import Foundation

// MARK: - Genius + Wikipedia + Mimo Song Insights & Interactive Mimo Music Q&A Client

private struct GetSongInsightsRequest: Encodable, Sendable {
    let action: String
    let title: String
    let artist: String
    let lyricsLines: [String]
    let forceRefresh: Bool
}

private struct AskMimoSongHistoryTurn: Encodable, Sendable {
    let role: String
    let text: String
}

private struct AskMimoSongRequest: Encodable, Sendable {
    let action: String
    let title: String
    let artist: String
    let senderProfile: String
    let question: String
    let selectedLyric: String?
    let storySummary: String?
    let geniusUrl: String?
    let lyricsExcerpt: String?
    let annotations: [SongLyricAnnotation]
    let history: [AskMimoSongHistoryTurn]
}

struct AskMimoSongResponse: Decodable, Sendable {
    let ok: Bool?
    let reply: String?
    let usedGeniusContext: Bool?
    let usedWebSearch: Bool?
    let error: String?
}

actor MusicInsightsService {
    static let shared = MusicInsightsService()

    private var memoryCache: [String: SongInsightsResult] = [:]

    func cached(for track: MusicTrack) -> SongInsightsResult? {
        memoryCache[cacheKey(for: track)]
    }

    func fetchInsights(
        for track: MusicTrack,
        lyricsLines: [String] = [],
        forceRefresh: Bool = false
    ) async throws -> SongInsightsResult {
        let key = cacheKey(for: track)
        if !forceRefresh, let hit = memoryCache[key] {
            return hit
        }

        let payload = GetSongInsightsRequest(
            action: "get_insights",
            title: track.title,
            artist: track.artist,
            lyricsLines: Array(lyricsLines.prefix(80)),
            forceRefresh: forceRefresh
        )
        let decoded: SongInsightsResult = try await EdgeFunctionClient.shared.post(
            slug: "music-insights",
            body: payload,
            timeout: 35,
            errorDomain: "MusicInsightsService"
        )
        memoryCache[key] = decoded
        return decoded
    }

    /// Interactive Q&A with Mimo where Mimo directly sees the Genius song story, original Genius annotations & lyrics!
    func askMimoAboutSong(
        track: MusicTrack,
        senderProfile: CoupleProfile,
        question: String,
        selectedLyric: String? = nil,
        insights: SongInsightsResult? = nil,
        lyricsLines: [String] = [],
        history: [MimoSongChatTurn] = []
    ) async throws -> AskMimoSongResponse {
        let excerpt = lyricsLines.prefix(60).joined(separator: "\n")
        let payload = AskMimoSongRequest(
            action: "ask_mimo",
            title: track.title,
            artist: track.artist,
            senderProfile: senderProfile.rawValue,
            question: question,
            selectedLyric: selectedLyric,
            storySummary: insights?.storySummary,
            geniusUrl: insights?.geniusUrl,
            lyricsExcerpt: excerpt.isEmpty ? nil : excerpt,
            annotations: insights?.annotations ?? [],
            history: history.suffix(6).map { AskMimoSongHistoryTurn(role: $0.role, text: $0.text) }
        )
        return try await EdgeFunctionClient.shared.post(
            slug: "music-insights",
            body: payload,
            timeout: 40,
            errorDomain: "MusicInsightsService"
        )
    }

    private func cacheKey(for track: MusicTrack) -> String {
        "\(track.title.lowercased())|\(track.artist.lowercased())"
    }

    /// Calls `music-insights` action `recommend_next` (Gemini 3.5 + BaRT taste signals) for Spotify-style Smart Shuffle AI!
    func fetchAISmartRecommendations(
        currentTitle: String,
        currentArtist: String,
        currentBpm: Double?,
        currentEnergy: Double?,
        topArtists: [String],
        likedSongs: [String],
        skippedArtists: [String],
        excludeTitles: [String]
    ) async -> [AISmartRecommendationSeed] {
        struct RecRequest: Encodable, Sendable {
            let action: String
            let currentTitle: String
            let currentArtist: String
            let currentBpm: Double?
            let currentEnergy: Double?
            let topArtists: [String]
            let likedSongs: [String]
            let skippedArtists: [String]
            let excludeTitles: [String]
            let timeOfDay: String
        }
        struct RecResponse: Decodable, Sendable {
            let ok: Bool?
            let recommendations: [AISmartRecommendationSeed]?
        }

        let hour = Calendar.current.component(.hour, from: Date())
        let timeLabel: String = {
            switch hour {
            case 5..<11: return "pagi"
            case 11..<15: return "siang"
            case 15..<19: return "sore"
            default: return "malam"
            }
        }()

        let payload = RecRequest(
            action: "recommend_next",
            currentTitle: currentTitle,
            currentArtist: currentArtist,
            currentBpm: currentBpm,
            currentEnergy: currentEnergy,
            topArtists: topArtists,
            likedSongs: likedSongs,
            skippedArtists: skippedArtists,
            excludeTitles: excludeTitles,
            timeOfDay: timeLabel
        )
        guard let decoded: RecResponse = try? await EdgeFunctionClient.shared.post(
            slug: "music-insights",
            body: payload,
            timeout: 18,
            errorDomain: "MusicInsightsService"
        ) else {
            return []
        }
        return decoded.recommendations ?? []
    }
}
