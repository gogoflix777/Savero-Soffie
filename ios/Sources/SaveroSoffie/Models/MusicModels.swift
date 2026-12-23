import Foundation
import SwiftUI

// MARK: - Core Music Track, Playlist, Lyrics, Canvas & Listen Together Models (Phase 7 / Tahap 1)

struct MusicTrack: Codable, Identifiable, Hashable, Sendable {
    let id: String // Usually YouTube videoId (e.g., "1RrF6Ee_io0") or stable fallback key
    var youtubeVideoId: String?
    var title: String
    var artist: String
    var album: String?
    var durationSeconds: Double
    var artworkUrl: String?
    var previewUrl: String? // Optional iTunes 30s fallback preview URL

    var resolvedArtworkURL: URL? {
        guard let artworkUrl, !artworkUrl.isEmpty else { return nil }
        return URL(string: artworkUrl)
    }

    var formattedDuration: String {
        let total = max(0, Int(round(durationSeconds)))
        guard total > 0 else { return "" }
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    static func fromItunes(_ item: ItunesMusicTrack, videoId: String? = nil, duration: Double = 30) -> MusicTrack {
        MusicTrack(
            id: videoId ?? "itunes-\(item.id)",
            youtubeVideoId: videoId,
            title: item.title,
            artist: item.artist,
            album: nil,
            durationSeconds: duration,
            artworkUrl: item.artworkUrl,
            previewUrl: item.previewUrl
        )
    }
}

struct CoupleMusicTrackRow: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var playlistName: String
    var youtubeVideoId: String
    var title: String
    var artist: String
    var album: String?
    var durationSeconds: Double
    var artworkUrl: String?
    var addedBy: String
    var isFavorite: Bool
    let createdAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case playlistName = "playlist_name"
        case youtubeVideoId = "youtube_video_id"
        case title
        case artist
        case album
        case durationSeconds = "duration_seconds"
        case artworkUrl = "artwork_url"
        case addedBy = "added_by"
        case isFavorite = "is_favorite"
        case createdAt = "created_at"
    }

    func toMusicTrack() -> MusicTrack {
        MusicTrack(
            id: youtubeVideoId,
            youtubeVideoId: youtubeVideoId,
            title: title,
            artist: artist,
            album: album,
            durationSeconds: durationSeconds,
            artworkUrl: artworkUrl,
            previewUrl: nil
        )
    }
}

struct MusicShelf: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let tracks: [MusicTrack]
}

struct ResolvedAudioStream: Equatable, Sendable {
    let url: URL
    let headers: [String: String]
    let mimeType: String
    let bitrateKbps: Int?
    let sampleRateHz: Int?
    let clientName: String
    let isHLS: Bool
    let isPreviewFallback: Bool
    let downloadUrl: URL?
    let downloadHeaders: [String: String]
    let initRangeStart: Int64?
    let initRangeEnd: Int64?
    let indexRangeStart: Int64?
    let indexRangeEnd: Int64?
    let contentLength: Int64?

    init(
        url: URL,
        headers: [String: String],
        mimeType: String,
        bitrateKbps: Int?,
        sampleRateHz: Int?,
        clientName: String,
        isHLS: Bool,
        isPreviewFallback: Bool,
        downloadUrl: URL? = nil,
        downloadHeaders: [String: String] = [:],
        initRangeStart: Int64? = nil,
        initRangeEnd: Int64? = nil,
        indexRangeStart: Int64? = nil,
        indexRangeEnd: Int64? = nil,
        contentLength: Int64? = nil
    ) {
        self.url = url
        self.headers = headers
        self.mimeType = mimeType
        self.bitrateKbps = bitrateKbps
        self.sampleRateHz = sampleRateHz
        self.clientName = clientName
        self.isHLS = isHLS
        self.isPreviewFallback = isPreviewFallback
        self.downloadUrl = downloadUrl
        self.downloadHeaders = downloadHeaders
        self.initRangeStart = initRangeStart
        self.initRangeEnd = initRangeEnd
        self.indexRangeStart = indexRangeStart
        self.indexRangeEnd = indexRangeEnd
        self.contentLength = contentLength
    }

    var hasDashIndexRanges: Bool {
        guard let iStart = initRangeStart, let iEnd = initRangeEnd,
              let xStart = indexRangeStart, let xEnd = indexRangeEnd else {
            return false
        }
        return iEnd > iStart && xEnd > xStart
    }

    var qualityLabel: String {
        if isPreviewFallback { return "Preview 30s" }
        if let kbps = bitrateKbps, kbps > 0 {
            return isHLS ? "HLS AAC \(kbps) kbps" : "AAC \(kbps) kbps"
        }
        return isHLS ? "HLS AAC" : "AAC"
    }
}

struct SpotifyTrackReference: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let title: String
    let artist: String
    let durationSeconds: Double

    var searchQuery: String {
        "\(title) \(artist)".trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct SpotifyImportResult: Equatable, Sendable {
    let collectionTitle: String
    var coverArtworkUrl: String? = nil
    let tracks: [SpotifyTrackReference]
}

// MARK: - Synced Lyrics (Word-by-Word TTML + Line-Synced LRC + Translation)

struct LyricWord: Identifiable, Hashable, Sendable {
    let id: Int
    let text: String
    let startMs: Double
    let endMs: Double
    var trailingSpace: Bool = true
}

struct LyricLine: Identifiable, Hashable, Sendable {
    let id: Int
    let timeMs: Double
    let endMs: Double?
    let text: String
    var translatedText: String?
    let words: [LyricWord]

    var isWordSynced: Bool { !words.isEmpty }
}

struct SyncedLyricsResult: Sendable {
    let sourceLabel: String
    let isWordSynced: Bool
    let isSynced: Bool
    var lines: [LyricLine]

    func activeLineIndex(atSeconds seconds: Double) -> Int? {
        guard isSynced, !lines.isEmpty else { return nil }
        let ms = seconds * 1000.0 + 140.0 // slight visual lead for crisp karaoke feel
        var best: Int? = nil
        for (idx, line) in lines.enumerated() {
            if line.timeMs <= ms {
                best = idx
            } else {
                break
            }
        }
        return best
    }
}

// MARK: - Apple Music Motion Artwork (Looping HLS Cover)

struct MotionArtworkAsset: Equatable, Sendable {
    let squareURL: URL?
    let portraitURL: URL?
    let sourceLabel: String

    var bestURL: URL? { portraitURL ?? squareURL }
}

// MARK: - Full Player Skins (Vinyl · Poster · MV)

enum MusicPlayerSkin: String, CaseIterable, Identifiable, Codable, Sendable {
    case vinyl
    case poster
    case mv

    var id: String { rawValue }

    var label: String {
        switch self {
        case .vinyl: return "Vinyl"
        case .poster: return "Poster"
        case .mv: return "MV"
        }
    }

    var systemImage: String {
        switch self {
        case .vinyl: return "record.circle"
        case .poster: return "square.inset.filled"
        case .mv: return "play.rectangle"
        }
    }
}

struct ResolvedMusicVideo: Equatable, Sendable {
    let videoId: String
    let title: String
    let streamURL: URL?
    let headers: [String: String]
    let isHLS: Bool
}

enum MusicRepeatMode: String, CaseIterable, Sendable {
    case off
    case all
    case one

    var next: MusicRepeatMode {
        switch self {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }

    var systemImage: String {
        switch self {
        case .off, .all: return "repeat"
        case .one: return "repeat.1"
        }
    }
}

// MARK: - Listen Together (Anchored Clock Sync + Co-Pilot DJ over Supabase Realtime Broadcast)

struct ListenTogetherPacket: Codable, Sendable {
    let sessionId: String
    let action: String // "sync", "leave", "request_sync"
    let hostProfile: String
    let updatedBy: String
    let track: MusicTrack?
    let queue: [MusicTrack]
    let currentIndex: Int
    let positionMs: Double
    let anchorMs: Double // UTC epoch ms when playhead was at positionMs (+350ms lead time on play/seek)
    let isPlaying: Bool
    let sentAtMs: Double
}

struct ListeningPresencePacket: Codable, Sendable {
    let profile: String
    let track: MusicTrack?
    let isPlaying: Bool
    let isInJam: Bool
    let sessionId: String?
    let updatedAtMs: Double
}

// MARK: - Phase 7B (v1.4.0): Audio Studio, Forced Dolby Spatial, 10-Band EQ, AutoMix BPM & Vinyl Studio Models

enum AudioQualityPreference: String, CaseIterable, Identifiable, Codable, Sendable {
    case high
    case low

    var id: String { rawValue }

    var label: String {
        switch self {
        case .high: return "Tinggi (131 kbps)"
        case .low: return "Hemat Data (50 kbps)"
        }
    }

    var shortLabel: String {
        switch self {
        case .high: return "Tinggi"
        case .low: return "Hemat"
        }
    }

    var detail: String {
        switch self {
        case .high: return "AAC-LC 131 kbps · 44.1 kHz Stereo (Default, jernih & penuh)"
        case .low: return "HE-AAC 50 kbps · Hemat kuota untuk sinyal lemah / perjalanan"
        }
    }
}

enum AutoMixMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case automix
    case crossfade
    case off

    var id: String { rawValue }

    var label: String {
        switch self {
        case .automix: return "AutoMix BPM"
        case .crossfade: return "Crossfade"
        case .off: return "Mati"
        }
    }

    var detail: String {
        switch self {
        case .automix: return "Menyamakan tempo BPM + DJ Bass Swap mulus ala Apple Music & ReChord"
        case .crossfade: return "Transisi equal-power halus antar lagu tanpa jeda sunyi"
        case .off: return "Putar normal sampai akhir lagu"
        }
    }
}

enum SpatialDolbyStrength: String, CaseIterable, Identifiable, Codable, Sendable {
    case balanced
    case cinema

    var id: String { rawValue }

    var label: String {
        switch self {
        case .balanced: return "Balanced"
        case .cinema: return "Cinema 3D"
        }
    }

    var widthGain: Float {
        switch self {
        case .balanced: return 1.65
        case .cinema: return 2.25
        }
    }

    var crossfeedGain: Float {
        switch self {
        case .balanced: return 0.14
        case .cinema: return 0.21
        }
    }

    var outputGain: Float {
        switch self {
        case .balanced: return 0.88
        case .cinema: return 0.82
        }
    }

    var airWetMix: Float {
        switch self {
        case .balanced: return 4.5
        case .cinema: return 8.5
        }
    }
}

enum EqualizerPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case dolbyCinema
    case vocalWarm
    case deepBass
    case acoustic
    case lateNight
    case flat
    case custom

    var id: String { rawValue }

    static let selectablePresets: [EqualizerPreset] = [.dolbyCinema, .vocalWarm, .deepBass, .acoustic, .lateNight, .flat]
    static let bandFrequencies: [Float] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    static let bandLabels: [String] = ["32", "64", "125", "250", "500", "1K", "2K", "4K", "8K", "16K"]

    var label: String {
        switch self {
        case .dolbyCinema: return "Dolby Cinema"
        case .vocalWarm: return "Vokal Hangat"
        case .deepBass: return "Deep Bass"
        case .acoustic: return "Akustik"
        case .lateNight: return "Santai Malam"
        case .flat: return "Flat"
        case .custom: return "Kustom"
        }
    }

    var gainsDb: [Float] {
        switch self {
        case .dolbyCinema: return [3.2, 2.6, 1.4, -0.4, 0.2, 1.0, 2.0, 2.8, 3.0, 2.4]
        case .vocalWarm:   return [-0.5, 0.5, 1.2, 1.8, 2.4, 3.2, 2.6, 1.2, 0.4, 0.0]
        case .deepBass:    return [5.2, 4.6, 3.0, 1.0, -0.5, 0.0, 0.8, 1.4, 1.8, 1.2]
        case .acoustic:    return [1.2, 1.0, 0.6, 0.4, 1.2, 1.4, 2.0, 2.4, 2.0, 1.6]
        case .lateNight:   return [2.2, 1.8, 0.8, 0.0, 0.6, 1.2, 0.8, -0.4, -1.2, -1.8]
        case .flat:        return [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        case .custom:      return [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        }
    }
}

enum VinylFinish: String, CaseIterable, Identifiable, Codable, Sendable {
    case marbled
    case plain
    case translucent
    case smoked
    case swirl
    case galaxy
    case splatter
    case split
    case metallic
    case pictureDisc
    case pinwheel
    case goldRecord

    var id: String { rawValue }

    var label: String {
        switch self {
        case .marbled: return "Marbled"
        case .plain: return "Plain"
        case .translucent: return "Translucent"
        case .smoked: return "Smoked"
        case .swirl: return "Swirl"
        case .galaxy: return "Galaxy"
        case .splatter: return "Splatter"
        case .split: return "Split"
        case .metallic: return "Metallic"
        case .pictureDisc: return "Picture Disc"
        case .pinwheel: return "Pinwheel"
        case .goldRecord: return "Gold Record"
        }
    }
}

enum VinylColorMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case matchArtwork
    case classicBlack
    case roseGold
    case emerald
    case midnightBlue

    var id: String { rawValue }

    var label: String {
        switch self {
        case .matchArtwork: return "Ikut Cover"
        case .classicBlack: return "Hitam Klasik"
        case .roseGold: return "Rose"
        case .emerald: return "Emerald"
        case .midnightBlue: return "Midnight"
        }
    }
}

struct TrackBeatAnalysis: Codable, Sendable, Equatable {
    let videoId: String
    let bpm: Double
    let confidence: Double
    let introEntrySeconds: Double
    let outroStartSeconds: Double
    let durationSeconds: Double
    var firstBeatSeconds: Double = 0.0
    var energyScore: Double = 0.55 // 0.0 (calm acoustic) ... 1.0 (high energy)
}

struct AudioOutputTelemetry: Equatable, Sendable {
    var sampleRateHz: Double = 44_100
    var outputChannels: Int = 2
    var routeName: String = "iPhone"
    var isEngineDSPActive: Bool = false
    var isSpatialDolbyActive: Bool = true
    var activeBpm: Double? = nil
    var nextBpm: Double? = nil
    var isAutoMixing: Bool = false
    var autoMixStatusLabel: String? = nil

    var formattedSampleRate: String {
        let khz = sampleRateHz / 1000.0
        if abs(khz.rounded() - khz) < 0.05 {
            return String(format: "%.0f kHz", khz)
        }
        return String(format: "%.1f kHz", khz)
    }
}

enum KitaSubTab: String, CaseIterable, Identifiable, Sendable {
    case us
    case music

    var id: String { rawValue }

    var label: String {
        switch self {
        case .us: return AppStrings.t("Kita", en: "Us")
        case .music: return AppStrings.t("Musik", en: "Music")
        }
    }
}

// MARK: - Phase 7C (v1.5.0): Artist Profile, Album Detail, Charts, Shared Partner Experience & Genius + Mimo Insights

struct MusicArtistSummary: Codable, Identifiable, Hashable, Sendable {
    let id: String // YouTube Music browseId (e.g. "UCKRnq8aBOCanYlffje7HyvA")
    let name: String
    var artworkUrl: String?
    var subtitle: String? // e.g. "703 jt audiens bulanan" or "7,16 jt subscriber"
    var chartRank: Int?
    var chartRegion: String? // e.g. "Indonesia" or "Global"

    var resolvedArtworkURL: URL? {
        guard let artworkUrl, !artworkUrl.isEmpty else { return nil }
        return URL(string: artworkUrl)
    }
}

struct MusicAlbumSummary: Codable, Identifiable, Hashable, Sendable {
    let id: String // YouTube Music browseId (e.g. "MPREb_...")
    let title: String
    let artist: String
    var year: String?
    var kindLabel: String? // "Album", "Single", "EP"
    var artworkUrl: String?

    var resolvedArtworkURL: URL? {
        guard let artworkUrl, !artworkUrl.isEmpty else { return nil }
        return URL(string: artworkUrl)
    }
}

struct MusicArtistTopSong: Identifiable, Hashable, Sendable {
    let id: String
    let track: MusicTrack
    let rank: Int
    let playCountText: String? // e.g. "2,6 M pemutaran"
}

struct MusicArtistProfile: Identifiable, Sendable {
    let id: String // browseId
    let name: String
    let artworkUrl: String?
    let monthlyListenersText: String? // e.g. "703 jt audiens bulanan"
    let subscriberCountText: String?  // e.g. "13,5 jt"
    let totalViewsText: String?       // e.g. "12.496.998.011x ditonton"
    let bio: String?
    var chartRankIndonesia: Int?
    var chartRankGlobal: Int?
    let topSongs: [MusicArtistTopSong]
    let albums: [MusicAlbumSummary]
    let singles: [MusicAlbumSummary]
    let relatedArtists: [MusicArtistSummary]

    var resolvedArtworkURL: URL? {
        guard let artworkUrl, !artworkUrl.isEmpty else { return nil }
        return URL(string: artworkUrl)
    }
}

struct MusicAlbumDetail: Identifiable, Sendable {
    let id: String
    let title: String
    let artist: String
    let artistBrowseId: String?
    let year: String?
    let subtitle: String?
    let artworkUrl: String?
    let tracks: [MusicTrack]

    var resolvedArtworkURL: URL? {
        guard let artworkUrl, !artworkUrl.isEmpty else { return nil }
        return URL(string: artworkUrl)
    }
}

struct MusicUnifiedSearchResult: Sendable {
    let artists: [MusicArtistSummary]
    let songs: [MusicTrack]
    let albums: [MusicAlbumSummary]
}

struct MusicChartsPayload: Sendable {
    let regionCode: String
    let regionTitle: String
    let topArtists: [MusicArtistSummary]
    let topSongs: [MusicTrack]
}

// Persistent Partner Listening State (music_listening_state)
struct MusicListeningStateRow: Codable, Identifiable, Hashable, Sendable {
    var id: String { profile }
    let profile: String
    let youtubeVideoId: String
    let title: String
    let artist: String
    let album: String?
    let artworkUrl: String?
    let durationSeconds: Double
    let isPlaying: Bool
    let isInJam: Bool
    let sessionId: String?
    let updatedAt: String

    enum CodingKeys: String, CodingKey {
        case profile
        case youtubeVideoId = "youtube_video_id"
        case title
        case artist
        case album
        case artworkUrl = "artwork_url"
        case durationSeconds = "duration_seconds"
        case isPlaying = "is_playing"
        case isInJam = "is_in_jam"
        case sessionId = "session_id"
        case updatedAt = "updated_at"
    }

    func toMusicTrack() -> MusicTrack {
        MusicTrack(
            id: youtubeVideoId,
            youtubeVideoId: youtubeVideoId,
            title: title,
            artist: artist,
            album: album,
            durationSeconds: durationSeconds,
            artworkUrl: artworkUrl,
            previewUrl: nil
        )
    }
}

// Persistent Per-Profile Play History (music_play_history)
struct MusicPlayHistoryRow: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let profile: String
    let youtubeVideoId: String
    let title: String
    let artist: String
    let album: String?
    let artworkUrl: String?
    let durationSeconds: Double
    let playedAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case profile
        case youtubeVideoId = "youtube_video_id"
        case title
        case artist
        case album
        case artworkUrl = "artwork_url"
        case durationSeconds = "duration_seconds"
        case playedAt = "played_at"
    }

    func toMusicTrack() -> MusicTrack {
        MusicTrack(
            id: youtubeVideoId,
            youtubeVideoId: youtubeVideoId,
            title: title,
            artist: artist,
            album: album,
            durationSeconds: durationSeconds,
            artworkUrl: artworkUrl,
            previewUrl: nil
        )
    }
}

// Live Music Chat & Persistent Song Memories (music_song_notes)
struct MusicSongNoteRow: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let youtubeVideoId: String
    let songTitle: String
    let songArtist: String
    let authorProfile: String
    let body: String
    let lyricExcerpt: String?
    let emoji: String?
    let createdAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case youtubeVideoId = "youtube_video_id"
        case songTitle = "song_title"
        case songArtist = "song_artist"
        case authorProfile = "author_profile"
        case body
        case lyricExcerpt = "lyric_excerpt"
        case emoji
        case createdAt = "created_at"
    }
}

// Followed Artists (music_followed_artists)
struct MusicFollowedArtistRow: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let profile: String
    let artistBrowseId: String
    let name: String
    let artworkUrl: String?
    let monthlyListeners: String?
    let createdAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case profile
        case artistBrowseId = "artist_browse_id"
        case name
        case artworkUrl = "artwork_url"
        case monthlyListeners = "monthly_listeners"
        case createdAt = "created_at"
    }

    func toSummary() -> MusicArtistSummary {
        MusicArtistSummary(
            id: artistBrowseId,
            name: name,
            artworkUrl: artworkUrl,
            subtitle: monthlyListeners,
            chartRank: nil,
            chartRegion: nil
        )
    }
}

// Genius + Wikipedia + Mimo Song Insights & Per-Lyric Breakdown
struct SongLyricAnnotation: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let fragment: String
    let explanationId: String
    let geniusOriginal: String?
    let verified: Bool?
    let source: String // "Genius" | "Mimo"
}

struct SongInsightsResult: Codable, Sendable {
    let ok: Bool?
    let cached: Bool?
    let geniusConfigured: Bool?
    let songKey: String?
    let geniusSongId: Int?
    let geniusUrl: String?
    let storySummary: String?
    let releaseDate: String?
    let writers: String?
    let producers: String?
    let albumName: String?
    let sourceBadge: String?
    let hasGeniusData: Bool?
    let annotations: [SongLyricAnnotation]

    /// Fuzzy-matches a Genius/Mimo lyric fragment against a single displayed lyric line.
    func annotation(matchingLyricLine lineText: String) -> SongLyricAnnotation? {
        let needle = Self.normalizeForMatch(lineText)
        guard needle.count >= 6 else { return nil }
        for ann in annotations {
            let frag = Self.normalizeForMatch(ann.fragment)
            guard frag.count >= 6 else { continue }
            if frag.contains(needle) || needle.contains(frag) {
                return ann
            }
            // Token overlap >= 65% for minor punctuation / contraction differences
            let needleWords = Set(needle.split(separator: " ").filter { $0.count >= 3 })
            let fragWords = Set(frag.split(separator: " ").filter { $0.count >= 3 })
            if needleWords.count >= 3 {
                let common = needleWords.intersection(fragWords).count
                if Double(common) / Double(needleWords.count) >= 0.65 {
                    return ann
                }
            }
        }
        return nil
    }

    private static func normalizeForMatch(_ s: String) -> String {
        s.lowercased()
            .replacingOccurrences(of: #"[^a-z0-9\s]"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct MimoSongChatTurn: Identifiable, Hashable, Sendable {
    let id = UUID()
    let role: String // "user" | "mimo"
    let text: String
    let usedGeniusContext: Bool
    var usedWebSearch: Bool = false
}

// MARK: - Phase 7D (v1.6.0): Custom User Playlists & Spotify-Style Smart Shuffle / Taste Profile

enum MusicShuffleMode: String, CaseIterable, Codable, Sendable {
    case off
    case balanced       // Martin Fiedler Artist-Dispersed Balanced Shuffle
    case smartAI        // Spotify Smart Shuffle + BaRT Personalized Vibe Injection

    var next: MusicShuffleMode {
        switch self {
        case .off: return .balanced
        case .balanced: return .smartAI
        case .smartAI: return .off
        }
    }

    var label: String {
        switch self {
        case .off: return "Mati"
        case .balanced: return "Acak Seimbang"
        case .smartAI: return "Smart Shuffle AI"
        }
    }
}

struct CoupleMusicPlaylistRow: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var description: String?
    var createdBy: String
    var artworkUrl: String?
    let createdAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case description
        case createdBy = "created_by"
        case artworkUrl = "artwork_url"
        case createdAt = "created_at"
    }
}

struct MusicTasteSignalRow: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let profile: String
    let youtubeVideoId: String
    let title: String
    let artist: String
    let bpm: Double?
    let energy: Double?
    let eventType: String // "complete" | "skip_early" | "like" | "replay" | "manual_play"
    let weight: Double
    let createdAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case profile
        case youtubeVideoId = "youtube_video_id"
        case title
        case artist
        case bpm
        case energy
        case eventType = "event_type"
        case weight
        case createdAt = "created_at"
    }
}

struct AISmartRecommendationSeed: Decodable, Sendable {
    let title: String
    let artist: String
    let reason: String?
}
