import SwiftUI

// MARK: - Complete Contact Info Sheet (Free-Text Rename ONLY — Zero Hardcoded Presets + Voice/Video/Search + Media/Links/Docs + Starred + Chat Theme)

private enum ContactSubSheet: String, Identifiable {
    case mediaDocs
    case starred
    var id: String { rawValue }
}

struct ContactInfoSheetView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let thread: ChatThreadKind
    let onStartSearch: () -> Void
    let onOpenTheme: () -> Void
    let onJumpToMessage: (String) -> Void

    @State private var nameDraft = ""
    @State private var isEditingName = false
    @State private var activeSubSheet: ContactSubSheet?

    private var theme: ThemeEngine { ThemeEngine.shared }

    private var mediaDocsCount: Int {
        store.localChatPhotos(for: thread).count
            + store.galleryMemories.count
            + store.sharedLinks(for: thread).count
            + store.sharedDocuments(for: thread).count
    }

    private var starredCount: Int {
        store.starredMessages(for: thread).count
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // 1. Centered Animated Chibi + Pure Customizable Nickname (ZERO hardcoded preset chips!)
                    VStack(spacing: 8) {
                        AnimatedChibiView(
                            profile: store.activeProfile.partner,
                            mood: store.latestMood(for: store.activeProfile.partner),
                            size: 104,
                            showParticles: true
                        )

                        if isEditingName {
                            HStack(spacing: 8) {
                                TextField(AppStrings.t("Ketik nama panggilan...", en: "Type nickname..."), text: $nameDraft)
                                    .font(.system(size: 18, weight: .bold))
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 9)
                                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .foregroundStyle(theme.ink)
                                    .submitLabel(.done)
                                    .onSubmit { saveNickname() }

                                Button(AppStrings.save) { saveNickname() }
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(theme.accentInk)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 9)
                                    .background(theme.accent, in: Capsule())
                                    .disabled(nameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            }
                            .padding(.horizontal, 18)
                        } else {
                            Button {
                                Haptics.tap()
                                nameDraft = store.partnerDisplayName
                                withAnimation(GraviMotion.ui) { isEditingName = true }
                            } label: {
                                HStack(spacing: 6) {
                                    Text(store.partnerDisplayName)
                                        .font(.system(size: 24, weight: .bold))
                                        .foregroundStyle(theme.ink)
                                    Image(systemName: "pencil.circle.fill")
                                        .font(.system(size: 17))
                                        .foregroundStyle(theme.mutedInk)
                                }
                            }
                            .buttonStyle(.plain)
                        }

                        Text("\(store.activeProfile.partner.roleSubtitle) · \(store.latestMood(for: store.activeProfile.partner).label)")
                            .font(.system(size: 12.5))
                            .foregroundStyle(theme.secondaryInk)
                    }
                    .padding(.top, 6)

                    // 2. 3 Quick Action Tiles: Voice | Video | Search (Exact WhatsApp Style!)
                    HStack(spacing: 10) {
                        quickTile(icon: "phone.fill", title: AppStrings.t("Suara", en: "Voice")) {
                            dismiss()
                            store.activeCallIsVideo = false
                            store.activeCallPeer = .partner
                        }
                        quickTile(icon: "video.fill", title: "Video") {
                            dismiss()
                            store.activeCallIsVideo = true
                            store.activeCallPeer = .partner
                        }
                        quickTile(icon: "magnifyingglass", title: AppStrings.t("Cari", en: "Search")) {
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                                onStartSearch()
                            }
                        }
                    }

                    // 3. Media, Links & Docs + Starred + Chat Theme & Wallpaper
                    VStack(spacing: 0) {
                        infoRow(
                            icon: "photo.on.rectangle",
                            iconColor: theme.accent,
                            title: AppStrings.t("Media, tautan, dan dokumen", en: "Media, links and docs"),
                            trailing: "\(mediaDocsCount)"
                        ) { activeSubSheet = .mediaDocs }

                        rowDivider

                        infoRow(
                            icon: "star",
                            iconColor: SemanticPalette.warning,
                            title: AppStrings.t("Pesan berbintang", en: "Starred"),
                            trailing: starredCount == 0 ? AppStrings.t("Kosong", en: "None") : "\(starredCount)"
                        ) { activeSubSheet = .starred }

                        rowDivider

                        infoRow(
                            icon: "paintpalette",
                            iconColor: theme.accent,
                            title: AppStrings.t("Tema & Wallpaper chat", en: "Chat theme & wallpaper"),
                            trailing: theme.themeMode.label
                        ) {
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                                onOpenTheme()
                            }
                        }
                    }
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))

                    // 4. Live Location, Streak & Heart Pulse
                    VStack(spacing: 0) {
                        infoRow(
                            icon: "location.fill",
                            iconColor: SemanticPalette.success,
                            title: AppStrings.t("Posisi Live (Find My)", en: "Live Location (Find My)"),
                            trailing: store.partnerDistanceText
                        ) {
                            dismiss()
                            store.activeChatThread = nil
                            store.selectedTab = .peta
                            store.mapModeIndex = 0
                        }

                        rowDivider

                        HStack {
                            Image(systemName: "flame.fill")
                                .foregroundStyle(SemanticPalette.warning)
                                .frame(width: 24)
                            Text(AppStrings.t("Streak Berdua", en: "Couple Streak"))
                                .font(.system(size: 14.5))
                                .foregroundStyle(theme.ink)
                            Spacer()
                            Text("\(store.streakDays) \(AppStrings.days.lowercased())")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(SemanticPalette.warning)
                        }
                        .padding(.horizontal, 15)
                        .padding(.vertical, 13)

                        rowDivider

                        HStack {
                            Image(systemName: "heart.fill")
                                .foregroundStyle(theme.accent)
                                .frame(width: 24)
                            Text(AppStrings.t("Hati Hari Ini", en: "Heart Today"))
                                .font(.system(size: 14.5))
                                .foregroundStyle(theme.ink)
                            Spacer()
                            Text("\(Int(round(store.heartProgress[store.activeProfile] ?? 0)))%")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(theme.accent)
                        }
                        .padding(.horizontal, 15)
                        .padding(.vertical, 13)
                    }
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
                .padding(18)
            }
            .background(theme.canvas.ignoresSafeArea())
            .navigationTitle(AppStrings.t("Info Kontak", en: "Contact info"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(AppStrings.done) { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(theme.accent)
                }
            }
            .sheet(item: $activeSubSheet) { sub in
                Group {
                    switch sub {
                    case .mediaDocs:
                        ChatMediaDocsView(thread: thread).environment(store)
                    case .starred:
                        StarredMessagesSheetView(thread: thread) { msgId in
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                                onJumpToMessage(msgId)
                            }
                        }
                        .environment(store)
                    }
                }
                .applyAppTheme()
            }
        }
    }

    private func saveNickname() {
        let clean = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        withAnimation(GraviMotion.ui) { isEditingName = false }
        Task { await store.renamePartner(to: clean) }
    }

    private func quickTile(icon: String, title: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(theme.accent)
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(theme.ink)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(GelatinousPressStyle(scale: 0.94))
    }

    private func infoRow(icon: String, iconColor: Color, title: String, trailing: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(iconColor)
                    .frame(width: 24)
                Text(title)
                    .font(.system(size: 14.5, weight: .medium))
                    .foregroundStyle(theme.ink)
                Spacer()
                Text(trailing)
                    .font(.system(size: 13.5))
                    .foregroundStyle(theme.secondaryInk)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.mutedInk)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 13.5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(theme.separator)
            .frame(height: 0.5)
            .padding(.leading, 50)
    }
}
