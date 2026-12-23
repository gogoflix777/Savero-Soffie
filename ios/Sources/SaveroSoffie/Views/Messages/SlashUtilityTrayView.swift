import SwiftUI

// MARK: - Unified Keyboard-Height Bottom Tray Modes (Zero Resize, Zero Chat Clutter)

enum SlashUtilityCommand: Equatable, Hashable, Sendable {
    case bioskop(query: String)
    case nonton(query: String)
    case shift
    case posisi
    case wishlist

    var title: String {
        switch self {
        case .bioskop: return AppStrings.t("Bioskop Semarang", en: "Semarang Cinema")
        case .nonton: return AppStrings.t("Nonton & Riwayat", en: "Watch & History")
        case .shift: return AppStrings.t("Shift Soffie", en: "Soffie's Shifts")
        case .posisi: return AppStrings.t("Lokasi Pasangan", en: "Partner Location")
        case .wishlist: return AppStrings.t("Wishlist Berdua", en: "Shared Wishlist")
        }
    }
}

enum ChatBottomTrayMode: Equatable {
    case none
    case stickers
    case slashUtility(SlashUtilityCommand)

    var isOpen: Bool { self != .none }
    var isStickers: Bool { self == .stickers }
}

// MARK: - 10-Minute In-Memory Cinema Cache (Instant Re-Open Without Network Wait)

@MainActor
final class CinemaTrayCache {
    static let shared = CinemaTrayCache()

    private var cachedMovies: [CinemaCardMovie] = []
    private var cachedStudioCount: Int = 0
    private var cachedAt: Date?

    var movies: [CinemaCardMovie] { cachedMovies }
    var studioCount: Int { cachedStudioCount }

    var isFresh: Bool {
        guard let cachedAt, !cachedMovies.isEmpty else { return false }
        return Date().timeIntervalSince(cachedAt) < 600
    }

    func store(movies: [CinemaCardMovie]) {
        cachedMovies = movies
        var studios = Set<String>()
        for m in movies {
            for s in m.showtimes { studios.insert(s.theater) }
        }
        cachedStudioCount = studios.count
        cachedAt = Date()
    }
}

// MARK: - Ephemeral Keyboard-Height Slash Utility Tray (iMessage / Telegram Mini-App Pattern, Strict /unslop)

struct SlashUtilityTrayView: View {
    @Environment(AppStore.self) private var store

    let command: SlashUtilityCommand
    let onOpenMovieDetail: (CinemaCardMovie) -> Void
    let onShareMovieToChat: (CinemaCardMovie) -> Void
    let onShareShiftToChat: () -> Void
    let onSharePosisiToChat: () -> Void
    let onShareWishlistPlaceToChat: (WishlistPlace) -> Void
    let onOpenTixWeb: () -> Void
    let onOpenAgenda: () -> Void
    let onOpenMap: () -> Void
    let onOpenWishlist: () -> Void
    let onClose: () -> Void
    var onOpenCinemaTab: (() -> Void)? = nil
    var onSearchFocusChanged: ((Bool) -> Void)? = nil

    private var theme: ThemeEngine { ThemeEngine.shared }

    @State private var cinemaMovies: [CinemaCardMovie] = CinemaTrayCache.shared.movies
    @State private var isLoadingCinema = false
    @State private var isRefreshingWatchHistory = false
    @State private var cinemaError: String?
    @State private var selectedMallFilter: String = "all"
    @State private var addingTitles: Set<String> = []

    private static let mallFilters: [(id: String, label: String, needle: String)] = [
        ("all", "Semua", ""),
        ("imax", "IMAX", "imax"),
        ("premiere", "Premiere", "premiere"),
        ("paragon", "Paragon", "paragon"),
        ("dpmall", "DP Mall", "dp mall"),
        ("thepark", "The Park", "the park"),
        ("23mall", "23 Mall", "23 semarang"),
        ("tentrem", "Tentrem", "tentrem"),
        ("queencity", "Queen City", "queen city"),
        ("java", "Java", "java"),
        ("uptown", "Uptown BSB", "uptown"),
        ("setiabudi", "Setiabudi", "setiabudi"),
        ("citra", "Citra", "citra"),
        ("majapahit", "Majapahit", "majapahit"),
        ("central", "Central City", "central city")
    ]

    var body: some View {
        let _ = theme.palette
        VStack(spacing: 0) {
            trayHeaderBar
            Rectangle()
                .fill(theme.separator.opacity(0.6))
                .frame(height: 0.5)

            switch command {
            case .bioskop(let initialQuery):
                bioskopContent(initialQuery: initialQuery)
            case .nonton(let initialQuery):
                NontonSlashTrayContent(
                    initialQuery: initialQuery,
                    onDismissTray: onClose,
                    onSearchFocusChanged: onSearchFocusChanged
                )
            case .shift:
                shiftContent
            case .posisi:
                posisiContent
            case .wishlist:
                wishlistContent
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .task(id: command) {
            if case .bioskop(let q) = command {
                applyInitialQueryFilter(q)
                if CinemaTrayCache.shared.isFresh && !CinemaTrayCache.shared.movies.isEmpty {
                    cinemaMovies = CinemaTrayCache.shared.movies
                } else {
                    await loadCinema(force: false)
                }
            }
        }
    }

    // MARK: - Compact Quiet Header (Matches InlineStickerGifTrayView Height & Rhythm)

    private var trayHeaderBar: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(command.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.ink)
                    .lineLimit(1)

                if let sub = headerMetaSubtitle {
                    Text(sub)
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(theme.mutedInk)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            headerTrailingControls

            Button {
                Haptics.tap()
                onClose()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.secondaryInk)
                    .frame(width: 28, height: 28)
                    .background(theme.surface, in: Circle())
                    .overlay(Circle().strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.5))
            }
            .buttonStyle(GelatinousPressStyle(scale: 0.90))
            .accessibilityLabel(AppStrings.t("Tutup panel", en: "Close tray"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var headerMetaSubtitle: String? {
        switch command {
        case .bioskop:
            if isLoadingCinema { return AppStrings.t("Memuat 16 studio", en: "Loading showtimes") }
            let count = filteredCinemaMovies.count
            let studios = CinemaTrayCache.shared.studioCount
            if count == 0 { return nil }
            return studios > 0 ? "\(count) film · \(studios) studio" : "\(count) film"
        case .nonton:
            let cinema = CinemaWatchStore.shared
            if let presence = cinema.partnerPresence {
                let ageSec = (Date().timeIntervalSince1970 * 1000 - presence.updatedAtMs) / 1000.0
                if ageSec >= -5 && ageSec < 600 {
                    return "\(store.partnerDisplayName) · \(presence.title)"
                }
            }
            let total = cinema.unifiedContinueWatching().count
            if total > 0 {
                return AppStrings.t("\(total) riwayat", en: "\(total) watched")
            }
            return AppStrings.t("Film, serial & anime", en: "Movies, series & anime")
        case .shift:
            let count = upcomingShifts.count
            return count > 0 ? "\(count) hari ke depan" : nil
        case .posisi:
            return store.locationMap.partnerDistanceText
        case .wishlist:
            let count = unvisitedWishlist.count
            return "\(count) belum dikunjungi"
        }
    }

    @ViewBuilder
    private var headerTrailingControls: some View {
        switch command {
        case .bioskop:
            Button {
                Haptics.tap()
                Task { await loadCinema(force: true) }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.secondaryInk)
                    .frame(width: 28, height: 28)
                    .background(theme.surface, in: Circle())
                    .overlay(Circle().strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.5))
            }
            .buttonStyle(GelatinousPressStyle(scale: 0.90))
            .disabled(isLoadingCinema)

            Button {
                Haptics.tap()
                onOpenTixWeb()
            } label: {
                Text("TIX ID")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(theme.accent.opacity(0.12), in: Capsule())
            }
            .buttonStyle(GelatinousPressStyle(scale: 0.94))

        case .nonton:
            Button {
                Haptics.tap()
                guard !isRefreshingWatchHistory else { return }
                isRefreshingWatchHistory = true
                Task {
                    await CinemaWatchStore.shared.loadWatchProgress()
                    isRefreshingWatchHistory = false
                }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.secondaryInk)
                    .frame(width: 28, height: 28)
                    .background(theme.surface, in: Circle())
                    .overlay(Circle().strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.5))
            }
            .buttonStyle(GelatinousPressStyle(scale: 0.90))
            .disabled(isRefreshingWatchHistory)
            .accessibilityLabel(AppStrings.t("Segarkan riwayat", en: "Refresh history"))

            Button {
                Haptics.tap()
                onOpenCinemaTab?()
            } label: {
                Image(systemName: "tv")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.secondaryInk)
                    .frame(width: 28, height: 28)
                    .background(theme.surface, in: Circle())
                    .overlay(Circle().strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.5))
            }
            .buttonStyle(GelatinousPressStyle(scale: 0.90))
            .accessibilityLabel(AppStrings.t("Buka tab Sinema", en: "Open Cinema tab"))

        case .shift:
            Button {
                Haptics.tap()
                onShareShiftToChat()
            } label: {
                Text(AppStrings.t("Kirim", en: "Send"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(theme.accent.opacity(0.12), in: Capsule())
            }
            .buttonStyle(GelatinousPressStyle(scale: 0.94))

            Button {
                Haptics.tap()
                onOpenAgenda()
            } label: {
                Text(AppStrings.t("Agenda", en: "Agenda"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.secondaryInk)
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(theme.surface, in: Capsule())
                    .overlay(Capsule().strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.5))
            }
            .buttonStyle(GelatinousPressStyle(scale: 0.94))

        case .posisi:
            Button {
                Haptics.tap()
                onSharePosisiToChat()
            } label: {
                Text(AppStrings.t("Kirim", en: "Send"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(theme.accent.opacity(0.12), in: Capsule())
            }
            .buttonStyle(GelatinousPressStyle(scale: 0.94))

            Button {
                Haptics.tap()
                onOpenMap()
            } label: {
                Text(AppStrings.t("Peta", en: "Map"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.secondaryInk)
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(theme.surface, in: Capsule())
                    .overlay(Capsule().strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.5))
            }
            .buttonStyle(GelatinousPressStyle(scale: 0.94))

        case .wishlist:
            Button {
                Haptics.tap()
                onOpenWishlist()
            } label: {
                Text(AppStrings.t("Semua", en: "All"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(theme.accent.opacity(0.12), in: Capsule())
            }
            .buttonStyle(GelatinousPressStyle(scale: 0.94))
        }
    }

    // MARK: - 1. /bioskop Utility Tray (Zero-Clutter Semarang Movies + Mall Chips + Per-Movie Share)

    private var filteredCinemaMovies: [CinemaCardMovie] {
        guard let filter = Self.mallFilters.first(where: { $0.id == selectedMallFilter }),
              !filter.needle.isEmpty else {
            return cinemaMovies
        }
        return cinemaMovies.compactMap { movie in
            let matching = movie.showtimes.filter { $0.theater.localizedCaseInsensitiveContains(filter.needle) }
            guard !matching.isEmpty else { return nil }
            var copy = movie
            copy.showtimes = matching
            let summary = matching.prefix(2).map { st -> String in
                let times = st.times.prefix(4).joined(separator: ", ")
                let price = st.price.map { " · \($0)" } ?? ""
                return "\(st.theater) (\(times))\(price)"
            }.joined(separator: " · ")
            copy.details = summary
            return copy
        }
    }

    @ViewBuilder
    private func bioskopContent(initialQuery: String) -> some View {
        VStack(spacing: 0) {
            // Compact horizontal mall/studio filter strip
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Self.mallFilters, id: \.id) { item in
                        let active = selectedMallFilter == item.id
                        Button {
                            Haptics.selection()
                            selectedMallFilter = item.id
                        } label: {
                            Text(item.label)
                                .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                                .foregroundStyle(active ? theme.accentInk : theme.secondaryInk)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(active ? theme.accent : theme.surface, in: Capsule())
                                .overlay(Capsule().strokeBorder(active ? Color.clear : theme.separator.opacity(0.6), lineWidth: 0.5))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }

            Rectangle()
                .fill(theme.separator.opacity(0.45))
                .frame(height: 0.5)

            if isLoadingCinema && cinemaMovies.isEmpty {
                VStack(spacing: 8) {
                    ProgressView().tint(theme.accent)
                    Text(AppStrings.t("Mengambil jadwal 16 studio Semarang", en: "Loading Semarang showtimes"))
                        .font(.system(size: 12.5))
                        .foregroundStyle(theme.secondaryInk)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let err = cinemaError, cinemaMovies.isEmpty {
                VStack(spacing: 10) {
                    Text(err)
                        .font(.system(size: 13))
                        .foregroundStyle(theme.secondaryInk)
                    Button(AppStrings.t("Coba lagi", en: "Retry")) {
                        Haptics.tap()
                        Task { await loadCinema(force: true) }
                    }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(theme.accent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filteredCinemaMovies.isEmpty {
                VStack(spacing: 8) {
                    Text(AppStrings.t("Tidak ada jadwal di filter ini hari ini", en: "No showtimes match this filter today"))
                        .font(.system(size: 13))
                        .foregroundStyle(theme.secondaryInk)
                    if selectedMallFilter != "all" {
                        Button(AppStrings.t("Tampilkan semua bioskop", en: "Show all cinemas")) {
                            Haptics.selection()
                            selectedMallFilter = "all"
                        }
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(theme.accent)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        let list = filteredCinemaMovies
                        ForEach(Array(list.enumerated()), id: \.element.id) { idx, movie in
                            cinemaTrayRow(movie)
                            if idx < list.count - 1 {
                                Rectangle()
                                    .fill(theme.separator.opacity(0.45))
                                    .frame(height: 0.5)
                                    .padding(.leading, 58)
                            }
                        }
                    }
                    .padding(.bottom, 12)
                }
            }
        }
    }

    private func cinemaTrayRow(_ movie: CinemaCardMovie) -> some View {
        let isSaved = CinemaTitleMatcher.findMatch(title: movie.title, in: store.movies) != nil
        let key = CinemaTitleMatcher.normalize(movie.title)
        let isAdding = addingTitles.contains(key)
        let goldColor = SemanticPalette.gold(isLight: theme.isLight)

        return HStack(alignment: .center, spacing: 10) {
            Button {
                Haptics.tap()
                onOpenMovieDetail(movie)
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    CinemaMiniPosterView(
                        title: movie.title,
                        primaryPosterURL: movie.posterUrl
                    )

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text(movie.title)
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(theme.ink)
                                .lineLimit(1)

                            if isSaved {
                                Text(AppStrings.t("Daftar Saya", en: "My List"))
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(goldColor)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(goldColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                        }

                        if !movie.details.isEmpty {
                            Text(movie.details)
                                .font(.system(size: 11.5).monospacedDigit())
                                .foregroundStyle(theme.secondaryInk)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HStack(spacing: 6) {
                Button {
                    if isSaved {
                        Haptics.tap()
                        onOpenMovieDetail(movie)
                    } else {
                        quickAddMovieToWatchlist(movie)
                    }
                } label: {
                    Group {
                        if isAdding {
                            ProgressView().controlSize(.mini).tint(theme.accent)
                        } else {
                            Image(systemName: isSaved ? "checkmark" : "plus")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(isSaved ? SemanticPalette.success : theme.secondaryInk)
                        }
                    }
                    .frame(width: 28, height: 28)
                    .background(
                        (isSaved ? SemanticPalette.success.opacity(0.12) : theme.surface),
                        in: Circle()
                    )
                    .overlay(Circle().strokeBorder(isSaved ? Color.clear : theme.separator.opacity(0.6), lineWidth: 0.5))
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.90))
                .disabled(isAdding)
                .accessibilityLabel(isSaved ? "Sudah di Watchlist" : "Tambah ke Watchlist")

                Button {
                    Haptics.tap()
                    onShareMovieToChat(movie)
                } label: {
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.accent)
                        .frame(width: 28, height: 28)
                        .background(theme.accent.opacity(0.12), in: Circle())
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.90))
                .accessibilityLabel(AppStrings.t("Kirim film ke chat", en: "Share movie to chat"))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func applyInitialQueryFilter(_ rawQuery: String) {
        let lower = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else {
            selectedMallFilter = "all"
            return
        }
        if let matched = Self.mallFilters.first(where: { !$0.needle.isEmpty && (lower.contains($0.needle) || lower.contains($0.label.lowercased())) }) {
            selectedMallFilter = matched.id
        } else {
            selectedMallFilter = "all"
        }
    }

    private func loadCinema(force: Bool) async {
        guard !isLoadingCinema else { return }
        if !force && CinemaTrayCache.shared.isFresh && !CinemaTrayCache.shared.movies.isEmpty {
            cinemaMovies = CinemaTrayCache.shared.movies
            return
        }
        isLoadingCinema = true
        cinemaError = nil
        defer { isLoadingCinema = false }

        do {
            let res = try await SupabaseService.shared.fetchCinemaDirect(
                query: "",
                senderProfile: store.activeProfile
            )
            let fetched = res.card?.cinemaMovies ?? []
            if !fetched.isEmpty {
                CinemaTrayCache.shared.store(movies: fetched)
                cinemaMovies = fetched
            } else {
                cinemaError = AppStrings.t("Jadwal bioskop belum tersedia", en: "Showtimes unavailable")
            }
        } catch {
            cinemaError = AppStrings.t("Gagal memuat jadwal bioskop", en: "Failed to load showtimes")
        }
    }

    private func quickAddMovieToWatchlist(_ movie: CinemaCardMovie) {
        let key = CinemaTitleMatcher.normalize(movie.title)
        guard !addingTitles.contains(key) else { return }
        addingTitles.insert(key)
        Haptics.tap()
        Task {
            defer { addingTitles.remove(key) }
            if let tmdbItem = await CinemaTmdbLookupCache.shared.resolveMovie(
                title: movie.title,
                fallbackPoster: movie.posterUrl,
                addedBy: store.activeProfile.rawValue
            ) {
                await store.addMovie(tmdbItem)
            } else {
                let slug = key.replacingOccurrences(of: " ", with: "-")
                let fallback = MovieItem(
                    id: "cinema-\(slug)",
                    tmdbId: nil,
                    title: movie.title,
                    year: Calendar.current.component(.year, from: Date()),
                    posterUrl: movie.posterUrl ?? "",
                    backdropUrl: nil,
                    genres: nil,
                    durationMinutes: nil,
                    overview: nil,
                    tmdbRating: nil,
                    status: "watchlist",
                    addedBy: store.activeProfile.rawValue,
                    watchedDate: nil,
                    ratingSavero: nil,
                    ratingSoffie: nil,
                    notes: nil
                )
                await store.addMovie(fallback)
            }
        }
    }

    // MARK: - 2. /shift Utility Tray

    private var upcomingShifts: [WorkShiftRecord] {
        let today = store.todayJakarta
        return store.agendaCycle.workShifts
            .filter { $0.shiftDate >= today }
            .sorted { $0.shiftDate < $1.shiftDate }
            .prefix(7)
            .map { $0 }
    }

    private var shiftContent: some View {
        let items = upcomingShifts
        return Group {
            if items.isEmpty {
                VStack(spacing: 8) {
                    Text(AppStrings.t("Belum ada jadwal shift tercatat", en: "No shifts recorded yet"))
                        .font(.system(size: 13))
                        .foregroundStyle(theme.secondaryInk)
                    Button(AppStrings.t("Buka Agenda", en: "Open Agenda")) {
                        Haptics.tap()
                        onOpenAgenda()
                    }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(theme.accent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { idx, sh in
                            HStack(spacing: 10) {
                                Circle()
                                    .fill(Self.shiftColor(for: sh.shiftCode, fallback: theme.accent))
                                    .frame(width: 7, height: 7)

                                Text(Self.shortDate(sh.shiftDate))
                                    .font(.system(size: 13, weight: .medium).monospacedDigit())
                                    .foregroundStyle(theme.ink)
                                    .frame(width: 78, alignment: .leading)

                                Text(sh.displayLabel)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(theme.secondaryInk)
                                    .lineLimit(1)

                                Spacer(minLength: 4)

                                if let s = sh.startTime, let e = sh.endTime, !s.isEmpty, !e.isEmpty {
                                    Text("\(s)–\(e)")
                                        .font(.system(size: 12).monospacedDigit())
                                        .foregroundStyle(theme.mutedInk)
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)

                            if idx < items.count - 1 {
                                Rectangle()
                                    .fill(theme.separator.opacity(0.45))
                                    .frame(height: 0.5)
                                    .padding(.leading, 32)
                            }
                        }
                    }
                    .padding(.bottom, 12)
                }
            }
        }
    }

    // MARK: - 3. /posisi Utility Tray

    private var posisiContent: some View {
        let partner = store.activeProfile.partner
        let loc = store.locationMap.liveLocations[partner]
        let dist = store.locationMap.partnerDistanceText
        let area = loc?.areaLabel ?? AppStrings.t("Lokasi belum tersedia", en: "Location unavailable")
        let batt = loc.map { "\($0.batteryPct)%\($0.isCharging ? " · mengisi" : "")" } ?? "—"

        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(store.partnerDisplayName)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(theme.ink)
                    Spacer()
                    Text(dist)
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .foregroundStyle(theme.accent)
                }

                Text(area)
                    .font(.system(size: 13.5))
                    .foregroundStyle(theme.secondaryInk)

                HStack(spacing: 12) {
                    Label(batt, systemImage: loc?.isCharging == true ? "battery.100.bolt" : "battery.75")
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(theme.mutedInk)

                    if let dest = loc?.destinationLabel, !dest.isEmpty {
                        Label("OTW \(dest)", systemImage: "arrow.triangle.turn.up.right.diamond")
                            .font(.system(size: 12))
                            .foregroundStyle(theme.accent)
                            .lineLimit(1)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.6))

            Spacer(minLength: 0)
        }
        .padding(12)
    }

    // MARK: - 4. /wishlist Utility Tray

    private var unvisitedWishlist: [WishlistPlace] {
        store.agendaCycle.wishlistPlaces.filter { !($0.isVisited ?? false) }
    }

    private var wishlistContent: some View {
        let places = unvisitedWishlist
        return Group {
            if places.isEmpty {
                VStack(spacing: 8) {
                    Text(AppStrings.t("Belum ada tujuan wishlist yang tersisa", en: "No unvisited wishlist places"))
                        .font(.system(size: 13))
                        .foregroundStyle(theme.secondaryInk)
                    Button(AppStrings.t("Buka Wishlist", en: "Open Wishlist")) {
                        Haptics.tap()
                        onOpenWishlist()
                    }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(theme.accent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(places.prefix(16).enumerated()), id: \.element.id) { idx, place in
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(place.name)
                                        .font(.system(size: 13.5, weight: .medium))
                                        .foregroundStyle(theme.ink)
                                        .lineLimit(1)
                                    Text(place.area)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(theme.secondaryInk)
                                        .lineLimit(1)
                                }

                                Spacer(minLength: 8)

                                Button {
                                    Haptics.tap()
                                    onShareWishlistPlaceToChat(place)
                                } label: {
                                    Image(systemName: "paperplane.fill")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(theme.accent)
                                        .frame(width: 28, height: 28)
                                        .background(theme.accent.opacity(0.12), in: Circle())
                                }
                                .buttonStyle(GelatinousPressStyle(scale: 0.90))
                                .accessibilityLabel(AppStrings.t("Kirim ke chat", en: "Send to chat"))
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)

                            if idx < min(places.count, 16) - 1 {
                                Rectangle()
                                    .fill(theme.separator.opacity(0.45))
                                    .frame(height: 0.5)
                                    .padding(.leading, 14)
                            }
                        }
                    }
                    .padding(.bottom, 12)
                }
            }
        }
    }

    // MARK: - Formatting Helpers

    private static let ymdParser: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        df.locale = Locale(identifier: "en_US_POSIX")
        return df
    }()

    private static let shortDateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "EEE, d MMM"
        df.locale = Locale(identifier: "id_ID")
        return df
    }()

    private static func shortDate(_ ymd: String) -> String {
        guard let d = ymdParser.date(from: ymd) else { return ymd }
        return shortDateFormatter.string(from: d)
    }

    private static func shiftColor(for code: String, fallback: Color) -> Color {
        switch code.lowercased() {
        case "pagi": return SemanticPalette.shiftPagi
        case "siang": return SemanticPalette.shiftSiang
        case "malam": return SemanticPalette.shiftMalam
        case "lepas_jaga": return SemanticPalette.shiftLepasJaga
        case "libur": return SemanticPalette.shiftLibur
        default: return fallback
        }
    }
}
