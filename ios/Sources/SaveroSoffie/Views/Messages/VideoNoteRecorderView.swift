@preconcurrency import AVFoundation
import AVKit
import SwiftUI
import UIKit

// MARK: - Fullscreen Video Sheet & WhatsApp Interactive Circular Video Note Bubble (AVQueuePlayer + AVPlayerLooper + 1x/1.5x/2x + Progress Ring!)

struct ChatVideoPlayerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let url: URL
    @State private var player: AVPlayer?

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            if let player {
                VideoPlayer(player: player)
                    .ignoresSafeArea()
            }
            Button {
                player?.pause()
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(.black.opacity(0.55), in: Circle())
            }
            .padding(.top, 16)
            .padding(.trailing, 16)
        }
        .onAppear {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try? AVAudioSession.sharedInstance().setActive(true)
            let p = AVPlayer(url: url)
            player = p
            p.play()
        }
        .onDisappear {
            player?.pause()
            player = nil
        }
    }
}

// Dedicated @MainActor controller eliminates Swift 6 struct-capture warnings & guarantees smooth silent auto-loop + audio progress tracking
@MainActor
private final class CircularVideoNoteController: ObservableObject {
    @Published var queuePlayer: AVQueuePlayer?
    @Published var isPlayingAudio = false
    @Published var playbackProgress: Double = 0
    @Published var elapsedSeconds: Double = 0
    @Published var playbackRate: Float = 1.0

    private var playerLooper: AVPlayerLooper?
    private var loadedURL: URL?
    private var timeObserver: Any?
    private var duration: Double = 1.0

    var speedLabel: String {
        if playbackRate == 1.5 { return "1.5x" }
        if playbackRate == 2.0 { return "2x" }
        return "1x"
    }

    func ensureLoaded(url: URL?, duration: Double) {
        self.duration = max(0.5, duration)
        guard let url, loadedURL != url else { return }
        teardown()
        loadedURL = url

        let item = AVPlayerItem(url: url)
        let qp = AVQueuePlayer(playerItem: item)
        qp.isMuted = true
        qp.automaticallyWaitsToMinimizeStalling = true
        let looper = AVPlayerLooper(player: qp, templateItem: item)
        qp.play()

        queuePlayer = qp
        playerLooper = looper

        let interval = CMTime(seconds: 0.1, preferredTimescale: 600)
        timeObserver = qp.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] cmTime in
            let sec = CMTimeGetSeconds(cmTime)
            Task { @MainActor [weak self] in
                guard let self, self.isPlayingAudio else { return }
                let cur = sec.isFinite ? max(0, sec) : 0
                if self.playbackProgress > 0.85 && cur < 0.35 {
                    self.collapseToSilentLoop()
                } else {
                    self.elapsedSeconds = cur
                    self.playbackProgress = min(1.0, cur / max(0.5, self.duration))
                }
            }
        }
    }

    func toggleAudioPlayback(fallbackURL: URL?, onOpenFull: (URL) -> Void) {
        guard let targetURL = fallbackURL else { return }
        Haptics.tap()
        if queuePlayer == nil {
            ensureLoaded(url: targetURL, duration: duration)
        }
        guard let p = queuePlayer else {
            onOpenFull(targetURL)
            return
        }
        if isPlayingAudio {
            collapseToSilentLoop()
        } else {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try? AVAudioSession.sharedInstance().setActive(true)
            playbackProgress = 0
            elapsedSeconds = 0
            isPlayingAudio = true
            let rate = playbackRate
            p.isMuted = false
            p.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.isPlayingAudio else { return }
                    self.queuePlayer?.play()
                    self.queuePlayer?.rate = rate
                }
            }
        }
    }

    func cyclePlaybackSpeed() {
        if playbackRate == 1.0 {
            playbackRate = 1.5
        } else if playbackRate == 1.5 {
            playbackRate = 2.0
        } else {
            playbackRate = 1.0
        }
        if isPlayingAudio {
            queuePlayer?.rate = playbackRate
        }
    }

    func collapseToSilentLoop() {
        queuePlayer?.isMuted = true
        queuePlayer?.rate = 1.0
        isPlayingAudio = false
        playbackProgress = 0
        elapsedSeconds = 0
        playbackRate = 1.0
    }

    func teardown() {
        if let obs = timeObserver, let p = queuePlayer {
            p.removeTimeObserver(obs)
            timeObserver = nil
        }
        queuePlayer?.pause()
        playerLooper?.disableLooping()
        playerLooper = nil
        queuePlayer = nil
        loadedURL = nil
        isPlayingAudio = false
        playbackProgress = 0
        elapsedSeconds = 0
    }
}

struct CircularVideoNoteBubble: View {
    let url: URL?
    let duration: Double
    let isMine: Bool
    let onOpenFull: (URL) -> Void

    @StateObject private var ctrl = CircularVideoNoteController()

    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let isPlayingAudio = ctrl.isPlayingAudio
        let baseSize: CGFloat = isPlayingAudio ? 222 : 190

        ZStack(alignment: .topLeading) {
            ZStack {
                if let queuePlayer = ctrl.queuePlayer {
                    VideoNoteFillPlayer(player: queuePlayer)
                        .frame(width: baseSize, height: baseSize)
                        .clipShape(Circle())
                } else {
                    Circle()
                        .fill(theme.surface)
                        .frame(width: baseSize, height: baseSize)
                        .overlay {
                            ProgressView().tint(theme.secondaryInk)
                        }
                }

                // Subtle outer ring
                Circle()
                    .strokeBorder(
                        isPlayingAudio ? Color.white.opacity(0.24) : (isMine ? theme.accent.opacity(0.55) : theme.separator),
                        lineWidth: isPlayingAudio ? 3.5 : 2.5
                    )
                    .frame(width: baseSize, height: baseSize)

                // Live circular audio playback progress ring
                if isPlayingAudio {
                    Circle()
                        .trim(from: 0, to: min(1.0, max(0.02, ctrl.playbackProgress)))
                        .stroke(theme.accent, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: baseSize - 3.5, height: baseSize - 3.5)
                        .animation(.linear(duration: 0.1), value: ctrl.playbackProgress)
                }

                // Bottom Overlay: Duration + Audio state
                VStack {
                    Spacer()
                    HStack(spacing: 5) {
                        Image(systemName: isPlayingAudio ? "speaker.wave.2.fill" : "speaker.slash.fill")
                            .font(.system(size: 10, weight: .bold))
                        Text(formatTime(isPlayingAudio ? ctrl.elapsedSeconds : duration))
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(.black.opacity(0.58), in: Capsule())
                    .padding(.bottom, 10)
                }
            }
            .frame(width: baseSize, height: baseSize)
            .shadow(color: .black.opacity(isPlayingAudio ? 0.24 : 0.14), radius: isPlayingAudio ? 16 : 9, y: 4)
            .onTapGesture {
                ctrl.toggleAudioPlayback(fallbackURL: url, onOpenFull: onOpenFull)
            }

            // Exact WhatsApp `1x / 1.5x / 2x` speed toggle top-left while playing audio!
            if isPlayingAudio {
                Button {
                    Haptics.selection()
                    ctrl.cyclePlaybackSpeed()
                } label: {
                    Text(ctrl.speedLabel)
                        .font(.system(size: 11.5, weight: .bold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(.black.opacity(0.68), in: Capsule())
                        .overlay(Capsule().strokeBorder(.white.opacity(0.25), lineWidth: 0.6))
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.88))
                .offset(x: -6, y: 2)
                .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .animation(GraviMotion.pop, value: isPlayingAudio)
        .onAppear { ctrl.ensureLoaded(url: url, duration: duration) }
        .onChange(of: url) { _, newURL in ctrl.ensureLoaded(url: newURL, duration: duration) }
        .onDisappear { ctrl.teardown() }
    }

    private func formatTime(_ sec: Double) -> String {
        let s = max(0, Int(round(sec)))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

struct VideoNoteFillPlayer: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerContainerView {
        let v = PlayerContainerView()
        v.playerLayer.player = player
        v.playerLayer.videoGravity = .resizeAspectFill
        return v
    }

    func updateUIView(_ uiView: PlayerContainerView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
    }

    final class PlayerContainerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}
