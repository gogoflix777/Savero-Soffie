import SwiftUI
import UIKit

// MARK: - Frameless Upper Safe-Band Danmaku (Top Anchor) + Transparent IG/TikTok Corner Overlay (BottomRight/BottomLeft)

/// Concrete isolated leaf view so 30/60fps timestamp interpolation never re-renders the parent player or WKWebView.
struct CinemaDanmakuStageOverlayView: View {
    let stageSize: CGSize
    private var cinema: CinemaWatchStore { CinemaWatchStore.shared }

    var body: some View {
        if cinema.liveChatEnabled && !cinema.danmakuMessages.isEmpty {
            if cinema.liveChatAnchor.isFloating {
                floatingTopBand
            } else if cinema.liveChatAnchor.isCornerOverlay {
                cornerInstagramTikTokOverlay
            }
        }
    }

    private var floatingTopBand: some View {
        let speed = max(5.0, min(14.0, cinema.liveChatSpeedSec))
        let opacity = Double(max(35, min(100, cinema.liveChatOpacityPct))) / 100.0
        let seed = cinema.liveChatColorSeed
        let subOff = cinema.subtitleOffsetSec
        let lanes = stageSize.height > 360 ? 5 : 4

        return TimelineView(.periodic(from: .now, by: cinema.localIsPlaying ? 0.033 : 0.45)) { _ in
            let curSec = cinema.estimatedPlaybackSeconds()
            let filtered = cinema.filteredLiveChatRows(at: curSec, scopeOverride: .allHistory)
            let scheduled = CinemaLiveChatEngine.scheduleFloatingTracks(
                rows: filtered,
                curSec: curSec,
                subOffset: subOff,
                speedSec: speed,
                stageWidth: Double(stageSize.width),
                laneCount: lanes
            )

            ZStack(alignment: .topLeading) {
                ForEach(scheduled) { item in
                    let travelSpan = stageSize.width + 300
                    let xPos = stageSize.width + 20 - CGFloat(item.progress) * travelSpan
                    let laneY = max(12, stageSize.height * CGFloat(item.topFraction))
                    CinemaFramelessDanmakuText(row: item.row, colorSeed: seed)
                        .opacity(opacity)
                        .offset(x: xPos, y: laneY)
                }
            }
            .frame(width: stageSize.width, height: stageSize.height, alignment: .topLeading)
            .clipped()
            .allowsHitTesting(false)
        }
    }

    /// Frameless transparent Instagram Live / TikTok Live corner stream with smooth top alpha fade wall!
    private var cornerInstagramTikTokOverlay: some View {
        let opacity = Double(max(35, min(100, cinema.liveChatOpacityPct))) / 100.0
        let seed = cinema.liveChatColorSeed
        let isLeft = cinema.liveChatAnchor == .bottomLeft
        let overlayW = min(280, max(190, stageSize.width * 0.44))
        let overlayH = min(210, max(116, stageSize.height * 0.48))

        return TimelineView(.periodic(from: .now, by: cinema.localIsPlaying ? 0.5 : 1.5)) { _ in
            let curSec = cinema.estimatedPlaybackSeconds()
            let rows = Array(
                cinema.filteredLiveChatRows(at: curSec, scopeOverride: .replaySynced, replayWindowSec: 45.0)
                    .suffix(6)
            )
            if !rows.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Spacer(minLength: 0)
                    ForEach(rows) { dm in
                        let hue = CinemaLiveChatEngine.pastelHueFraction(for: dm.profile, seed: seed)
                        let pastel = Color(hue: hue, saturation: 0.42, brightness: 0.96)
                        HStack(alignment: .top, spacing: 6) {
                            CinemaMiniChibiBadge(
                                profile: dm.resolvedProfile,
                                mood: MoodExpression(rawValue: dm.mood) ?? .bahagia,
                                size: 18,
                                ringColor: pastel
                            )
                            VStack(alignment: .leading, spacing: 1) {
                                if let rp = dm.replyToProfile, !rp.isEmpty {
                                    Text("↳ @\(rp)")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(Color.white.opacity(0.74))
                                }
                                (Text(dm.profile).font(.system(size: 12, weight: .bold)).foregroundColor(pastel)
                                 + Text(" \(dm.body)").font(.system(size: 12, weight: .medium)).foregroundColor(.white))
                                    .lineLimit(2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                        }
                        .shadow(color: Color.black.opacity(0.92), radius: 2, y: 1)
                        .shadow(color: Color.black.opacity(0.72), radius: 5, y: 1)
                    }
                }
                .padding(.top, 26)
                .padding(.horizontal, 8)
                .padding(.bottom, 6)
                .frame(width: overlayW, height: overlayH, alignment: .bottomLeading)
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .black.opacity(0.35), location: 0.18),
                            .init(color: .black, location: 0.42),
                            .init(color: .black, location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .opacity(opacity)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isLeft ? .bottomLeading : .bottomTrailing)
                .padding(.horizontal, 12)
                .padding(.bottom, stageSize.height > 320 ? 58 : 16)
                .allowsHitTesting(false)
            }
        }
    }
}

/// Pure frameless floating text matching authentic Netflix subtitle shadow & random per-episode pastel color.
private struct CinemaFramelessDanmakuText: View {
    let row: CinemaDanmakuRow
    let colorSeed: UInt64

    var body: some View {
        let prof = row.resolvedProfile
        let hue = CinemaLiveChatEngine.pastelHueFraction(for: row.profile, seed: colorSeed)
        let pastel = Color(hue: hue, saturation: 0.42, brightness: 0.96)

        HStack(spacing: 5) {
            CinemaMiniChibiBadge(profile: prof, mood: MoodExpression(rawValue: row.mood) ?? .bahagia, size: 19, ringColor: pastel)
            if let rp = row.replyToProfile, !rp.isEmpty {
                Text("@\(rp)")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.76))
            }
            Text(prof.rawValue)
                .font(.system(size: 12.5, weight: .bold))
                .foregroundStyle(pastel)
            Text(row.body)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
        }
        .shadow(color: Color.black.opacity(0.95), radius: 1.8, y: 1)
        .shadow(color: Color.black.opacity(0.78), radius: 4.5, y: 1)
    }
}

// MARK: - Flexible Live Chat Panel (5 Anchors, Random Pastel, Reply @Tag, Pin Moment, Dynamic Scene Time, Search)

struct CinemaLiveChatPanelView: View {
    var isCompactDarkOverlay: Bool = false
    var onClose: (() -> Void)? = nil

    @Environment(AppStore.self) private var store
    @State private var draft = ""
    @State private var searchQuery = ""
    @State private var alsoSendToComments = false
    @State private var showClearMineConfirm = false
    @FocusState private var isComposerFocused: Bool

    private var cinema: CinemaWatchStore { CinemaWatchStore.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        let inkCol: Color = isCompactDarkOverlay ? .white : theme.ink
        let subCol: Color = isCompactDarkOverlay ? Color.white.opacity(0.72) : theme.secondaryInk
        let mutedCol: Color = isCompactDarkOverlay ? Color.white.opacity(0.55) : theme.mutedInk
        let cardBg: Color = isCompactDarkOverlay ? Color.white.opacity(0.08) : theme.surface
        let sepCol: Color = isCompactDarkOverlay ? Color.white.opacity(0.14) : theme.separator
        let meLower = store.activeProfile.rawValue.lowercased()
        let totalCount = cinema.danmakuMessages.count
        let mineCount = cinema.danmakuMessages.filter { $0.profile.lowercased() == meLower }.count
        let pinnedRow = cinema.danmakuMessages.last(where: { $0.isPinned })
        let colorSeed = cinema.liveChatColorSeed
        let subOff = cinema.subtitleOffsetSec
        let showTs = cinema.liveChatScope != .replaySynced || cinema.liveChatShowTimestampsInReplay

        TimelineView(.periodic(from: .now, by: cinema.localIsPlaying ? 0.5 : 1.5)) { _ in
            let curSec = cinema.estimatedPlaybackSeconds()
            let replayWin: Double? = cinema.liveChatScope == .replaySynced ? 75.0 : nil
            let visible = cinema.filteredLiveChatRows(
                at: curSec,
                replayWindowSec: replayWin,
                searchQuery: cinema.liveChatScope == .replaySynced ? "" : searchQuery
            )

            VStack(spacing: 0) {
                // Header: Scope Menu + Count + Flexible Settings (⋮) + Close
                HStack(spacing: 8) {
                    Menu {
                        ForEach(LiveChatHistoryScope.allCases) { sc in
                            Button {
                                Haptics.selection()
                                cinema.liveChatScope = sc
                            } label: {
                                if cinema.liveChatScope == sc {
                                    Label(sc.label, systemImage: "checkmark")
                                } else {
                                    Text(sc.label)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(cinema.liveChatScope.label)
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(inkCol)
                                .lineLimit(1)
                            Text("\(visible.count)/\(totalCount)")
                                .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                                .foregroundStyle(subCol)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(sepCol.opacity(0.55), in: Capsule())
                            Image(systemName: "chevron.down")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(subCol)
                        }
                    }

                    Spacer(minLength: 4)

                    Menu {
                        Section(AppStrings.t("Posisi & Mode (5 Anchor)", en: "Position & Mode")) {
                            ForEach(LiveChatAnchor.allCases) { anchor in
                                Button {
                                    Haptics.selection()
                                    cinema.setLiveChatAnchor(anchor)
                                } label: {
                                    if cinema.liveChatAnchor == anchor {
                                        Label(anchor.label, systemImage: "checkmark")
                                    } else {
                                        Text(anchor.label)
                                    }
                                }
                            }
                        }
                        Section(AppStrings.t("Transparansi", en: "Opacity")) {
                            ForEach([50, 72, 85, 100], id: \.self) { pct in
                                Button {
                                    cinema.setLiveChatOpacityPct(pct)
                                } label: {
                                    if cinema.liveChatOpacityPct == pct {
                                        Label("\(pct)%", systemImage: "checkmark")
                                    } else {
                                        Text("\(pct)%")
                                    }
                                }
                            }
                        }
                        Section(AppStrings.t("Filter Riwayat", en: "History Filter")) {
                            ForEach(LiveChatAuthorFilter.allCases) { af in
                                Button {
                                    Haptics.selection()
                                    cinema.setLiveChatAuthorFilter(af)
                                } label: {
                                    if cinema.liveChatAuthorFilter == af {
                                        Label(af.label, systemImage: "checkmark")
                                    } else {
                                        Text(af.label)
                                    }
                                }
                            }
                        }
                        Section(AppStrings.t("Kecepatan Melayang", en: "Floating Speed")) {
                            ForEach([(12.0, "Santai"), (9.0, "Normal"), (6.0, "Cepat")], id: \.0) { sec, lbl in
                                Button {
                                    cinema.setLiveChatSpeedSec(sec)
                                } label: {
                                    if abs(cinema.liveChatSpeedSec - sec) < 0.5 {
                                        Label(lbl, systemImage: "checkmark")
                                    } else {
                                        Text(lbl)
                                    }
                                }
                            }
                        }
                        Section {
                            Button {
                                cinema.setLiveChatShowTimestampsInReplay(!cinema.liveChatShowTimestampsInReplay)
                            } label: {
                                Label(
                                    AppStrings.t("Waktu di Mode Rekaman", en: "Show Time in Replay"),
                                    systemImage: cinema.liveChatShowTimestampsInReplay ? "checkmark.circle.fill" : "circle"
                                )
                            }
                            Button {
                                cinema.setLiveChatAutoScroll(!cinema.liveChatAutoScroll)
                            } label: {
                                Label(
                                    AppStrings.t("Auto-Scroll Rekaman", en: "Auto-Scroll Replay"),
                                    systemImage: cinema.liveChatAutoScroll ? "checkmark.circle.fill" : "circle"
                                )
                            }
                            if mineCount > 0 {
                                Button(role: .destructive) {
                                    showClearMineConfirm = true
                                } label: {
                                    Label(
                                        AppStrings.t("Hapus Semua Live Chat-ku (\(mineCount))", en: "Clear My Live Chats (\(mineCount))"),
                                        systemImage: "trash"
                                    )
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(subCol)
                            .frame(width: 30, height: 30)
                    }

                    if let onClose {
                        Button {
                            Haptics.tap()
                            onClose()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(inkCol)
                                .frame(width: 30, height: 30)
                                .background(Color.white.opacity(0.12), in: Circle())
                        }
                        .buttonStyle(CinemaQuietPressStyle(scale: 0.92))
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)

                Rectangle().fill(sepCol).frame(height: 0.5)

                // Quick 3-tab Scope Strip: Rekaman | Semua | Chat-ku
                HStack(spacing: 4) {
                    ForEach(LiveChatHistoryScope.allCases) { sc in
                        let active = cinema.liveChatScope == sc
                        let title: String = {
                            switch sc {
                            case .replaySynced: return sc.shortLabel
                            case .allHistory: return "\(sc.shortLabel) (\(totalCount))"
                            case .mineOnly: return "\(sc.shortLabel) (\(mineCount))"
                            }
                        }()
                        Button {
                            Haptics.selection()
                            cinema.liveChatScope = sc
                        } label: {
                            Text(title)
                                .font(.system(size: 11.5, weight: active ? .semibold : .medium).monospacedDigit())
                                .foregroundStyle(active ? theme.accent : subCol)
                                .frame(maxWidth: .infinity)
                                .frame(height: 28)
                                .background(active ? theme.accent.opacity(0.15) : Color.clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)

                // History Search Bar (Semua & Chat-ku)
                if cinema.liveChatScope != .replaySynced {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11.5))
                            .foregroundStyle(mutedCol)
                        TextField(AppStrings.t("Cari momen atau ketikan...", en: "Search messages..."), text: $searchQuery)
                            .font(.system(size: 12))
                            .foregroundStyle(inkCol)
                        if !searchQuery.isEmpty {
                            Button { searchQuery = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 12))
                                    .foregroundStyle(mutedCol)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 9)
                    .frame(height: 30)
                    .background(cardBg, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(sepCol, lineWidth: 0.5))
                    .padding(.horizontal, 8)
                    .padding(.bottom, 6)
                }

                // Pinned Moment Banner ("Sematkan Momen")
                if let pin = pinnedRow {
                    let pinSec = pin.effectiveVideoSec(subOffset: subOff)
                    let pinTs = CinemaWatchStore.formatTimestamp(pinSec)
                    let pinHue = CinemaLiveChatEngine.pastelHueFraction(for: pin.profile, seed: colorSeed)
                    let pinPastel = Color(hue: pinHue, saturation: 0.42, brightness: 0.96)
                    Button {
                        Haptics.selection()
                        cinema.seekTo(seconds: pinSec)
                        cinema.showToast(AppStrings.t("Lompat ke momen \(pinTs)", en: "Jumped to \(pinTs)"))
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 10.5))
                                .foregroundStyle(theme.accent)
                            Text(pin.profile)
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(pinPastel)
                            Text(pin.body)
                                .font(.system(size: 11.5))
                                .foregroundStyle(inkCol)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text(pinTs)
                                .font(.system(size: 10, weight: .bold).monospacedDigit())
                                .foregroundStyle(theme.accent)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(theme.accent.opacity(0.13), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 8)
                    .padding(.bottom, 6)
                }

                Rectangle().fill(sepCol).frame(height: 0.5)

                // Chronological Feed
                ScrollViewReader { proxy in
                    ScrollView {
                        if visible.isEmpty {
                            VStack(spacing: 6) {
                                Image(systemName: "captions.bubble")
                                    .font(.system(size: 22))
                                    .foregroundStyle(mutedCol)
                                Text(
                                    cinema.liveChatScope == .mineOnly
                                        ? AppStrings.t("Belum ada Live Chat-mu", en: "No live chats from you yet")
                                        : (cinema.liveChatScope == .replaySynced && totalCount > 0
                                            ? AppStrings.t("Menunggu chat di detik ini...", en: "Waiting for chat at this moment...")
                                            : AppStrings.t("Belum ada Live Chat di tayangan ini", en: "No live chat yet"))
                                )
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(subCol)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 28)
                            .padding(.horizontal, 14)
                        } else {
                            LazyVStack(spacing: 2) {
                                ForEach(visible) { dm in
                                    liveChatRow(
                                        dm,
                                        isMine: dm.profile.lowercased() == meLower,
                                        colorSeed: colorSeed,
                                        subOff: subOff,
                                        showTs: showTs,
                                        ink: inkCol,
                                        sub: subCol,
                                        muted: mutedCol
                                    )
                                    .id(dm.id)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                        }
                    }
                    .frame(minHeight: isCompactDarkOverlay ? 130 : 200, maxHeight: isCompactDarkOverlay ? .infinity : 310)
                    .scrollIndicators(.hidden)
                    .onChange(of: visible.last?.id) { _, lastId in
                        if cinema.liveChatAutoScroll, cinema.liveChatScope == .replaySynced, let lastId {
                            withAnimation(.easeOut(duration: 0.22)) {
                                proxy.scrollTo(lastId, anchor: .bottom)
                            }
                        }
                    }
                }

                Rectangle().fill(sepCol).frame(height: 0.5)

                // Composer with Reply Banner + Live Timestamp + "+ Komentar"
                VStack(spacing: 6) {
                    if let rt = cinema.liveChatReplyTarget {
                        let rHue = CinemaLiveChatEngine.pastelHueFraction(for: rt.profile, seed: colorSeed)
                        let rPastel = Color(hue: rHue, saturation: 0.42, brightness: 0.96)
                        HStack(spacing: 6) {
                            Image(systemName: "arrowshape.turn.up.left.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(theme.accent)
                            Text("@\(rt.profile)")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(rPastel)
                            Text(rt.body)
                                .font(.system(size: 11))
                                .foregroundStyle(subCol)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Button { cinema.liveChatReplyTarget = nil } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(mutedCol)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(sepCol.opacity(0.42), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }

                    HStack(spacing: 8) {
                        HStack(spacing: 4) {
                            Image(systemName: "clock").font(.system(size: 10.5))
                            Text(AppStrings.t("di \(CinemaWatchStore.formatTimestamp(curSec))", en: "at \(CinemaWatchStore.formatTimestamp(curSec))"))
                                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        }
                        .foregroundStyle(mutedCol)
                        Spacer()
                        Button {
                            Haptics.selection()
                            alsoSendToComments.toggle()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: alsoSendToComments ? "checkmark.circle.fill" : "text.bubble")
                                    .font(.system(size: 10.5))
                                Text(AppStrings.t("Juga ke Komentar", en: "Also to Comments"))
                                    .font(.system(size: 10.5, weight: .semibold))
                            }
                            .foregroundStyle(alsoSendToComments ? theme.accent : subCol)
                            .padding(.horizontal, 8)
                            .frame(height: 22)
                            .background(alsoSendToComments ? theme.accent.opacity(0.16) : sepCol.opacity(0.45), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    HStack(spacing: 7) {
                        CinemaMiniChibiBadge(
                            profile: store.activeProfile,
                            mood: store.latestMood(for: store.activeProfile),
                            size: 24,
                            ringColor: theme.accent
                        )
                        TextField(AppStrings.t("Tulis live chat...", en: "Write live chat..."), text: $draft)
                            .font(.system(size: 12.5))
                            .foregroundStyle(inkCol)
                            .focused($isComposerFocused)
                            .submitLabel(.send)
                            .onSubmit { submitLiveChat() }

                        Button { submitLiveChat() } label: {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(theme.accentInk)
                                .frame(width: 28, height: 28)
                                .background(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? sepCol : theme.accent, in: Circle())
                        }
                        .buttonStyle(CinemaQuietPressStyle(scale: 0.92))
                        .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    .padding(.leading, 7)
                    .padding(.trailing, 4)
                    .frame(height: 36)
                    .background(cardBg, in: Capsule())
                    .overlay(Capsule().strokeBorder(sepCol, lineWidth: 0.5))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
            .background(
                isCompactDarkOverlay ? Color.black.opacity(0.86) : theme.surface.opacity(0.76),
                in: RoundedRectangle(cornerRadius: isCompactDarkOverlay ? 0 : 14, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: isCompactDarkOverlay ? 0 : 14, style: .continuous)
                    .strokeBorder(sepCol, lineWidth: isCompactDarkOverlay ? 0 : 0.6)
            )
        }
        .confirmationDialog(
            AppStrings.t("Hapus semua Live Chat-mu di tayangan ini?", en: "Delete all your live chats for this episode?"),
            isPresented: $showClearMineConfirm,
            titleVisibility: .visible
        ) {
            Button(AppStrings.t("Hapus Live Chat-ku (Komentar Tetap Aman)", en: "Delete My Live Chats (Comments Stay)"), role: .destructive) {
                cinema.clearMyDanmakuForCurrentEpisode()
            }
            Button(AppStrings.t("Batal", en: "Cancel"), role: .cancel) {}
        }
    }

    private func liveChatRow(
        _ dm: CinemaDanmakuRow,
        isMine: Bool,
        colorSeed: UInt64,
        subOff: Double,
        showTs: Bool,
        ink: Color,
        sub: Color,
        muted: Color
    ) -> some View {
        let prof = dm.resolvedProfile
        let hue = CinemaLiveChatEngine.pastelHueFraction(for: dm.profile, seed: colorSeed)
        let pastel = Color(hue: hue, saturation: 0.42, brightness: 0.96)
        let effSec = dm.effectiveVideoSec(subOffset: subOff)
        let tsText = CinemaWatchStore.formatTimestamp(effSec)

        return HStack(alignment: .top, spacing: 8) {
            CinemaMiniChibiBadge(
                profile: prof,
                mood: MoodExpression(rawValue: dm.mood) ?? .bahagia,
                size: 24,
                ringColor: pastel
            )

            VStack(alignment: .leading, spacing: 2) {
                if let rp = dm.replyToProfile, !rp.isEmpty {
                    let rHue = CinemaLiveChatEngine.pastelHueFraction(for: rp, seed: colorSeed)
                    let rPastel = Color(hue: rHue, saturation: 0.42, brightness: 0.96)
                    HStack(spacing: 4) {
                        Image(systemName: "arrowshape.turn.up.left")
                            .font(.system(size: 9))
                            .foregroundStyle(muted)
                        Text("@\(rp)")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(rPastel)
                        if let prev = dm.replyPreview, !prev.isEmpty {
                            Text(prev)
                                .font(.system(size: 10.5))
                                .foregroundStyle(muted)
                                .lineLimit(1)
                        }
                    }
                }

                HStack(spacing: 5) {
                    if showTs {
                        Button {
                            Haptics.selection()
                            cinema.seekTo(seconds: effSec)
                            cinema.showToast(AppStrings.t("Ikuti scene \(tsText)", en: "Jumped to \(tsText)"))
                        } label: {
                            Text(tsText)
                                .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                                .foregroundStyle(theme.accent)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(theme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }

                    Text(prof.rawValue)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(pastel)

                    if isMine {
                        Text(AppStrings.t("Kamu", en: "You"))
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(theme.accent)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(theme.accent.opacity(0.16), in: Capsule())
                    }
                    if dm.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 9.5))
                            .foregroundStyle(theme.accent)
                    }
                }

                Text(dm.body)
                    .font(.system(size: 12.5))
                    .foregroundStyle(ink)
                    .lineSpacing(1.5)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 4)

            Menu {
                Button {
                    Haptics.selection()
                    cinema.liveChatReplyTarget = dm
                    isComposerFocused = true
                } label: {
                    Label(AppStrings.t("Balas (@\(prof.rawValue))", en: "Reply (@\(prof.rawValue))"), systemImage: "arrowshape.turn.up.left")
                }
                Button {
                    Haptics.selection()
                    cinema.seekTo(seconds: effSec)
                    cinema.showToast(AppStrings.t("Ikuti scene \(tsText)", en: "Jumped to \(tsText)"))
                } label: {
                    Label(AppStrings.t("Ikuti Scene (\(tsText))", en: "Jump to Scene (\(tsText))"), systemImage: "clock")
                }
                Button {
                    cinema.toggleDanmakuPin(dm)
                } label: {
                    Label(
                        dm.isPinned ? AppStrings.t("Lepas Sematan", en: "Unpin") : AppStrings.t("Sematkan Momen", en: "Pin Moment"),
                        systemImage: dm.isPinned ? "pin.slash" : "pin"
                    )
                }
                Button {
                    Haptics.selection()
                    cinema.sendDanmakuToComments(dm)
                } label: {
                    Label(AppStrings.t("Kirim ke Komentar", en: "Send to Comments"), systemImage: "text.bubble")
                }
                Button {
                    UIPasteboard.general.string = dm.body
                    cinema.showToast(AppStrings.t("Teks disalin", en: "Copied"))
                } label: {
                    Label(AppStrings.t("Salin Teks", en: "Copy Text"), systemImage: "doc.on.doc")
                }
                Button(role: .destructive) {
                    cinema.deleteDanmaku(dm)
                } label: {
                    Label(AppStrings.t("Hapus Live Chat", en: "Delete Live Chat"), systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 12))
                    .foregroundStyle(sub)
                    .frame(width: 26, height: 26)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 6)
        .background(isMine ? theme.accent.opacity(0.08) : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contextMenu {
            Button {
                cinema.liveChatReplyTarget = dm
                isComposerFocused = true
            } label: {
                Label(AppStrings.t("Balas (@\(prof.rawValue))", en: "Reply (@\(prof.rawValue))"), systemImage: "arrowshape.turn.up.left")
            }
            Button {
                cinema.seekTo(seconds: effSec)
                cinema.showToast(AppStrings.t("Ikuti scene \(tsText)", en: "Jumped to \(tsText)"))
            } label: {
                Label(AppStrings.t("Ikuti Scene (\(tsText))", en: "Jump to Scene (\(tsText))"), systemImage: "clock")
            }
            Button { cinema.toggleDanmakuPin(dm) } label: {
                Label(dm.isPinned ? AppStrings.t("Lepas Sematan", en: "Unpin") : AppStrings.t("Sematkan Momen", en: "Pin Moment"), systemImage: dm.isPinned ? "pin.slash" : "pin")
            }
            Button { cinema.sendDanmakuToComments(dm) } label: {
                Label(AppStrings.t("Kirim ke Komentar", en: "Send to Comments"), systemImage: "text.bubble")
            }
            Button(role: .destructive) { cinema.deleteDanmaku(dm) } label: {
                Label(AppStrings.t("Hapus Live Chat", en: "Delete Live Chat"), systemImage: "trash")
            }
        }
    }

    private func submitLiveChat() {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        Haptics.selection()
        draft = ""
        isComposerFocused = false
        let mood = store.latestMood(for: store.activeProfile)
        cinema.sendDanmaku(body: trimmed, mood: mood.rawValue, alsoSendToComments: alsoSendToComments)
    }
}

// MARK: - Inline Timestamped Danmaku Composer Bar (Portrait Watch Page when not on Live Chat tab)

struct CinemaDanmakuInlineComposerBar: View {
    @Environment(AppStore.self) private var store
    @State private var draft: String = ""
    private var cinema: CinemaWatchStore { CinemaWatchStore.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        HStack(spacing: 8) {
            Button {
                Haptics.selection()
                cinema.toggleLiveChatEnabled()
            } label: {
                Image(systemName: cinema.liveChatEnabled ? "captions.bubble.fill" : "captions.bubble")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(cinema.liveChatEnabled ? theme.accent : theme.mutedInk)
                    .frame(width: 34, height: 34)
                    .background(theme.surface, in: Circle())
                    .overlay(Circle().strokeBorder(cinema.liveChatEnabled ? theme.accent.opacity(0.45) : theme.separator, lineWidth: 0.5))
            }
            .buttonStyle(CinemaQuietPressStyle(scale: 0.94))
            .accessibilityLabel(cinema.liveChatEnabled ? AppStrings.t("Matikan Live Chat", en: "Disable Live Chat") : AppStrings.t("Nyalakan Live Chat", en: "Enable Live Chat"))

            HStack(spacing: 6) {
                CinemaMiniChibiBadge(
                    profile: store.activeProfile,
                    mood: store.latestMood(for: store.activeProfile),
                    size: 20,
                    ringColor: theme.accent
                )
                TextField(
                    AppStrings.t("Kirim live chat di \(CinemaWatchStore.formatTimestamp(cinema.localPositionSec))...", en: "Live chat at \(CinemaWatchStore.formatTimestamp(cinema.localPositionSec))..."),
                    text: $draft
                )
                .font(.system(size: 13))
                .foregroundStyle(theme.ink)
                .submitLabel(.send)
                .onSubmit { sendNow() }
            }
            .padding(.horizontal, 10)
            .frame(height: 36)
            .background(theme.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(theme.separator, lineWidth: 0.5))

            Button { sendNow() } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.accentInk)
                    .frame(width: 34, height: 34)
                    .background(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? theme.surface2 : theme.accent, in: Circle())
            }
            .buttonStyle(CinemaQuietPressStyle(scale: 0.92))
            .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private func sendNow() {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        Haptics.selection()
        draft = ""
        let mood = store.latestMood(for: store.activeProfile)
        cinema.sendDanmaku(body: trimmed, mood: mood.rawValue)
    }
}
