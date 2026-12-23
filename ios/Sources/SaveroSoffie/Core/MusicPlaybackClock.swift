import Foundation
import Observation

// MARK: - Isolated 10Hz Playback Clock (Prevents RootView & MusicHubView Invalidations During Playback)

@MainActor
@Observable
final class MusicPlaybackClock {
    static let shared = MusicPlaybackClock()

    var currentTimeSeconds: Double = 0
    var durationSeconds: Double = 0

    var progressRatio: Double {
        guard durationSeconds > 0.5 else { return 0 }
        return min(1.0, max(0.0, currentTimeSeconds / durationSeconds))
    }

    private init() {}

    func reset() {
        currentTimeSeconds = 0
        durationSeconds = 0
    }
}
