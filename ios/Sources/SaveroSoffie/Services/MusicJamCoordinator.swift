@preconcurrency import AVFoundation
import Foundation

// MARK: - Listen Together Jam Coordinator (Anchored Clock Sync + Co-Pilot DJ + Presence)

extension MusicPlayerEngine {
    func startListenTogether(autoJoinPartnerInCall: Bool = false) {
        let me = activeProfileProvider?().rawValue ?? "Savero"
        let sid = jamSessionId ?? UUID().uuidString.lowercased()
        jamSessionId = sid
        jamHostProfile = me
        lastJamUpdatedBy = me
        isJamActive = true
        startJamHeartbeat()
        let action = autoJoinPartnerInCall ? "auto_join_call" : "sync"
        broadcastCurrentJamState(leadMs: isPlaying ? 350 : 0, action: action)
        broadcastPresence()

        if !autoJoinPartnerInCall, let track = currentTrack {
            onNotifyPartnerJamStart?(track, sid)
        }
    }

    func leaveListenTogether() {
        guard isJamActive else { return }
        let me = activeProfileProvider?().rawValue ?? "Savero"
        let sid = jamSessionId ?? ""
        isJamActive = false
        jamHeartbeatTask?.cancel()
        jamHeartbeatTask = nil
        let leavePkt = ListenTogetherPacket(
            sessionId: sid,
            action: "leave",
            hostProfile: jamHostProfile ?? me,
            updatedBy: me,
            track: currentTrack,
            queue: [],
            currentIndex: 0,
            positionMs: currentTimeSeconds * 1000.0,
            anchorMs: Date().timeIntervalSince1970 * 1000.0,
            isPlaying: false,
            sentAtMs: Date().timeIntervalSince1970 * 1000.0
        )
        onBroadcastJam?(leavePkt)
        jamSessionId = nil
        jamHostProfile = nil
        lastJamUpdatedBy = nil
        broadcastPresence()
    }

    /// Joins partner's active track or Jam session immediately!
    func joinPartnerListening() {
        guard let partner = partnerListening, let track = partner.track else { return }
        let me = activeProfileProvider?().rawValue ?? "Savero"
        let sid = partner.sessionId ?? UUID().uuidString.lowercased()
        jamSessionId = sid
        jamHostProfile = partner.profile
        lastJamUpdatedBy = partner.profile
        isJamActive = true
        startJamHeartbeat()

        // Request exact anchored timestamp from partner + immediately warm up the track
        let reqPkt = ListenTogetherPacket(
            sessionId: sid,
            action: "request_sync",
            hostProfile: partner.profile,
            updatedBy: me,
            track: track,
            queue: [],
            currentIndex: 0,
            positionMs: 0,
            anchorMs: Date().timeIntervalSince1970 * 1000.0,
            isPlaying: partner.isPlaying,
            sentAtMs: Date().timeIntervalSince1970 * 1000.0
        )
        onBroadcastJam?(reqPkt)
        if currentTrack?.id != track.id {
            playTrackWithRadio(track, startSeconds: 0, autoOpenPlayer: true)
        } else {
            isFullPlayerPresented = true
        }
        broadcastPresence()
    }

    func handleIncomingPresence(_ packet: ListeningPresencePacket) {
        let me = activeProfileProvider?().rawValue ?? ""
        guard packet.profile != me else { return }
        // Ignore stale presence older than 10 minutes
        let ageSec = Date().timeIntervalSince1970 - (packet.updatedAtMs / 1000.0)
        if ageSec > 600 || packet.track == nil {
            partnerListening = nil
        } else {
            partnerListening = packet
        }
    }

    func handleIncomingJamPacket(_ packet: ListenTogetherPacket) {
        let me = activeProfileProvider?().rawValue ?? ""
        guard packet.updatedBy != me else { return }

        if packet.action == "request_sync" {
            if isJamActive || currentTrack != nil {
                isJamActive = true
                if jamSessionId == nil { jamSessionId = packet.sessionId }
                if jamHostProfile == nil { jamHostProfile = me }
                startJamHeartbeat()
                broadcastCurrentJamState(leadMs: 250)
            }
            return
        }

        if packet.action == "leave" {
            if packet.sessionId == jamSessionId {
                lastJamUpdatedBy = packet.updatedBy
            }
            return
        }

        let shouldAutoJoinInCall = (packet.action == "auto_join_call" && isPartnerCallActive)
        if shouldAutoJoinInCall {
            let wasAlreadyInSession = isJamActive && jamSessionId == packet.sessionId
            isJamActive = true
            jamSessionId = packet.sessionId
            jamHostProfile = packet.hostProfile
            lastJamUpdatedBy = packet.updatedBy
            if !wasAlreadyInSession {
                startJamHeartbeat()
            }
        }

        // Only auto-apply sync packets if user is in this Jam session (or auto-joined via active partner call)
        guard isJamActive else { return }

        isApplyingRemoteSync = true
        defer { isApplyingRemoteSync = false }

        jamSessionId = packet.sessionId
        jamHostProfile = packet.hostProfile
        lastJamUpdatedBy = packet.updatedBy

        let nowMs = Date().timeIntervalSince1970 * 1000.0
        let elapsedSinceAnchorMs = packet.isPlaying ? max(0, nowMs - packet.anchorMs) : 0
        let targetSec = max(0, (packet.positionMs + elapsedSinceAnchorMs) / 1000.0)

        let previousTrackId = currentTrack?.id

        if !packet.queue.isEmpty {
            queue = packet.queue
            currentIndex = max(0, min(packet.currentIndex, queue.count - 1))
        } else if let remoteTrack = packet.track, currentTrack?.id != remoteTrack.id {
            queue = [remoteTrack]
            currentIndex = 0
        }

        guard let targetTrack = packet.track ?? currentTrack else { return }
        let needsTrackMount = (previousTrackId != targetTrack.id)
            || (!isUsingDeckEngine && player.currentItem == nil)
            || (isUsingDeckEngine && deckEngine.activeDeck.fileURL == nil)

        if needsTrackMount {
            // Never forces `isFullPlayerPresented = true` so in-call auto-join never hijacks Call or Cinema screens.
            startCurrentTrack(seekSeconds: targetSec, autoPlay: packet.isPlaying, broadcastJam: false)
        } else {
            // Drift check: only seek if off by >= 1.15 seconds so playback never stutters!
            let drift = abs(currentTimeSeconds - targetSec)
            if drift >= 1.15 {
                if isUsingDeckEngine {
                    deckEngine.seek(to: targetSec, keepPlaying: packet.isPlaying)
                } else {
                    let cm = CMTime(seconds: targetSec, preferredTimescale: 600)
                    player.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero)
                }
                currentTimeSeconds = targetSec
                applyEffectiveOutputVolume()
            }
            if packet.isPlaying && !isPlaying {
                activateBackgroundAudioSession()
                if isUsingDeckEngine { deckEngine.play() } else { player.play() }
                applyEffectiveOutputVolume()
                isPlaying = true
            } else if !packet.isPlaying && isPlaying {
                if isUsingDeckEngine { deckEngine.pause() } else { player.pause() }
                isPlaying = false
            }
            updateNowPlayingInfo()
        }

        if shouldAutoJoinInCall {
            broadcastPresence()
        }
    }

    func broadcastCurrentJamState(leadMs: Double, action: String = "sync") {
        guard isJamActive else { return }
        let me = activeProfileProvider?().rawValue ?? "Savero"
        let sid = jamSessionId ?? UUID().uuidString.lowercased()
        jamSessionId = sid
        let nowMs = Date().timeIntervalSince1970 * 1000.0
        let pkt = ListenTogetherPacket(
            sessionId: sid,
            action: action,
            hostProfile: jamHostProfile ?? me,
            updatedBy: me,
            track: currentTrack,
            queue: Array(queue.prefix(25)),
            currentIndex: currentIndex,
            positionMs: currentTimeSeconds * 1000.0,
            anchorMs: nowMs + leadMs,
            isPlaying: isPlaying,
            sentAtMs: nowMs
        )
        onBroadcastJam?(pkt)
    }

    func startJamHeartbeat() {
        jamHeartbeatTask?.cancel()
        jamHeartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(6))
                guard !Task.isCancelled else { break }
                await MainActor.run { [weak self] in
                    guard let self, self.isJamActive, self.isPlaying else { return }
                    let me = self.activeProfileProvider?().rawValue ?? ""
                    if self.lastJamUpdatedBy == me || self.jamHostProfile == me {
                        self.broadcastCurrentJamState(leadMs: 0)
                    }
                }
            }
        }
    }

    func broadcastPresence() {
        let me = activeProfileProvider?().rawValue ?? "Savero"
        let pkt = ListeningPresencePacket(
            profile: me,
            track: isPlaying ? currentTrack : nil,
            isPlaying: isPlaying,
            isInJam: isJamActive,
            sessionId: jamSessionId,
            updatedAtMs: Date().timeIntervalSince1970 * 1000.0
        )
        onBroadcastPresence?(pkt)
        onPersistListeningState?(currentTrack, isPlaying, isJamActive, jamSessionId)
    }
}
