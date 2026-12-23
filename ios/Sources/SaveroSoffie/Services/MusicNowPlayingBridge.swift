@preconcurrency import AVFoundation
import CoreImage
import Foundation
import MediaPlayer
import UIKit

// MARK: - Native iOS Lock Screen, Control Center, Audio Session & Artwork Visuals Bridge

extension MusicPlayerEngine {
    func activateBackgroundAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            if isPartnerCallActive {
                // Preserve `.playAndRecord` + `.mixWithOthers` owned by the live LiveKit partner call
                // so music and cinema audio coexist cleanly without interrupting WebRTC voice/video.
                try session.setActive(true)
                refreshAudioTelemetry()
                return
            }
            try session.setCategory(.playback, mode: .default, options: [])
            if #available(iOS 15.0, *) {
                try? session.setSupportsMultichannelContent(forcedDolbySpatial)
            }
            try session.setActive(true)
            refreshAudioTelemetry()
        } catch {
            // Non-fatal on simulator / interrupted state
        }
    }

    nonisolated private static func bindRemoteCommand(
        _ command: MPRemoteCommand,
        action: @escaping @Sendable (MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus
    ) {
        command.addTarget { event in
            action(event)
        }
    }

    nonisolated private static func makeNowPlayingArtwork(from image: UIImage) -> MPMediaItemArtwork {
        let size = image.size
        return MPMediaItemArtwork(boundsSize: size) { _ in
            image
        }
    }

    func setupRemoteCommandCenter() {
        let cc = MPRemoteCommandCenter.shared()
        cc.playCommand.isEnabled = true
        cc.pauseCommand.isEnabled = true
        cc.togglePlayPauseCommand.isEnabled = true
        cc.nextTrackCommand.isEnabled = true
        cc.previousTrackCommand.isEnabled = true
        cc.changePlaybackPositionCommand.isEnabled = true

        Self.bindRemoteCommand(cc.playCommand) { [weak self] _ in
            Task { @MainActor [weak self] in self?.resumePlayback() }
            return .success
        }
        Self.bindRemoteCommand(cc.pauseCommand) { [weak self] _ in
            Task { @MainActor [weak self] in self?.pausePlayback() }
            return .success
        }
        Self.bindRemoteCommand(cc.togglePlayPauseCommand) { [weak self] _ in
            Task { @MainActor [weak self] in self?.togglePlayPause() }
            return .success
        }
        Self.bindRemoteCommand(cc.nextTrackCommand) { [weak self] _ in
            Task { @MainActor [weak self] in self?.nextTrack(userInitiated: true) }
            return .success
        }
        Self.bindRemoteCommand(cc.previousTrackCommand) { [weak self] _ in
            Task { @MainActor [weak self] in self?.previousTrack() }
            return .success
        }
        Self.bindRemoteCommand(cc.changePlaybackPositionCommand) { [weak self] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            let target = posEvent.positionTime
            Task { @MainActor [weak self] in self?.seek(to: target) }
            return .success
        }
    }

    func updateNowPlayingInfo() {
        guard let track = currentTrack else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: isJamActive ? "\(track.artist) · Dengar Bareng" : track.artist,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTimeSeconds,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
        if let album = track.album, !album.isEmpty {
            info[MPMediaItemPropertyAlbumTitle] = album
        }
        if durationSeconds > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = durationSeconds
        }
        if let art = currentArtworkImage {
            info[MPMediaItemPropertyArtwork] = Self.makeNowPlayingArtwork(from: art)
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    func setupTimeObserver() {
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] cm in
            let sec = CMTimeGetSeconds(cm)
            Task { @MainActor [weak self] in
                guard let self, !self.isUsingDeckEngine, !self.isScrubbingVinyl else { return }
                if sec.isFinite && sec >= 0 {
                    self.currentTimeSeconds = sec
                }
                if let item = self.player.currentItem {
                    let dur = CMTimeGetSeconds(item.duration)
                    if dur.isFinite && dur > 1.0 && abs(self.durationSeconds - dur) > 0.5 {
                        self.durationSeconds = dur
                        self.updateNowPlayingInfo()
                    }
                }
                if let endLimit = self.noteClipEndSeconds, self.currentTimeSeconds >= endLimit {
                    self.noteClipEndSeconds = nil
                    self.pausePlayback(broadcast: false)
                    return
                }
            }
        }
    }

    func recomputeCachedArtworkVisuals(image: UIImage?, gen: UInt64) {
        let mode = vinylColorMode
        Task.detached(priority: .utility) { [weak self] in
            let pal = VinylPalette.resolve(mode: mode, artwork: image)
            let blurred = Self.makePreBlurredBackdrop(from: image)
            await MainActor.run { [weak self] in
                guard let self, self.playbackGeneration == gen else { return }
                self.cachedVinylPalette = pal
                if let blurred {
                    self.cachedSoftBackdropImage = blurred
                }
            }
        }
    }

    /// Pre-blurs artwork ONCE on a tiny 64×64 canvas off the Main Thread (~0.8 ms total)
    /// so Player & Lyrics render at locked 60-120fps with ZERO live GPU `.blur(radius: 75)`!
    nonisolated static func makePreBlurredBackdrop(from image: UIImage?) -> UIImage? {
        guard let image, let cg = image.cgImage else { return nil }
        let side: CGFloat = 64
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side))
        let tiny = renderer.image { _ in
            UIImage(cgImage: cg).draw(in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        guard let ciIn = CIImage(image: tiny) else { return tiny }
        let clamped = ciIn.clampedToExtent()
        guard let filter = CIFilter(name: "CIGaussianBlur") else { return tiny }
        filter.setValue(clamped, forKey: kCIInputImageKey)
        filter.setValue(9.5, forKey: kCIInputRadiusKey)
        guard let ciOut = filter.outputImage?.cropped(to: ciIn.extent) else { return tiny }
        let ctx = CIContext(options: [.useSoftwareRenderer: false])
        guard let outCG = ctx.createCGImage(ciOut, from: ciIn.extent) else { return tiny }
        return UIImage(cgImage: outCG)
    }

    func setupSessionObservers() {
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] notif in
            let rawType = notif.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let rawOpt = notif.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt
            Task { @MainActor [weak self] in
                guard let self, let rawType, let type = AVAudioSession.InterruptionType(rawValue: rawType) else { return }
                if type == .began {
                    self.wasPlayingBeforeInterruption = self.isPlaying
                    if self.isPlaying {
                        self.pausePlayback(broadcast: false)
                    }
                } else if type == .ended {
                    let opts = AVAudioSession.InterruptionOptions(rawValue: rawOpt ?? 0)
                    if opts.contains(.shouldResume) && self.wasPlayingBeforeInterruption {
                        self.resumePlayback(broadcast: false)
                    }
                    self.wasPlayingBeforeInterruption = false
                }
            }
        }

        routeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] notif in
            let rawReason = notif.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            Task { @MainActor [weak self] in
                guard let self, let rawReason,
                      let reason = AVAudioSession.RouteChangeReason(rawValue: rawReason) else { return }
                if reason == .oldDeviceUnavailable && self.isPlaying {
                    self.pausePlayback()
                }
                self.refreshAudioTelemetry()
            }
        }
    }

    func recordRecentlyPlayed(_ track: MusicTrack) {
        recentlyPlayed.removeAll { $0.id == track.id }
        recentlyPlayed.insert(track, at: 0)
        if recentlyPlayed.count > 24 {
            recentlyPlayed = Array(recentlyPlayed.prefix(24))
        }
        if let encoded = try? JSONEncoder().encode(recentlyPlayed) {
            UserDefaults.standard.set(encoded, forKey: recentKey)
        }
    }
}
