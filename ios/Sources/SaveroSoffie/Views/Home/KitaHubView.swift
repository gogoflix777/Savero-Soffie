import SwiftUI

// MARK: - Tab 3: Kita / Us (Apple HIG Inset-Grouped Rhythm + Unified Counter + Chibi & Liquid Heart + Authentic Instant Memories Gallery)

private struct KitaPinGalleryPhoto: Identifiable, Sendable {
    let id: String
    let url: URL
    let title: String
    let subtitle: String
    let sortKey: String
}

private struct KitaInstantLightboxRequest: Identifiable {
    let id: String
    let items: [DailyCheckin]
    let initialIndex: Int
}

private enum KitaMemoryFilter: String, CaseIterable, Identifiable {
    case all
    case instant
    case chat
    case map

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: return AppStrings.t("Semua", en: "All")
        case .instant: return "Instant"
        case .chat: return "Chat"
        case .map: return AppStrings.t("Peta", en: "Map")
        }
    }
}

private enum KitaUnifiedMemoryTile: Identifiable {
    case chat(GalleryMemoryItem, dateLabel: String, sortKey: String)
    case instant(DailyCheckin, indexInInstants: Int, sortKey: String)
    case mapPin(KitaPinGalleryPhoto)

    var id: String {
        switch self {
        case .chat(let item, _, _): return "chat-\(item.id)"
        case .instant(let entry, _, _): return "instant-\(entry.id)"
        case .mapPin(let photo): return "pin-\(photo.id)"
        }
    }

    var sortKey: String {
        switch self {
        case .chat(_, _, let key): return key
        case .instant(_, _, let key): return key
        case .mapPin(let photo): return photo.sortKey
        }
    }
}

private enum KitaActiveSheet: Identifiable {
    case instantViewer(CoupleProfile)
    case instantComposer
    case instantAlbum
    case streak
    case romantic
    case galleryDetail(GalleryMemoryItem)
    case pinPhotoDetail(KitaPinGalleryPhoto)

    var id: String {
        switch self {
        case .instantViewer(let p): return "instant-\(p.rawValue)"
        case .instantComposer: return "composer"
        case .instantAlbum: return "album"
        case .streak: return "streak"
        case .romantic: return "romantic"
        case .galleryDetail(let item): return "gallery-\(item.id)"
        case .pinPhotoDetail(let photo): return "pinphoto-\(photo.id)"
        }
    }
}

struct KitaHubView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.isSceneTimelineActive) private var isTimelineActive

    let onOpenTheme: () -> Void
    let onOpenSettings: () -> Void
    let onOpenTrophies: () -> Void
    let onPlayCollision: () -> Void

    @State private var activeSheet: KitaActiveSheet?
    @State private var instantLightbox: KitaInstantLightboxRequest?
    @State private var memoryFilter: KitaMemoryFilter = .all

    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        ZStack {
            theme.canvas
                .ignoresSafeArea()

            VStack(spacing: 0) {
                // Apple HIG Single-Row Header (44x44pt Chrome Targets · Sole Home of Theme & Settings)
                HStack(spacing: AppSpacing.sm) {
                    Text(AppStrings.tabUs)
                        .font(AppType.screenTitle)
                        .tracking(-0.3)
                        .foregroundStyle(theme.ink)

                    Spacer()

                    AdaptiveChromeGroup(spacing: 6) {
                        HStack(spacing: 2) {
                            AppIconChromeButton(
                                systemName: "paintpalette",
                                accessibilityLabel: AppStrings.theme
                            ) {
                                onOpenTheme()
                            }

                            AppIconChromeButton(
                                systemName: "gearshape",
                                accessibilityLabel: AppStrings.t("Pengaturan", en: "Settings")
                            ) {
                                onOpenSettings()
                            }
                        }
                    }
                }
                .padding(.horizontal, AppSpacing.screenHorizontal)
                .padding(.top, AppSpacing.xs)
                .padding(.bottom, AppSpacing.sm)

                ScrollView {
                    VStack(alignment: .leading, spacing: AppSpacing.lg) {
                        // 1. Unified Apple Inset-Grouped Time Together Card (Zero Nested Metric Boxes!)
                        liveTimeTogetherCard

                        // 2. Centerpiece Moment: Hybrid 2.5D Chibi Stage + 60fps Liquid Heart + Calm Mood Selector
                        chibiAndHeartStageCard

                        // 3. Apple Settings-Rhythm Inset-Grouped Navigation List
                        groupedNavigationSection

                        // 4. Apple Photos-Style Memories Gallery (Instant -> Instant Viewer · Chat -> Date + Lightbox · Map -> Lightbox)
                        memoriesGallerySection
                    }
                    .padding(.horizontal, AppSpacing.screenHorizontal)
                    .padding(.top, AppSpacing.xs)
                    .tabContentBottomInset()
                }
                .scrollIndicators(.hidden)
                .scrollEdgeSoftEffect(.bottom)
                .refreshable {
                    await store.refreshBerandaData()
                }
            }
        }
        .sheet(item: $activeSheet) { sheet in
            Group {
                switch sheet {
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
                case .streak:
                    StreakInfoSheet().environment(store)
                case .romantic:
                    NavigationStack {
                        RomanticView()
                            .environment(store)
                            .toolbar {
                                ToolbarItem(placement: .topBarTrailing) {
                                    Button(AppStrings.done) { activeSheet = nil }
                                        .foregroundStyle(theme.accent)
                                }
                            }
                    }
                case .galleryDetail(let item):
                    let liveItem = store.galleryMemories.first(where: { $0.id == item.id }) ?? item
                    let dateStr = memoryDateDisplay(for: liveItem)
                    let locStr = liveItem.locationLabel?.trimmingCharacters(in: .whitespacesAndNewlines)
                    let subtitleParts = [
                        liveItem.savedBy,
                        dateStr.isEmpty ? nil : dateStr,
                        (locStr?.isEmpty == false ? locStr : "Semarang")
                    ].compactMap { $0 }
                    OriginalRatioPhotoLightbox(
                        url: liveItem.photoURL,
                        thumbURL: liveItem.thumbURL,
                        thumbHash: liveItem.thumbHash,
                        caption: liveItem.caption.isEmpty ? AppStrings.t("Kenangan Berdua", en: "Shared Memory") : liveItem.caption,
                        subtitle: subtitleParts.joined(separator: " · "),
                        story: liveItem.aiStory,
                        isSavedToMemory: nil,
                        onToggleSaveMemory: nil,
                        onDelete: {
                            Task { await store.deleteGalleryMemory(liveItem) }
                        },
                        isGeneratingStory: store.isDreaming,
                        onGenerateStory: {
                            Task { await store.runMimoDream(force: true) }
                        }
                    )
                    .id(liveItem.id)
                case .pinPhotoDetail(let photo):
                    OriginalRatioPhotoLightbox(
                        url: photo.url,
                        caption: photo.title,
                        subtitle: photo.subtitle,
                        isSavedToMemory: nil,
                        onToggleSaveMemory: nil,
                        onDelete: nil
                    )
                    .id(photo.id)
                }
            }
            .applyAppTheme()
        }
        // Authentic Instant Squircle Viewer when tapping ANY Instant photo from Memories Gallery!
        .fullScreenCover(item: $instantLightbox) { req in
            InstantLightboxView(items: req.items, initialIndex: req.initialIndex)
                .applyAppTheme()
        }
    }

    // MARK: - 1. Unified Apple Inset-Grouped Live Time Together Card

    private var liveTimeTogetherCard: some View {
        let start = JakartaDate.parse(store.settings.anniversaryDate) ?? Date()

        return VStack(alignment: .leading, spacing: AppSpacing.md) {
            HStack(alignment: .firstTextBaseline) {
                Text(AppStrings.timeTogether)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(theme.secondaryInk)
                Spacer(minLength: 8)
                Text(JakartaDate.formatDisplay(store.settings.anniversaryDate))
                    .font(.caption.weight(.medium).monospacedDigit())
                    .foregroundStyle(theme.mutedInk)
            }

            TimelineView(.periodic(from: .now, by: isTimelineActive && !ThermalGuard.shared.isConstrained ? 1.0 : 60.0)) { timeline in
                let diff = max(0, Int(timeline.date.timeIntervalSince(start)))
                let days = diff / 86400
                let hours = (diff % 86400) / 3600
                let mins = (diff % 3600) / 60
                let secs = diff % 60

                HStack(spacing: 0) {
                    counterColumn(value: "\(days)", label: AppStrings.days, highlight: true)
                    counterVerticalDivider
                    counterColumn(value: String(format: "%02d", hours), label: AppStrings.hours, highlight: false)
                    counterVerticalDivider
                    counterColumn(value: String(format: "%02d", mins), label: AppStrings.minutes, highlight: false)
                    counterVerticalDivider
                    counterColumn(value: String(format: "%02d", secs), label: AppStrings.seconds, highlight: false)
                }
            }
        }
        .padding(AppSpacing.lg)
        .appQuietCard(cornerRadius: AppRadius.card)
    }

    private func counterColumn(value: String, label: String, highlight: Bool) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.title3.weight(.semibold).monospacedDigit())
                .foregroundStyle(highlight ? theme.accent : theme.ink)
                .contentTransition(.numericText())
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(theme.secondaryInk)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    private var counterVerticalDivider: some View {
        Rectangle()
            .fill(theme.separator.opacity(0.65))
            .frame(width: 0.5, height: 28)
    }

    // MARK: - 2. Hybrid 2.5D Chibi Stage + 60fps Liquid Heart + Accessible Mood Bar

    private var chibiAndHeartStageCard: some View {
        let activeMood = store.latestMood(for: store.activeProfile)

        return VStack(spacing: AppSpacing.md) {
            HStack(alignment: .center, spacing: AppSpacing.xs) {
                VStack(spacing: 4) {
                    AnimatedChibiView(
                        profile: store.activeProfile.partner,
                        mood: store.latestMood(for: store.activeProfile.partner),
                        size: 74,
                        showParticles: true,
                        onTap: { activeSheet = .instantViewer(store.activeProfile.partner) }
                    )
                    Text("\(store.partnerDisplayName) · \(Int(round(store.heartProgress[store.activeProfile.partner] ?? 0)))%")
                        .font(.caption.weight(.medium).monospacedDigit())
                        .foregroundStyle(theme.ink)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)

                InteractiveLiquidHeartView(
                    profile: store.activeProfile,
                    dailyPercentage: store.heartProgress[store.activeProfile] ?? 0,
                    meetingPercentage: store.meetingFillProgress[store.activeProfile] ?? 0,
                    isMeetingLocked: store.isMyMeetingLockedToday,
                    isMutualMeeting: store.isMutualMeetingToday,
                    heartScale: 0.72,
                    onProgressUpdate: { pct, force in
                        store.updateMyHeartProgress(pct, forceSync: force)
                    },
                    onMeetingUpdate: { pct, force in
                        store.updateMyMeetingFill(pct, forceSync: force)
                    },
                    onResetDaily: {
                        store.resetMyDailyHeartViaHammer()
                    },
                    onCancelMeeting: {
                        store.cancelMyMeetingViaHammer()
                    }
                )
                .frame(width: 112, height: 112)

                VStack(spacing: 4) {
                    AnimatedChibiView(
                        profile: store.activeProfile,
                        mood: store.latestMood(for: store.activeProfile),
                        size: 74,
                        showParticles: true,
                        onTap: { activeSheet = .instantViewer(store.activeProfile) }
                    )
                    Text("\(store.activeProfile.rawValue) · \(Int(round(store.heartProgress[store.activeProfile] ?? 0)))%")
                        .font(.caption.weight(.medium).monospacedDigit())
                        .foregroundStyle(theme.ink)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
            }

            Text(AppStrings.t("Ketuk chibi untuk Instant · Tahan hati untuk mengisi", en: "Tap chibi for Instant · Hold heart to fill"))
                .font(.caption)
                .foregroundStyle(theme.secondaryInk)
                .multilineTextAlignment(.center)

            Rectangle()
                .fill(theme.separator.opacity(0.6))
                .frame(height: 0.5)

            // Calm 3×2 Mood Grid (40pt comfortable touch target · Zero noisy borders)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: AppSpacing.sm), count: 3), spacing: AppSpacing.sm) {
                ForEach(MoodExpression.allCases) { mood in
                    let selected = mood == activeMood
                    Button {
                        store.setQuickMood(mood)
                    } label: {
                        Text(mood.label)
                            .font(.caption.weight(selected ? .semibold : .medium))
                            .foregroundStyle(selected ? theme.accentInk : theme.secondaryInk)
                            .frame(maxWidth: .infinity)
                            .frame(height: 38)
                            .background(selected ? theme.accent : theme.surface2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.96))
                }
            }
        }
        .padding(AppSpacing.lg)
        .appQuietCard(cornerRadius: AppRadius.card)
    }

    // MARK: - 3. Apple Settings-Rhythm Grouped Navigation Section

    private var groupedNavigationSection: some View {
        VStack(spacing: 0) {
            streakGroupedRow

            rowDivider

            groupedRow(
                icon: "camera.on.rectangle.fill",
                iconColor: theme.accent,
                title: AppStrings.t("Instant & Album Harian", en: "Daily Instant & Album"),
                value: "\(store.dailyCheckins.count) \(AppStrings.t("momen", en: "moments"))"
            ) { activeSheet = .instantAlbum }

            rowDivider

            groupedRow(
                icon: "medal.fill",
                iconColor: theme.accent,
                title: AppStrings.t("Medali & Pencapaian 3D", en: "3D Medals & Badges"),
                value: "\(store.achievementBadges.filter(\.isUnlocked).count) / \(store.achievementBadges.count)"
            ) { onOpenTrophies() }

            rowDivider

            groupedRow(
                icon: "envelope.open.fill",
                iconColor: theme.accent,
                title: AppStrings.t("Warkat Cinta & Kilas Balik", en: "Love Letters & Milestones"),
                value: "\(store.loveLetters.count) \(AppStrings.t("surat", en: "letters"))"
            ) { activeSheet = .romantic }
        }
        .appQuietCard(cornerRadius: AppRadius.card)
    }

    // MARK: - 4. Apple Photos-Style Memories Gallery (Instant -> InstantLightboxView!)

    private var checkinPhotosWithImages: [DailyCheckin] {
        store.dailyCheckins.filter { $0.photoURL != nil }
    }

    private var memoryPinPhotos: [KitaPinGalleryPhoto] {
        var list: [KitaPinGalleryPhoto] = []
        for pin in store.visiblePins {
            for (idx, raw) in pin.photos.enumerated() {
                if let url = store.resolvedPhotoURL(for: raw) {
                    list.append(KitaPinGalleryPhoto(
                        id: "mpin-\(pin.id)-\(idx)",
                        url: url,
                        title: pin.title,
                        subtitle: JakartaDate.formatDisplay(pin.date),
                        sortKey: pin.date
                    ))
                }
            }
        }
        return list
    }

    private var unifiedTiles: [KitaUnifiedMemoryTile] {
        let checkins = checkinPhotosWithImages
        let pins = memoryPinPhotos
        var tiles: [KitaUnifiedMemoryTile] = []

        if memoryFilter == .all || memoryFilter == .chat {
            for item in store.galleryMemories {
                tiles.append(.chat(
                    item,
                    dateLabel: memoryDateDisplay(for: item),
                    sortKey: memorySortKey(for: item)
                ))
            }
        }
        if memoryFilter == .all || memoryFilter == .instant {
            for (idx, entry) in checkins.prefix(memoryFilter == .instant ? 36 : 12).enumerated() {
                tiles.append(.instant(entry, indexInInstants: idx, sortKey: entry.logDate))
            }
        }
        if memoryFilter == .all || memoryFilter == .map {
            for pinPhoto in pins.prefix(memoryFilter == .map ? 36 : 12) {
                tiles.append(.mapPin(pinPhoto))
            }
        }

        return tiles.sorted { $0.sortKey > $1.sortKey }
    }

    private var totalGalleryCount: Int {
        store.galleryMemories.count + checkinPhotosWithImages.count + memoryPinPhotos.count
    }

    private var activeSourceCount: Int {
        (store.galleryMemories.isEmpty ? 0 : 1)
            + (checkinPhotosWithImages.isEmpty ? 0 : 1)
            + (memoryPinPhotos.isEmpty ? 0 : 1)
    }

    private var memoriesGallerySection: some View {
        let tiles = unifiedTiles
        let checkins = checkinPhotosWithImages

        return VStack(alignment: .leading, spacing: AppSpacing.sm) {
            HStack(alignment: .firstTextBaseline) {
                Text(AppStrings.memoryGallery)
                    .font(AppType.sectionTitle)
                    .foregroundStyle(theme.ink)
                Spacer()
                Text("\(totalGalleryCount) \(AppStrings.t("foto", en: "photos"))")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(theme.secondaryInk)
            }
            .padding(.top, AppSpacing.xs)

            // Quiet Apple Photos-Style Filter Strip (only shown when photos span multiple origins)
            if activeSourceCount > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: AppSpacing.sm) {
                        ForEach(KitaMemoryFilter.allCases) { option in
                            let selected = memoryFilter == option
                            Button {
                                Haptics.selection()
                                withAnimation(.easeOut(duration: 0.18)) {
                                    memoryFilter = option
                                }
                            } label: {
                                Text(option.label)
                                    .font(.caption.weight(selected ? .semibold : .medium))
                                    .foregroundStyle(selected ? theme.accentInk : theme.secondaryInk)
                                    .padding(.horizontal, 12)
                                    .frame(height: 30)
                                    .background(selected ? theme.accent : theme.surface, in: Capsule())
                                    .overlay(
                                        Capsule()
                                            .strokeBorder(selected ? Color.clear : theme.separator.opacity(0.6), lineWidth: 0.5)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.bottom, 2)
            }

            if totalGalleryCount == 0 {
                HStack(spacing: AppSpacing.sm) {
                    bundledMemoryTile(asset: "couple-hug", title: "Mie Gacoan · 24 Mar")
                    bundledMemoryTile(asset: "couple-travel", title: "Semarang")
                    bundledMemoryTile(asset: "couple-cinema", title: "Sinema")
                }
            } else if tiles.isEmpty {
                Text(AppStrings.t("Belum ada foto di kategori ini", en: "No photos in this category yet"))
                    .font(.footnote)
                    .foregroundStyle(theme.secondaryInk)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, AppSpacing.xl)
                    .appQuietCard(cornerRadius: AppRadius.card)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2.5), count: 3), spacing: 2.5) {
                    ForEach(tiles) { tile in
                        switch tile {
                        case .chat(let item, let dateLabel, _):
                            chatMemoryTile(item: item, dateLabel: dateLabel)
                        case .instant(let entry, let idx, _):
                            instantMemoryTile(entry: entry, indexInInstants: idx, allInstants: checkins)
                        case .mapPin(let photo):
                            pinMemoryTile(photo: photo)
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous))
            }
        }
    }

    private func chatMemoryTile(item: GalleryMemoryItem, dateLabel: String) -> some View {
        Button {
            Haptics.tap()
            activeSheet = .galleryDetail(item)
        } label: {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    ZStack {
                        if let url = item.photoURL {
                            CachedRemoteImage(
                                url: url,
                                thumbURL: item.thumbURL,
                                maxPixelSize: 360,
                                thumbHash: item.thumbHash
                            ) { img in
                                img.resizable().scaledToFill()
                            } placeholder: {
                                theme.surface
                            }
                        } else {
                            theme.surface
                        }

                        tileBottomScrimAndMeta(
                            dateLabel: dateLabel,
                            sourceIcon: nil,
                            hasStory: (item.aiStory?.isEmpty == false)
                        )
                    }
                }
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(role: .destructive) {
                Task { await store.deleteGalleryMemory(item) }
            } label: {
                Label(AppStrings.t("Hapus dari Memori", en: "Delete Memory"), systemImage: "trash")
            }
        }
    }

    private func instantMemoryTile(entry: DailyCheckin, indexInInstants: Int, allInstants: [DailyCheckin]) -> some View {
        Button {
            Haptics.tap()
            // Opens the authentic Instant squircle viewer starting at THIS EXACT photo!
            instantLightbox = KitaInstantLightboxRequest(
                id: entry.id,
                items: allInstants,
                initialIndex: indexInInstants
            )
        } label: {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    ZStack {
                        if let url = entry.photoURL {
                            CachedRemoteImage(
                                url: url,
                                thumbURL: entry.thumbURL,
                                maxPixelSize: 360,
                                thumbHash: entry.thumbHash
                            ) { img in
                                img.resizable().scaledToFill()
                            } placeholder: {
                                theme.surface
                            }
                        } else {
                            theme.surface
                        }

                        tileBottomScrimAndMeta(
                            dateLabel: JakartaDate.formatDisplay(entry.logDate),
                            sourceIcon: "camera.viewfinder",
                            hasStory: false
                        )
                    }
                }
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func pinMemoryTile(photo: KitaPinGalleryPhoto) -> some View {
        Button {
            Haptics.tap()
            activeSheet = .pinPhotoDetail(photo)
        } label: {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    ZStack {
                        CachedRemoteImage(url: photo.url, maxPixelSize: 360) { img in
                            img.resizable().scaledToFill()
                        } placeholder: {
                            theme.surface
                        }

                        tileBottomScrimAndMeta(
                            dateLabel: photo.subtitle,
                            sourceIcon: "mappin",
                            hasStory: false
                        )
                    }
                }
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func tileBottomScrimAndMeta(dateLabel: String, sourceIcon: String?, hasStory: Bool) -> some View {
        ZStack {
            if !dateLabel.isEmpty {
                LinearGradient(colors: [.clear, .black.opacity(0.56)], startPoint: .center, endPoint: .bottom)
                    .frame(height: 36)
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }

            VStack {
                HStack {
                    if let sourceIcon {
                        Image(systemName: sourceIcon)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                            .padding(4.5)
                            .background(Color.black.opacity(0.42), in: Circle())
                            .padding(5)
                    }
                    Spacer(minLength: 0)
                    if hasStory {
                        Image(systemName: "text.quote")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                            .padding(4.5)
                            .background(Color.black.opacity(0.42), in: Circle())
                            .padding(5)
                    }
                }
                Spacer(minLength: 0)
                if !dateLabel.isEmpty {
                    HStack {
                        Text(dateLabel)
                            .font(.caption2.weight(.medium).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.94))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(6)
                }
            }
        }
    }

    private func memorySortKey(for item: GalleryMemoryItem) -> String {
        let raw = item.createdAt.trimmingCharacters(in: .whitespacesAndNewlines)
        if let dt = ISO8601Cache.date(from: raw) {
            return JakartaDate.todayString(from: dt)
        }
        if raw.count >= 10, JakartaDate.parse(String(raw.prefix(10))) != nil {
            return String(raw.prefix(10))
        }
        if item.photoPath.count >= 10, JakartaDate.parse(String(item.photoPath.prefix(10))) != nil {
            return String(item.photoPath.prefix(10))
        }
        return ""
    }

    private func memoryDateDisplay(for item: GalleryMemoryItem) -> String {
        let key = memorySortKey(for: item)
        return key.isEmpty ? "" : JakartaDate.formatDisplay(key)
    }

    private func bundledMemoryTile(asset: String, title: String) -> some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                ZStack(alignment: .bottomLeading) {
                    BundledImage(asset)
                        .scaledToFill()
                    LinearGradient(colors: [.clear, .black.opacity(0.62)], startPoint: .center, endPoint: .bottom)
                    Text(title)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .padding(7)
                }
            }
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - Apple Settings-Rhythm Grouped Rows (48pt Comfortable Tap Target)

    private var streakGroupedRow: some View {
        let flameTint = store.isTodayQualified ? store.currentStreakTier.outerEnd : theme.mutedInk
        return Button {
            Haptics.tap()
            activeSheet = .streak
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(flameTint.opacity(0.14))
                        .frame(width: 30, height: 30)
                    AnimatedStreakFlameView(
                        tier: store.currentStreakTier,
                        isLit: store.isTodayQualified,
                        size: 16
                    )
                }

                Text(AppStrings.t("Streak Berdua", en: "Couple Streak"))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(theme.ink)
                    .lineLimit(1)

                Spacer(minLength: 6)

                Text("\(store.streakDays) \(AppStrings.days.lowercased())")
                    .font(.footnote.weight(.semibold).monospacedDigit())
                    .foregroundStyle(flameTint)

                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(theme.mutedInk.opacity(0.75))
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func groupedRow(
        icon: String,
        iconColor: Color,
        title: String,
        value: String,
        valueColor: Color? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(iconColor)
                    .frame(width: 30, height: 30)
                    .background(iconColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(theme.ink)
                    .lineLimit(1)

                Spacer(minLength: 6)

                Text(value)
                    .font(.footnote.weight(.semibold).monospacedDigit())
                    .foregroundStyle(valueColor ?? theme.secondaryInk)

                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(theme.mutedInk.opacity(0.75))
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(theme.separator)
            .frame(height: 0.5)
            .padding(.leading, 56)
    }
}
