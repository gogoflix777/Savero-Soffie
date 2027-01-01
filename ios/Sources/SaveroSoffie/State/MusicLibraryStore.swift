import Foundation
import Observation
import UIKit

/// Owns synced couple music tracks, custom playlists, taste signals, partner listening states, play history, followed artists, and song notes.
@MainActor
@Observable
final class MusicLibraryStore {
    var coupleMusicTracks: [CoupleMusicTrackRow] = []
    var coupleMusicPlaylists: [CoupleMusicPlaylistRow] = []
    var musicTasteSignals: [MusicTasteSignalRow] = []
    var musicListeningStates: [String: MusicListeningStateRow] = [:]
    var musicPlayHistory: [MusicPlayHistoryRow] = []
    var followedArtists: [MusicFollowedArtistRow] = []
    var musicSongNotesByVideo: [String: [MusicSongNoteRow]] = [:]
    var recentMusicSongNotes: [MusicSongNoteRow] = []

    @ObservationIgnored private let session: AppSessionStore
    @ObservationIgnored private var lastPersistedHistoryVideoId: String?
    @ObservationIgnored private var lastPersistedHistoryAt: Date = .distantPast
    @ObservationIgnored var onBroadcastSongNote: ((MusicSongNoteRow) -> Void)?

    init(session: AppSessionStore) {
        self.session = session
    }

    // MARK: - MusicPlayerEngine Callback Wiring

    func wireMusicPlayerCallbacks(
        onBroadcastJam: @escaping (ListenTogetherPacket) -> Void,
        onBroadcastPresence: @escaping (ListeningPresencePacket) -> Void
    ) {
        let music = MusicPlayerEngine.shared
        music.activeProfileProvider = { [weak self] in
            self?.session.activeProfile ?? .savero
        }
        music.onBroadcastJam = onBroadcastJam
        music.onBroadcastPresence = onBroadcastPresence
        music.onNotifyPartnerJamStart = { [weak self] track, _ in
            guard let self else { return }
            let sender = self.session.activeProfile
            Task {
                await PushNotifyService.shared.notifyPartner(
                    sender: sender,
                    title: "\(sender.rawValue) · Dengar Bareng 🎵",
                    subtitle: track.title,
                    body: "Ngajak dengerin \"\(track.title)\" — \(track.artist) bareng. Ketuk buat langsung gabung!",
                    deepLink: "saverosoffie://music?jam=join",
                    group: "SaveroSoffie-Music"
                )
            }
        }
        music.onPersistListeningState = { [weak self] track, isPlaying, isInJam, sessionId in
            guard let self, let track else { return }
            let me = self.session.activeProfile
            Task {
                try? await SupabaseService.shared.upsertMusicListeningState(
                    profile: me,
                    track: track,
                    isPlaying: isPlaying,
                    isInJam: isInJam,
                    sessionId: sessionId
                )
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    self.musicListeningStates[me.rawValue] = MusicListeningStateRow(
                        profile: me.rawValue,
                        youtubeVideoId: track.youtubeVideoId ?? track.id,
                        title: track.title,
                        artist: track.artist,
                        album: track.album,
                        artworkUrl: track.artworkUrl,
                        durationSeconds: track.durationSeconds,
                        isPlaying: isPlaying,
                        isInJam: isInJam,
                        sessionId: sessionId,
                        updatedAt: ISO8601Cache.nowString()
                    )
                }
            }
        }
        music.onRecordPlayHistory = { [weak self] track in
            guard let self else { return }
            let vid = track.youtubeVideoId ?? track.id
            let now = Date()
            if self.lastPersistedHistoryVideoId == vid && now.timeIntervalSince(self.lastPersistedHistoryAt) < 60 {
                return
            }
            self.lastPersistedHistoryVideoId = vid
            self.lastPersistedHistoryAt = now
            let me = self.session.activeProfile
            Task {
                if let saved = try? await SupabaseService.shared.recordMusicPlayHistory(profile: me, track: track) {
                    await MainActor.run { [weak self] in
                        guard let self else { return }
                        self.musicPlayHistory.insert(saved, at: 0)
                        if self.musicPlayHistory.count > 160 {
                            self.musicPlayHistory.removeLast(self.musicPlayHistory.count - 160)
                        }
                    }
                }
            }
        }
        music.onRecordTasteSignal = { [weak self] track, eventType, bpm, energy in
            guard let self else { return }
            let me = self.session.activeProfile
            let weight: Double = {
                switch eventType {
                case "complete": return 2.5
                case "like": return 4.0
                case "skip_early": return -3.0
                default: return 1.8
                }
            }()
            Task {
                try? await SupabaseService.shared.recordMusicTasteSignal(
                    profile: me,
                    track: track,
                    eventType: eventType,
                    bpm: bpm,
                    energy: energy,
                    weight: weight
                )
            }
        }
    }

    // MARK: - Playlists & Library Computed Properties

    var couplePlaylistNames: [String] {
        var ordered: [String] = []
        var seen = Set<String>()
        for pl in coupleMusicPlaylists {
            let clean = pl.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty, seen.insert(clean).inserted {
                ordered.append(clean)
            }
        }
        for row in coupleMusicTracks {
            let clean = row.playlistName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty, seen.insert(clean).inserted {
                ordered.append(clean)
            }
        }
        return ordered
    }

    var defaultSavePlaylistName: String {
        couplePlaylistNames.first ?? "Favorit"
    }

    func playlistRow(named name: String) -> CoupleMusicPlaylistRow? {
        coupleMusicPlaylists.first { $0.name == name }
    }

    func playlistCoverURL(named name: String) -> URL? {
        if let raw = playlistRow(named: name)?.artworkUrl,
           !raw.isEmpty,
           !raw.hasPrefix("storage://"),
           let u = URL(string: raw) {
            return u
        }
        return coupleMusicTracks.first(where: { $0.playlistName == name })?.toMusicTrack().resolvedArtworkURL
    }

    func playlistTotalDurationText(named name: String) -> String {
        let rows = coupleMusicTracks.filter { $0.playlistName == name }
        let count = rows.count
        let countLabel = AppStrings.t(
            "\(count) lagu",
            en: count == 1 ? "1 song" : "\(count) songs"
        )
        let totalSec = Int(round(rows.reduce(0.0) { $0 + max(0, $1.durationSeconds) }))
        guard totalSec > 0 else {
            return countLabel
        }
        let hrs = totalSec / 3600
        let mins = (totalSec % 3600) / 60
        let durStr: String
        if hrs > 0 {
            durStr = mins > 0
                ? AppStrings.t("\(hrs) jam \(mins) mnt", en: "\(hrs) hr \(mins) min")
                : AppStrings.t("\(hrs) jam", en: "\(hrs) hr")
        } else if mins > 0 {
            durStr = AppStrings.t("\(mins) mnt", en: "\(mins) min")
        } else {
            durStr = AppStrings.t("\(totalSec) dtk", en: "\(totalSec) sec")
        }
        return "\(countLabel) · \(durStr)"
    }

    // MARK: - Playlist & Track CRUD

    @discardableResult
    func createCustomPlaylist(name: String, description: String? = nil, artworkUrl: String? = nil) async -> String? {
        let clean = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(36))
        guard !clean.isEmpty else { return nil }
        do {
            let created = try await SupabaseService.shared.createCoupleMusicPlaylist(
                name: clean,
                description: description,
                artworkUrl: artworkUrl,
                createdBy: session.activeProfile
            )
            coupleMusicPlaylists.removeAll { $0.name.lowercased() == created.name.lowercased() }
            coupleMusicPlaylists.insert(created, at: 0)
            Haptics.success()
            session.showBanner("Playlist \"\(created.name)\" dibuat")
            return created.name
        } catch {
            Haptics.error()
            session.showBanner("Gagal membuat playlist")
            return nil
        }
    }

    func updateCustomPlaylistArtwork(name: String, image: UIImage) async {
        let side: CGFloat = 640
        let srcW = image.size.width
        let srcH = image.size.height
        let scale = max(side / max(1, srcW), side / max(1, srcH))
        let drawW = srcW * scale
        let drawH = srcH * scale
        let origin = CGPoint(x: (side - drawW) * 0.5, y: (side - drawH) * 0.5)
        let square = UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { _ in
            image.draw(in: CGRect(origin: origin, size: CGSize(width: drawW, height: drawH)))
        }
        guard let jpeg = square.jpegData(compressionQuality: 0.82) else { return }

        do {
            if !coupleMusicPlaylists.contains(where: { $0.name == name }) {
                if let created = try? await SupabaseService.shared.createCoupleMusicPlaylist(name: name, createdBy: session.activeProfile) {
                    coupleMusicPlaylists.insert(created, at: 0)
                }
            }
            let uploaded = try await SupabaseService.shared.uploadPlaylistCoverPhoto(jpegData: jpeg, playlistName: name)
            try await SupabaseService.shared.updateCoupleMusicPlaylistArtwork(name: name, artworkUrl: uploaded.storageRef)
            if let idx = coupleMusicPlaylists.firstIndex(where: { $0.name == name }) {
                coupleMusicPlaylists[idx].artworkUrl = uploaded.signedURL?.absoluteString ?? uploaded.storageRef
            }
            Haptics.success()
            session.showBanner("Foto cover \"\(name)\" diperbarui")
        } catch {
            Haptics.error()
            session.showBanner("Gagal menyimpan foto cover playlist")
        }
    }

    func deleteCustomPlaylist(name: String) async {
        coupleMusicPlaylists.removeAll { $0.name == name }
        coupleMusicTracks.removeAll { $0.playlistName == name }
        do {
            try await SupabaseService.shared.deleteCoupleMusicPlaylist(name: name)
            Haptics.tap()
            session.showBanner("Playlist \"\(name)\" dihapus")
        } catch {
            Haptics.error()
            session.showBanner("Gagal menghapus playlist")
        }
    }

    func isTrackSavedInCoupleLibrary(_ track: MusicTrack, playlistName: String? = nil) -> Bool {
        let vid = track.youtubeVideoId ?? track.id
        return coupleMusicTracks.contains { row in
            row.youtubeVideoId == vid && (playlistName == nil || row.playlistName == playlistName)
        }
    }

    func saveTrackToCouplePlaylist(
        _ track: MusicTrack,
        playlistName: String? = nil,
        isFavorite: Bool = true
    ) async {
        let targetName = playlistName ?? defaultSavePlaylistName
        if !coupleMusicPlaylists.contains(where: { $0.name == targetName }) {
            if let pl = try? await SupabaseService.shared.createCoupleMusicPlaylist(name: targetName, createdBy: session.activeProfile) {
                coupleMusicPlaylists.insert(pl, at: 0)
            }
        }
        do {
            let saved = try await SupabaseService.shared.saveCoupleMusicTrack(
                track: track,
                playlistName: targetName,
                addedBy: session.activeProfile,
                isFavorite: isFavorite
            )
            coupleMusicTracks.removeAll { $0.id == saved.id || ($0.playlistName == saved.playlistName && $0.youtubeVideoId == saved.youtubeVideoId) }
            coupleMusicTracks.insert(saved, at: 0)
            MusicPlayerEngine.shared.prefetchTrackForOffline(track)
            MusicPlayerEngine.shared.onRecordTasteSignal?(track, "like", nil, nil)
            Task { await SpotifySmartShuffleEngine.shared.recordInMemorySignal(track: track, eventType: "like", bpm: nil) }
            Haptics.success()
            session.showBanner(AppStrings.t("Disimpan ke \(targetName)", en: "Saved to \(targetName)"))
        } catch {
            Haptics.error()
            session.showBanner(AppStrings.t("Gagal menyimpan lagu", en: "Failed to save song"))
        }
    }

    func toggleTrackSavedInCoupleLibrary(_ track: MusicTrack, playlistName: String? = nil) async {
        let targetName = playlistName ?? defaultSavePlaylistName
        let vid = track.youtubeVideoId ?? track.id
        if let existing = coupleMusicTracks.first(where: { $0.youtubeVideoId == vid && $0.playlistName == targetName }) {
            await removeTrackFromCouplePlaylist(existing)
        } else {
            await saveTrackToCouplePlaylist(track, playlistName: targetName, isFavorite: true)
        }
    }

    func removeTrackFromCouplePlaylist(_ row: CoupleMusicTrackRow) async {
        coupleMusicTracks.removeAll { $0.id == row.id }
        do {
            try await SupabaseService.shared.deleteCoupleMusicTrack(id: row.id)
            Haptics.tap()
            session.showBanner(AppStrings.t("Lagu dihapus dari \(row.playlistName)", en: "Removed from \(row.playlistName)"))
        } catch {
            Haptics.error()
            session.showBanner(AppStrings.t("Gagal menghapus lagu", en: "Failed to remove song"))
        }
    }

    func saveTracksBatchToCouplePlaylist(
        _ tracks: [MusicTrack],
        playlistName: String,
        artworkUrl: String? = nil,
        isFavorite: Bool = true
    ) async -> Int {
        guard !tracks.isEmpty else { return 0 }
        if !coupleMusicPlaylists.contains(where: { $0.name == playlistName }) {
            if let pl = try? await SupabaseService.shared.createCoupleMusicPlaylist(
                name: playlistName,
                artworkUrl: artworkUrl,
                createdBy: session.activeProfile
            ) {
                coupleMusicPlaylists.insert(pl, at: 0)
            }
        } else if let artworkUrl, !artworkUrl.isEmpty,
                  let idx = coupleMusicPlaylists.firstIndex(where: { $0.name == playlistName }),
                  (coupleMusicPlaylists[idx].artworkUrl ?? "").isEmpty {
            try? await SupabaseService.shared.updateCoupleMusicPlaylistArtwork(name: playlistName, artworkUrl: artworkUrl)
            coupleMusicPlaylists[idx].artworkUrl = artworkUrl
        }
        do {
            let saved = try await SupabaseService.shared.saveCoupleMusicTracksBatch(
                tracks: tracks,
                playlistName: playlistName,
                addedBy: session.activeProfile,
                isFavorite: isFavorite
            )
            let savedIds = Set(saved.map(\.id))
            let savedKeys = Set(saved.map { "\($0.playlistName)|\($0.youtubeVideoId)" })
            coupleMusicTracks.removeAll { savedIds.contains($0.id) || savedKeys.contains("\($0.playlistName)|\($0.youtubeVideoId)") }
            coupleMusicTracks.insert(contentsOf: saved, at: 0)
            for t in tracks.prefix(4) {
                MusicPlayerEngine.shared.prefetchTrackForOffline(t)
            }
            return saved.count
        } catch {
            return 0
        }
    }

    // MARK: - Shared Partner Music Experience

    var partnerMusicState: MusicListeningStateRow? {
        musicListeningStates[session.activeProfile.partner.rawValue]
    }

    var partnerPlayHistory: [MusicPlayHistoryRow] {
        musicPlayHistory.filter { $0.profile == session.activeProfile.partner.rawValue }
    }

    var myPlayHistory: [MusicPlayHistoryRow] {
        musicPlayHistory.filter { $0.profile == session.activeProfile.rawValue }
    }

    var sharedTasteTracks: [MusicTrack] {
        let partnerVids = Set(partnerPlayHistory.map(\.youtubeVideoId))
            .union(coupleMusicTracks.filter { $0.addedBy == session.activeProfile.partner.rawValue }.map(\.youtubeVideoId))
        let myVids = Set(myPlayHistory.map(\.youtubeVideoId))
            .union(coupleMusicTracks.filter { $0.addedBy == session.activeProfile.rawValue }.map(\.youtubeVideoId))
        let common = partnerVids.intersection(myVids)
        var seen = Set<String>()
        var result: [MusicTrack] = []
        for row in musicPlayHistory where common.contains(row.youtubeVideoId) {
            if seen.insert(row.youtubeVideoId).inserted {
                result.append(row.toMusicTrack())
            }
        }
        for row in coupleMusicTracks where common.contains(row.youtubeVideoId) {
            if seen.insert(row.youtubeVideoId).inserted {
                result.append(row.toMusicTrack())
            }
        }
        return result
    }

    var partnerTopTracks: [(track: MusicTrack, playCount: Int)] {
        var counts: [String: Int] = [:]
        var latestTrack: [String: MusicTrack] = [:]
        for row in partnerPlayHistory {
            counts[row.youtubeVideoId, default: 0] += 1
            if latestTrack[row.youtubeVideoId] == nil {
                latestTrack[row.youtubeVideoId] = row.toMusicTrack()
            }
        }
        return counts
            .sorted { $0.value > $1.value }
            .compactMap { vid, cnt in latestTrack[vid].map { ($0, cnt) } }
            .prefix(10)
            .map { $0 }
    }

    func applyHydratedMusic(
        tracks: [CoupleMusicTrackRow]?,
        playlists: [CoupleMusicPlaylistRow]?,
        signals: [MusicTasteSignalRow]?,
        states: [MusicListeningStateRow]?,
        history: [MusicPlayHistoryRow]?,
        artists: [MusicFollowedArtistRow]?,
        songNotes: [MusicSongNoteRow]?
    ) {
        if let tracks {
            coupleMusicTracks = tracks
            for row in tracks.filter(\.isFavorite).prefix(6) {
                MusicPlayerEngine.shared.prefetchTrackForOffline(row.toMusicTrack())
            }
        }
        if let playlists { coupleMusicPlaylists = playlists }
        if let signals { musicTasteSignals = signals }
        Task {
            await SpotifySmartShuffleEngine.shared.rebuildTasteProfile(
                signals: musicTasteSignals,
                savedTracks: coupleMusicTracks,
                recentlyPlayed: MusicPlayerEngine.shared.recentlyPlayed,
                activeProfile: session.activeProfile
            )
        }
        if let states {
            var map: [String: MusicListeningStateRow] = [:]
            for s in states { map[s.profile] = s }
            musicListeningStates = map
        }
        if let history { musicPlayHistory = history }
        if let artists { followedArtists = artists }
        if let songNotes { recentMusicSongNotes = songNotes }
    }

    func refreshSharedMusicExperience() async {
        async let tracksTask = SupabaseService.shared.loadCoupleMusicTracks()
        async let statesTask = SupabaseService.shared.loadMusicListeningStates()
        async let histTask = SupabaseService.shared.loadMusicPlayHistory(limit: 120)
        async let artistsTask = SupabaseService.shared.loadFollowedArtists()
        async let notesTask = SupabaseService.shared.loadRecentMusicSongNotes(limit: 30)
        async let plsTask = SupabaseService.shared.loadCoupleMusicPlaylists()
        async let tasteTask = SupabaseService.shared.loadMusicTasteSignals(limit: 200)

        let tracks = try? await tracksTask
        let states = try? await statesTask
        let hist = try? await histTask
        let fa = try? await artistsTask
        let sn = try? await notesTask
        let pls = try? await plsTask
        let sigs = try? await tasteTask

        if let tracks { coupleMusicTracks = tracks }
        if let states {
            var map: [String: MusicListeningStateRow] = [:]
            for s in states { map[s.profile] = s }
            musicListeningStates = map
        }
        if let hist { musicPlayHistory = hist }
        if let fa { followedArtists = fa }
        if let sn { recentMusicSongNotes = sn }
        if let pls { coupleMusicPlaylists = pls }
        if let sigs { musicTasteSignals = sigs }

        await SpotifySmartShuffleEngine.shared.rebuildTasteProfile(
            signals: musicTasteSignals,
            savedTracks: coupleMusicTracks,
            recentlyPlayed: MusicPlayerEngine.shared.recentlyPlayed,
            activeProfile: session.activeProfile
        )
    }

    func loadSongNotes(for videoId: String) async {
        guard !videoId.isEmpty else { return }
        if let notes = try? await SupabaseService.shared.loadMusicSongNotes(videoId: videoId) {
            musicSongNotesByVideo[videoId] = notes
        }
    }

    func sendSongNote(
        track: MusicTrack,
        body: String,
        lyricExcerpt: String? = nil,
        emoji: String? = nil
    ) async {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            let saved = try await SupabaseService.shared.addMusicSongNote(
                track: track,
                author: session.activeProfile,
                body: trimmed,
                lyricExcerpt: lyricExcerpt,
                emoji: emoji
            )
            receiveSongNote(saved)
            onBroadcastSongNote?(saved)
            Haptics.success()
        } catch {
            Haptics.error()
        }
    }

    func receiveSongNote(_ note: MusicSongNoteRow) {
        var arr = musicSongNotesByVideo[note.youtubeVideoId] ?? []
        if !arr.contains(where: { $0.id == note.id }) {
            arr.append(note)
            musicSongNotesByVideo[note.youtubeVideoId] = arr
        }
        if !recentMusicSongNotes.contains(where: { $0.id == note.id }) {
            recentMusicSongNotes.insert(note, at: 0)
        }
    }

    func isFollowingArtist(browseId: String, profile: CoupleProfile? = nil) -> Bool {
        let target = (profile ?? session.activeProfile).rawValue
        return followedArtists.contains { $0.profile == target && $0.artistBrowseId == browseId }
    }

    func toggleFollowArtist(
        browseId: String,
        name: String,
        artworkUrl: String?,
        monthlyListeners: String?
    ) async {
        let me = session.activeProfile
        if let existing = followedArtists.first(where: { $0.profile == me.rawValue && $0.artistBrowseId == browseId }) {
            followedArtists.removeAll { $0.id == existing.id }
            try? await SupabaseService.shared.unfollowArtist(profile: me, browseId: browseId)
            Haptics.tap()
        } else {
            if let saved = try? await SupabaseService.shared.followArtist(
                profile: me,
                browseId: browseId,
                name: name,
                artworkUrl: artworkUrl,
                monthlyListeners: monthlyListeners
            ) {
                followedArtists.removeAll { $0.id == saved.id }
                followedArtists.insert(saved, at: 0)
                Haptics.success()
            }
        }
    }
}
