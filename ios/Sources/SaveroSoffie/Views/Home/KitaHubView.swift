import SwiftUI

// MARK: - Tab 3: Kita (Live Relationship Counter + Hybrid 2.5D Chibi Stage + 60fps Liquid Heart + 6-Mood Selector + Memories Gallery)

private enum KitaActiveSheet: Identifiable {
    case instantViewer(CoupleProfile)
    case instantComposer
    case instantAlbum
    case streak
    case romantic
    case galleryDetail(GalleryMemoryItem)

    var id: String {
        switch self {
        case .instantViewer(let p): return "instant-\(p.rawValue)"
        case .instantComposer: return "composer"
        case .instantAlbum: return "album"
        case .streak: return "streak"
        case .romantic: return "romantic"
        case .galleryDetail(let item): return "gallery-\(item.id)"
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

    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        ZStack {
            theme.canvas
                .ignoresSafeArea()

            VStack(spacing: 0) {
                // Unified Tab Header (Identical geometry & typography to Pesan & Agenda)
                VStack(spacing: 12) {
                    HStack(spacing: 8) {
                        Text(AppStrings.tabUs)
                            .font(.system(size: 26, weight: .semibold))
                            .tracking(-0.35)
                            .foregroundStyle(theme.ink)

                        Spacer()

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
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 8)

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {

                // 1. Live Waktu Bersama Counter (Days · Hours · Minutes · Seconds)
                liveTimeTogetherCard

                // 2. Hybrid 2.5D Animated Chibi Stage + 60fps Liquid Heart + Seamless 6-Mood Bar
                VStack(spacing: 12) {
                    HStack(alignment: .center, spacing: 6) {
                        // Partner Chibi (Tap -> Instant Viewer + Squishy Bounce!)
                        VStack(spacing: 3) {
                            AnimatedChibiView(
                                profile: store.activeProfile.partner,
                                mood: store.latestMood(for: store.activeProfile.partner),
                                size: 76,
                                showParticles: true,
                                onTap: { activeSheet = .instantViewer(store.activeProfile.partner) }
                            )
                            Text("\(store.partnerDisplayName) · \(Int(round(store.heartProgress[store.activeProfile.partner] ?? 0)))%")
                                .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                                .foregroundStyle(theme.ink)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)

                        // Interactive 60fps Liquid Heart (All Golden-Leak & Reset RPC fixes preserved!)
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
                        .frame(width: 116, height: 116)

                        // My Chibi (Tap -> Instant Viewer + Squishy Bounce!)
                        VStack(spacing: 3) {
                            AnimatedChibiView(
                                profile: store.activeProfile,
                                mood: store.latestMood(for: store.activeProfile),
                                size: 76,
                                showParticles: true,
                                onTap: { activeSheet = .instantViewer(store.activeProfile) }
                            )
                            Text("\(store.activeProfile.rawValue) · \(Int(round(store.heartProgress[store.activeProfile] ?? 0)))%")
                                .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                                .foregroundStyle(theme.ink)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                    }

                    // Quiet 1-line interaction guide so Chibi & Liquid Heart controls are self-explanatory
                    Text(AppStrings.t("Ketuk chibi untuk Instant · Tahan hati untuk mengisi", en: "Tap chibi for Instant · Hold heart to fill"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(theme.mutedInk)
                        .multilineTextAlignment(.center)

                    // 3×2 Clean Mood Selector (Zero Clipping — Seamless Cross-Morph on Both Chibis!)
                    let activeMood = store.latestMood(for: store.activeProfile)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                        ForEach(MoodExpression.allCases) { mood in
                            let selected = mood == activeMood
                            Button {
                                store.setQuickMood(mood)
                            } label: {
                                Text(mood.label)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(selected ? theme.accentInk : theme.secondaryInk)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 7)
                                    .background(selected ? theme.accent : theme.canvas, in: Capsule())
                            }
                            .buttonStyle(GelatinousPressStyle(scale: 0.94))
                        }
                    }
                }
                .padding(16)
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(theme.separator.opacity(0.60), lineWidth: 0.6))

                // 3. Streak, Instant/Album, 3D Medals & Warkat Cinta
                VStack(spacing: 0) {
                    groupedRow(
                        icon: "flame.fill",
                        iconColor: SemanticPalette.warning,
                        title: AppStrings.t("Streak Berdua", en: "Couple Streak"),
                        value: "\(store.streakDays) \(AppStrings.days.lowercased())",
                        valueColor: SemanticPalette.warning
                    ) { activeSheet = .streak }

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
                        iconColor: SemanticPalette.gold(isLight: theme.isLight),
                        title: AppStrings.t("Medali & Pencapaian 3D", en: "3D Medals & Badges"),
                        value: "\(store.achievementBadges.filter(\.isUnlocked).count) / \(store.achievementBadges.count)"
                    ) { onOpenTrophies() }

                    rowDivider

                    groupedRow(
                        icon: "envelope.open.fill",
                        iconColor: theme.secondaryAccent,
                        title: AppStrings.t("Warkat Cinta & Kilas Balik", en: "Love Letters & Milestones"),
                        value: "\(store.loveLetters.count) \(AppStrings.t("surat", en: "letters"))"
                    ) { activeSheet = .romantic }
                }
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(theme.separator.opacity(0.60), lineWidth: 0.6))

                // 4. Galeri Kenangan & Memori (Auto-populated when Holding any Photo in Chat!)
                HStack {
                    Text(AppStrings.memoryGallery)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.secondaryInk)
                    Spacer()
                    Text("\(totalGalleryCount) \(AppStrings.t("foto", en: "photos"))")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.mutedInk)
                }
                .padding(.top, 2)

                gallerySection
            }
            .padding(.horizontal, 16)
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
                    OriginalRatioPhotoLightbox(
                        url: liveItem.photoURL,
                        thumbURL: liveItem.thumbURL,
                        thumbHash: liveItem.thumbHash,
                        caption: liveItem.caption.isEmpty ? AppStrings.t("Kenangan Berdua", en: "Shared Memory") : liveItem.caption,
                        subtitle: "\(liveItem.savedBy) · \(liveItem.locationLabel ?? "Semarang")",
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
                }
            }
            .applyAppTheme()
        }
    }

    private var liveTimeTogetherCard: some View {
        let start = JakartaDate.parse(store.settings.anniversaryDate) ?? Date()
        let baseDays = max(0, Int(Date().timeIntervalSince(start)) / 86400)

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(AppStrings.timeTogether) \(JakartaDate.formatDisplay(store.settings.anniversaryDate))")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.secondaryInk)
                Spacer()
                Text("\(baseDays) \(AppStrings.days.lowercased())")
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(theme.mutedInk)
            }

            TimelineView(.periodic(from: .now, by: isTimelineActive && !ThermalGuard.shared.isConstrained ? 1.0 : 60.0)) { timeline in
                let diff = max(0, Int(timeline.date.timeIntervalSince(start)))
                let days = diff / 86400
                let hours = (diff % 86400) / 3600
                let mins = (diff % 3600) / 60
                let secs = diff % 60

                HStack(spacing: 8) {
                    counterTile(value: "\(days)", label: AppStrings.days, highlight: true)
                    counterTile(value: String(format: "%02d", hours), label: AppStrings.hours, highlight: false)
                    counterTile(value: String(format: "%02d", mins), label: AppStrings.minutes, highlight: false)
                    counterTile(value: String(format: "%02d", secs), label: AppStrings.seconds, highlight: false)
                }
            }
        }
    }

    private func counterTile(value: String, label: String, highlight: Bool) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 20, weight: .semibold).monospacedDigit())
                .foregroundStyle(highlight ? theme.accent : theme.ink)
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(theme.secondaryInk)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(theme.separator.opacity(0.65), lineWidth: 0.6))
    }

    private var memoryPinPhotos: [(id: String, url: URL, title: String, subtitle: String)] {
        var list: [(id: String, url: URL, title: String, subtitle: String)] = []
        for pin in store.visiblePins {
            for (idx, raw) in pin.photos.enumerated() {
                if let url = store.resolvedPhotoURL(for: raw) {
                    list.append((
                        id: "mpin-\(pin.id)-\(idx)",
                        url: url,
                        title: pin.title,
                        subtitle: JakartaDate.formatDisplay(pin.date)
                    ))
                }
            }
        }
        return list
    }

    private var totalGalleryCount: Int {
        store.galleryMemories.count + store.dailyCheckins.filter { $0.photoURL != nil }.count + memoryPinPhotos.count
    }

    @ViewBuilder
    private var gallerySection: some View {
        let checkinPhotos = store.dailyCheckins.filter { $0.photoURL != nil }
        let pinPhotos = memoryPinPhotos
        if store.galleryMemories.isEmpty && checkinPhotos.isEmpty && pinPhotos.isEmpty {
            HStack(spacing: 8) {
                bundledMemoryTile(asset: "couple-hug", title: "Mie Gacoan · 24 Mar")
                bundledMemoryTile(asset: "couple-travel", title: "Semarang")
                bundledMemoryTile(asset: "couple-cinema", title: "Sinema")
            }
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(store.galleryMemories) { item in
                    Button {
                        Haptics.tap()
                        activeSheet = .galleryDetail(item)
                    } label: {
                        Color.clear
                            .aspectRatio(1, contentMode: .fit)
                            .overlay {
                                ZStack(alignment: .bottomLeading) {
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
                                    LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom)
                                    VStack(alignment: .leading, spacing: 2) {
                                        if let s = item.aiStory, !s.isEmpty {
                                            Image(systemName: "text.quote")
                                                .font(.system(size: 9, weight: .semibold))
                                                .foregroundStyle(.white.opacity(0.85))
                                        }
                                        Text(item.caption.isEmpty ? (item.locationLabel ?? "Memori") : item.caption)
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(.white)
                                            .lineLimit(1)
                                    }
                                    .padding(7)
                                }
                            }
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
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

                ForEach(checkinPhotos.prefix(9)) { entry in
                    Button {
                        Haptics.tap()
                        activeSheet = .instantViewer(entry.profile)
                    } label: {
                        Color.clear
                            .aspectRatio(1, contentMode: .fit)
                            .overlay {
                                ZStack(alignment: .bottomLeading) {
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
                                    LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom)
                                    Text(JakartaDate.formatDisplay(entry.logDate))
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                        .padding(7)
                                }
                            }
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                ForEach(pinPhotos.prefix(9), id: \.id) { pPhoto in
                    Button {
                        Haptics.tap()
                        store.selectedTab = .peta
                    } label: {
                        Color.clear
                            .aspectRatio(1, contentMode: .fit)
                            .overlay {
                                ZStack(alignment: .bottomLeading) {
                                    CachedRemoteImage(url: pPhoto.url, maxPixelSize: 360) { img in
                                        img.resizable().scaledToFill()
                                    } placeholder: {
                                        theme.surface
                                    }
                                    LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(pPhoto.title)
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(.white)
                                            .lineLimit(1)
                                        Text(pPhoto.subtitle)
                                            .font(.system(size: 9))
                                            .foregroundStyle(.white.opacity(0.8))
                                            .lineLimit(1)
                                    }
                                    .padding(7)
                                }
                            }
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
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
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .padding(7)
                }
            }
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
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
            HStack(spacing: 11) {
                Image(systemName: icon)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(iconColor)
                    .frame(width: 28, height: 28)
                    .background(iconColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                Text(title)
                    .font(.system(size: 14.5, weight: .medium))
                    .foregroundStyle(theme.ink)
                    .lineLimit(1)

                Spacer(minLength: 6)

                Text(value)
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .foregroundStyle(valueColor ?? theme.secondaryInk)

                Image(systemName: "chevron.right")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(theme.mutedInk.opacity(0.75))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11.5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(theme.separator)
            .frame(height: 0.5)
            .padding(.leading, 53)
    }
}
