import SwiftUI

// MARK: - Official Vector Critic Score Icons (Rotten Tomatoes, Popcornmeter, Metacritic, IMDb)

struct CinemaRottenTomatoesIcon: View {
    let pct: Int
    let certified: Bool
    var size: CGFloat = 15

    var body: some View {
        ZStack {
            if pct >= 60 {
                // Fresh / Certified Fresh Tomato
                if certified {
                    Circle()
                        .fill(Color(red: 0.99, green: 0.82, blue: 0.14))
                        .frame(width: size * 1.15, height: size * 1.15)
                }
                Circle()
                    .fill(Color(red: 0.94, green: 0.21, blue: 0.14))
                    .frame(width: size * 0.88, height: size * 0.82)
                    .offset(y: size * 0.08)
                Image(systemName: "leaf.fill")
                    .font(.system(size: size * 0.44, weight: .bold))
                    .foregroundStyle(Color(red: 0.16, green: 0.72, blue: 0.28))
                    .offset(y: -size * 0.34)
            } else {
                // Rotten Green Splat
                Image(systemName: "seal.fill")
                    .font(.system(size: size, weight: .bold))
                    .foregroundStyle(Color(red: 0.12, green: 0.76, blue: 0.30))
            }
        }
        .frame(width: size * 1.2, height: size * 1.2)
    }
}

struct CinemaPopcornmeterIcon: View {
    let pct: Int
    let verifiedHot: Bool
    var size: CGFloat = 15

    var body: some View {
        ZStack {
            if pct >= 60 {
                if verifiedHot {
                    RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                        .fill(Color(red: 0.14, green: 0.72, blue: 0.68).opacity(0.28))
                        .frame(width: size * 1.22, height: size * 1.22)
                }
                VStack(spacing: -size * 0.18) {
                    Circle()
                        .fill(Color(red: 0.99, green: 0.85, blue: 0.18))
                        .frame(width: size * 0.62, height: size * 0.40)
                    RoundedRectangle(cornerRadius: size * 0.12, style: .continuous)
                        .fill(Color(red: 0.92, green: 0.18, blue: 0.15))
                        .frame(width: size * 0.64, height: size * 0.62)
                        .overlay(
                            HStack(spacing: size * 0.12) {
                                Rectangle().fill(Color.white).frame(width: max(1, size * 0.11))
                                Rectangle().fill(Color.white).frame(width: max(1, size * 0.11))
                            }
                            .padding(.vertical, 1)
                        )
                }
            } else {
                // Spilled Stale Popcorn Bucket
                RoundedRectangle(cornerRadius: size * 0.14, style: .continuous)
                    .fill(Color(red: 0.16, green: 0.66, blue: 0.32))
                    .frame(width: size * 0.74, height: size * 0.52)
                    .rotationEffect(.degrees(-18))
            }
        }
        .frame(width: size * 1.22, height: size * 1.22)
    }
}

struct CinemaMetacriticBadge: View {
    let score: Int
    var compact: Bool = true

    private var bgColor: Color {
        if score >= 61 { return Color(red: 0.24, green: 0.76, blue: 0.32) }
        if score >= 40 { return Color(red: 0.95, green: 0.74, blue: 0.18) }
        return Color(red: 0.88, green: 0.22, blue: 0.20)
    }

    var body: some View {
        Text("\(score)")
            .font(.system(size: compact ? 10.5 : 13, weight: .bold).monospacedDigit())
            .foregroundStyle(score >= 40 && score < 61 ? Color.black : Color.white)
            .frame(minWidth: compact ? 22 : 28, minHeight: compact ? 20 : 26)
            .padding(.horizontal, 4)
            .background(bgColor, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
    }
}

// MARK: - Compact Multi-Score Strip (RT Critics · Popcornmeter · Metacritic · IMDb)

struct CinemaMultiScoreStrip: View {
    let reviews: CinemaCriticReviews?
    let isLoading: Bool
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        if let r = reviews, r.hasAnyScore {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if let rt = r.rottenTomatoesPct {
                        HStack(spacing: 5) {
                            CinemaRottenTomatoesIcon(pct: rt, certified: r.isCertifiedFresh, size: 13)
                            Text("\(rt)%")
                                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                .foregroundStyle(theme.ink)
                        }
                        .padding(.horizontal, 8).frame(height: 26)
                        .background(theme.surface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }

                    if let aud = r.rottenTomatoesAudiencePct {
                        HStack(spacing: 5) {
                            CinemaPopcornmeterIcon(pct: aud, verifiedHot: r.isVerifiedHot, size: 13)
                            Text("\(aud)%")
                                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                .foregroundStyle(theme.ink)
                        }
                        .padding(.horizontal, 8).frame(height: 26)
                        .background(theme.surface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }

                    if let mc = r.metacriticScore {
                        HStack(spacing: 5) {
                            CinemaMetacriticBadge(score: mc, compact: true)
                            Text("Metascore")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(theme.secondaryInk)
                        }
                        .padding(.horizontal, 8).frame(height: 26)
                        .background(theme.surface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }

                    if let imdb = r.imdbRating {
                        HStack(spacing: 4) {
                            Text("IMDb")
                                .font(.system(size: 10, weight: .black))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 4).padding(.vertical, 1.5)
                                .background(Color(red: 0.96, green: 0.77, blue: 0.14), in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                            Text(String(format: "%.1f", imdb))
                                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                .foregroundStyle(theme.ink)
                        }
                        .padding(.horizontal, 8).frame(height: 26)
                        .background(theme.surface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                }
            }
        } else if isLoading {
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini).tint(theme.mutedInk)
                Text(AppStrings.t("Memuat skor kritikus…", en: "Loading critic scores…"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.mutedInk)
            }
        }
    }
}

// MARK: - Full Critic Reviews Tab (Score Cards + Wikipedia Critical Reception + TMDB Reviews)

struct CinemaCriticReviewsTabView: View {
    let mediaType: CinemaMediaType
    let tmdbId: Int?
    let imdbId: String?
    let title: String
    let releaseYear: Int?

    @Environment(\.openURL) private var openURL
    @State private var expandedReviewIds: Set<String> = []
    private var cinema: CinemaWatchStore { CinemaWatchStore.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }

    private var reviews: CinemaCriticReviews? {
        cinema.criticReviews(mediaType: mediaType, tmdbId: tmdbId)
    }

    private var isLoading: Bool {
        guard let tid = tmdbId, tid > 0 else { return false }
        return cinema.loadingCriticKeys.contains(CinemaWatchStore.criticKey(mediaType: mediaType, tmdbId: tid))
    }

    var body: some View {
        let _ = theme.palette
        VStack(alignment: .leading, spacing: 14) {
            if isLoading && reviews == nil {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small).tint(theme.mutedInk)
                    Text(AppStrings.t("Mengumpulkan ulasan kritikus…", en: "Gathering critic reviews…"))
                        .font(.system(size: 13))
                        .foregroundStyle(theme.mutedInk)
                }
                .padding(.vertical, 12)
            } else if let r = reviews, r.hasAnyContent {
                if r.hasAnyScore {
                    scoreCardsRow(r)
                }

                if let summary = r.wikipediaSummary, !summary.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(AppStrings.t("Konsensus Kritikus", en: "Critical Reception"))
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(theme.ink)
                            Spacer()
                            if let urlStr = r.wikipediaUrl, let url = URL(string: urlStr) {
                                Button { Haptics.tap(); openURL(url) } label: {
                                    HStack(spacing: 4) {
                                        Text("Wikipedia")
                                        Image(systemName: "arrow.up.right")
                                    }
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(theme.accent)
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        Text(summary)
                            .font(.system(size: 13))
                            .foregroundStyle(theme.secondaryInk)
                            .lineSpacing(3.5)
                    }
                    .padding(12)
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                if !r.tmdbReviews.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(AppStrings.t("Ulasan Penonton (\(r.tmdbReviews.count))", en: "Audience Reviews (\(r.tmdbReviews.count))"))
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(theme.ink)

                        ForEach(r.tmdbReviews) { rev in
                            reviewCard(rev)
                        }
                    }
                }
            } else {
                Text(AppStrings.t("Belum ada ulasan kritikus untuk judul ini.", en: "No critic reviews available for this title yet."))
                    .font(.system(size: 13))
                    .foregroundStyle(theme.mutedInk)
                    .padding(.vertical, 12)
            }
        }
        .task(id: "\(mediaType.rawValue):\(tmdbId ?? 0)") {
            guard let tid = tmdbId, tid > 0 else { return }
            cinema.ensureCriticReviewsLoaded(
                mediaType: mediaType,
                tmdbId: tid,
                imdbId: imdbId,
                title: title,
                releaseYear: releaseYear
            )
        }
    }

    private func scoreCardsRow(_ r: CinemaCriticReviews) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                if let rt = r.rottenTomatoesPct {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            CinemaRottenTomatoesIcon(pct: rt, certified: r.isCertifiedFresh, size: 17)
                            Text("\(rt)%")
                                .font(.system(size: 17, weight: .bold).monospacedDigit())
                                .foregroundStyle(theme.ink)
                        }
                        Text(r.isCertifiedFresh ? "Certified Fresh" : (rt >= 60 ? "Tomatometer" : "Rotten"))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(theme.mutedInk)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                if let aud = r.rottenTomatoesAudiencePct {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            CinemaPopcornmeterIcon(pct: aud, verifiedHot: r.isVerifiedHot, size: 17)
                            Text("\(aud)%")
                                .font(.system(size: 17, weight: .bold).monospacedDigit())
                                .foregroundStyle(theme.ink)
                        }
                        Text(r.isVerifiedHot ? "Verified Hot" : "Popcornmeter")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(theme.mutedInk)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                if let mc = r.metacriticScore {
                    VStack(alignment: .leading, spacing: 4) {
                        CinemaMetacriticBadge(score: mc, compact: false)
                        Text("Metacritic")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(theme.mutedInk)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                if let imdb = r.imdbRating {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(String(format: "%.1f / 10", imdb))
                            .font(.system(size: 16, weight: .bold).monospacedDigit())
                            .foregroundStyle(theme.ink)
                        Text("IMDb")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color(red: 0.96, green: 0.77, blue: 0.14))
                    }
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
        }
    }

    private func reviewCard(_ rev: TmdbUserReview) -> some View {
        let isExpanded = expandedReviewIds.contains(rev.id)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(rev.author)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(theme.ink)
                Spacer()
                if let rating = rev.rating, rating > 0 {
                    HStack(spacing: 3) {
                        Image(systemName: "star.fill").font(.system(size: 10)).foregroundStyle(theme.mutedInk)
                        Text(String(format: "%.1f", rating))
                            .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(theme.secondaryInk)
                    }
                }
            }

            Text(rev.content)
                .font(.system(size: 12.5))
                .foregroundStyle(theme.secondaryInk)
                .lineSpacing(3)
                .lineLimit(isExpanded ? nil : 4)

            if rev.content.count > 220 {
                Button {
                    withAnimation(.easeOut(duration: 0.18)) {
                        if isExpanded { expandedReviewIds.remove(rev.id) } else { expandedReviewIds.insert(rev.id) }
                    }
                } label: {
                    Text(isExpanded ? AppStrings.t("Tutup", en: "Less") : AppStrings.t("Baca selengkapnya", en: "Read more"))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(theme.accent)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

// MARK: - Anime Filler Badge & Summary Filter Bar

struct CinemaAnimeFillerBadge: View {
    let kind: AnimeFillerKind

    private var iconName: String {
        switch kind {
        case .canon: return "checkmark.circle"
        case .mixed: return "circle.lefthalf.filled"
        case .filler: return "minus.circle"
        case .recap: return "arrow.counterclockwise.circle"
        }
    }

    private var tint: Color {
        switch kind {
        case .canon: return Color(red: 0.28, green: 0.80, blue: 0.48)
        case .mixed: return Color(red: 0.96, green: 0.72, blue: 0.24)
        case .filler: return Color(red: 0.94, green: 0.36, blue: 0.36)
        case .recap: return Color(red: 0.56, green: 0.62, blue: 0.74)
        }
    }

    var body: some View {
        Image(systemName: iconName)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(tint)
            .accessibilityLabel(kind.shortLabel)
    }
}

struct CinemaAnimeFillerSummaryBar: View {
    let filler: CinemaAnimeFillerData
    private var cinema: CinemaWatchStore { CinemaWatchStore.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    if filler.canonCount > 0 {
                        statChip(icon: "checkmark.circle", text: "\(filler.canonCount) Canon", color: Color(red: 0.28, green: 0.80, blue: 0.48))
                    }
                    if filler.mixedCount > 0 {
                        statChip(icon: "circle.lefthalf.filled", text: "\(filler.mixedCount) Mixed", color: Color(red: 0.96, green: 0.72, blue: 0.24))
                    }
                    if filler.fillerCount > 0 {
                        statChip(icon: "minus.circle", text: "\(filler.fillerCount) Filler", color: Color(red: 0.94, green: 0.36, blue: 0.36))
                    }
                    if filler.recapCount > 0 {
                        statChip(icon: "arrow.counterclockwise.circle", text: "\(filler.recapCount) Recap", color: Color(red: 0.56, green: 0.62, blue: 0.74))
                    }
                }
            }

            if filler.fillerCount > 0 || filler.recapCount > 0 {
                HStack(spacing: 8) {
                    Button {
                        Haptics.selection()
                        cinema.setHideAnimeFiller(!cinema.hideAnimeFiller)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: cinema.hideAnimeFiller ? "eye.slash.fill" : "eye")
                                .font(.system(size: 11))
                            Text(AppStrings.t("Sembunyikan Filler", en: "Hide Filler"))
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .foregroundStyle(cinema.hideAnimeFiller ? theme.accentInk : theme.secondaryInk)
                        .padding(.horizontal, 10).frame(height: 28)
                        .background(cinema.hideAnimeFiller ? theme.accent : theme.surface, in: Capsule())
                    }
                    .buttonStyle(.plain)

                    Button {
                        Haptics.selection()
                        cinema.setAutoSkipAnimeFiller(!cinema.autoSkipAnimeFiller)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: cinema.autoSkipAnimeFiller ? "forward.fill" : "forward")
                                .font(.system(size: 11))
                            Text(AppStrings.t("Auto-Skip Filler", en: "Auto-Skip Filler"))
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .foregroundStyle(cinema.autoSkipAnimeFiller ? theme.accentInk : theme.secondaryInk)
                        .padding(.horizontal, 10).frame(height: 28)
                        .background(cinema.autoSkipAnimeFiller ? theme.accent : theme.surface, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func statChip(icon: String, text: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 11, weight: .semibold))
            Text(text).font(.system(size: 11, weight: .semibold).monospacedDigit())
        }
        .foregroundStyle(color)
        .padding(.horizontal, 8).frame(height: 24)
        .background(color.opacity(0.14), in: Capsule())
    }
}

// MARK: - Exclusive Harry Potter / Hogwarts Dorm Selector Strip

struct CinemaHogwartsDormStrip: View {
    private var cinema: CinemaWatchStore { CinemaWatchStore.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        let accent = cinema.effectivePlayerAccentColor
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: cinema.hogwartsHouse.sfSymbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(accent)
                Text("\(cinema.hogwartsHouse.label) · \(cinema.hogwartsHouse.dormLocation)")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.ink)
                Spacer()
                Text(cinema.hogwartsHouse.mottoID)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(theme.mutedInk)
                    .lineLimit(1)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(HogwartsHouse.allCases) { house in
                        let selected = cinema.hogwartsHouse == house
                        let hColor = RGBColor(hex: house.accentHex)?.color ?? accent
                        Button {
                            cinema.setHogwartsHouse(house)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: house.sfSymbol).font(.system(size: 10.5, weight: .semibold))
                                Text(house.label).font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                            }
                            .foregroundStyle(selected ? .black : theme.ink)
                            .padding(.horizontal, 10).frame(height: 28)
                            .background(selected ? hColor : theme.surface2, in: Capsule())
                        }
                        .buttonStyle(CinemaQuietPressStyle(scale: 0.95))
                    }
                }
            }
        }
        .padding(10)
        .background(accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
