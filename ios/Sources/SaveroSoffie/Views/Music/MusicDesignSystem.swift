import SwiftUI

// MARK: - Hybrid Apple Music × Spotify Design Tokens (100% ThemeEngine.shared + 4pt Grid)

enum MusicDesignTokens {
    static let screenPadding: CGFloat = 16
    static let gridGap: CGFloat = 10
    static let sectionGap: CGFloat = 24
    static let cardGap: CGFloat = 12

    static let smallArtworkRadius: CGFloat = 6
    static let cardArtworkRadius: CGFloat = 6
    static let editorialCardRadius: CGFloat = 14
    static let miniPlayerRadius: CGFloat = 10
    static let miniPlayerHeight: CGFloat = 56

    static let springMotion: Animation = .spring(response: 0.36, dampingFraction: 0.84)
    static let quickMotion: Animation = .easeOut(duration: 0.18)

    // Semantic Dynamic Type Typography (Apple HIG — scales smoothly up to 200%+ Accessibility sizes)
    static let screenTitleFont: Font = .title2.weight(.semibold)
    static let sectionTitleFont: Font = .title3.weight(.semibold)
    static let cardTitleFont: Font = .subheadline.weight(.semibold)
    static let cardSubtitleFont: Font = .caption
    static let rowTitleFont: Font = .subheadline.weight(.medium)
    static let rowTitleActiveFont: Font = .subheadline.weight(.semibold)
    static let rowSubtitleFont: Font = .caption
    static let chipFont: Font = .footnote.weight(.medium)
    static let chipActiveFont: Font = .footnote.weight(.semibold)
    static let eyebrowFont: Font = .caption.weight(.medium)
}

// MARK: - Adaptive Visual Tier Modifier (Tier A: iOS 26 Liquid Glass · Tier B: 60fps Frosted Fallback)

enum AdaptiveMusicGlassShape {
    case capsule
    case roundedRect(CGFloat)
}

struct AdaptiveMusicGlassModifier: ViewModifier {
    let shape: AdaptiveMusicGlassShape
    let tint: Color?
    let interactive: Bool

    func body(content: Content) -> some View {
        let mappedShape: AppChromeShape = {
            switch shape {
            case .capsule: return .capsule
            case .roundedRect(let r): return .roundedRect(r)
            }
        }()
        content.adaptiveAppChrome(shape: mappedShape, tint: tint, interactive: interactive, emphasis: .regular)
    }
}

extension View {
    func adaptiveMusicGlass(
        shape: AdaptiveMusicGlassShape = .roundedRect(MusicDesignTokens.miniPlayerRadius),
        tint: Color? = nil,
        interactive: Bool = true
    ) -> some View {
        modifier(AdaptiveMusicGlassModifier(shape: shape, tint: tint, interactive: interactive))
    }

    /// Associates a view with a Liquid Glass morphing identifier on iOS 26+ (no-op on iOS 17–18).
    func adaptiveGlassMorphID(_ id: String, in namespace: Namespace.ID) -> some View {
        adaptiveChromeMorphID(id, in: namespace)
    }
}

/// Groups sibling Liquid Glass elements inside `GlassEffectContainer` on iOS 26+ (zero-cost pass-through on iOS 17–18).
struct AdaptiveMusicGlassGroup<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    init(spacing: CGFloat = 10, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        AdaptiveChromeGroup(spacing: spacing) {
            content()
        }
    }
}

// MARK: - Adaptive Now Playing Backdrop (iOS 18+/26 MeshGradient vs Lightweight Pre-Blurred / LinearGradient Fallback)

struct AdaptiveMusicBackdropView: View {
    let palette: VinylPalette
    let softArtwork: UIImage?
    let skin: MusicPlayerSkin
    let trackId: String?

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var thermal: ThermalGuard { ThermalGuard.shared }

    var body: some View {
        ZStack {
            if reduceTransparency {
                Color(white: 0.06)
            } else if #available(iOS 18.0, *), !thermal.isConstrained, !reduceMotion, skin != .vinyl {
                meshGradientLayer
                    .animation(.easeOut(duration: 0.55), value: trackId)
            } else {
                classicLightweightLayer
            }

            // Calm contrast scrim ensuring lyrics & controls always maintain >= 4.5:1 readability
            LinearGradient(
                stops: [
                    .init(color: Color.black.opacity(skin == .mv ? 0.36 : 0.24), location: 0.0),
                    .init(color: Color.black.opacity(skin == .mv ? 0.62 : 0.52), location: 0.52),
                    .init(color: Color.black.opacity(0.92), location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
    }

    @available(iOS 18.0, *)
    private var meshGradientLayer: some View {
        let deep = palette.bgDeep
        let mid = palette.waxBase
        let darkMid = palette.waxDark
        let softAccent = palette.accent.opacity(0.42)
        let darkBase = Color(white: 0.05)

        return ZStack {
            MeshGradient(
                width: 3,
                height: 3,
                points: [
                    [0.0, 0.0], [0.5, 0.0], [1.0, 0.0],
                    [0.0, 0.48], [0.52, 0.42], [1.0, 0.50],
                    [0.0, 1.0], [0.5, 1.0], [1.0, 1.0]
                ],
                colors: [
                    mid, deep, darkBase,
                    softAccent, darkMid, deep,
                    darkBase, deep, darkBase
                ]
            )
            if let softArtwork {
                Image(uiImage: softArtwork)
                    .resizable()
                    .scaledToFill()
                    .opacity(skin == .mv ? 0.18 : 0.30)
            }
        }
    }

    private var classicLightweightLayer: some View {
        ZStack {
            LinearGradient(
                colors: [
                    skin == .vinyl ? palette.bgDeep : palette.waxDark,
                    palette.bgDeep,
                    Color(white: 0.05)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            if !thermal.isConstrained, let softArtwork {
                Image(uiImage: softArtwork)
                    .resizable()
                    .scaledToFill()
                    .opacity(skin == .vinyl ? 0.28 : (skin == .mv ? 0.22 : 0.40))
                    .animation(.easeOut(duration: 0.40), value: trackId)
            }
        }
    }
}

// MARK: - Thermal-Safe Animated Mini Equalizer Bars (Pauses Automatically When Paused / Critical)

struct MusicMiniEqualizerBars: View {
    let isPlaying: Bool
    var tint: Color? = nil
    var barWidth: CGFloat = 2.5
    var maxHeight: CGFloat = 13

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isSceneTimelineActive) private var isTimelineActive
    private var theme: ThemeEngine { ThemeEngine.shared }
    private var thermal: ThermalGuard { ThermalGuard.shared }

    var body: some View {
        let _ = theme.palette
        let activeColor = tint ?? theme.accent
        let shouldAnimate = isPlaying && isTimelineActive && !reduceMotion && !thermal.isCritical

        TimelineView(.animation(minimumInterval: thermal.animationInterval(normalFps: 24, constrainedFps: 12), paused: !shouldAnimate)) { ctx in
            let t = shouldAnimate ? ctx.date.timeIntervalSinceReferenceDate : 0.0
            let h1 = shouldAnimate ? (0.35 + 0.65 * abs(sin(t * 5.2))) : (isPlaying ? 0.55 : 0.30)
            let h2 = shouldAnimate ? (0.30 + 0.70 * abs(sin(t * 6.4 + 1.3))) : (isPlaying ? 0.90 : 0.42)
            let h3 = shouldAnimate ? (0.35 + 0.65 * abs(sin(t * 4.7 + 2.6))) : (isPlaying ? 0.62 : 0.28)

            HStack(alignment: .bottom, spacing: 2) {
                Capsule().fill(activeColor).frame(width: barWidth, height: max(3, maxHeight * h1))
                Capsule().fill(activeColor).frame(width: barWidth, height: max(3, maxHeight * h2))
                Capsule().fill(activeColor).frame(width: barWidth, height: max(3, maxHeight * h3))
            }
            .frame(height: maxHeight, alignment: .bottom)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Apple Music Section Header

struct MusicSectionHeader: View {
    let title: String
    var subtitle: String? = nil
    var actionTitle: String? = nil
    var onAction: (() -> Void)? = nil

    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(MusicDesignTokens.sectionTitleFont)
                    .foregroundStyle(theme.ink)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(MusicDesignTokens.cardSubtitleFont)
                        .foregroundStyle(theme.secondaryInk)
                }
            }
            Spacer(minLength: 8)
            if let onAction {
                Button {
                    Haptics.tap()
                    onAction()
                } label: {
                    HStack(spacing: 3) {
                        if let actionTitle {
                            Text(actionTitle)
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(theme.accent)
                        }
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(actionTitle == nil ? theme.mutedInk : theme.accent)
                            .accessibilityHidden(true)
                    }
                    .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(actionTitle ?? title)
            }
        }
    }
}

// MARK: - Apple Music Listen Now Editorial Hero Card (Zero Hardcoded Copy)

struct MusicEditorialHeroItem: Identifiable {
    let id: String
    let eyebrow: String
    let title: String
    let subtitle: String
    let artworkURL: URL?
    let track: MusicTrack
    let queue: [MusicTrack]
}

struct MusicEditorialHeroCard: View {
    let item: MusicEditorialHeroItem
    let isCurrentlyPlaying: Bool
    let onPlay: () -> Void
    let onViewArtist: () -> Void

    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        Button {
            Haptics.medium()
            onPlay()
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text(item.eyebrow)
                    .font(MusicDesignTokens.eyebrowFont)
                    .foregroundStyle(theme.secondaryInk)
                    .lineLimit(1)

                // Apple Music Listen Now 2-Part Editorial Card: Unobstructed Artwork Top + Dedicated Editorial Plate Bottom
                VStack(spacing: 0) {
                    ZStack(alignment: .bottomTrailing) {
                        Group {
                            if let u = item.artworkURL {
                                CachedRemoteImage(url: u, maxPixelSize: 560) { img in
                                    img.resizable().scaledToFill()
                                } placeholder: {
                                    theme.surface2
                                }
                            } else {
                                ZStack {
                                    theme.surface2
                                    Image(systemName: "music.note")
                                        .font(.title.weight(.light))
                                        .foregroundStyle(theme.mutedInk)
                                        .accessibilityHidden(true)
                                }
                            }
                        }
                        .frame(width: 264, height: 204)
                        .contentShape(Rectangle())
                        .clipped()

                        ZStack {
                            if isCurrentlyPlaying {
                                MusicMiniEqualizerBars(isPlaying: true, tint: .white, barWidth: 2.5, maxHeight: 12)
                            } else {
                                Image(systemName: "play.fill")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .offset(x: 1)
                                    .accessibilityHidden(true)
                            }
                        }
                        .frame(width: 38, height: 38)
                        .background(Color.black.opacity(0.42), in: Circle())
                        .adaptiveMusicGlass(shape: .capsule, tint: theme.accent.opacity(0.32), interactive: false)
                        .padding(12)
                    }

                    // Dedicated Bottom Editorial Plate (matches 04_apple_music_ios_dark_screen_01.png)
                    VStack(spacing: 3) {
                        Text(item.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(theme.ink)
                            .lineLimit(1)

                        Text(item.subtitle)
                            .font(.caption)
                            .foregroundStyle(theme.secondaryInk)
                            .lineLimit(1)

                        if let album = item.track.album, !album.isEmpty {
                            Text(album)
                                .font(.caption2)
                                .foregroundStyle(theme.mutedInk)
                                .lineLimit(1)
                        }
                    }
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .frame(width: 264)
                    .frame(minHeight: 68)
                    .background(
                        LinearGradient(
                            colors: [
                                theme.surface2.opacity(theme.isLight ? 0.96 : 0.92),
                                theme.surface
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
                .frame(width: 264)
                .clipShape(RoundedRectangle(cornerRadius: MusicDesignTokens.editorialCardRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: MusicDesignTokens.editorialCardRadius, style: .continuous)
                        .strokeBorder(theme.separator.opacity(0.55), lineWidth: 0.6)
                )
            }
            .frame(width: 264, alignment: .leading)
        }
        .buttonStyle(GelatinousPressStyle(scale: 0.97))
        .accessibilityLabel("\(item.eyebrow): \(item.title) — \(item.subtitle)")
        .contextMenu {
            Button { onPlay() } label: {
                Label(AppStrings.t("Putar Sekarang", en: "Play Now"), systemImage: "play.fill")
            }
            Button { onViewArtist() } label: {
                Label(AppStrings.t("Lihat Artis · \(item.track.artist)", en: "View Artist · \(item.track.artist)"), systemImage: "person.circle")
            }
        }
    }
}

// MARK: - Universal Reusable Square Track Card & Track List Row

struct MusicSquareTrackCard: View {
    let track: MusicTrack
    var size: CGFloat = 132
    let isCurrent: Bool
    let isPlaying: Bool
    let savePlaylistName: String
    let onPlay: () -> Void
    let onViewArtist: () -> Void
    let onPlayNext: () -> Void
    let onAppendQueue: () -> Void
    let onToggleSave: () -> Void

    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        Button {
            Haptics.tap()
            onPlay()
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .bottomTrailing) {
                    Group {
                        if let u = track.resolvedArtworkURL {
                            CachedRemoteImage(url: u, maxPixelSize: 280) { img in
                                img.resizable().scaledToFill()
                            } placeholder: { theme.surface2 }
                        } else {
                            ZStack {
                                theme.surface2
                                Image(systemName: "music.note")
                                    .font(.system(size: 20, weight: .light))
                                    .foregroundStyle(theme.mutedInk)
                            }
                        }
                    }
                    .frame(width: size, height: size)
                    .contentShape(Rectangle())
                    .clipped()

                    if isCurrent {
                        MusicMiniEqualizerBars(isPlaying: isPlaying, tint: .white, barWidth: 2.2, maxHeight: 10)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 5)
                            .background(Color.black.opacity(0.65), in: Capsule())
                            .padding(6)
                    }
                }
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: MusicDesignTokens.cardArtworkRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: MusicDesignTokens.cardArtworkRadius, style: .continuous)
                        .strokeBorder(isCurrent ? theme.accent.opacity(0.80) : theme.separator.opacity(0.40), lineWidth: isCurrent ? 1.2 : 0.5)
                )

                Text(track.title)
                    .font(MusicDesignTokens.cardTitleFont)
                    .foregroundStyle(isCurrent ? theme.accent : theme.ink)
                    .lineLimit(1)

                Text(track.artist)
                    .font(MusicDesignTokens.cardSubtitleFont)
                    .foregroundStyle(theme.secondaryInk)
                    .lineLimit(1)
            }
            .frame(width: size, alignment: .leading)
        }
        .buttonStyle(GelatinousPressStyle(scale: 0.96))
        .contextMenu {
            Button { onViewArtist() } label: {
                Label(AppStrings.t("Lihat Artis · \(track.artist)", en: "View Artist"), systemImage: "person.circle")
            }
            Button { onPlayNext() } label: {
                Label(AppStrings.t("Putar Berikutnya", en: "Play Next"), systemImage: "text.line.first.and.arrowtriangle.forward")
            }
            Button { onAppendQueue() } label: {
                Label(AppStrings.t("Tambahkan ke Antrean", en: "Add to Queue"), systemImage: "text.badge.plus")
            }
            Button { onToggleSave() } label: {
                Label(AppStrings.t("Simpan ke \(savePlaylistName)", en: "Save to \(savePlaylistName)"), systemImage: "heart")
            }
        }
    }
}

struct MusicTrackListRow: View {
    let track: MusicTrack
    var rankNumber: Int? = nil
    var extraMeta: String = ""
    let isCurrent: Bool
    let isPlaying: Bool
    let isSaved: Bool
    let targetPlaylistName: String
    var showDivider: Bool = false
    let onPlay: () -> Void
    let onViewArtist: () -> Void
    let onPlayNext: () -> Void
    let onAppendQueue: () -> Void
    let onOpenSongChat: () -> Void
    let onToggleSave: () -> Void
    var onRemove: (() -> Void)? = nil

    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                if let rankNumber {
                    Text("\(rankNumber)")
                        .font(.footnote.weight(.semibold).monospacedDigit())
                        .foregroundStyle(rankNumber <= 3 ? theme.accent : theme.mutedInk)
                        .frame(width: 24, alignment: .center)
                }

                Button(action: onPlay) {
                    HStack(spacing: 12) {
                        ZStack {
                            Group {
                                if let u = track.resolvedArtworkURL {
                                    CachedRemoteImage(url: u, maxPixelSize: 160) { img in
                                        img.resizable().scaledToFill()
                                    } placeholder: { theme.surface2 }
                                } else {
                                    ZStack {
                                        theme.surface2
                                        Image(systemName: "music.note")
                                            .font(.footnote)
                                            .foregroundStyle(theme.mutedInk)
                                            .accessibilityHidden(true)
                                    }
                                }
                            }
                            .frame(width: 48, height: 48)
                            .contentShape(Rectangle())
                            .clipped()

                            if isCurrent {
                                Color.black.opacity(0.45)
                                MusicMiniEqualizerBars(isPlaying: isPlaying, tint: .white, barWidth: 2.3, maxHeight: 13)
                            }
                        }
                        .frame(width: 48, height: 48)
                        .clipShape(RoundedRectangle(cornerRadius: MusicDesignTokens.smallArtworkRadius, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: MusicDesignTokens.smallArtworkRadius, style: .continuous)
                                .strokeBorder(theme.separator.opacity(0.35), lineWidth: 0.5)
                        )

                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title)
                                .font(isCurrent ? MusicDesignTokens.rowTitleActiveFont : MusicDesignTokens.rowTitleFont)
                                .foregroundStyle(isCurrent ? theme.accent : theme.ink)
                                .lineLimit(1)

                            let sub = extraMeta.isEmpty ? track.artist : "\(track.artist) · \(extraMeta)"
                            Text(sub)
                                .font(MusicDesignTokens.rowSubtitleFont)
                                .foregroundStyle(theme.secondaryInk)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 4)
                    }
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Menu {
                    Button { onViewArtist() } label: {
                        Label(AppStrings.t("Lihat Artis · \(track.artist)", en: "View Artist"), systemImage: "person.circle")
                    }
                    Button { onPlayNext() } label: {
                        Label(AppStrings.t("Putar Berikutnya", en: "Play Next"), systemImage: "text.line.first.and.arrowtriangle.forward")
                    }
                    Button { onAppendQueue() } label: {
                        Label(AppStrings.t("Tambahkan ke Antrean", en: "Add to Queue"), systemImage: "text.badge.plus")
                    }
                    Button { onOpenSongChat() } label: {
                        Label(AppStrings.t("Catatan Lagu Ini", en: "Song Memories"), systemImage: "note.text")
                    }
                    if let onRemove {
                        Divider()
                        Button(role: .destructive) { onRemove() } label: {
                            Label(AppStrings.t("Hapus dari Playlist", en: "Remove from Playlist"), systemImage: "trash")
                        }
                    } else {
                        Button { onToggleSave() } label: {
                            Label(
                                isSaved
                                    ? AppStrings.t("Hapus dari \(targetPlaylistName)", en: "Remove from \(targetPlaylistName)")
                                    : AppStrings.t("Simpan ke \(targetPlaylistName)", en: "Save to \(targetPlaylistName)"),
                                systemImage: isSaved ? "heart.slash" : "heart"
                            )
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(theme.mutedInk)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(AppStrings.t("Opsi lainnya", en: "More options"))
            }
            .padding(.vertical, 4)

            if showDivider {
                Rectangle()
                    .fill(theme.separator.opacity(0.40))
                    .frame(height: 0.5)
                    .padding(.leading, rankNumber != nil ? 94 : 60)
            }
        }
    }
}
