import SwiftUI

// MARK: - Lightweight Static Chibi Avatar Badge (Zero Timeline Loop, 120Hz Scroll-Safe)

struct CinemaMiniChibiBadge: View {
    let profile: CoupleProfile
    var mood: MoodExpression = .bahagia
    var size: CGFloat = 24
    var ringColor: Color? = nil

    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        let border = ringColor ?? (profile == .savero ? theme.accent : theme.secondaryAccent)
        ZStack {
            Circle().fill(theme.surface)
            BundledImage(mood.bundledHeadAssetName(for: profile))
                .scaledToFit()
                .padding(size * 0.08)
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(border, lineWidth: 1.5))
    }
}

// MARK: - Inline Couple Comments Tab & Composer (Detail Modal + Watch Page)

struct CinemaCommentsTabView: View {
    let mediaType: CinemaMediaType
    let externalId: String
    let tmdbId: Int?
    let malId: Int?
    let title: String
    let posterPath: String?
    let backdropPath: String?
    var currentSeason: Int? = nil
    var currentEpisode: Int? = nil
    var isCompactDarkOverlay: Bool = false

    @Environment(AppStore.self) private var store
    @State private var draft = ""
    @State private var isSubmitting = false
    @FocusState private var isComposerFocused: Bool

    private var cinema: CinemaWatchStore { CinemaWatchStore.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }
    private var comments: [CinemaCommentRow] { cinema.comments(for: mediaType, externalId: externalId) }

    var body: some View {
        let _ = theme.palette
        let inkColor: Color = isCompactDarkOverlay ? .white : theme.ink
        let subColor: Color = isCompactDarkOverlay ? Color.white.opacity(0.72) : theme.secondaryInk
        let mutedColor: Color = isCompactDarkOverlay ? Color.white.opacity(0.55) : theme.mutedInk
        let fieldBg: Color = isCompactDarkOverlay ? Color.white.opacity(0.12) : theme.surface2
        let borderCol: Color = isCompactDarkOverlay ? Color.white.opacity(0.18) : theme.separator.opacity(0.6)

        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                CinemaMiniChibiBadge(
                    profile: store.activeProfile,
                    mood: store.latestMood(for: store.activeProfile),
                    size: 28,
                    ringColor: theme.accent
                )

                TextField(
                    episodePromptPlaceholder,
                    text: $draft,
                    axis: .vertical
                )
                .font(.system(size: 13))
                .foregroundStyle(inkColor)
                .lineLimit(1...3)
                .focused($isComposerFocused)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(fieldBg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(borderCol, lineWidth: 0.5))

                Button { submitComment() } label: {
                    if isSubmitting {
                        ProgressView().controlSize(.mini).frame(width: 34, height: 34)
                    } else {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(canSend ? theme.accentInk : mutedColor)
                            .frame(width: 34, height: 34)
                            .background(canSend ? theme.accent : fieldBg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
                .buttonStyle(CinemaQuietPressStyle(scale: 0.94))
                .disabled(!canSend || isSubmitting)
                .accessibilityLabel(AppStrings.t("Kirim komentar", en: "Send comment"))
            }

            if comments.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "text.bubble")
                        .font(.system(size: 18, weight: .regular))
                        .foregroundStyle(mutedColor)
                    Text(AppStrings.t("Belum ada komentar — tulis kesan kalian di atas", en: "No comments yet — leave a note above"))
                        .font(.system(size: 12.5))
                        .foregroundStyle(mutedColor)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(Array(comments.enumerated()), id: \.element.id) { idx, c in
                        commentRow(c, ink: inkColor, sub: subColor, muted: mutedColor)
                        if idx < comments.count - 1 {
                            Rectangle().fill(borderCol).frame(height: 0.5).padding(.leading, 40)
                        }
                    }
                }
            }
        }
        .task(id: "\(mediaType.rawValue):\(externalId)") {
            await cinema.loadComments(mediaType: mediaType, externalId: externalId)
        }
    }

    private var canSend: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private var episodePromptPlaceholder: String {
        if mediaType == .tv, let s = currentSeason, let e = currentEpisode {
            return AppStrings.t("Tulis komentar untuk S\(s):E\(e)", en: "Comment on S\(s):E\(e)")
        }
        if mediaType == .anime, let e = currentEpisode {
            return AppStrings.t("Tulis komentar untuk Ep \(e)", en: "Comment on Ep \(e)")
        }
        return AppStrings.t("Tulis komentar kalian", en: "Write a comment")
    }

    private func commentRow(_ c: CinemaCommentRow, ink: Color, sub: Color, muted: Color) -> some View {
        let isMine = c.resolvedProfile == store.activeProfile
        let ring: Color = isMine ? theme.accent : theme.secondaryAccent

        return HStack(alignment: .top, spacing: 10) {
            CinemaMiniChibiBadge(
                profile: c.resolvedProfile,
                mood: store.latestMood(for: c.resolvedProfile),
                size: 30,
                ringColor: ring
            )

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(c.profile)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(ink)
                    if let epTag = c.episodeTag {
                        Text(epTag)
                            .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(ring)
                    }
                    if let rel = CinemaWatchStore.formatRelativeWatchedAt(c.createdAt) {
                        Text("· \(rel)")
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(muted)
                    }
                    Spacer(minLength: 4)
                    if isMine {
                        Button {
                            Task { await cinema.deleteComment(c) }
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 11.5))
                                .foregroundStyle(muted)
                                .frame(width: 24, height: 24)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(AppStrings.t("Hapus komentar", en: "Delete comment"))
                    }
                }

                Text(c.body)
                    .font(.system(size: 13))
                    .foregroundStyle(sub)
                    .lineSpacing(2.5)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 10)
    }

    private func submitComment() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSubmitting else { return }
        isSubmitting = true
        isComposerFocused = false
        Task {
            defer { isSubmitting = false }
            let ok = await cinema.postComment(
                mediaType: mediaType,
                externalId: externalId,
                tmdbId: tmdbId,
                malId: malId,
                title: title,
                posterPath: posterPath,
                backdropPath: backdropPath,
                season: currentSeason,
                episode: currentEpisode,
                body: text
            )
            if ok { draft = "" }
        }
    }
}

// MARK: - Home "Komen Terbaru" Horizontal Rail (Inspired by Gogoflix CommentsRow, Strict /unslop)

struct CinemaLatestCommentsRail: View {
    let comments: [CinemaCommentRow]
    let onSelect: (CinemaCommentRow) -> Void

    @Environment(AppStore.self) private var store
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        if !comments.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text(AppStrings.t("Komen Terbaru", en: "Latest Comments"))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(theme.ink)
                    Spacer()
                    Text("\(comments.count)")
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(theme.mutedInk)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(comments.prefix(12)) { c in
                            commentCard(c)
                        }
                    }
                }
            }
        }
    }

    private func commentCard(_ c: CinemaCommentRow) -> some View {
        let isMine = c.resolvedProfile == store.activeProfile
        let ring: Color = isMine ? theme.accent : theme.secondaryAccent
        let thumbURL = CinemaHistoryHelpers.resolveImageURL(c.posterPath ?? c.backdropPath, tmdbSize: "w185")

        return Button { Haptics.tap(); onSelect(c) } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    CinemaMiniChibiBadge(
                        profile: c.resolvedProfile,
                        mood: store.latestMood(for: c.resolvedProfile),
                        size: 28,
                        ringColor: ring
                    )
                    VStack(alignment: .leading, spacing: 1) {
                        Text(c.profile)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(theme.ink)
                            .lineLimit(1)
                        if let rel = CinemaWatchStore.formatRelativeWatchedAt(c.createdAt) {
                            Text(rel)
                                .font(.system(size: 10.5).monospacedDigit())
                                .foregroundStyle(theme.mutedInk)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 4)
                }

                Text(c.body)
                    .font(.system(size: 12.5))
                    .foregroundStyle(theme.secondaryInk)
                    .lineSpacing(2)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: 50, alignment: .topLeading)

                Rectangle().fill(theme.separator.opacity(0.45)).frame(height: 0.5)

                HStack(spacing: 8) {
                    CachedRemoteImage(url: thumbURL, maxPixelSize: 120) { $0.resizable().scaledToFill() } placeholder: {
                        theme.surface2.overlay(Image(systemName: c.resolvedMediaType == .tv ? "tv" : "film").font(.system(size: 10)).foregroundStyle(theme.mutedInk))
                    }
                    .frame(width: 24, height: 34)
                    .contentShape(Rectangle())
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))

                    VStack(alignment: .leading, spacing: 1) {
                        Text(c.title)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(theme.ink)
                            .lineLimit(1)
                        Text([c.resolvedMediaType.label, c.episodeTag].compactMap { $0 }.joined(separator: " · "))
                            .font(.system(size: 10.5).monospacedDigit())
                            .foregroundStyle(theme.mutedInk)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(12)
            .frame(width: 224, alignment: .leading)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(CinemaQuietPressStyle(scale: 0.97))
    }
}
