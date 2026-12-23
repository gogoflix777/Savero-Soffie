import AVFoundation
import Foundation
import Observation

// MARK: - Free Apple iTunes Search Music Service + 30-Second Preview Player for Instagram-Style Notes

enum MusicSearchService {
    private struct SearchResponse: Decodable {
        let results: [RawTrack]
    }

    private struct RawTrack: Decodable {
        let trackId: Int?
        let trackName: String?
        let artistName: String?
        let artworkUrl100: String?
        let previewUrl: String?
    }

    static func search(query: String) async throws -> [ItunesMusicTrack] {
        let clean = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let term = clean.isEmpty ? "Tulus Nadin Amizah Hindia" : clean
        var comps = URLComponents(string: "https://itunes.apple.com/search")!
        comps.queryItems = [
            URLQueryItem(name: "term", value: term),
            URLQueryItem(name: "media", value: "music"),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "country", value: "ID"),
            URLQueryItem(name: "limit", value: "16")
        ]
        guard let url = comps.url else { return [] }
        let (data, _) = try await URLSession.shared.data(from: url)
        let decoded = try JSONDecoder().decode(SearchResponse.self, from: data)
        return decoded.results.compactMap { raw in
            guard let id = raw.trackId, let title = raw.trackName, let artist = raw.artistName else { return nil }
            let hiResArt = raw.artworkUrl100?.replacingOccurrences(of: "100x100bb", with: "300x300bb")
            return ItunesMusicTrack(
                id: id,
                title: title,
                artist: artist,
                artworkUrl: hiResArt,
                previewUrl: raw.previewUrl
            )
        }
    }
}

@MainActor
@Observable
final class NoteMusicPlayer {
    static let shared = NoteMusicPlayer()

    var playingPreviewURL: String? = nil
    var isPlaying: Bool = false

    private var player: AVPlayer?
    private var endObserver: NSObjectProtocol?

    private init() {}

    func toggle(previewURLString: String?) {
        guard let raw = previewURLString, let url = URL(string: raw) else { return }
        if playingPreviewURL == raw && isPlaying {
            stop()
            return
        }
        stop()

        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default)
        try? session.setActive(true)

        let item = AVPlayerItem(url: url)
        let p = AVPlayer(playerItem: item)
        player = p
        playingPreviewURL = raw
        isPlaying = true
        p.play()

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.stop()
            }
        }
    }

    func stop() {
        player?.pause()
        player = nil
        if let obs = endObserver {
            NotificationCenter.default.removeObserver(obs)
            endObserver = nil
        }
        isPlaying = false
        playingPreviewURL = nil
    }
}
