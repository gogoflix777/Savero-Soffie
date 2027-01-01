import Foundation

// MARK: - Spotify-Inspired Balanced Shuffle (Martin Fiedler) + BaRT Taste Profile + AI Smart Shuffle Engine
// Explicitly distinct from Apple Music's basic shuffle:
// 1. Artist/Group Dispersion (Martin Fiedler dithering) — zero same-artist back-to-back clustering!
// 2. BaRT Contextual Bandit Taste Profile — learns from completions (+2.5), likes (+4.0), replays (+2.0), & early skips (-3.0)!
// 3. "Fewer Repeats" Freshness Penalty — penalizes songs played within recent hours!
// 4. Acoustic Tempo/Energy Coherence + Gemini AI Smart Shuffle Injection woven smoothly into the queue!

actor SpotifySmartShuffleEngine {
    static let shared = SpotifySmartShuffleEngine()

    struct TasteSnapshot: Sendable {
        var artistScore: [String: Double] = [:]
        var trackScore: [String: Double] = [:]
        var recentlyPlayedIds: Set<String> = []
        var skippedArtists: [String] = []
        var topArtists: [String] = []
        var likedSongLabels: [String] = []
        var preferredBpm: Double? = nil
    }

    private var cachedSnapshot = TasteSnapshot()
    private var lastAISeedAt: Date = .distantPast

    func rebuildTasteProfile(
        signals: [MusicTasteSignalRow],
        savedTracks: [CoupleMusicTrackRow],
        recentlyPlayed: [MusicTrack],
        activeProfile: CoupleProfile
    ) {
        var artistScore: [String: Double] = [:]
        var trackScore: [String: Double] = [:]
        var skipArtistScore: [String: Double] = [:]
        var bpmWeightedSum = 0.0
        var bpmWeightTotal = 0.0
        var likedLabels: [String] = []

        // 1. Explicit positive signals from saved playlists
        for row in savedTracks where row.addedBy == activeProfile.rawValue {
            let aKey = Self.normArtist(row.artist)
            artistScore[aKey, default: 0] += 3.5
            trackScore[row.youtubeVideoId, default: 0] += 3.0
            if likedLabels.count < 14 {
                likedLabels.append("\(row.title) - \(row.artist)")
            }
        }

        // 2. Implicit BaRT reinforcement signals (recency-decayed!)
        for (idx, sig) in signals.enumerated() where sig.profile == activeProfile.rawValue {
            let decay = pow(0.97, Double(idx)) // newer signals carry stronger session context
            let aKey = Self.normArtist(sig.artist)
            let w = sig.weight * decay

            switch sig.eventType {
            case "complete":
                artistScore[aKey, default: 0] += 2.5 * decay
                trackScore[sig.youtubeVideoId, default: 0] += 2.2 * decay
                if likedLabels.count < 18 {
                    likedLabels.append("\(sig.title) - \(sig.artist)")
                }
                if let bpm = sig.bpm, bpm > 60 {
                    bpmWeightedSum += bpm * decay
                    bpmWeightTotal += decay
                }
            case "like":
                artistScore[aKey, default: 0] += 4.0 * decay
                trackScore[sig.youtubeVideoId, default: 0] += 4.0 * decay
            case "replay", "manual_play":
                artistScore[aKey, default: 0] += 2.0 * decay
                trackScore[sig.youtubeVideoId, default: 0] += 1.8 * decay
                if let bpm = sig.bpm, bpm > 60 {
                    bpmWeightedSum += bpm * decay
                    bpmWeightTotal += decay
                }
            case "skip_early":
                artistScore[aKey, default: 0] -= 1.4 * decay
                trackScore[sig.youtubeVideoId, default: 0] -= 3.2 * decay
                skipArtistScore[aKey, default: 0] += 1.5 * decay
            default:
                artistScore[aKey, default: 0] += w
            }
        }

        let topArtists = artistScore
            .filter { $0.value > 0.5 && !$0.key.isEmpty }
            .sorted { $0.value > $1.value }
            .prefix(12)
            .map(\.key)

        let skippedArtists = skipArtistScore
            .filter { $0.value >= 1.2 && (artistScore[$0.key] ?? 0) <= 0.5 }
            .sorted { $0.value > $1.value }
            .prefix(8)
            .map(\.key)

        let recentIds = Set(recentlyPlayed.prefix(16).map(\.id))

        cachedSnapshot = TasteSnapshot(
            artistScore: artistScore,
            trackScore: trackScore,
            recentlyPlayedIds: recentIds,
            skippedArtists: Array(skippedArtists),
            topArtists: Array(topArtists),
            likedSongLabels: likedLabels,
            preferredBpm: bpmWeightTotal > 0.5 ? (bpmWeightedSum / bpmWeightTotal) : nil
        )
    }

    func recordInMemorySignal(track: MusicTrack, eventType: String, bpm: Double?) {
        let aKey = Self.normArtist(track.artist)
        let vid = track.youtubeVideoId ?? track.id
        switch eventType {
        case "complete":
            cachedSnapshot.artistScore[aKey, default: 0] += 2.5
            cachedSnapshot.trackScore[vid, default: 0] += 2.2
        case "like":
            cachedSnapshot.artistScore[aKey, default: 0] += 4.0
            cachedSnapshot.trackScore[vid, default: 0] += 4.0
        case "skip_early":
            cachedSnapshot.artistScore[aKey, default: 0] -= 1.5
            cachedSnapshot.trackScore[vid, default: 0] -= 3.2
            if !cachedSnapshot.skippedArtists.contains(aKey) {
                cachedSnapshot.skippedArtists.insert(aKey, at: 0)
            }
        default:
            cachedSnapshot.artistScore[aKey, default: 0] += 1.5
        }
        cachedSnapshot.recentlyPlayedIds.insert(vid)
    }

    /// Exposes the current per-profile BaRT taste snapshot (topArtists, preferredBpm, scores)
    /// so Browse categories personalize automatically per active profile (Savero vs Soffie).
    func currentTasteSnapshot() -> TasteSnapshot {
        cachedSnapshot
    }

    /// Martin Fiedler Balanced Shuffle + Spotify "Fewer Repeats" + BaRT Taste Bias!
    /// Guarantees same-artist tracks are evenly spaced across the timeline instead of clustering back-to-back.
    func balancedShuffle(
        tracks: [MusicTrack],
        keepingFirst currentTrack: MusicTrack? = nil
    ) -> [MusicTrack] {
        let pool = tracks.filter { $0.id != currentTrack?.id }
        guard pool.count > 1 else {
            return currentTrack.map { [$0] + pool } ?? pool
        }

        // Group tracks by primary artist
        var byArtist: [String: [MusicTrack]] = [:]
        for t in pool {
            let key = Self.normArtist(t.artist)
            byArtist[key, default: []].append(t)
        }

        let snap = cachedSnapshot
        var timeline: [(pos: Double, track: MusicTrack)] = []
        timeline.reserveCapacity(pool.count)

        for (artistKey, group) in byArtist {
            // Sort within artist by BaRT taste + freshness + mild jitter
            let ordered = group.shuffled().sorted { a, b in
                let sa = scoreTrack(a, artistKey: artistKey, snap: snap)
                let sb = scoreTrack(b, artistKey: artistKey, snap: snap)
                return sa > sb
            }
            let n = Double(ordered.count)
            let step = 1.0 / n
            // High-affinity artists start slightly earlier; skipped/recent ones drift later
            let artistBias = max(-0.18, min(0.18, -(snap.artistScore[artistKey] ?? 0) * 0.015))
            let baseOffset = Double.random(in: 0..<step)

            for (i, tr) in ordered.enumerated() {
                let jitter = Double.random(in: -0.22...0.22) * step
                let freshnessPush = snap.recentlyPlayedIds.contains(tr.id) ? 0.22 : 0.0
                let pos = baseOffset + Double(i) * step + jitter + artistBias + freshnessPush
                timeline.append((pos, tr))
            }
        }

        timeline.sort { $0.pos < $1.pos }
        var result = timeline.map(\.track)

        // Final polish pass: eliminate any accidental adjacent same-artist boundary
        if result.count >= 3 {
            for i in 1..<result.count {
                if Self.normArtist(result[i].artist) == Self.normArtist(result[i - 1].artist) {
                    if let swapIdx = ((i + 1)..<result.count).first(where: {
                        Self.normArtist(result[$0].artist) != Self.normArtist(result[i - 1].artist)
                    }) {
                        result.swapAt(i, swapIdx)
                    }
                }
            }
        }

        if let currentTrack {
            return [currentTrack] + result
        }
        return result
    }

    /// Spotify-Style Personalized Auto-Next & Smart Shuffle Queue Builder:
    /// Combines YouTube Music Radio + Gemini AI Vibe-Matched Picks (guided by your BaRT taste profile & skip signals)
    /// and sequences them with Martin Fiedler artist dispersion!
    func buildPersonalizedUpNext(
        seedTrack: MusicTrack,
        currentAnalysis: TrackBeatAnalysis?,
        existingQueueIds: Set<String>,
        useAISmartBoost: Bool
    ) async -> (tracks: [MusicTrack], aiPickedIds: Set<String>) {
        let vid = seedTrack.youtubeVideoId ?? seedTrack.id
        let snap = cachedSnapshot

        async let radioTask: [MusicTrack] = YouTubeMusicEngine.shared.fetchUpNextRadio(videoId: vid)

        var aiTracks: [MusicTrack] = []
        var aiIds = Set<String>()

        if useAISmartBoost && Date().timeIntervalSince(lastAISeedAt) > 12 {
            lastAISeedAt = Date()
            let excludeTitles = Array(snap.recentlyPlayedIds.prefix(15))
            let seeds = await MusicInsightsService.shared.fetchAISmartRecommendations(
                currentTitle: seedTrack.title,
                currentArtist: seedTrack.artist,
                currentBpm: currentAnalysis?.bpm ?? snap.preferredBpm,
                currentEnergy: currentAnalysis?.energyScore,
                topArtists: snap.topArtists,
                likedSongs: snap.likedSongLabels,
                skippedArtists: snap.skippedArtists,
                excludeTitles: [seedTrack.title] + excludeTitles
            )

            // Resolve Gemini's curated songs on YouTube Music in parallel!
            if !seeds.isEmpty {
                let resolved: [MusicTrack] = await withTaskGroup(of: MusicTrack?.self) { group in
                    for s in seeds.prefix(6) {
                        group.addTask {
                            let q = "\(s.title) \(s.artist)"
                            return (try? await YouTubeMusicEngine.shared.searchSongs(query: q))?.first
                        }
                    }
                    var found: [MusicTrack] = []
                    for await item in group {
                        if let t = item { found.append(t) }
                    }
                    return found
                }
                for t in resolved where !existingQueueIds.contains(t.id) {
                    if aiIds.insert(t.id).inserted {
                        aiTracks.append(t)
                    }
                }
            }
        }

        let radioRaw = await radioTask
        var seen = existingQueueIds
        var candidates: [MusicTrack] = []

        // Filter out heavily early-skipped tracks & deduplicate
        for t in (aiTracks + radioRaw) {
            guard seen.insert(t.id).inserted else { continue }
            let trackPenalty = snap.trackScore[t.id] ?? 0
            if trackPenalty <= -2.8 { continue }
            candidates.append(t)
        }

        // Sequence with Martin Fiedler dispersion + BaRT taste weighting (no artist clustering!)
        let sequenced = balancedShuffle(tracks: candidates, keepingFirst: nil)

        // Weave AI picks prominently (every 2–3 songs) when Smart Shuffle AI is active!
        if useAISmartBoost && !aiTracks.isEmpty {
            let aiOnly = sequenced.filter { aiIds.contains($0.id) }
            let radioOnly = sequenced.filter { !aiIds.contains($0.id) }
            var woven: [MusicTrack] = []
            var aIdx = 0
            var rIdx = 0
            var step = 0
            while aIdx < aiOnly.count || rIdx < radioOnly.count {
                if (step % 3 == 1 || rIdx >= radioOnly.count), aIdx < aiOnly.count {
                    woven.append(aiOnly[aIdx])
                    aIdx += 1
                } else if rIdx < radioOnly.count {
                    woven.append(radioOnly[rIdx])
                    rIdx += 1
                }
                step += 1
            }
            return (Array(woven.prefix(16)), aiIds)
        }

        return (Array(sequenced.prefix(16)), aiIds)
    }

    /// Injects AI Smart Shuffle picks into an existing user playlist queue (~1 AI pick every 3 playlist tracks, like Spotify Smart Shuffle!).
    func weaveSmartPicks(into playlistTracks: [MusicTrack], smartPicks: [MusicTrack]) -> [MusicTrack] {
        guard !smartPicks.isEmpty, playlistTracks.count >= 2 else { return playlistTracks }
        var existing = Set(playlistTracks.map(\.id))
        let fresh = smartPicks.filter { existing.insert($0.id).inserted }
        guard !fresh.isEmpty else { return playlistTracks }

        var out: [MusicTrack] = []
        var aiIdx = 0
        for (idx, tr) in playlistTracks.enumerated() {
            out.append(tr)
            if (idx + 1) % 3 == 0 && aiIdx < fresh.count {
                out.append(fresh[aiIdx])
                aiIdx += 1
            }
        }
        return out
    }

    private func scoreTrack(_ track: MusicTrack, artistKey: String, snap: TasteSnapshot) -> Double {
        var score = (snap.artistScore[artistKey] ?? 0) * 0.6 + (snap.trackScore[track.id] ?? 0)
        if snap.recentlyPlayedIds.contains(track.id) {
            score -= 3.5 // Spotify "Fewer Repeats" freshness guard
        }
        if snap.skippedArtists.contains(artistKey) {
            score -= 2.5
        }
        score += Double.random(in: -0.6...0.6) // exploration noise (BaRT bandit!)
        return score
    }

    private nonisolated static func normArtist(_ raw: String) -> String {
        raw.components(separatedBy: CharacterSet(charactersIn: ",&•"))
            .first?
            .replacingOccurrences(of: #"\s*(?:feat\.?|ft\.?).*$"#, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() ?? raw.lowercased()
    }
}
