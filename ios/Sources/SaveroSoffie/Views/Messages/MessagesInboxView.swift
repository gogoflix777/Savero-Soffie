import SwiftUI

// MARK: - Tab 1: Ultra-Clean Messages Inbox (3-Avatar Row: [My Chibi] | [Mimo Center] | [Partner Chibi] + Instagram Notes & Music + Today's Instant Badge)

private enum InboxActiveSheet: Identifiable {
    case myNoteComposer
    case partnerNote(CoupleNoteRecord)
    case instantViewer(CoupleProfile)
    case instantComposer
    case instantAlbum
    case callHistory

    var id: String {
        switch self {
        case .myNoteComposer: return "note-composer"
        case .partnerNote(let n): return "partner-note-\(n.profile)"
        case .instantViewer(let p): return "instant-\(p.rawValue)"
        case .instantComposer: return "instant-composer"
        case .instantAlbum: return "instant-album"
        case .callHistory: return "call-history"
        }
    }
}

struct MessagesInboxView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.isSceneTimelineActive) private var isTimelineActive

    let onOpenTheme: () -> Void
    let onOpenMimoBrain: () -> Void
    let onOpenSettings: () -> Void

    @State private var activeSheet: InboxActiveSheet?

    private var theme: ThemeEngine { ThemeEngine.shared }

    private var lastPartnerPreview: String {
        if let last = store.chat.lastVisibleMessage(for: .partner) {
            let snippet = last.previewSnippet
            if !snippet.isEmpty { return snippet }
        }
        return AppStrings.t("Belum ada pesan", en: "No messages yet")
    }

    private var lastMimoPreview: String {
        if let last = store.chat.lastVisibleMessage(for: .mimo) {
            let snippet = last.previewSnippet
            if !snippet.isEmpty { return snippet }
        }
        return AppStrings.t("Asisten pribadi & penasihat berdua", en: "Personal assistant & advisor")
    }

    private var lastPartnerTime: String {
        guard let last = store.chat.lastVisibleMessage(for: .partner) else { return "" }
        return Self.timeLabel(last.createdDate)
    }

    private var lastMimoTime: String {
        guard let last = store.chat.lastVisibleMessage(for: .mimo) else { return "" }
        return Self.timeLabel(last.createdDate)
    }

    var body: some View {
        let _ = theme.palette
        ZStack {
            theme.canvas
                .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    // Unified Tab Header: Left 26pt Semibold Title | Right 36pt Glass Action Pills
                    HStack(spacing: 8) {
                        Text(AppStrings.tabMessages)
                            .font(.system(size: 26, weight: .semibold))
                            .tracking(-0.35)
                            .foregroundStyle(theme.ink)

                        Spacer()

                        // 1-Tap Small Phone Icon -> Recent Calls History (Semua | Tak Terjawab)
                        Button {
                            Haptics.tap()
                            activeSheet = .callHistory
                        } label: {
                            Image(systemName: "phone")
                                .font(.system(size: 14.5, weight: .medium))
                                .foregroundStyle(theme.ink)
                                .frame(width: 36, height: 36)
                                .liquidGlassPill(interactive: true)
                        }
                        .buttonStyle(GelatinousPressStyle(scale: 0.94))
                        .accessibilityLabel(AppStrings.t("Riwayat Panggilan", en: "Call History"))

                        // 1-Tap Spinning Mini-Vinyl Music Shortcut (Pauses automatically when tab is hidden!)
                        let musicEngine = MusicPlayerEngine.shared
                        Button {
                            Haptics.tap()
                            if musicEngine.isPlaying && musicEngine.hasActiveTrack {
                                musicEngine.isFullPlayerPresented = true
                            } else {
                                withAnimation(GraviMotion.ui) {
                                    store.openMusicTab()
                                }
                            }
                        } label: {
                            ZStack(alignment: .topTrailing) {
                                TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: !(musicEngine.isPlaying && isTimelineActive))) { timeline in
                                    let spin = musicEngine.isPlaying
                                        ? timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 6.0) * 60.0
                                        : 0.0
                                    ZStack {
                                        if let track = musicEngine.currentTrack, let u = track.resolvedArtworkURL {
                                            CachedRemoteImage(url: u, maxPixelSize: 96) { img in
                                                img.resizable().scaledToFill()
                                            } placeholder: {
                                                Image(systemName: "music.note")
                                                    .font(.system(size: 14, weight: .medium))
                                                    .foregroundStyle(theme.ink)
                                            }
                                            .frame(width: 24, height: 24)
                                            .clipShape(Circle())
                                            .overlay(Circle().strokeBorder(Color.black.opacity(0.45), lineWidth: 2))
                                            .overlay(Circle().fill(theme.canvas).frame(width: 5, height: 5))
                                            .rotationEffect(.degrees(spin))
                                        } else {
                                            Image(systemName: "music.note")
                                                .font(.system(size: 15, weight: .medium))
                                                .foregroundStyle(theme.ink)
                                        }
                                    }
                                    .frame(width: 36, height: 36)
                                    .liquidGlassPill(interactive: true)
                                }

                                if musicEngine.isPlaying || musicEngine.isJamActive {
                                    Circle()
                                        .fill(musicEngine.isJamActive ? SemanticPalette.success : ThemeEngine.shared.accent)
                                        .frame(width: 8, height: 8)
                                        .overlay(Circle().strokeBorder(theme.canvas, lineWidth: 1.5))
                                        .offset(x: 1, y: -1)
                                }
                            }
                        }
                        .buttonStyle(GelatinousPressStyle(scale: 0.94))
                        .accessibilityLabel(AppStrings.t("Musik Kita", en: "Our Music"))

                        Button {
                            Haptics.tap()
                            onOpenTheme()
                        } label: {
                            Image(systemName: "paintpalette")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(theme.ink)
                                .frame(width: 36, height: 36)
                                .liquidGlassPill(interactive: true)
                        }
                        .buttonStyle(GelatinousPressStyle(scale: 0.94))
                        .accessibilityLabel(AppStrings.theme)

                        Button {
                            Haptics.tap()
                            onOpenSettings()
                        } label: {
                            Image(systemName: "gearshape")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(theme.ink)
                                .frame(width: 36, height: 36)
                                .liquidGlassPill(interactive: true)
                        }
                        .buttonStyle(GelatinousPressStyle(scale: 0.94))
                        .accessibilityLabel(AppStrings.t("Pengaturan", en: "Settings"))
                    }
                    .padding(.top, 8)
                    .padding(.bottom, 12)

                    // 3-Avatar Instagram-Style Top Row: [My Chibi] | [Mimo Center] | [Partner Chibi]
                    HStack(alignment: .top, spacing: 12) {
                        myAvatarTile
                            .frame(maxWidth: .infinity)
                        mimoCenterTile
                            .frame(maxWidth: .infinity)
                        partnerAvatarTile
                            .frame(maxWidth: .infinity)
                    }
                    .padding(.top, 4)
                    .padding(.bottom, 12)

                    // Live Couple Distance & Proximity Bridge Strip (Tap -> Opens Peta Tab!)
                    coupleDistanceBridgeStrip
                        .padding(.bottom, 12)

                    // Compact Morning Briefing Banner (06:30 WIB Auto Card or Morning 1-Tap Request!)
                    inboxMorningBriefingSection

                    // Live Partner Listening Banner (Only visible when partner is playing music -> 1-tap Listen Together!)
                    if let pListen = MusicPlayerEngine.shared.partnerListening,
                       let pTrack = pListen.track,
                       pListen.isPlaying {
                        Button {
                            Haptics.medium()
                            MusicPlayerEngine.shared.joinPartnerListening()
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "waveform")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(ThemeEngine.shared.accent)
                                Text("\(store.partnerDisplayName) · \(pTrack.title)")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(theme.ink)
                                    .lineLimit(1)
                                Spacer()
                                Text(AppStrings.t("Ikut Dengar", en: "Listen"))
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(theme.accentInk)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(ThemeEngine.shared.accent, in: Capsule())
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(ThemeEngine.shared.accent.opacity(0.35), lineWidth: 0.7))
                        }
                        .buttonStyle(GelatinousPressStyle(scale: 0.97))
                        .padding(.bottom, 12)
                    }

                    // Clear Visual Separation: Section Header + Grouped Conversation Card
                    Text(AppStrings.t("Percakapan", en: "Conversations"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(theme.secondaryInk)
                        .padding(.leading, 4)
                        .padding(.top, 4)
                        .padding(.bottom, 8)

                    VStack(spacing: 0) {
                        partnerConversationRow
                        conversationDivider
                            .padding(.leading, 76)
                        mimoConversationRow
                    }
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(theme.separator.opacity(0.60), lineWidth: 0.6)
                    )
                }
                .padding(.horizontal, 16)
                .tabContentBottomInset()
            }
            .scrollIndicators(.hidden)
            .scrollEdgeSoftEffect(.bottom)
            .refreshable {
                await store.refreshMimoOSData()
            }
        }
        .sheet(item: $activeSheet) { sheet in
            Group {
                switch sheet {
                case .myNoteComposer:
                    NoteComposerSheetView {
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(150))
                            activeSheet = .instantComposer
                        }
                    }
                    .environment(store)
                case .partnerNote(let note):
                    PartnerNoteViewerSheet(author: store.activeProfile.partner, note: note) {
                        store.activeChatThread = .partner
                    }
                    .environment(store)
                case .instantViewer(let profile):
                    InstantViewerSheet(
                        profile: profile,
                        onOpenComposer: {
                            Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(150))
                                activeSheet = .instantComposer
                            }
                        },
                        onOpenAlbum: {
                            Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(150))
                                activeSheet = .instantAlbum
                            }
                        }
                    )
                    .environment(store)
                case .instantComposer:
                    InstantComposerSheet().environment(store)
                case .instantAlbum:
                    InstantAlbumSheet().environment(store)
                case .callHistory:
                    CallHistorySheetView().environment(store)
                }
            }
            .applyAppTheme()
        }
        .onAppear {
            if let target = store.deepLinkInstantProfile {
                store.deepLinkInstantProfile = nil
                activeSheet = .instantViewer(target)
            }
        }
        .onChange(of: store.deepLinkInstantProfile) { _, target in
            if let target {
                store.deepLinkInstantProfile = nil
                activeSheet = .instantViewer(target)
            }
        }
    }

    // MARK: - 3-Avatar Row: My Chibi (Left) | Mimo (Center) | Partner Chibi (Right)

    private var myAvatarTile: some View {
        let myProfile = store.activeProfile
        let myNote = store.coupleNotes[myProfile]
        let myTodayInstant = store.todayInstant(for: myProfile)
        let myLocation = store.resolvedLocationLabel(for: myProfile)

        return VStack(spacing: 6) {
            ZStack(alignment: .top) {
                // Avatar Circle + Upgraded Polaroid Mini Instant Badge (or 1-Tap Camera + Badge!)
                ZStack(alignment: .bottomTrailing) {
                    Button {
                        Haptics.tap()
                        if myTodayInstant != nil {
                            activeSheet = .instantViewer(myProfile)
                        } else {
                            activeSheet = .myNoteComposer
                        }
                    } label: {
                        Circle()
                            .fill(theme.surface)
                            .frame(width: 76, height: 76)
                            .overlay {
                                AnimatedChibiView(
                                    profile: myProfile,
                                    mood: store.latestMood(for: myProfile),
                                    size: 68,
                                    interactive: false
                                )
                            }
                            .overlay(
                                Circle().strokeBorder(
                                    myTodayInstant != nil
                                        ? LinearGradient(colors: [theme.accent, ThemeEngine.shared.accent], startPoint: .topLeading, endPoint: .bottomTrailing)
                                        : LinearGradient(colors: [theme.separator.opacity(0.6), theme.separator.opacity(0.4)], startPoint: .top, endPoint: .bottom),
                                    lineWidth: myTodayInstant != nil ? 2.2 : 0.8
                                )
                            )
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.94))

                    if let instant = myTodayInstant, let url = instant.photoURL {
                        Button {
                            Haptics.tap()
                            activeSheet = .instantViewer(myProfile)
                        } label: {
                            todayInstantMiniBadge(url: url, thumbURL: instant.thumbURL, thumbHash: instant.thumbHash, isPartner: false)
                        }
                        .buttonStyle(GelatinousPressStyle(scale: 0.88))
                        .offset(x: 6, y: 5)
                    } else {
                        Button {
                            Haptics.tap()
                            activeSheet = .instantComposer
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(theme.accent)
                                    .frame(width: 24, height: 24)
                                Image(systemName: "camera.fill")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundStyle(theme.accentInk)
                            }
                            .overlay(Circle().strokeBorder(theme.canvas, lineWidth: 2.2))
                            .shadow(color: .black.opacity(0.20), radius: 4, y: 2)
                        }
                        .buttonStyle(GelatinousPressStyle(scale: 0.86))
                        .offset(x: 3, y: 3)
                    }
                }
                .padding(.top, 26)

                // Floating Instagram Thought-Bubble Note above Avatar
                Button {
                    Haptics.tap()
                    activeSheet = .myNoteComposer
                } label: {
                    noteBubblePill(
                        note: myNote,
                        placeholder: AppStrings.t("Catatan...", en: "Note...")
                    )
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.92))
            }

            VStack(spacing: 2) {
                Text(myProfile.rawValue)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(theme.ink)
                    .lineLimit(1)

                avatarLocationMicroTag(label: myLocation, isPaused: false)
            }
        }
    }

    private var mimoCenterTile: some View {
        Button {
            Haptics.tap()
            store.activeChatThread = .mimo
        } label: {
            VStack(spacing: 6) {
                ZStack(alignment: .bottom) {
                    Circle()
                        .fill(theme.surface)
                        .frame(width: 78, height: 78)
                        .overlay {
                            MimoBlobView(mode: .mini, size: 60)
                        }
                        .overlay(
                            Circle().strokeBorder(
                                store.isDreaming ? theme.accent.opacity(0.8) : theme.separator.opacity(0.55),
                                lineWidth: store.isDreaming ? 1.8 : 0.8
                            )
                        )

                    Text(store.isDreaming ? AppStrings.t("Mimpi...", en: "Dreaming...") : AppStrings.active)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(store.isDreaming ? theme.accent : theme.secondaryInk)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(theme.canvas, in: Capsule())
                        .overlay(Capsule().strokeBorder(theme.separator, lineWidth: 0.5))
                        .offset(y: 4)
                }
                .padding(.top, 26)

                VStack(spacing: 2) {
                    Text("Mimo")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(theme.ink)
                        .lineLimit(1)

                    Text(AppStrings.t("Asisten AI", en: "AI Assistant"))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(theme.mutedInk)
                        .lineLimit(1)
                }
            }
        }
        .buttonStyle(GelatinousPressStyle(scale: 0.94))
        .contextMenu {
            Button {
                Haptics.medium()
                onOpenMimoBrain()
            } label: {
                Label(AppStrings.t("Otak & Memori Mimo", en: "Mimo Brain & Memory"), systemImage: "sparkles")
            }

            Button {
                Haptics.tap()
                Task { await store.runMimoDream(force: true) }
            } label: {
                Label(AppStrings.t("Jalankan Dreaming Sekarang", en: "Run Dreaming Now"), systemImage: "moon.stars.fill")
            }

            Button {
                Haptics.tap()
                onOpenTheme()
            } label: {
                Label(AppStrings.t("Kustomisasi Avatar Mimo", en: "Customize Mimo Avatar"), systemImage: "paintpalette")
            }
        }
    }

    private var partnerAvatarTile: some View {
        let partner = store.activeProfile.partner
        let partnerNote = store.coupleNotes[partner]
        let partnerTodayInstant = store.todayInstant(for: partner)
        let partnerLocRec = store.liveLocations[partner]
        let isPaused = partnerLocRec == nil || partnerLocRec?.ghostMode == true
        let partnerLocation = store.resolvedLocationLabel(for: partner)

        return VStack(spacing: 6) {
            ZStack(alignment: .top) {
                ZStack(alignment: .bottomTrailing) {
                    Button {
                        Haptics.tap()
                        store.activeChatThread = .partner
                    } label: {
                        Circle()
                            .fill(theme.surface)
                            .frame(width: 76, height: 76)
                            .overlay {
                                AnimatedChibiView(
                                    profile: partner,
                                    mood: store.latestMood(for: partner),
                                    size: 68,
                                    interactive: false
                                )
                            }
                            .overlay(
                                Circle().strokeBorder(
                                    partnerTodayInstant != nil
                                        ? LinearGradient(colors: [ThemeEngine.shared.accent, ThemeEngine.shared.secondaryAccent], startPoint: .topLeading, endPoint: .bottomTrailing)
                                        : LinearGradient(colors: [theme.separator.opacity(0.6), theme.separator.opacity(0.4)], startPoint: .top, endPoint: .bottom),
                                    lineWidth: partnerTodayInstant != nil ? 2.4 : 0.8
                                )
                            )
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.94))

                    // Bottom-Right Upgraded Polaroid Mini Instant Badge -> Tap views Instant & Replies to Chat!
                    if let instant = partnerTodayInstant, let url = instant.photoURL {
                        Button {
                            Haptics.tap()
                            activeSheet = .instantViewer(partner)
                        } label: {
                            todayInstantMiniBadge(url: url, thumbURL: instant.thumbURL, thumbHash: instant.thumbHash, isPartner: true)
                        }
                        .buttonStyle(GelatinousPressStyle(scale: 0.88))
                        .offset(x: 6, y: 5)
                    }
                }
                .padding(.top, 26)

                // Above Avatar: Dedicated strictly to Partner's IG Note / Music (never collides with location!)
                if let partnerNote, partnerNote.hasContent {
                    Button {
                        Haptics.tap()
                        activeSheet = .partnerNote(partnerNote)
                    } label: {
                        noteBubblePill(note: partnerNote, placeholder: "")
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.92))
                } else {
                    // Subtle mood pill when no note is active
                    let partnerMood = store.latestMood(for: partner)
                    Text(partnerMood.label)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(theme.secondaryInk)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(theme.surface, in: Capsule())
                        .overlay(Capsule().strokeBorder(theme.separator, lineWidth: 0.5))
                        .offset(y: 4)
                }
            }

            VStack(spacing: 2) {
                Text(store.partnerDisplayName)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(theme.ink)
                    .lineLimit(1)

                avatarLocationMicroTag(label: partnerLocation, isPaused: isPaused)
            }
        }
    }

    private func avatarLocationMicroTag(label: String, isPaused: Bool) -> some View {
        HStack(spacing: 2.5) {
            Image(systemName: isPaused ? "location.slash.fill" : "location.fill")
                .font(.system(size: 8.5, weight: .semibold))
                .foregroundStyle(isPaused ? theme.mutedInk : theme.accent)
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(isPaused ? theme.mutedInk : theme.secondaryInk)
                .lineLimit(1)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
    }

    private var coupleDistanceBridgeStrip: some View {
        Button {
            Haptics.tap()
            store.mapModeIndex = 0
            store.selectedTab = .peta
        } label: {
            HStack(spacing: 8) {
                if store.isCoupleNearbyNow {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(ThemeEngine.shared.accent)

                    Text(AppStrings.t(
                        "Sedang bersama di \(store.resolvedLocationLabel(for: store.activeProfile))",
                        en: "Together at \(store.resolvedLocationLabel(for: store.activeProfile))"
                    ))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.ink)
                    .lineLimit(1)
                } else if let metric = store.coupleDistanceAndEtaText {
                    Image(systemName: "point.topleft.down.to.point.bottomright.curvepath.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.accent)

                    Text("\(metric.distance) · ~\(metric.etaMinutes) \(AppStrings.t("mnt", en: "min"))")
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(theme.ink)
                        .lineLimit(1)

                    Text("·")
                        .foregroundStyle(theme.mutedInk)

                    Text(store.resolvedLocationLabel(for: store.activeProfile.partner))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(theme.secondaryInk)
                        .lineLimit(1)
                } else {
                    Image(systemName: "map.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.mutedInk)

                    Text(AppStrings.t("Posisi kamu: \(store.resolvedLocationLabel(for: store.activeProfile)) · Lokasi \(store.partnerDisplayName) terjeda", en: "You: \(store.resolvedLocationLabel(for: store.activeProfile)) · \(store.partnerDisplayName) paused"))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(theme.secondaryInk)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(theme.mutedInk)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                store.isCoupleNearbyNow
                    ? theme.accent.opacity(theme.isLight ? 0.10 : 0.18)
                    : theme.surface,
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(
                    store.isCoupleNearbyNow ? ThemeEngine.shared.accent.opacity(0.36) : theme.separator.opacity(0.65),
                    lineWidth: 0.6
                )
            )
        }
        .buttonStyle(GelatinousPressStyle(scale: 0.97))
    }

    private func noteBubblePill(note: CoupleNoteRecord?, placeholder: String) -> some View {
        let hasActive = note?.hasContent == true
        return VStack(spacing: 1.5) {
            HStack(spacing: 4) {
                if hasActive, note?.hasMusic == true {
                    Image(systemName: "music.note")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(theme.accent)
                }
                let text: String = {
                    if let n = note, n.hasContent {
                        if !n.noteText.isEmpty { return n.noteText }
                        if let song = n.musicTitle { return song }
                    }
                    return placeholder
                }()
                Text(text)
                    .font(.system(size: 10.5, weight: hasActive ? .semibold : .regular))
                    .foregroundStyle(hasActive ? theme.ink : theme.mutedInk)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .frame(minWidth: 68, maxWidth: 108)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(theme.separator, lineWidth: 0.5))
            .shadow(color: .black.opacity(theme.isLight ? 0.08 : 0.24), radius: 5, y: 2)

            Circle()
                .fill(theme.surface)
                .frame(width: 6, height: 6)
                .overlay(Circle().strokeBorder(theme.separator, lineWidth: 0.4))
                .offset(x: -10)
        }
    }

    private func todayInstantMiniBadge(url: URL, thumbURL: URL? = nil, thumbHash: String? = nil, isPartner: Bool) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(theme.canvas)
                .frame(width: 34, height: 34)

            CachedRemoteImage(
                url: url,
                thumbURL: thumbURL,
                maxPixelSize: 160,
                thumbHash: thumbHash
            ) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                theme.surface2
            }
            .frame(width: 28, height: 28)
            .clipShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                    .strokeBorder(
                        isPartner
                            ? LinearGradient(colors: [ThemeEngine.shared.accent, ThemeEngine.shared.secondaryAccent], startPoint: .topLeading, endPoint: .bottomTrailing)
                            : LinearGradient(colors: [.white.opacity(0.65), theme.accent.opacity(0.45)], startPoint: .top, endPoint: .bottom),
                        lineWidth: isPartner ? 1.5 : 0.9
                    )
            )
        }
        .rotationEffect(.degrees(isPartner ? 4 : -4))
        .shadow(color: (isPartner ? ThemeEngine.shared.accent : Color.black).opacity(0.28), radius: 5, y: 2)
    }

    // MARK: - Conversation Rows (Direct NavigationStack Push — Zero Freeze!)

    private var partnerConversationRow: some View {
        Button {
            Haptics.tap()
            store.activeChatThread = .partner
        } label: {
            HStack(spacing: 12) {
                Circle()
                    .fill(theme.surface)
                    .frame(width: 50, height: 50)
                    .overlay {
                        AnimatedChibiView(
                            profile: store.activeProfile.partner,
                            mood: store.latestMood(for: store.activeProfile.partner),
                            size: 46,
                            interactive: false
                        )
                    }

                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(store.partnerDisplayName)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(theme.ink)
                            .lineLimit(1)
                        Spacer()
                        if !lastPartnerTime.isEmpty {
                            Text(lastPartnerTime)
                                .font(.system(size: 12.5).monospacedDigit())
                                .foregroundStyle(theme.mutedInk)
                        }
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(theme.mutedInk.opacity(0.7))
                    }

                    Text(lastPartnerPreview)
                        .font(.system(size: 14))
                        .foregroundStyle(theme.secondaryInk)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var mimoConversationRow: some View {
        Button {
            Haptics.tap()
            store.activeChatThread = .mimo
        } label: {
            HStack(spacing: 12) {
                Circle()
                    .fill(theme.canvas.opacity(0.75))
                    .frame(width: 50, height: 50)
                    .overlay {
                        MimoBlobView(mode: .mini, size: 42)
                    }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("Mimo")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(theme.ink)
                        Text(AppStrings.t("Asisten", en: "Assistant"))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(theme.accent)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2)
                            .background(theme.accent.opacity(0.12), in: Capsule())
                        Spacer()
                        if !lastMimoTime.isEmpty {
                            Text(lastMimoTime)
                                .font(.system(size: 12.5).monospacedDigit())
                                .foregroundStyle(theme.mutedInk)
                        }
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(theme.mutedInk.opacity(0.7))
                    }

                    Text(lastMimoPreview)
                        .font(.system(size: 14))
                        .foregroundStyle(theme.secondaryInk)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var conversationDivider: some View {
        Rectangle()
            .fill(theme.separator)
            .frame(height: 0.5)
    }

    private var isJakartaMorningWindow: Bool {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Jakarta") ?? .current
        let hour = cal.component(.hour, from: Date())
        return hour >= 5 && hour <= 11
    }

    @ViewBuilder
    private var inboxMorningBriefingSection: some View {
        if store.shouldShowInboxMorningBriefingCard, let msg = store.todayMorningBriefing, let card = msg.cardJson {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 7) {
                    Image(systemName: "sun.horizon.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(SemanticPalette.warning)
                    Text(card.kickerLeft)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(theme.secondaryInk)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if let chip = card.kickerRight, !chip.isEmpty {
                        Text(chip)
                            .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(theme.accent)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(theme.accent.opacity(0.12), in: Capsule())
                    }
                    Button {
                        Haptics.tap()
                        withAnimation(GraviMotion.ui) {
                            store.dismissTodayMorningBriefingCard()
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(theme.mutedInk)
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    Haptics.tap()
                    store.activeChatThread = .mimo
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(msg.body)
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(theme.ink)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        HStack(spacing: 4) {
                            Text(AppStrings.t("Baca selengkapnya di Chat Mimo", en: "Read full briefing in Mimo"))
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(theme.accent)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(theme.accent)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(12)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(theme.separator.opacity(0.60), lineWidth: 0.6))
            .padding(.bottom, 12)
            .transition(.opacity.combined(with: .move(edge: .top)))
        } else if isJakartaMorningWindow && store.todayMorningBriefing == nil {
            Button {
                Haptics.tap()
                Task { await store.triggerMorningBriefingNow(force: true) }
            } label: {
                HStack(spacing: 8) {
                    if store.isGeneratingBriefing {
                        ProgressView().scaleEffect(0.75)
                    } else {
                        Image(systemName: "sun.horizon.fill")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(SemanticPalette.warning)
                    }
                    Text(store.isGeneratingBriefing
                         ? AppStrings.t("Mimo sedang menyiapkan briefing pagi...", en: "Mimo is preparing your morning briefing...")
                         : AppStrings.t("Minta Briefing Pagi dari Mimo", en: "Get Today's Morning Briefing"))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(theme.ink)
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(theme.mutedInk)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(theme.separator.opacity(0.60), lineWidth: 0.6))
            }
            .buttonStyle(GelatinousPressStyle(scale: 0.97))
            .disabled(store.isGeneratingBriefing)
            .padding(.bottom, 12)
        }
    }

    private static let cachedTimeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.timeZone = TimeZone(identifier: "Asia/Jakarta")
        df.dateFormat = "HH:mm"
        return df
    }()

    private static func timeLabel(_ date: Date) -> String {
        cachedTimeFormatter.string(from: date)
    }
}
