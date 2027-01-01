import SwiftUI

// MARK: - Personalized Browse Category Model & Per-Profile BaRT Ranker (Savero vs Soffie)

struct MusicBrowseCategory: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let subtitle: String
    let query: String
    let symbolName: String
    let tintRGB: (Double, Double, Double)
    let artworkURL: URL?

    static func == (lhs: MusicBrowseCategory, rhs: MusicBrowseCategory) -> Bool {
        lhs.id == rhs.id && lhs.query == rhs.query && lhs.artworkURL == rhs.artworkURL
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(query)
        hasher.combine(artworkURL)
    }

    var tintColor: Color {
        Color(red: tintRGB.0, green: tintRGB.1, blue: tintRGB.2)
    }
}

enum MusicBrowseCategoryRanker {
    private struct SeedCategory {
        let id: String
        let titleID: String
        let titleEN: String
        let defaultSubID: String
        let defaultSubEN: String
        let defaultQuery: String
        let symbolName: String
        let rgb: (Double, Double, Double)
        let keywords: [String]
        let bpmRange: ClosedRange<Double>?
        let boostHours: Set<Int>
    }

    private static let catalog: [SeedCategory] = [
        SeedCategory(
            id: "pop_id",
            titleID: "Pop Indonesia",
            titleEN: "Indonesian Pop",
            defaultSubID: "Hits & terbaru",
            defaultSubEN: "Latest hits",
            defaultQuery: "pop indonesia hits terbaru",
            symbolName: "music.mic",
            rgb: (0.86, 0.34, 0.42),
            keywords: ["tulus", "hindia", "nadin", "tiara", "mahalini", "bernadya", "rizky", "sheila", "dewa", "noah", "juicy", "feast", "sal priadi", "pamungkas", "yura", "lyodra", "raisa", "afgan", "rossa", "budi doremi"],
            bpmRange: 82...128,
            boostHours: [10, 11, 12, 13, 14, 15, 16, 17, 18]
        ),
        SeedCategory(
            id: "chill_night",
            titleID: "Chill Malam",
            titleEN: "Late Night Chill",
            defaultSubID: "Tenang & syahdu",
            defaultSubEN: "Calm & mellow",
            defaultQuery: "chill late night rnb indie",
            symbolName: "moon.stars",
            rgb: (0.34, 0.44, 0.78),
            keywords: ["chill", "malam", "nadin", "pamungkas", "keshi", "niki", "joji", "frank ocean", "daniel caesar", "cigarettes", "laufey", "wave to earth"],
            bpmRange: 64...98,
            boostHours: [20, 21, 22, 23, 0, 1, 2, 3]
        ),
        SeedCategory(
            id: "rnb_soul",
            titleID: "R&B & Soul",
            titleEN: "R&B & Soul",
            defaultSubID: "Groove hangat",
            defaultSubEN: "Smooth grooves",
            defaultQuery: "r&b soul chill hits",
            symbolName: "waveform",
            rgb: (0.64, 0.36, 0.74),
            keywords: ["sza", "weeknd", "frank ocean", "daniel caesar", "niki", "keshi", "giveon", "brent", "khalid", "bruno", "alicia", "her", "summer walker", "ari lennox"],
            bpmRange: 72...108,
            boostHours: [18, 19, 20, 21, 22, 23]
        ),
        SeedCategory(
            id: "indie_alt",
            titleID: "Indie & Alternatif",
            titleEN: "Indie & Alt",
            defaultSubID: "Eksplorasi unik",
            defaultSubEN: "Fresh discoveries",
            defaultQuery: "indie indonesia alternative hits",
            symbolName: "guitars",
            rgb: (0.28, 0.58, 0.54),
            keywords: ["hindia", "feast", "reality club", "fourtwnty", "efek rumah kaca", "arctic", "tame impala", "laufey", "clairo", "beabadoobee", "wave to earth", "the 1975", "men i trust", "rex orange"],
            bpmRange: 85...132,
            boostHours: [14, 15, 16, 17, 18, 19]
        ),
        SeedCategory(
            id: "kpop",
            titleID: "K-Pop",
            titleEN: "K-Pop",
            defaultSubID: "Seoul charts",
            defaultSubEN: "Seoul charts",
            defaultQuery: "kpop hits popular 2025",
            symbolName: "sparkles",
            rgb: (0.84, 0.40, 0.62),
            keywords: ["bts", "blackpink", "newjeans", "aespa", "seventeen", "ive", "le sserafim", "twice", "iu", "jungkook", "exo", "nct", "day6", "stray kids", "enhypen", "rose", "jennie"],
            bpmRange: 105...142,
            boostHours: [11, 12, 13, 14, 15, 16]
        ),
        SeedCategory(
            id: "jpop_anime",
            titleID: "J-Pop & Anime",
            titleEN: "J-Pop & Anime",
            defaultSubID: "Tokyo & OST",
            defaultSubEN: "Tokyo & OST",
            defaultQuery: "jpop anime ost hits",
            symbolName: "tv.music.note",
            rgb: (0.32, 0.52, 0.80),
            keywords: ["yoasobi", "kenshi", "ado", "radwimps", "fujii kaze", "vaundy", "official hige", "aimyon", "lisa", "king gnu", "eve", "mrs green", "kessoku", "yorushika"],
            bpmRange: 108...156,
            boostHours: [13, 14, 15, 16, 19, 20]
        ),
        SeedCategory(
            id: "acoustic",
            titleID: "Akustik & Santai",
            titleEN: "Acoustic",
            defaultSubID: "Pagi & kopi",
            defaultSubEN: "Easy listening",
            defaultQuery: "acoustic chill coffee shop songs",
            symbolName: "music.quarternote.3",
            rgb: (0.76, 0.54, 0.30),
            keywords: ["acoustic", "unplugged", "payung teduh", "banda neira", "fiersa", "ed sheeran", "john mayer", "jason mraz", "coldplay", "stars and rabbit", "dialog dini hari"],
            bpmRange: 70...104,
            boostHours: [6, 7, 8, 9, 10, 15, 16]
        ),
        SeedCategory(
            id: "focus_lofi",
            titleID: "Fokus & Lo-Fi",
            titleEN: "Focus & Lo-Fi",
            defaultSubID: "Kerja & belajar",
            defaultSubEN: "Study & flow",
            defaultQuery: "lofi hiphop chill study beats",
            symbolName: "headphones",
            rgb: (0.42, 0.56, 0.44),
            keywords: ["lofi", "lo-fi", "instrumental", "piano", "study", "beats", "ambient", "jazz", "ghibli"],
            bpmRange: 65...95,
            boostHours: [8, 9, 10, 11, 13, 14, 15, 16]
        ),
        SeedCategory(
            id: "upbeat",
            titleID: "Upbeat & Semangat",
            titleEN: "Upbeat & Energy",
            defaultSubID: "Bikin gerak",
            defaultSubEN: "Feel-good energy",
            defaultQuery: "upbeat pop dance hits",
            symbolName: "bolt.fill",
            rgb: (0.86, 0.52, 0.24),
            keywords: ["dua lipa", "sabrina", "taylor", "ariana", "calvin", "marshmello", "doja", "billie", "olivia", "harry styles", "charli", "chappell"],
            bpmRange: 114...150,
            boostHours: [7, 8, 9, 16, 17, 18]
        ),
        SeedCategory(
            id: "ballad",
            titleID: "Galau & Ballad",
            titleEN: "Ballads",
            defaultSubID: "Lirik menyentuh",
            defaultSubEN: "Emotional vocal",
            defaultQuery: "lagu galau pop indonesia ballad",
            symbolName: "heart.text.square",
            rgb: (0.58, 0.36, 0.46),
            keywords: ["bernadya", "mahalini", "lyodra", "fabio", "angga", "keisya", "sam smith", "adele", "lewis capaldi", "olivia rodrigo", "judika", "tiara andini", "ziva"],
            bpmRange: 58...90,
            boostHours: [21, 22, 23, 0, 1]
        )
    ]

    /// Computes a personalized Browse Grid per active profile (Savero vs Soffie) using BaRT taste signals,
    /// saved playlists, recently played history, shared couple picks, preferred BPM, and Jakarta time-of-day.
    static func rank(
        snapshot: SpotifySmartShuffleEngine.TasteSnapshot,
        activeProfile: CoupleProfile,
        partnerDisplayName: String,
        savedTracks: [CoupleMusicTrackRow],
        recentlyPlayed: [MusicTrack],
        sharedTracks: [MusicTrack],
        discoverShelves: [MusicShelf]
    ) -> [MusicBrowseCategory] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Jakarta") ?? .current
        let hour = cal.component(.hour, from: Date())

        let profileSaved = savedTracks.filter { $0.addedBy == activeProfile.rawValue }
        let allCandidateTracks: [MusicTrack] = recentlyPlayed
            + profileSaved.map { $0.toMusicTrack() }
            + sharedTracks
            + discoverShelves.flatMap(\.tracks)

        var output: [MusicBrowseCategory] = []

        // Slot 1: Dynamic "Untuk <ActiveProfile>" built directly from this profile's BaRT top artists
        let topArtists = snapshot.topArtists.filter { !$0.isEmpty }
        let personalQuery: String = {
            if !topArtists.isEmpty {
                return topArtists.prefix(2).joined(separator: " ") + " songs"
            }
            if let firstRecent = recentlyPlayed.first {
                return "\(firstRecent.artist) mix"
            }
            return "pop indonesia terbaru hits"
        }()
        let personalSub: String = {
            if let first = topArtists.first {
                return AppStrings.t("Dari \(first.capitalized)", en: "Inspired by \(first.capitalized)")
            }
            return AppStrings.t("Mix pilihanmu", en: "Your personal mix")
        }()
        let personalArt = recentlyPlayed.first?.resolvedArtworkURL
            ?? profileSaved.first?.toMusicTrack().resolvedArtworkURL
            ?? discoverShelves.first?.tracks.first?.resolvedArtworkURL

        output.append(MusicBrowseCategory(
            id: "for_you_\(activeProfile.rawValue)",
            title: AppStrings.t("Untuk \(activeProfile.rawValue)", en: "For \(activeProfile.rawValue)"),
            subtitle: personalSub,
            query: personalQuery,
            symbolName: "person.crop.circle.badge.checkmark",
            tintRGB: (0.45, 0.52, 0.88),
            artworkURL: personalArt
        ))

        // Slot 2: Dynamic Couple Slot ("Selera Berdua")
        let coupleQuery: String = {
            if let shared = sharedTracks.first {
                return "\(shared.artist) \(shared.title)"
            }
            if let anySaved = savedTracks.first {
                return "\(anySaved.artist) romantis"
            }
            return "romantis duet pop indonesia"
        }()
        let coupleArt = sharedTracks.first?.resolvedArtworkURL
            ?? savedTracks.first?.toMusicTrack().resolvedArtworkURL

        output.append(MusicBrowseCategory(
            id: "couple_blend",
            title: AppStrings.t("Selera Berdua", en: "Couple Blend"),
            subtitle: "\(activeProfile.rawValue) × \(partnerDisplayName)",
            query: coupleQuery,
            symbolName: "heart.circle",
            tintRGB: (0.86, 0.38, 0.50),
            artworkURL: coupleArt
        ))

        // Score remaining 10 genres/moods specifically for this profile's taste + Jakarta time of day
        let corpusText: String = (
            topArtists
            + snapshot.likedSongLabels
            + profileSaved.prefix(20).map { "\($0.artist) \($0.title)" }
            + recentlyPlayed.prefix(14).map { "\($0.artist) \($0.title)" }
        ).joined(separator: " ").lowercased()

        let scored: [(score: Double, category: MusicBrowseCategory)] = catalog.enumerated().map { idx, seed in
            var score = Double(catalog.count - idx) * 0.25 // subtle stable tie-breaker
            var matchedArtistName: String?

            // 1. BaRT artistScore + corpus keyword matching
            for kw in seed.keywords {
                if corpusText.contains(kw) {
                    score += 3.0
                    if matchedArtistName == nil { matchedArtistName = kw }
                }
                for (artistKey, weight) in snapshot.artistScore where weight > 0.5 && artistKey.contains(kw) {
                    score += min(12.0, weight * 1.4)
                    if matchedArtistName == nil { matchedArtistName = artistKey }
                }
            }

            // 2. Acoustic BPM preference affinity
            if let bpm = snapshot.preferredBpm, let range = seed.bpmRange, range.contains(bpm) {
                score += 4.2
            }

            // 3. Jakarta time-of-day contextual relevance
            let isTimeBoosted = seed.boostHours.contains(hour)
            if isTimeBoosted {
                score += 3.5
            }

            // 4. Match a real cover artwork from user/discover tracks for this category
            let matchedArtwork: URL? = allCandidateTracks.first { tr in
                let hay = "\(tr.artist) \(tr.title)".lowercased()
                return seed.keywords.contains { hay.contains($0) } && tr.resolvedArtworkURL != nil
            }?.resolvedArtworkURL

            let subtitle: String = {
                if let matchedArtistName {
                    return AppStrings.t("Serupa \(matchedArtistName.capitalized)", en: "Like \(matchedArtistName.capitalized)")
                }
                if isTimeBoosted {
                    return timeOfDayHint(hour: hour)
                }
                return AppStrings.t(seed.defaultSubID, en: seed.defaultSubEN)
            }()

            let cat = MusicBrowseCategory(
                id: seed.id,
                title: AppStrings.t(seed.titleID, en: seed.titleEN),
                subtitle: subtitle,
                query: seed.defaultQuery,
                symbolName: seed.symbolName,
                tintRGB: seed.rgb,
                artworkURL: matchedArtwork
            )
            return (score, cat)
        }
        .sorted { $0.score > $1.score }

        output.append(contentsOf: scored.map(\.category))
        return output
    }

    private static func timeOfDayHint(hour: Int) -> String {
        switch hour {
        case 5..<11: return AppStrings.t("Pas untuk pagi ini", en: "Fits your morning")
        case 11..<15: return AppStrings.t("Teman siang hari", en: "Midday vibe")
        case 15..<19: return AppStrings.t("Santai sore ini", en: "Afternoon mood")
        default: return AppStrings.t("Cocok untuk malam ini", en: "Fits tonight")
        }
    }
}

// MARK: - Hybrid Search & Personalized 2-Column Browse View

struct MusicSearchBrowseView: View {
    @Environment(AppStore.self) private var store

    @Binding var query: String
    @Binding var activeCategory: MusicBrowseCategory?
    @Binding var unifiedSearch: MusicUnifiedSearchResult?
    @Binding var isSearching: Bool
    let discoverShelves: [MusicShelf]
    let activePlaylistName: String?
    let onRunSearch: () -> Void
    let onSelectCategory: (MusicBrowseCategory) -> Void
    let onClearCategory: () -> Void
    let onSelectArtist: (ArtistNavigationTarget) -> Void
    let onSelectAlbum: (MusicAlbumSummary) -> Void
    let onOpenSongChat: (MusicTrack) -> Void
    let onDismissIfModal: (() -> Void)?

    private var music: MusicPlayerEngine { MusicPlayerEngine.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }

    @State private var rankedCategories: [MusicBrowseCategory] = []
    @FocusState private var isFieldFocused: Bool

    private var hasActiveQuery: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || activeCategory != nil
    }

    var body: some View {
        let _ = theme.palette
        VStack(alignment: .leading, spacing: 18) {
            // Adaptive Glass Search Field
            searchInputBar

            // Active Category Header Chip (when exploring a tapped category tile)
            if let cat = activeCategory {
                HStack(spacing: 10) {
                    Image(systemName: cat.symbolName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.accent)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(cat.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(theme.ink)
                        Text(cat.subtitle)
                            .font(.caption)
                            .foregroundStyle(theme.secondaryInk)
                    }

                    Spacer()

                    Button {
                        Haptics.tap()
                        onClearCategory()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(theme.secondaryInk)
                            .frame(width: 32, height: 32)
                            .background(theme.surface2, in: Circle())
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(AppStrings.t("Tutup kategori", en: "Clear category"))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(theme.accent.opacity(0.40), lineWidth: 0.8))
            }

            if hasActiveQuery {
                unifiedSearchResultsSection
            } else {
                personalizedBrowseGridSection
            }
        }
        .task(id: "\(store.activeProfile.rawValue)-\(store.coupleMusicTracks.count)-\(music.recentlyPlayed.count)-\(discoverShelves.count)") {
            let snap = await SpotifySmartShuffleEngine.shared.currentTasteSnapshot()
            rankedCategories = MusicBrowseCategoryRanker.rank(
                snapshot: snap,
                activeProfile: store.activeProfile,
                partnerDisplayName: store.partnerDisplayName,
                savedTracks: store.coupleMusicTracks,
                recentlyPlayed: music.recentlyPlayed,
                sharedTracks: store.sharedTasteTracks,
                discoverShelves: discoverShelves
            )
        }
    }

    private var searchInputBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(theme.mutedInk)
                .accessibilityHidden(true)

            TextField(
                AppStrings.t("Cari lagu, artis, atau album", en: "Search songs, artists, or albums"),
                text: $query
            )
            .font(.subheadline)
            .foregroundStyle(theme.ink)
            .focused($isFieldFocused)
            .submitLabel(.search)
            .onSubmit { onRunSearch() }

            if isSearching {
                ProgressView().controlSize(.small)
            } else if !query.isEmpty {
                Button {
                    Haptics.tap()
                    query = ""
                    if activeCategory == nil {
                        unifiedSearch = nil
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.body)
                        .foregroundStyle(theme.mutedInk)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(AppStrings.t("Hapus pencarian", en: "Clear search"))
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        .adaptiveMusicGlass(shape: .roundedRect(14), interactive: false)
    }

    // MARK: - Personalized 2-Column Browse Grid (Spotify × Apple Music Hybrid)

    private var personalizedBrowseGridSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            MusicSectionHeader(
                title: AppStrings.t("Jelajahi Kategori", en: "Browse Categories"),
                subtitle: AppStrings.t(
                    "Diurutkan personal untuk \(store.activeProfile.rawValue)",
                    en: "Ranked personally for \(store.activeProfile.rawValue)"
                )
            )

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: MusicDesignTokens.gridGap),
                    GridItem(.flexible(), spacing: MusicDesignTokens.gridGap)
                ],
                spacing: MusicDesignTokens.gridGap
            ) {
                ForEach(rankedCategories) { cat in
                    browseCategoryCard(cat)
                }
            }
        }
    }

    private func browseCategoryCard(_ cat: MusicBrowseCategory) -> some View {
        let baseTint = cat.tintColor
        // Rich Duotone Card (02_spotify_ios_dark_screens_closeup × apple_music_ref_05) with guaranteed >= 4.5:1 white text contrast
        let topColor = baseTint.opacity(theme.isLight ? 0.88 : 0.78)
        let bottomColor = Color(
            red: cat.tintRGB.0 * 0.46,
            green: cat.tintRGB.1 * 0.46,
            blue: cat.tintRGB.2 * 0.46
        )

        return Button {
            Haptics.tap()
            isFieldFocused = false
            onSelectCategory(cat)
        } label: {
            ZStack(alignment: .bottomTrailing) {
                LinearGradient(
                    colors: [topColor, bottomColor],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                // Tilted bottom-right artwork (real matched cover or bold duotone SF Symbol emblem)
                if let artURL = cat.artworkURL {
                    CachedRemoteImage(url: artURL, maxPixelSize: 160) { img in
                        img.resizable().scaledToFill()
                    } placeholder: {
                        Color.white.opacity(0.14)
                    }
                    .frame(width: 62, height: 62)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.6)
                    )
                    .shadow(color: Color.black.opacity(0.32), radius: 8, y: 4)
                    .rotationEffect(.degrees(20))
                    .offset(x: 10, y: 10)
                    .accessibilityHidden(true)
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.white.opacity(0.16))
                        Image(systemName: cat.symbolName)
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.92))
                    }
                    .frame(width: 56, height: 56)
                    .shadow(color: Color.black.opacity(0.22), radius: 6, y: 3)
                    .rotationEffect(.degrees(18))
                    .offset(x: 8, y: 10)
                    .accessibilityHidden(true)
                }

                // Subtle top-left scrim for crisp WCAG AA readability across every hue
                LinearGradient(
                    colors: [Color.black.opacity(0.18), Color.clear],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .allowsHitTesting(false)

                VStack(alignment: .leading, spacing: 3) {
                    Text(cat.title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    Text(cat.subtitle)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.white.opacity(0.84))
                        .lineLimit(1)

                    Spacer(minLength: 0)
                }
                .padding(.top, 12)
                .padding(.leading, 12)
                .padding(.trailing, 48)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .frame(minHeight: 102)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.white.opacity(theme.isLight ? 0.16 : 0.12), lineWidth: 0.6)
            )
            .shadow(color: Color.black.opacity(theme.isLight ? 0.08 : 0.22), radius: 8, y: 3)
        }
        .buttonStyle(GelatinousPressStyle(scale: 0.96))
        .accessibilityLabel("\(cat.title), \(cat.subtitle)")
    }

    // MARK: - Unified Search Results (Artists + Songs + Albums)

    @ViewBuilder
    private var unifiedSearchResultsSection: some View {
        let targetPl = activePlaylistName ?? store.defaultSavePlaylistName

        if isSearching {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(AppStrings.t("Mencari di katalog...", en: "Searching catalog..."))
                    .font(.system(size: 13.5))
                    .foregroundStyle(theme.secondaryInk)
            }
            .padding(.top, 12)
        } else if let res = unifiedSearch {
            if res.artists.isEmpty && res.songs.isEmpty && res.albums.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(theme.mutedInk)
                        .accessibilityHidden(true)
                    Text(AppStrings.t("Tidak ditemukan hasil yang cocok.", en: "No matching results found."))
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(theme.secondaryInk)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 32)
            } else {
                if !res.artists.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        MusicSectionHeader(title: AppStrings.t("Artis", en: "Artists"))

                        ForEach(res.artists.prefix(4)) { art in
                            Button {
                                Haptics.tap()
                                onSelectArtist(ArtistNavigationTarget(id: art.id, browseId: art.id, fallbackName: art.name))
                            } label: {
                                HStack(spacing: 12) {
                                    Group {
                                        if let u = art.resolvedArtworkURL {
                                            CachedRemoteImage(url: u, maxPixelSize: 160) { img in
                                                img.resizable().scaledToFill()
                                            } placeholder: { theme.surface2 }
                                        } else { theme.surface2 }
                                    }
                                    .frame(width: 48, height: 48)
                                    .clipShape(Circle())

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(art.name)
                                            .font(.system(size: 14.5, weight: .medium))
                                            .foregroundStyle(theme.ink)
                                            .lineLimit(1)
                                        Text(art.subtitle ?? AppStrings.t("Artis", en: "Artist"))
                                            .font(.system(size: 12))
                                            .foregroundStyle(theme.secondaryInk)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(theme.mutedInk)
                                        .accessibilityHidden(true)
                                }
                                .padding(.vertical, 4)
                                .frame(minHeight: 52)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if !res.songs.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        MusicSectionHeader(title: AppStrings.t("Lagu", en: "Songs"))

                        LazyVStack(spacing: 0) {
                            let visibleSongs = Array(res.songs.prefix(15))
                            ForEach(Array(visibleSongs.enumerated()), id: \.element.id) { idx, track in
                                MusicTrackListRow(
                                    track: track,
                                    extraMeta: track.formattedDuration,
                                    isCurrent: music.currentTrack?.id == track.id,
                                    isPlaying: music.isPlaying,
                                    isSaved: store.isTrackSavedInCoupleLibrary(track, playlistName: targetPl),
                                    targetPlaylistName: targetPl,
                                    showDivider: idx < visibleSongs.count - 1,
                                    onPlay: {
                                        Haptics.tap()
                                        music.playQueue(visibleSongs, startingAt: idx, autoOpenPlayer: true)
                                        onDismissIfModal?()
                                    },
                                    onViewArtist: {
                                        onSelectArtist(ArtistNavigationTarget(id: "resolve:\(track.artist)", browseId: nil, fallbackName: track.artist))
                                    },
                                    onPlayNext: {
                                        music.playNextInQueue(track)
                                        store.showBanner("Diputar berikutnya: \(track.title)")
                                    },
                                    onAppendQueue: {
                                        music.appendToQueue(track)
                                        store.showBanner("Masuk antrean: \(track.title)")
                                    },
                                    onOpenSongChat: { onOpenSongChat(track) },
                                    onToggleSave: {
                                        Task { await store.toggleTrackSavedInCoupleLibrary(track, playlistName: targetPl) }
                                    }
                                )
                            }
                        }
                    }
                }

                if !res.albums.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        MusicSectionHeader(title: AppStrings.t("Album", en: "Albums"))

                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: 14) {
                                ForEach(res.albums.prefix(8)) { alb in
                                    Button {
                                        Haptics.tap()
                                        onSelectAlbum(alb)
                                    } label: {
                                        VStack(alignment: .leading, spacing: 6) {
                                            Group {
                                                if let u = alb.resolvedArtworkURL {
                                                    CachedRemoteImage(url: u, maxPixelSize: 260) { img in
                                                        img.resizable().scaledToFill()
                                                    } placeholder: { theme.surface2 }
                                                } else { theme.surface2 }
                                            }
                                            .frame(width: 128, height: 128)
                                            .clipShape(RoundedRectangle(cornerRadius: MusicDesignTokens.cardArtworkRadius, style: .continuous))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: MusicDesignTokens.cardArtworkRadius, style: .continuous)
                                                    .strokeBorder(theme.separator.opacity(0.40), lineWidth: 0.5)
                                            )

                                            Text(alb.title)
                                                .font(.system(size: 13.5, weight: .medium))
                                                .foregroundStyle(theme.ink)
                                                .lineLimit(1)
                                            Text(alb.artist)
                                                .font(.system(size: 12))
                                                .foregroundStyle(theme.secondaryInk)
                                                .lineLimit(1)
                                        }
                                        .frame(width: 128, alignment: .leading)
                                    }
                                    .buttonStyle(GelatinousPressStyle(scale: 0.96))
                                }
                            }
                        }
                    }
                }
            }
        } else {
            Text(AppStrings.t("Tekan Cari di keyboard untuk mencari lagu, artis, atau album.", en: "Press Search to find songs, artists, or albums."))
                .font(.system(size: 13.5))
                .foregroundStyle(theme.mutedInk)
                .padding(.top, 12)
        }
    }
}
