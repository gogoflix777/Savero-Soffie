import SwiftUI
import UIKit
import WebKit

// MARK: - Native TIX ID App Universal Link Launcher & Semarang Theater Search Mapper

@MainActor
enum TixIdLauncher {
    /// Verified Apple AASA Universal Link (`A7RQJ8HWKF.id.tix`, paths `/*`) from `app.tix.id`'s official OPEN APP action.
    static let universalAppURL = URL(string: "https://s.tix.id/AiBi")!
    static let semarangCityId = "973818514206887936"
    static let webHomeURL = URL(string: "https://app.tix.id/home?city_id=973818514206887936")!

    static func openPreferredApp(
        movieWebURL: URL? = nil,
        onFallbackWeb: @escaping @MainActor (URL) -> Void
    ) {
        let fallback = movieWebURL ?? webHomeURL
        UIApplication.shared.open(universalAppURL, options: [.universalLinksOnly: true]) { opened in
            if !opened {
                Task { @MainActor in
                    onFallbackWeb(fallback)
                }
            }
        }
    }

    static func openNativeAppOrSafari(movieWebURL: URL? = nil) {
        let fallback = movieWebURL ?? webHomeURL
        UIApplication.shared.open(universalAppURL, options: [.universalLinksOnly: true]) { opened in
            if !opened {
                Task { @MainActor in
                    UIApplication.shared.open(fallback)
                }
            }
        }
    }
}

/// Maps all 16 Semarang studio names to their exact verified TIX ID Semarang theater names
/// so `app.tix.id` filters straight to the exact tapped bioskop + studio format.
enum TixTheaterSearchMapper {
    static func map(theaterLabel: String) -> (searchQuery: String, studioFormat: String?) {
        let lower = theaterLabel.lowercased()
        let isPremiere = lower.contains("premiere")
        let isIMAX = lower.contains("imax")
        let is3D = lower.contains("3d")

        let format: String? = isIMAX ? "IMAX" : (isPremiere ? "PREMIERE" : (is3D ? "3D" : "2D"))

        if lower.contains("dp mall") {
            return (isPremiere ? "DP MALL PREMIERE" : "DP MALL XXI", format)
        }
        if lower.contains("23 semarang") {
            return (isPremiere ? "23 SEMARANG PREMIERE" : "23 SEMARANG XXI", format)
        }
        if lower.contains("tentrem") {
            return (isPremiere ? "TENTREM MALL PREMIERE" : "TENTREM MALL XXI", format)
        }
        if lower.contains("the park") {
            return (isIMAX ? "THE PARK SEMARANG IMAX" : "THE PARK SEMARANG XXI", format)
        }
        if lower.contains("paragon") {
            return ("PARAGON XXI", format)
        }
        if lower.contains("queen city") {
            return ("QUEEN CITY MALL XXI", format)
        }
        if lower.contains("java") || lower.contains("cinepolis") {
            return ("JAVA SUPERMALL SEMARANG CINEPOLIS", format)
        }
        if lower.contains("uptown") || lower.contains("bsb") {
            return ("UPTOWN MALL BSB CITY XXI", format)
        }
        if lower.contains("citra") {
            return ("CITRA XXI SEMARANG", format)
        }
        if lower.contains("central city") {
            return ("CENTRAL CITY XXI", format)
        }
        if lower.contains("setiabudi") {
            return ("TRANSMART SETIABUDI XXI", format)
        }
        if lower.contains("majapahit") {
            return ("TRANSMART MAJAPAHIT XXI", format)
        }

        let base = theaterLabel.components(separatedBy: " · ").first ?? theaterLabel
        return (base.uppercased(), format)
    }
}

struct TixWebLaunchTarget: Identifiable, Hashable, Sendable {
    let url: URL
    let title: String
    let theaterDisplay: String?
    let theaterSearchQuery: String?
    let studioFormat: String?
    let showtime: String?

    var id: String {
        "\(url.absoluteString)|\(theaterSearchQuery ?? "")|\(studioFormat ?? "")|\(showtime ?? "")"
    }
}

// MARK: - Lightweight In-Memory Poster Resolver Cache (Covers Legacy /bioskop Cards & Quick Watchlist Enrich)

@MainActor
final class CinemaTmdbLookupCache {
    static let shared = CinemaTmdbLookupCache()

    private var posterByNormTitle: [String: String] = [:]
    private var tmdbItemByNormTitle: [String: MovieItem] = [:]
    private var missedTitles: Set<String> = []

    func cachedPoster(for title: String) -> String? {
        posterByNormTitle[CinemaTitleMatcher.normalize(title)]
    }

    func resolveMovie(
        title: String,
        fallbackPoster: String?,
        addedBy: String
    ) async -> MovieItem? {
        let key = CinemaTitleMatcher.normalize(title)
        if let hit = tmdbItemByNormTitle[key] {
            return hit
        }
        if missedTitles.contains(key) {
            return nil
        }

        let cleanedQuery = title
            .replacingOccurrences(of: #"\s*\([^)]*\)"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedQuery.isEmpty else { return nil }

        if let results = try? await TmdbService.shared.search(kind: .movie, query: cleanedQuery),
           let first = results.first {
            var item = await TmdbService.shared.fetchMovieItem(
                from: first,
                status: "watchlist",
                addedBy: addedBy,
                preferredTitle: title
            )
            if item.posterUrl.isEmpty, let fb = fallbackPoster, !fb.isEmpty {
                item.posterUrl = fb
            }
            if !item.posterUrl.isEmpty {
                posterByNormTitle[key] = item.posterUrl
            }
            tmdbItemByNormTitle[key] = item
            return item
        }

        missedTitles.insert(key)
        return nil
    }
}

// MARK: - Mini Poster Thumbnail for /bioskop Card Rows (40x58 Rounded)

struct CinemaMiniPosterView: View {
    let title: String
    let primaryPosterURL: String?

    private var theme: ThemeEngine { ThemeEngine.shared }
    @State private var resolvedPosterURL: String?

    private var effectiveURLString: String {
        if let raw = primaryPosterURL, !raw.isEmpty { return raw }
        if let res = resolvedPosterURL, !res.isEmpty { return res }
        return CinemaTmdbLookupCache.shared.cachedPoster(for: title) ?? ""
    }

    var body: some View {
        Group {
            if let url = URL(string: effectiveURLString), !effectiveURLString.isEmpty {
                CachedRemoteImage(url: url, maxPixelSize: 180) { img in
                    img.resizable().scaledToFill()
                } placeholder: {
                    posterPlaceholder
                }
            } else {
                posterPlaceholder
            }
        }
        .frame(width: 40, height: 58)
        .contentShape(Rectangle())
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(theme.separator.opacity(0.55), lineWidth: 0.5)
        )
        .task(id: title) {
            guard (primaryPosterURL ?? "").isEmpty else { return }
            if let cached = CinemaTmdbLookupCache.shared.cachedPoster(for: title) {
                resolvedPosterURL = cached
                return
            }
            if let resolved = await CinemaTmdbLookupCache.shared.resolveMovie(
                title: title,
                fallbackPoster: nil,
                addedBy: "Savero"
            ), !resolved.posterUrl.isEmpty {
                resolvedPosterURL = resolved.posterUrl
            }
        }
    }

    private var posterPlaceholder: some View {
        theme.surface2
            .overlay(
                Image(systemName: "film")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(theme.mutedInk)
            )
    }
}

// MARK: - Full TMDB Movie Detail Modal + Live Semarang Showtimes & Exact-Slot TIX ID Launch

struct CinemaMovieDetailSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let cinemaMovie: CinemaCardMovie
    let onOpenCinemaTab: () -> Void
    var onShareToChat: ((CinemaCardMovie) -> Void)? = nil

    private var theme: ThemeEngine { ThemeEngine.shared }

    @State private var tmdbResolved: MovieItem?
    @State private var isLoadingTmdb = true
    @State private var isSavingWatchlist = false
    @State private var webTarget: TixWebLaunchTarget?
    @State private var refreshedShowtimes: [CinemaTheaterShowtime]?
    @State private var refreshedTixURL: String?
    @State private var isRefreshingShowtimes = false

    // Editable Watchlist/Katalog fields (matches MovieDetailSheet in MoviesView.swift)
    @State private var status = "watchlist"
    @State private var ratingSavero = 0
    @State private var ratingSoffie = 0
    @State private var notes = ""
    @State private var didSeedEditorFields = false
    @State private var studioFilter = "all"

    private var activeShowtimes: [CinemaTheaterShowtime] {
        let base = refreshedShowtimes ?? cinemaMovie.showtimes
        return base.sorted { $0.theater.localizedCaseInsensitiveCompare($1.theater) == .orderedAscending }
    }

    private var effectiveTixURL: URL {
        CinemaCardMovie.normalizeSemarangTixURL(raw: refreshedTixURL ?? cinemaMovie.tixUrl) ?? TixIdLauncher.webHomeURL
    }

    private var savedMovie: MovieItem? {
        if let tmdbId = tmdbResolved?.tmdbId,
           let byId = store.movies.first(where: { $0.tmdbId == tmdbId }) {
            return byId
        }
        return CinemaTitleMatcher.findMatch(title: cinemaMovie.title, in: store.movies)
    }

    private var displayPosterURL: String {
        if let saved = savedMovie, !saved.posterUrl.isEmpty { return saved.posterUrl }
        if let tmdb = tmdbResolved, !tmdb.posterUrl.isEmpty { return tmdb.posterUrl }
        return cinemaMovie.posterUrl ?? ""
    }

    /// Always preserves original cinema title — NEVER translated!
    private var displayTitle: String {
        cinemaMovie.title
    }

    private var displayYear: Int? {
        savedMovie?.year ?? tmdbResolved?.year
    }

    private var displayDuration: Int? {
        savedMovie?.durationMinutes ?? tmdbResolved?.durationMinutes
    }

    private var displayGenres: [String] {
        if let g = savedMovie?.genres, !g.isEmpty { return g }
        if let g = tmdbResolved?.genres, !g.isEmpty { return g }
        return []
    }

    private var displayTmdbRating: Double? {
        let r = savedMovie?.tmdbRating ?? tmdbResolved?.tmdbRating
        return (r ?? 0) > 0 ? r : nil
    }

    private var displayOverview: String? {
        let text = savedMovie?.overview ?? tmdbResolved?.overview
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return text
    }

    private var resolvedTmdbId: Int? {
        if let id = savedMovie?.tmdbId, id > 0 { return id }
        if let id = tmdbResolved?.tmdbId, id > 0 { return id }
        return nil
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    heroHeaderSection
                    tixActionButtonsSection

                    if let tmdbId = resolvedTmdbId {
                        onlineStreamingSection(tmdbId: tmdbId)
                    }

                    if !activeShowtimes.isEmpty || isRefreshingShowtimes {
                        semarangShowtimesSection
                    }

                    overviewSection
                    watchlistEditorSection
                }
                .padding(16)
            }
            .background { AmbientLiquidBackdrop() }
            .navigationTitle(AppStrings.t("Detail Film", en: "Movie Detail"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let onShareToChat {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            Haptics.tap()
                            var shareable = cinemaMovie
                            shareable.showtimes = activeShowtimes
                            if let freshUrl = refreshedTixURL { shareable.tixUrl = freshUrl }
                            onShareToChat(shareable)
                            dismiss()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "paperplane.fill")
                                    .font(.system(size: 12, weight: .semibold))
                                Text(AppStrings.t("Kirim", en: "Share"))
                                    .font(.system(size: 14, weight: .medium))
                            }
                            .foregroundStyle(theme.accent)
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(AppStrings.t("Tutup", en: "Close")) {
                        dismiss()
                    }
                    .foregroundStyle(theme.accent)
                }
            }
            .task(id: cinemaMovie.id) {
                seedEditorIfSaved()
                async let tmdbLoad: MovieItem? = CinemaTmdbLookupCache.shared.resolveMovie(
                    title: cinemaMovie.title,
                    fallbackPoster: cinemaMovie.posterUrl,
                    addedBy: store.activeProfile.rawValue
                )
                // Auto-refresh older/incomplete Semarang snapshots in parallel so all 16 studios show up even from old chat cards!
                if cinemaMovie.showtimes.count < 8 {
                    Task { await refreshLiveShowtimes() }
                }
                isLoadingTmdb = true
                tmdbResolved = await tmdbLoad
                isLoadingTmdb = false
                seedEditorIfSaved()
            }
            .sheet(item: $webTarget) { target in
                TixInAppBrowserSheet(target: target)
                    .applyAppTheme()
            }
        }
    }

    // MARK: - 1. Hero Header (Identical Proportions to MoviesView's MovieDetailSheet)

    private var heroHeaderSection: some View {
        HStack(alignment: .top, spacing: 14) {
            Group {
                if let url = URL(string: displayPosterURL), !displayPosterURL.isEmpty {
                    CachedRemoteImage(url: url, maxPixelSize: 360) { img in
                        img.resizable().scaledToFill()
                    } placeholder: {
                        theme.surface2
                    }
                } else {
                    theme.surface2
                        .overlay(Image(systemName: "film").foregroundStyle(theme.mutedInk))
                }
            }
            .frame(width: 96, height: 144)
            .contentShape(Rectangle())
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.6)
            )

            VStack(alignment: .leading, spacing: 6) {
                Text(displayTitle)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(theme.ink)
                    .fixedSize(horizontal: false, vertical: true)

                if let metaLine = formattedYearDurationLine {
                    Text(metaLine)
                        .font(.system(size: 13).monospacedDigit())
                        .foregroundStyle(theme.secondaryInk)
                } else if let rawGenre = cinemaMovie.genreDuration, !rawGenre.isEmpty {
                    Text(rawGenre)
                        .font(.system(size: 12.5))
                        .foregroundStyle(theme.secondaryInk)
                }

                if !displayGenres.isEmpty {
                    Text(displayGenres.prefix(3).joined(separator: ", "))
                        .font(.system(size: 12))
                        .foregroundStyle(theme.mutedInk)
                }

                HStack(spacing: 8) {
                    if let tmdb = displayTmdbRating {
                        Text(String(format: "TMDB %.1f", tmdb))
                            .font(.system(size: 12, weight: .medium).monospacedDigit())
                            .foregroundStyle(SemanticPalette.gold(isLight: theme.isLight))
                    } else if isLoadingTmdb {
                        HStack(spacing: 5) {
                            ProgressView().controlSize(.mini)
                            Text("TMDB")
                                .font(.system(size: 11.5))
                                .foregroundStyle(theme.mutedInk)
                        }
                    }

                    if let age = cinemaMovie.ageRating, !age.isEmpty {
                        Text(age)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(theme.secondaryInk)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(theme.surface2, in: Capsule())
                    }

                    if let price = cinemaMovie.price, !price.isEmpty {
                        Text(price)
                            .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(theme.accent)
                    }
                }
                .padding(.top, 2)
            }
        }
    }

    private var formattedYearDurationLine: String? {
        var parts: [String] = []
        if let y = displayYear { parts.append("\(y)") }
        if let d = displayDuration, d > 0 { parts.append(AppStrings.t("\(d) mnt", en: "\(d) min")) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    // MARK: - 2. Direct Semarang Movie Web Page + Native TIX ID App Shortcut

    private var tixActionButtonsSection: some View {
        HStack(spacing: 10) {
            Button {
                Haptics.tap()
                webTarget = TixWebLaunchTarget(
                    url: effectiveTixURL,
                    title: displayTitle,
                    theaterDisplay: nil,
                    theaterSearchQuery: nil,
                    studioFormat: nil,
                    showtime: nil
                )
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "ticket.fill")
                        .font(.system(size: 13, weight: .semibold))
                    Text(AppStrings.t("Lihat Kursi & Beli", en: "Seats & Tickets"))
                        .font(.system(size: 14, weight: .semibold))
                }
                .frame(maxWidth: .infinity)
            }
            .liquidPrimaryButton()

            Button {
                Haptics.tap()
                TixIdLauncher.openPreferredApp(movieWebURL: effectiveTixURL) { fallbackURL in
                    webTarget = TixWebLaunchTarget(
                        url: fallbackURL,
                        title: displayTitle,
                        theaterDisplay: nil,
                        theaterSearchQuery: nil,
                        studioFormat: nil,
                        showtime: nil
                    )
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.up.right.square")
                        .font(.system(size: 13, weight: .medium))
                    Text(AppStrings.t("App", en: "App"))
                        .font(.system(size: 13.5, weight: .medium))
                }
                .padding(.horizontal, 14)
            }
            .liquidSecondaryButton()
        }
    }

    // MARK: - 2B. Online Streaming & Watch Together (Dual-Path when TMDB ID Resolved)

    private func onlineStreamingSection(tmdbId: Int) -> some View {
        let playbackItem = CinemaPlaybackItem(
            mediaType: .movie,
            tmdbId: tmdbId,
            title: displayTitle,
            posterPath: displayPosterURL.isEmpty ? nil : displayPosterURL,
            backdropPath: savedMovie?.backdropUrl ?? tmdbResolved?.backdropUrl,
            overview: displayOverview
        )
        return CinemaPlaybackActionButtons(
            playLabel: AppStrings.t("Tonton Online", en: "Watch Online"),
            togetherLabel: AppStrings.t("Nonton Bareng", en: "Watch Together"),
            footnote: AppStrings.t(
                "Film yang baru tayang di bioskop mungkin belum tersedia HD di semua server.",
                en: "Brand-new theatrical releases may not have HD streams on every server yet."
            ),
            onPlaySolo: {
                dismiss()
                CinemaWatchStore.shared.playSolo(playbackItem)
            },
            onWatchTogether: {
                dismiss()
                CinemaWatchStore.shared.startWatchTogether(playbackItem, sendChatInvite: true)
            }
        )
    }

    // MARK: - 3. Live Semarang Showtimes by Mall (All 16 Studios + Exact Theater & Showtime Auto-Select)

    private var filteredShowtimes: [CinemaTheaterShowtime] {
        let all = activeShowtimes
        switch studioFilter {
        case "imax":
            return all.filter { $0.theater.localizedCaseInsensitiveContains("IMAX") }
        case "premiere":
            return all.filter { $0.theater.localizedCaseInsensitiveContains("Premiere") }
        case "cinepolis":
            return all.filter { $0.theater.localizedCaseInsensitiveContains("Cinepolis") }
        default:
            return all
        }
    }

    private var availableStudioFilters: [(id: String, label: String)] {
        let all = activeShowtimes
        var opts: [(String, String)] = [("all", AppStrings.t("Semua (\(all.count))", en: "All (\(all.count))"))]
        if all.contains(where: { $0.theater.localizedCaseInsensitiveContains("IMAX") }) {
            opts.append(("imax", "IMAX"))
        }
        if all.contains(where: { $0.theater.localizedCaseInsensitiveContains("Premiere") }) {
            opts.append(("premiere", "Premiere"))
        }
        if all.contains(where: { $0.theater.localizedCaseInsensitiveContains("Cinepolis") }) {
            opts.append(("cinepolis", "Cinépolis"))
        }
        return opts
    }

    private var semarangShowtimesSection: some View {
        let filters = availableStudioFilters
        let rows = filteredShowtimes

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(AppStrings.t("Jadwal Semarang Hari Ini", en: "Semarang Showtimes Today"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.secondaryInk)
                Spacer()
                if isRefreshingShowtimes {
                    ProgressView().controlSize(.mini)
                } else {
                    Button {
                        Haptics.tap()
                        Task { await refreshLiveShowtimes() }
                    } label: {
                        Text(AppStrings.t("\(activeShowtimes.count) studio · Perbarui", en: "\(activeShowtimes.count) studios · Refresh"))
                            .font(.system(size: 12).monospacedDigit())
                            .foregroundStyle(theme.accent)
                    }
                    .buttonStyle(.plain)
                }
            }

            if filters.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(filters, id: \.id) { f in
                            let active = studioFilter == f.id
                            Button {
                                Haptics.selection()
                                studioFilter = f.id
                            } label: {
                                Text(f.label)
                                    .font(.system(size: 12, weight: active ? .semibold : .medium))
                                    .foregroundStyle(active ? theme.accentInk : theme.secondaryInk)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(active ? theme.accent : theme.surface, in: Capsule())
                                    .overlay(Capsule().strokeBorder(active ? Color.clear : theme.separator.opacity(0.65), lineWidth: 0.6))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            if !rows.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { idx, st in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(st.theater)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(theme.ink)
                                Spacer(minLength: 8)
                                if let p = st.price, !p.isEmpty {
                                    Text(p)
                                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                                        .foregroundStyle(theme.secondaryInk)
                                }
                            }

                            LazyVGrid(
                                columns: [GridItem(.adaptive(minimum: 56, maximum: 68), spacing: 6)],
                                alignment: .leading,
                                spacing: 6
                            ) {
                                ForEach(st.times, id: \.self) { time in
                                    Button {
                                        Haptics.tap()
                                        let mapped = TixTheaterSearchMapper.map(theaterLabel: st.theater)
                                        webTarget = TixWebLaunchTarget(
                                            url: effectiveTixURL,
                                            title: displayTitle,
                                            theaterDisplay: st.theater,
                                            theaterSearchQuery: mapped.searchQuery,
                                            studioFormat: mapped.studioFormat,
                                            showtime: time
                                        )
                                    } label: {
                                        Text(time)
                                            .font(.system(size: 12, weight: .medium).monospacedDigit())
                                            .foregroundStyle(theme.ink)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 6)
                                            .background(theme.surface2, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                    .strokeBorder(theme.separator.opacity(0.65), lineWidth: 0.5)
                                            )
                                    }
                                    .buttonStyle(GelatinousPressStyle(scale: 0.94))
                                }
                            }
                        }
                        .padding(14)

                        if idx < rows.count - 1 {
                            Rectangle()
                                .fill(theme.separator.opacity(0.55))
                                .frame(height: 0.5)
                                .padding(.leading, 14)
                        }
                    }
                }
                .appleContentCard(cornerRadius: 16)
            }
        }
    }

    private func refreshLiveShowtimes() async {
        guard !isRefreshingShowtimes else { return }
        isRefreshingShowtimes = true
        defer { isRefreshingShowtimes = false }
        if let res = try? await SupabaseService.shared.fetchCinemaDirect(
            query: cinemaMovie.title,
            senderProfile: store.activeProfile
        ), let candidates = res.card?.cinemaMovies {
            let normTarget = CinemaTitleMatcher.normalize(cinemaMovie.title)
            if let match = candidates.first(where: { CinemaTitleMatcher.normalize($0.title) == normTarget })
                ?? candidates.first(where: {
                    let n = CinemaTitleMatcher.normalize($0.title)
                    return n.contains(normTarget) || normTarget.contains(n)
                }) {
                if !match.showtimes.isEmpty {
                    refreshedShowtimes = match.showtimes
                }
                if let freshUrl = match.tixUrl, !freshUrl.isEmpty {
                    refreshedTixURL = freshUrl
                }
            }
        }
    }

    // MARK: - 4. TMDB Synopsis

    @ViewBuilder
    private var overviewSection: some View {
        if let overview = displayOverview {
            VStack(alignment: .leading, spacing: 6) {
                Text(AppStrings.t("Sinopsis", en: "Synopsis"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.secondaryInk)

                Text(overview)
                    .font(.system(size: 14))
                    .foregroundStyle(theme.secondaryInk)
                    .lineSpacing(3)
            }
        } else if isLoadingTmdb {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(AppStrings.t("Memuat detail dari TMDB", en: "Loading details from TMDB"))
                    .font(.system(size: 13))
                    .foregroundStyle(theme.mutedInk)
            }
        }
    }

    // MARK: - 5. Watchlist Add / Full Couple Editor (Shared MovieStatusRatingNotesEditor)

    @ViewBuilder
    private var watchlistEditorSection: some View {
        if let movie = savedMovie {
            MovieStatusRatingNotesEditor(
                status: $status,
                ratingSavero: $ratingSavero,
                ratingSoffie: $ratingSoffie,
                notes: $notes,
                onSchedule: {
                    dismiss()
                    onOpenCinemaTab()
                },
                onSave: {
                    var updated = movie
                    updated.status = status
                    updated.ratingSavero = ratingSavero > 0 ? ratingSavero : nil
                    updated.ratingSoffie = ratingSoffie > 0 ? ratingSoffie : nil
                    updated.notes = notes.isEmpty ? nil : notes
                    if status == "together" && (updated.watchedDate == nil || updated.watchedDate?.isEmpty == true) {
                        updated.watchedDate = store.todayJakarta
                    }
                    Task {
                        await store.updateMovie(updated)
                        store.showBanner(AppStrings.t("Perubahan tersimpan", en: "Changes saved"))
                        dismiss()
                    }
                },
                onDelete: {
                    Task {
                        await store.removeMovie(movie)
                        store.showBanner(AppStrings.t("Dihapus dari katalog", en: "Removed from catalog"))
                        dismiss()
                    }
                }
            )
        } else {
            Button {
                Haptics.tap()
                addMovieToWatchlist()
            } label: {
                HStack(spacing: 7) {
                    if isSavingWatchlist {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 14.5, weight: .semibold))
                    }
                    Text(AppStrings.t("Tambah ke Daftar Saya", en: "Add to My List"))
                        .font(.system(size: 14, weight: .medium))
                }
                .frame(maxWidth: .infinity)
            }
            .disabled(isSavingWatchlist)
            .liquidSecondaryButton()
        }
    }

    private func seedEditorIfSaved() {
        guard !didSeedEditorFields, let movie = savedMovie else { return }
        didSeedEditorFields = true
        status = movie.status
        ratingSavero = movie.ratingSavero ?? 0
        ratingSoffie = movie.ratingSoffie ?? 0
        notes = movie.notes ?? ""
    }

    private func addMovieToWatchlist() {
        isSavingWatchlist = true
        Task {
            let item: MovieItem
            if let existingTmdb = tmdbResolved {
                item = existingTmdb
            } else if let fresh = await CinemaTmdbLookupCache.shared.resolveMovie(
                title: cinemaMovie.title,
                fallbackPoster: cinemaMovie.posterUrl,
                addedBy: store.activeProfile.rawValue
            ) {
                tmdbResolved = fresh
                item = fresh
            } else {
                let slug = CinemaTitleMatcher.normalize(cinemaMovie.title).replacingOccurrences(of: " ", with: "-")
                let fallbackId = "cinema-\(slug)"
                item = MovieItem(
                    id: fallbackId,
                    tmdbId: CinemaStableHash.negativeTmdbFallbackId(for: fallbackId),
                    title: cinemaMovie.title,
                    year: Calendar.current.component(.year, from: Date()),
                    posterUrl: cinemaMovie.posterUrl ?? "",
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
            }
            await store.addMovie(item)
            didSeedEditorFields = false
            seedEditorIfSaved()
            isSavingWatchlist = false
        }
    }
}

// MARK: - Persistent In-App TIX ID Browser Sheet (Locks Semarang + Exact Bioskop + Exact Showtime Auto-Select)

struct TixInAppBrowserSheet: View {
    @Environment(\.dismiss) private var dismiss

    let target: TixWebLaunchTarget

    private var theme: ThemeEngine { ThemeEngine.shared }
    @State private var controller = TixWebViewControllerState()
    @State private var isFilterActive: Bool

    init(target: TixWebLaunchTarget) {
        self.target = target
        self._isFilterActive = State(initialValue: target.theaterSearchQuery != nil)
    }

    init(url: URL, title: String) {
        let normalized = CinemaCardMovie.normalizeSemarangTixURL(raw: url.absoluteString) ?? url
        self.init(target: TixWebLaunchTarget(
            url: normalized,
            title: title,
            theaterDisplay: nil,
            theaterSearchQuery: nil,
            studioFormat: nil,
            showtime: nil
        ))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if isFilterActive, let theater = target.theaterDisplay {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(theme.accent)
                            .frame(width: 6, height: 6)

                        Text(filterStatusText(theater: theater))
                            .font(.system(size: 12, weight: .medium).monospacedDigit())
                            .foregroundStyle(theme.ink)
                            .lineLimit(1)

                        Spacer(minLength: 4)

                        Button {
                            Haptics.tap()
                            isFilterActive = false
                            controller.clearTheaterFilterAndReload(targetId: target.id)
                        } label: {
                            Text(AppStrings.t("Semua bioskop", en: "All cinemas"))
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(theme.accent)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(theme.surface)

                    Rectangle()
                        .fill(theme.separator.opacity(0.6))
                        .frame(height: 0.5)
                }

                ZStack(alignment: .top) {
                    PersistentTixWebView(target: target, state: controller)
                        .ignoresSafeArea(edges: .bottom)

                    if controller.isLoading {
                        ProgressView(value: max(0.08, controller.estimatedProgress))
                            .progressViewStyle(.linear)
                            .tint(theme.accent)
                    }
                }
            }
            .navigationTitle(target.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(AppStrings.t("Tutup", en: "Close")) {
                        dismiss()
                    }
                    .foregroundStyle(theme.accent)
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        Haptics.tap()
                        controller.reload()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 13.5, weight: .medium))
                    }

                    Menu {
                        Button {
                            TixIdLauncher.openNativeAppOrSafari(movieWebURL: controller.currentURL ?? target.url)
                        } label: {
                            Label(AppStrings.t("Buka App TIX ID", en: "Open TIX ID App"), systemImage: "ticket.fill")
                        }

                        Button {
                            UIApplication.shared.open(controller.currentURL ?? target.url)
                        } label: {
                            Label(AppStrings.t("Buka di Safari", en: "Open in Safari"), systemImage: "safari")
                        }
                    } label: {
                        Image(systemName: "arrow.up.right.square")
                            .font(.system(size: 14, weight: .medium))
                    }
                }

                ToolbarItemGroup(placement: .bottomBar) {
                    Button {
                        controller.goBack()
                    } label: {
                        Image(systemName: "chevron.backward")
                    }
                    .disabled(!controller.canGoBack)

                    Spacer()

                    Button {
                        controller.goForward()
                    } label: {
                        Image(systemName: "chevron.forward")
                    }
                    .disabled(!controller.canGoForward)

                    Spacer()

                    Button {
                        Haptics.tap()
                        TixIdLauncher.openNativeAppOrSafari(movieWebURL: controller.currentURL ?? target.url)
                    } label: {
                        Text(AppStrings.t("App TIX ID", en: "TIX ID App"))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(theme.accent)
                    }
                }
            }
        }
    }

    private func filterStatusText(theater: String) -> String {
        if let time = target.showtime, !time.isEmpty {
            return "Semarang · \(theater) · \(time)"
        }
        return "Semarang · \(theater)"
    }
}

@MainActor
@Observable
private final class TixWebViewControllerState {
    var isLoading = true
    var estimatedProgress: Double = 0.1
    var canGoBack = false
    var canGoForward = false
    var currentURL: URL?

    weak var webView: WKWebView?

    func goBack() { webView?.goBack() }
    func goForward() { webView?.goForward() }
    func reload() { webView?.reload() }

    func clearTheaterFilterAndReload(targetId: String) {
        guard let webView else { return }
        let encoded = PersistentTixWebView.encodeJSONString(targetId)
        let js = """
        try { sessionStorage.setItem('__ssTixClearedFor', \(encoded)); } catch (_) {}
        if (window.__ssTixTarget) { window.__ssTixTarget.filterActive = false; window.__ssTixTarget.clickedTime = true; }
        location.reload();
        """
        webView.evaluateJavaScript(js) { _, _ in }
    }
}

private struct PersistentTixWebView: UIViewRepresentable {
    let target: TixWebLaunchTarget
    let state: TixWebViewControllerState

    func makeCoordinator() -> Coordinator {
        Coordinator(state: state)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        // Shared persistent cookie/localStorage store across launches (stays logged in & keeps Semarang city!)
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true

        let controller = WKUserContentController()
        let scriptSource = Self.buildPreloadUserScript(target: target)
        let userScript = WKUserScript(source: scriptSource, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        controller.addUserScript(userScript)
        config.userContentController = controller

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        state.webView = webView
        state.currentURL = target.url

        context.coordinator.observe(webView)
        webView.load(URLRequest(url: target.url))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    /// Clean document-start script that:
    /// 1) Keeps `city_id=973818514206887936` (Semarang) on schedule queries
    /// 2) Applies the exact tapped theater's `search=<THEATER>` query param (identical to typing in TIX ID's Search cinema box)
    /// 3) Enables Flutter's standard accessibility semantics once and highlights the exact tapped showtime button (e.g. `14:45`).
    private static func buildPreloadUserScript(target: TixWebLaunchTarget) -> String {
        let targetIdJSON = encodeJSONString(target.id)
        let theaterJSON = encodeJSONString(target.theaterSearchQuery)
        let formatJSON = encodeJSONString(target.studioFormat)
        let timeJSON = encodeJSONString(target.showtime)

        return """
        (function() {
          const CITY_ID = "\(TixIdLauncher.semarangCityId)";
          const TARGET_ID = \(targetIdJSON);
          let cleared = false;
          try { cleared = (sessionStorage.getItem('__ssTixClearedFor') === TARGET_ID); } catch (_) {}
          window.__ssTixTarget = {
            theater: \(theaterJSON),
            format: \(formatJSON),
            time: \(timeJSON),
            filterActive: \(target.theaterSearchQuery != nil ? "!cleared" : "false"),
            clickedTime: cleared
          };

          function rewriteScheduleURL(rawUrl) {
            try {
              if (typeof rawUrl !== 'string') return rawUrl;
              if (rawUrl.indexOf('api-b2b.tix.id/v1/schedules/movies/') === -1) return rawUrl;
              const u = new URL(rawUrl, location.href);
              u.searchParams.set('city_id', CITY_ID);
              const cfg = window.__ssTixTarget;
              if (cfg && cfg.filterActive && cfg.theater && !u.searchParams.has('search')) {
                u.searchParams.set('search', cfg.theater);
              }
              return u.toString();
            } catch (_) {
              return rawUrl;
            }
          }

          // Wrap fetch for initial Semarang + theater filter
          const origFetch = window.fetch;
          if (typeof origFetch === 'function') {
            window.fetch = function(input, init) {
              if (typeof input === 'string') {
                return origFetch.call(this, rewriteScheduleURL(input), init);
              } else if (input && typeof input.url === 'string') {
                const nextUrl = rewriteScheduleURL(input.url);
                if (nextUrl !== input.url) {
                  return origFetch.call(this, new Request(nextUrl, input), init);
                }
              }
              return origFetch.call(this, input, init);
            };
          }

          // Wrap XMLHttpRequest.open for Flutter Web dio/http clients
          const origOpen = XMLHttpRequest.prototype.open;
          XMLHttpRequest.prototype.open = function(method, url) {
            const args = Array.prototype.slice.call(arguments);
            if (typeof url === 'string') {
              args[1] = rewriteScheduleURL(url);
            }
            return origOpen.apply(this, args);
          };

          // Auto-select the exact tapped showtime slot via Flutter Web's standard accessibility semantics tree
          if (window.__ssTixTarget.time) {
            let ticks = 0;
            let semanticsTriggered = false;
            const timer = setInterval(function() {
              ticks++;
              const cfg = window.__ssTixTarget;
              if (!cfg || cfg.clickedTime || ticks > 45 || location.pathname.indexOf('/movies/') === -1) {
                clearInterval(timer);
                return;
              }
              if (!semanticsTriggered) {
                const ph = document.querySelector('flt-semantics-placeholder');
                if (ph) {
                  semanticsTriggered = true;
                  try { ph.click(); } catch (_) {}
                }
              }
              const buttons = document.querySelectorAll('flt-semantics[role="button"][flt-tappable]');
              if (!buttons || buttons.length === 0) return;

              const targetTime = cfg.time.trim();
              const targetFmt = (cfg.format || '').toUpperCase();
              let best = null;
              for (let i = 0; i < buttons.length; i++) {
                const btn = buttons[i];
                if (btn.getAttribute('aria-disabled') === 'true') continue;
                const txt = (btn.innerText || btn.textContent || '').trim();
                if (txt !== targetTime) continue;

                const grp = btn.closest('[role="group"]');
                const grpLabel = (grp && grp.getAttribute('aria-label') ? grp.getAttribute('aria-label') : '').toUpperCase();
                if (targetFmt === '3D' && grpLabel.indexOf('3D') !== -1) {
                  best = btn;
                  break;
                }
                if (targetFmt === '2D' && grpLabel.indexOf('3D') === -1) {
                  best = btn;
                  break;
                }
                if (!best) best = btn;
              }

              if (best) {
                cfg.clickedTime = true;
                clearInterval(timer);
                try { best.scrollIntoView({ behavior: 'smooth', block: 'center' }); } catch (_) {}
                setTimeout(function() {
                  try { best.click(); } catch (_) {}
                }, 180);
              }
            }, 300);
          }
        })();
        """
    }

    static func encodeJSONString(_ value: String?) -> String {
        guard let value,
              let data = try? JSONSerialization.data(withJSONObject: [value]),
              let raw = String(data: data, encoding: .utf8),
              raw.count >= 2 else {
            return "null"
        }
        return String(raw.dropFirst().dropLast())
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        let state: TixWebViewControllerState
        private var observations: [NSKeyValueObservation] = []

        init(state: TixWebViewControllerState) {
            self.state = state
        }

        func observe(_ webView: WKWebView) {
            observations = [
                webView.observe(\.estimatedProgress, options: [.new]) { [weak self] _, change in
                    let p = change.newValue ?? 0.1
                    Task { @MainActor in self?.state.estimatedProgress = p }
                },
                webView.observe(\.isLoading, options: [.new]) { [weak self] _, change in
                    let loading = change.newValue ?? false
                    Task { @MainActor in
                        guard let self else { return }
                        self.state.isLoading = loading
                        if let wv = self.state.webView {
                            self.state.canGoBack = wv.canGoBack
                            self.state.canGoForward = wv.canGoForward
                            if let cur = wv.url { self.state.currentURL = cur }
                        }
                    }
                }
            ]
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction
        ) async -> WKNavigationActionPolicy {
            if let url = navigationAction.request.url {
                let host = (url.host ?? "").lowercased()
                // Intercept TIX ID Universal Link (`s.tix.id`) so clicking OPEN APP launches the native iOS app
                if host == "s.tix.id" {
                    let opened = await UIApplication.shared.open(url, options: [.universalLinksOnly: true])
                    if !opened {
                        await UIApplication.shared.open(url)
                    }
                    return .cancel
                }
                // Handle payment e-wallet deep links (DANA / GoPay / OVO / ShopeePay / bank apps) natively
                if let scheme = url.scheme?.lowercased(), scheme != "http" && scheme != "https" && scheme != "about" {
                    await UIApplication.shared.open(url)
                    return .cancel
                }
            }
            return .allow
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if let url = navigationAction.request.url {
                if (url.host ?? "").lowercased() == "s.tix.id" {
                    Task { @MainActor in
                        let opened = await UIApplication.shared.open(url, options: [.universalLinksOnly: true])
                        if !opened {
                            await UIApplication.shared.open(url)
                        }
                    }
                } else {
                    webView.load(navigationAction.request)
                }
            }
            return nil
        }
    }
}
