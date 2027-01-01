import SwiftUI

// MARK: - Unified Apple-Style Player Settings Gear Sheet (Zero Duplicate Controls, Zero Hard Borders)

struct CinemaPlayerSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    private var cinema: CinemaWatchStore { CinemaWatchStore.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }

    private enum SettingsSection: String, CaseIterable, Identifiable {
        case main, picture, audio, liveChat, automation
        var id: String { rawValue }
    }

    @State private var section: SettingsSection = .main

    var body: some View {
        let _ = theme.palette
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch section {
                    case .main: mainMenuBody
                    case .picture: pictureSectionBody
                    case .audio: audioSectionBody
                    case .liveChat: liveChatSectionBody
                    case .automation: automationSectionBody
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
            .background(theme.canvas.ignoresSafeArea())
            .navigationTitle(sectionTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if section != .main {
                        Button {
                            Haptics.selection()
                            withAnimation(.easeOut(duration: 0.18)) { section = .main }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "chevron.left").font(.system(size: 13, weight: .semibold))
                                Text(AppStrings.t("Pengaturan", en: "Settings")).font(.system(size: 14))
                            }
                            .foregroundStyle(theme.accent)
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(AppStrings.t("Selesai", en: "Done")) {
                        Haptics.tap(); dismiss()
                    }
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(theme.accent)
                }
            }
        }
    }

    private var sectionTitle: String {
        switch section {
        case .main: return AppStrings.t("Pengaturan Pemutar", en: "Player Settings")
        case .picture: return AppStrings.t("Gambar & Rasio", en: "Picture & Aspect")
        case .audio: return AppStrings.t("Audio & Suara", en: "Audio & Sound")
        case .liveChat: return "Live Chat"
        case .automation: return AppStrings.t("Otomatisasi & Nonton Bareng", en: "Automation & Party")
        }
    }

    // MARK: - Main Settings Hub

    private var mainMenuBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            if cinema.activeShowTheme == .harryPotter {
                CinemaHogwartsDormStrip()
            }

            // Quality quick selector
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    sectionHeader(AppStrings.t("Kualitas Video", en: "Video Quality"))
                    Spacer()
                    Text(cinema.currentQualityDetailLabel)
                        .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(cinema.preferredQualityHeight > 0 ? theme.accent : theme.mutedInk)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(cinema.availableQualities) { opt in
                            let sel = cinema.preferredQualityHeight == opt.height
                            Button { Haptics.selection(); cinema.selectQuality(height: opt.height) } label: {
                                Text(opt.label)
                                    .font(.system(size: 12.5, weight: sel ? .semibold : .medium).monospacedDigit())
                                    .foregroundStyle(sel ? theme.accentInk : theme.ink)
                                    .padding(.horizontal, 13).frame(height: 32)
                                    .background(sel ? theme.accent : theme.surface, in: Capsule())
                            }
                            .buttonStyle(CinemaQuietPressStyle(scale: 0.95))
                        }
                    }
                }
            }

            // Playback speed quick selector
            VStack(alignment: .leading, spacing: 8) {
                sectionHeader(AppStrings.t("Kecepatan Putar", en: "Playback Speed"))
                HStack(spacing: 6) {
                    ForEach([0.5, 0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { rate in
                        let sel = abs(cinema.playbackRate - rate) < 0.03
                        let txt = rate == 1.0 ? "1×" : (rate == 2.0 ? "2×" : String(format: "%.2g×", rate))
                        Button { Haptics.selection(); cinema.setPlaybackRate(rate) } label: {
                            Text(txt)
                                .font(.system(size: 12, weight: sel ? .semibold : .medium).monospacedDigit())
                                .foregroundStyle(sel ? theme.accentInk : theme.ink)
                                .frame(maxWidth: .infinity).frame(height: 32)
                                .background(sel ? theme.accent : theme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(CinemaQuietPressStyle(scale: 0.95))
                    }
                }
            }

            // Sub-settings navigation rows (Clean borderless card)
            VStack(spacing: 0) {
                navRow(
                    icon: "aspectratio",
                    title: AppStrings.t("Gambar & Rasio", en: "Picture & Aspect"),
                    detail: cinema.pictureAudioConfig.zoomPreset.label
                ) { section = .picture }
                rowDivider
                navRow(
                    icon: "waveform",
                    title: AppStrings.t("Audio & Suara", en: "Audio & Sound"),
                    detail: "\(cinema.pictureAudioConfig.soundPreset.label) · \(cinema.pictureAudioConfig.volumeBoostPct)%"
                ) { section = .audio }
                rowDivider
                navRow(
                    icon: "text.bubble",
                    title: "Live Chat",
                    detail: cinema.liveChatEnabled ? cinema.liveChatAnchor.shortLabel : AppStrings.t("Mati", en: "Off")
                ) { section = .liveChat }
                rowDivider
                navRow(
                    icon: "bolt.circle",
                    title: AppStrings.t("Otomatisasi & Nonton Bareng", en: "Automation & Party"),
                    detail: cinema.autoSkipIntro ? AppStrings.t("Auto-Skip aktif", en: "Auto-Skip on") : AppStrings.t("Standar", en: "Standard")
                ) { section = .automation }
            }
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            // Sleep Timer quick chips
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    sectionHeader("Sleep Timer")
                    Spacer()
                    if let lbl = cinema.sleepTimerShortLabel {
                        Text(lbl).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(theme.accent)
                    }
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        sleepChip(title: AppStrings.t("Mati", en: "Off"), active: !cinema.hasSleepTimerActive) {
                            cinema.setSleepTimer(minutes: nil, endOfEpisode: false)
                        }
                        ForEach([15, 30, 45, 60], id: \.self) { m in
                            sleepChip(title: "\(m)m", active: cinema.sleepTimerMinutes == m && !cinema.sleepTimerEndOfEpisode) {
                                cinema.setSleepTimer(minutes: m, endOfEpisode: false)
                            }
                        }
                        if cinema.activeItem?.mediaType != .movie {
                            sleepChip(title: AppStrings.t("Akhir Ep", en: "End Ep"), active: cinema.sleepTimerEndOfEpisode) {
                                cinema.setSleepTimer(minutes: nil, endOfEpisode: true)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Picture & Aspect Section

    private var pictureSectionBody: some View {
        let cfg = cinema.pictureAudioConfig
        return VStack(alignment: .leading, spacing: 14) {
            sectionHeader(AppStrings.t("Rasio Layar", en: "Aspect Ratio"))
            HStack(spacing: 8) {
                ForEach(PictureZoomPreset.allCases) { preset in
                    let sel = cfg.zoomPreset == preset
                    Button {
                        Haptics.selection()
                        var next = cfg; next.zoomPreset = preset
                        cinema.updatePictureAudioConfig(next)
                    } label: {
                        Text(preset.label)
                            .font(.system(size: 12, weight: sel ? .semibold : .medium))
                            .foregroundStyle(sel ? theme.accentInk : theme.ink)
                            .frame(maxWidth: .infinity).frame(height: 34)
                            .background(sel ? theme.accent : theme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(CinemaQuietPressStyle(scale: 0.95))
                }
            }

            VStack(spacing: 12) {
                filterSlider(title: AppStrings.t("Kecerahan", en: "Brightness"), value: cfg.brightness, range: 0.5...1.6) { v in
                    var next = cfg; next.brightness = v; cinema.updatePictureAudioConfig(next)
                }
                filterSlider(title: AppStrings.t("Kontras", en: "Contrast"), value: cfg.contrast, range: 0.6...1.6) { v in
                    var next = cfg; next.contrast = v; cinema.updatePictureAudioConfig(next)
                }
                filterSlider(title: AppStrings.t("Saturasi", en: "Saturation"), value: cfg.saturation, range: 0.4...1.8) { v in
                    var next = cfg; next.saturation = v; cinema.updatePictureAudioConfig(next)
                }
            }
            .padding(12)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            if cfg.isModified {
                Button { Haptics.tap(); cinema.resetPictureAudioConfig() } label: {
                    Text(AppStrings.t("Reset Gambar & Audio", en: "Reset Picture & Audio"))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(theme.accent)
                        .frame(maxWidth: .infinity).frame(height: 38)
                        .background(theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(CinemaQuietPressStyle(scale: 0.96))
            }
        }
    }

    // MARK: - Audio & DSP Section

    private var audioSectionBody: some View {
        let cfg = cinema.pictureAudioConfig
        return VStack(alignment: .leading, spacing: 14) {
            sectionHeader(AppStrings.t("Mode Suara", en: "Sound Mode"))
            HStack(spacing: 8) {
                ForEach(SoundPreset.allCases) { preset in
                    let sel = cfg.soundPreset == preset
                    Button {
                        Haptics.selection()
                        var next = cfg; next.soundPreset = preset
                        cinema.updatePictureAudioConfig(next)
                    } label: {
                        Text(preset.label)
                            .font(.system(size: 12, weight: sel ? .semibold : .medium))
                            .foregroundStyle(sel ? theme.accentInk : theme.ink)
                            .frame(maxWidth: .infinity).frame(height: 34)
                            .background(sel ? theme.accent : theme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(CinemaQuietPressStyle(scale: 0.95))
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(AppStrings.t("Volume Boost", en: "Volume Boost"))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(theme.ink)
                    Spacer()
                    Text("\(cfg.volumeBoostPct)%")
                        .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(cfg.volumeBoostPct > 100 ? theme.accent : theme.secondaryInk)
                }
                Slider(
                    value: Binding(
                        get: { Double(cfg.volumeBoostPct) },
                        set: { v in
                            var next = cfg; next.volumeBoostPct = Int((v / 10).rounded() * 10)
                            cinema.updatePictureAudioConfig(next)
                        }
                    ),
                    in: 100...200,
                    step: 10
                )
                .tint(theme.accent)
            }
            .padding(12)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            if let item = cinema.activeItem, item.mediaType == .anime {
                sectionHeader(AppStrings.t("Audio Anime", en: "Anime Audio"))
                HStack(spacing: 8) {
                    ForEach(AnimeAudioTrack.allCases) { track in
                        let sel = (item.animeAudio ?? .sub) == track
                        Button {
                            Haptics.selection()
                            cinema.selectEpisode(season: item.season, episode: item.episode, animeAudio: track)
                        } label: {
                            Text(track.label)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(sel ? theme.accentInk : theme.ink)
                                .frame(maxWidth: .infinity).frame(height: 36)
                                .background(sel ? theme.accent : theme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(CinemaQuietPressStyle(scale: 0.96))
                    }
                }
            } else if !cinema.availableAudioTracks.isEmpty {
                sectionHeader(AppStrings.t("Trek Audio", en: "Audio Tracks"))
                VStack(spacing: 0) {
                    ForEach(Array(cinema.availableAudioTracks.enumerated()), id: \.element.id) { idx, track in
                        let sel = cinema.selectedAudioIndex == track.index
                        Button { Haptics.selection(); cinema.selectAudio(index: track.index) } label: {
                            HStack {
                                Text(track.label)
                                    .font(.system(size: 13.5, weight: sel ? .semibold : .regular))
                                    .foregroundStyle(sel ? theme.accent : theme.ink)
                                Spacer()
                                if sel { Image(systemName: "checkmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.accent) }
                            }
                            .padding(.horizontal, 14).padding(.vertical, 11)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if idx < cinema.availableAudioTracks.count - 1 { rowDivider }
                    }
                }
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }

    // MARK: - Live Chat Settings Section

    private var liveChatSectionBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(spacing: 0) {
                Toggle(isOn: Binding(
                    get: { cinema.liveChatEnabled },
                    set: { _ in cinema.toggleLiveChatEnabled() }
                )) {
                    Text(AppStrings.t("Tampilkan Live Chat", en: "Show Live Chat"))
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(theme.ink)
                }
                .tint(theme.accent)
                .padding(.horizontal, 14).padding(.vertical, 10)
            }
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            sectionHeader(AppStrings.t("Posisi Live Chat", en: "Live Chat Position"))
            HStack(spacing: 6) {
                ForEach([LiveChatAnchor.top, .right, .bottomRight, .left], id: \.self) { anchor in
                    let sel = cinema.liveChatAnchor == anchor
                    Button { Haptics.selection(); cinema.setLiveChatAnchor(anchor) } label: {
                        Text(anchor.shortLabel)
                            .font(.system(size: 11.5, weight: sel ? .semibold : .medium))
                            .foregroundStyle(sel ? theme.accentInk : theme.ink)
                            .frame(maxWidth: .infinity).frame(height: 32)
                            .background(sel ? theme.accent : theme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(CinemaQuietPressStyle(scale: 0.95))
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(AppStrings.t("Transparansi", en: "Opacity"))
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(theme.ink)
                    Spacer()
                    Text("\(cinema.liveChatOpacityPct)%")
                        .font(.system(size: 12, weight: .semibold).monospacedDigit()).foregroundStyle(theme.secondaryInk)
                }
                Slider(
                    value: Binding(
                        get: { Double(cinema.liveChatOpacityPct) },
                        set: { cinema.setLiveChatOpacityPct(Int($0.rounded())) }
                    ),
                    in: 35...100,
                    step: 5
                )
                .tint(theme.accent)
            }
            .padding(12)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    // MARK: - Automation & Watch Party Section

    private var automationSectionBody: some View {
        VStack(spacing: 0) {
            toggleRow(AppStrings.t("Auto-Skip Intro", en: "Auto-Skip Intro"), isOn: Binding(
                get: { cinema.autoSkipIntro },
                set: { cinema.setAutoSkipIntro($0) }
            ))
            rowDivider
            toggleRow(AppStrings.t("Putar Episode Berikutnya Otomatis", en: "Auto-Play Next Episode"), isOn: Binding(
                get: { cinema.autoNextEpisode },
                set: { cinema.setAutoNextEpisode($0) }
            ))
            rowDivider
            toggleRow(AppStrings.t("Auto-Skip Episode Filler Anime", en: "Auto-Skip Anime Filler"), isOn: Binding(
                get: { cinema.autoSkipAnimeFiller },
                set: { cinema.setAutoSkipAnimeFiller($0) }
            ))
            rowDivider
            toggleRow(AppStrings.t("Auto-Tunggu Pasangan Saat Buffering", en: "Auto-Wait Partner Buffering"), isOn: Binding(
                get: { cinema.watchPartyAutoWaitBuffering },
                set: { cinema.setWatchPartyAutoWaitBuffering($0) }
            ))
        }
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - Helpers

    private func sectionHeader(_ text: String) -> some View {
        Text(text).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.secondaryInk)
    }

    private var rowDivider: some View {
        Rectangle().fill(theme.separator.opacity(0.45)).frame(height: 0.5).padding(.leading, 14)
    }

    private func navRow(icon: String, title: String, detail: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.selection()
            withAnimation(.easeOut(duration: 0.18)) { action() }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.system(size: 14, weight: .medium)).foregroundStyle(theme.accent).frame(width: 22)
                Text(title).font(.system(size: 14, weight: .medium)).foregroundStyle(theme.ink)
                Spacer(minLength: 6)
                Text(detail).font(.system(size: 12)).foregroundStyle(theme.mutedInk).lineLimit(1)
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.mutedInk)
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func toggleRow(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Text(title).font(.system(size: 13.5, weight: .medium)).foregroundStyle(theme.ink)
        }
        .tint(theme.accent)
        .padding(.horizontal, 14).padding(.vertical, 10)
    }

    private func sleepChip(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button { Haptics.selection(); action() } label: {
            Text(title)
                .font(.system(size: 12.5, weight: active ? .semibold : .medium))
                .foregroundStyle(active ? theme.accentInk : theme.ink)
                .padding(.horizontal, 13).frame(height: 32)
                .background(active ? theme.accent : theme.surface, in: Capsule())
        }
        .buttonStyle(CinemaQuietPressStyle(scale: 0.95))
    }

    private func filterSlider(title: String, value: Double, range: ClosedRange<Double>, onChange: @escaping @MainActor @Sendable (Double) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(theme.ink)
                Spacer()
                Text("\(Int((value * 100).rounded()))%")
                    .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(abs(value - 1.0) > 0.02 ? theme.accent : theme.mutedInk)
            }
            Slider(value: Binding(get: { value }, set: onChange), in: range, step: 0.05)
                .tint(theme.accent)
        }
    }
}

// MARK: - Compact 3-Tab Subtitle Hub (Subtitle | Sinkronisasi Zero-Confusion | Tampilan)

struct CinemaSubtitleHubContent: View {
    let onDismiss: () -> Void
    private var cinema: CinemaWatchStore { CinemaWatchStore.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }

    private enum SubTab: String, CaseIterable, Identifiable {
        case tracks, sync, style
        var id: String { rawValue }
    }
    private enum TrackSlot: String, CaseIterable { case primary, secondary }

    @State private var activeTab: SubTab = .tracks
    @State private var slot: TrackSlot = .primary
    @State private var sourceFilter: String = "all" // all | vidfast | opensubtitles | subsense
    @State private var showPrecisionTools = false
    @State private var draftOffset = "0.000s"
    @FocusState private var offsetFocused: Bool

    var body: some View {
        let _ = theme.palette
        VStack(spacing: 0) {
            Picker("", selection: $activeTab) {
                Text("Subtitle").tag(SubTab.tracks)
                Text(AppStrings.t("Sinkronisasi", en: "Sync")).tag(SubTab.sync)
                Text(AppStrings.t("Tampilan", en: "Style")).tag(SubTab.style)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 12)

            ScrollView {
                switch activeTab {
                case .tracks: tracksTabBody
                case .sync: syncTabBody
                case .style: styleTabBody
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    // MARK: - Tab 1: Subtitle Selection (Primary & Secondary + Server A/B/C Filter + AI Translate to ID)

    private var tracksTabBody: some View {
        let filteredExternal = cinema.externalSubtitles.filter {
            sourceFilter == "all" || $0.source == sourceFilter
        }

        return VStack(alignment: .leading, spacing: 14) {
            // Primary vs Secondary Slot Switcher (Double Subtitles!)
            HStack(spacing: 8) {
                slotPill(title: AppStrings.t("Utama", en: "Primary"), active: slot == .primary) { slot = .primary }
                slotPill(
                    title: cinema.secondaryExternalSubtitleId != nil
                        ? AppStrings.t("Tambahan · Aktif", en: "Secondary · On")
                        : AppStrings.t("Tambahan (Ganda)", en: "Secondary (Dual)"),
                    active: slot == .secondary
                ) { slot = .secondary }
            }

            // Source Filter Chips (Server A / Server B / Server C — zero leaked provider names!)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    filterChip(title: AppStrings.t("Semua", en: "All"), active: sourceFilter == "all") { sourceFilter = "all" }
                    filterChip(title: "Server A", active: sourceFilter == "vidfast") { sourceFilter = "vidfast" }
                    filterChip(title: "Server B", active: sourceFilter == "opensubtitles") { sourceFilter = "opensubtitles" }
                    filterChip(title: "Server C", active: sourceFilter == "subsense") { sourceFilter = "subsense" }
                }
            }

            if slot == .primary {
                // Built-in + Off
                VStack(spacing: 0) {
                    subTrackRow(
                        title: AppStrings.t("Mati", en: "Off"),
                        badge: nil,
                        selected: !cinema.hasActiveSubtitle
                    ) { cinema.selectSubtitle(index: -1) }

                    ForEach(cinema.availableSubtitles) { track in
                        Rectangle().fill(theme.separator.opacity(0.4)).frame(height: 0.5).padding(.leading, 14)
                        subTrackRow(
                            title: CinemaLanguageHelper.displayName(for: track.language.isEmpty ? track.label : track.language),
                            badge: AppStrings.t("Bawaan", en: "Built-in"),
                            selected: cinema.activeExternalSubtitleId == nil && cinema.selectedSubtitleIndex == track.index
                        ) { cinema.selectSubtitle(index: track.index) }
                    }
                }
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                // Secondary Off Row
                VStack(spacing: 0) {
                    subTrackRow(
                        title: AppStrings.t("Matikan Subtitle Tambahan", en: "Turn Off Secondary Subtitle"),
                        badge: nil,
                        selected: cinema.secondaryExternalSubtitleId == nil
                    ) { cinema.selectSecondaryExternalSubtitle(nil) }
                }
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            // External Tracks
            if cinema.isLoadingExternalSubtitles && cinema.externalSubtitles.isEmpty {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.mini).tint(theme.mutedInk)
                    Text(AppStrings.t("Mencari subtitle…", en: "Searching subtitles…"))
                        .font(.system(size: 12.5)).foregroundStyle(theme.mutedInk)
                }
            } else if !filteredExternal.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(filteredExternal.enumerated()), id: \.element.id) { idx, track in
                        let isSel = slot == .primary
                            ? (cinema.activeExternalSubtitleId == track.id)
                            : (cinema.secondaryExternalSubtitleId == track.id)
                        subTrackRow(
                            title: track.label,
                            badge: track.sourceDisplayTag,
                            selected: isSel
                        ) {
                            if slot == .primary {
                                cinema.selectExternalSubtitle(track)
                            } else {
                                cinema.selectSecondaryExternalSubtitle(track)
                            }
                        }
                        if idx < filteredExternal.count - 1 {
                            Rectangle().fill(theme.separator.opacity(0.4)).frame(height: 0.5).padding(.leading, 14)
                        }
                    }
                }
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            // AI Translate Active Subtitle to Indonesian
            if slot == .primary && cinema.activeExternalSubtitleId != nil {
                Button {
                    Haptics.tap()
                    cinema.translateActiveSubtitlesToIndonesian()
                } label: {
                    HStack(spacing: 8) {
                        if cinema.isTranslatingSubtitles {
                            ProgressView().controlSize(.small).tint(theme.ink)
                        } else {
                            Image(systemName: "translate").font(.system(size: 13.5, weight: .semibold))
                        }
                        Text(cinema.isSubtitleTranslatedToID
                            ? AppStrings.t("Sudah Diterjemahkan ke Indonesia ✓", en: "Translated to Indonesian ✓")
                            : AppStrings.t("Terjemahkan ke Bahasa Indonesia (AI)", en: "Translate to Indonesian (AI)"))
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(theme.ink)
                    .frame(maxWidth: .infinity).frame(height: 40)
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(CinemaQuietPressStyle(scale: 0.97))
                .disabled(cinema.isTranslatingSubtitles)
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 28)
    }

    // MARK: - Tab 2: Zero-Confusion Sync (AI Audio Sync + Symptom-First Buttons + Tap-Heard-Line + Collapsible Precision)

    private var syncTabBody: some View {
        let nearby = cinema.nearbySubtitleDialogueCues(limit: 7)
        return VStack(alignment: .leading, spacing: 14) {
            if cinema.activeExternalSubtitleId == nil {
                Text(AppStrings.t(
                    "Pilih salah satu subtitle eksternal di tab Subtitle untuk mengaktifkan AI Audio Sync dan penyesuaian timing.",
                    en: "Pick an external subtitle in the Subtitle tab to enable AI Audio Sync and timing adjustment."
                ))
                .font(.system(size: 13))
                .foregroundStyle(theme.secondaryInk)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                // 1. One-Tap Multi-Language AI Audio Sync Card
                VStack(alignment: .leading, spacing: 10) {
                    Button {
                        Haptics.tap()
                        cinema.triggerAISubtitleSync()
                    } label: {
                        HStack(spacing: 8) {
                            if cinema.isAISyncBusy {
                                ProgressView().controlSize(.small).tint(theme.accentInk)
                            } else {
                                Image(systemName: "waveform.badge.magnifyingglass").font(.system(size: 14, weight: .semibold))
                            }
                            Text(cinema.isAISyncBusy
                                ? "\(cinema.aiSyncStatus) (\(cinema.aiSyncPct)%)"
                                : AppStrings.t("Sinkronkan Otomatis dengan Audio (AI)", en: "Auto-Sync with Audio (AI)"))
                                .font(.system(size: 13.5, weight: .semibold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(theme.accentInk)
                        .frame(maxWidth: .infinity).frame(height: 42)
                        .background(theme.accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(CinemaQuietPressStyle(scale: 0.97))
                    .disabled(cinema.isAISyncBusy)

                    if cinema.isAISyncBusy {
                        ProgressView(value: Double(cinema.aiSyncPct), total: 100)
                            .tint(theme.accent)
                    } else if !cinema.aiSyncStatus.isEmpty {
                        HStack(spacing: 6) {
                            Image(systemName: cinema.aiSyncLocked ? "checkmark.circle.fill" : "info.circle")
                                .font(.system(size: 12))
                                .foregroundStyle(cinema.aiSyncLocked ? SemanticPalette.success : theme.mutedInk)
                            Text(cinema.aiSyncStatus)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(cinema.aiSyncLocked ? SemanticPalette.success : theme.secondaryInk)
                        }
                    }
                }

                // 2. Zero-Confusion Symptom-First Quick Nudge Buttons
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(AppStrings.t("Geser Cepat Tanpa Bingung", en: "Quick Adjustment"))
                            .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.secondaryInk)
                        Spacer()
                        Text(CinemaSubtitleSyncHelper.formatOffsetSigned(cinema.subtitleOffsetSec))
                            .font(.system(size: 12, weight: .bold).monospacedDigit())
                            .foregroundStyle(cinema.subtitleOffsetSec == 0 ? theme.mutedInk : theme.accent)
                    }

                    HStack(spacing: 8) {
                        Button {
                            Haptics.selection()
                            // Subtitle appeared TOO EARLY -> DELAY it by subtracting offset!
                            cinema.adjustSubtitleOffset(delta: -0.5)
                        } label: {
                            VStack(spacing: 3) {
                                Text(AppStrings.t("Muncul terlalu cepat", en: "Appears too early"))
                                    .font(.system(size: 11)).foregroundStyle(theme.mutedInk)
                                Text(AppStrings.t("Perlambat (-0.5d)", en: "Delay (-0.5s)"))
                                    .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.ink)
                            }
                            .frame(maxWidth: .infinity).padding(.vertical, 10)
                            .background(theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(CinemaQuietPressStyle(scale: 0.96))

                        Button {
                            Haptics.selection()
                            // Subtitle appeared TOO LATE -> ADVANCE it by adding offset!
                            cinema.adjustSubtitleOffset(delta: 0.5)
                        } label: {
                            VStack(spacing: 3) {
                                Text(AppStrings.t("Muncul terlalu lambat", en: "Appears too late"))
                                    .font(.system(size: 11)).foregroundStyle(theme.mutedInk)
                                Text(AppStrings.t("Percepat (+0.5d)", en: "Earlier (+0.5s)"))
                                    .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.ink)
                            }
                            .frame(maxWidth: .infinity).padding(.vertical, 10)
                            .background(theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(CinemaQuietPressStyle(scale: 0.96))
                    }
                }

                // 3. Tap-Heard-Line Live Dialogue Picker
                if !nearby.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(AppStrings.t("Ketuk baris dialog yang baru saja terdengar", en: "Tap the line you just heard"))
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(theme.secondaryInk)

                        VStack(spacing: 0) {
                            ForEach(Array(nearby.enumerated()), id: \.offset) { idx, cue in
                                Button {
                                    cinema.syncSubtitleToHeardCue(cue)
                                } label: {
                                    HStack(spacing: 10) {
                                        Text(CinemaSubtitleSyncHelper.formatTimestampShort(cue.start))
                                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                                            .foregroundStyle(theme.mutedInk)
                                            .frame(width: 40, alignment: .leading)
                                        Text(cue.text.replacingOccurrences(of: "\n", with: " "))
                                            .font(.system(size: 12.5))
                                            .foregroundStyle(theme.ink)
                                            .lineLimit(1)
                                        Spacer(minLength: 0)
                                    }
                                    .padding(.horizontal, 12).padding(.vertical, 9)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                if idx < nearby.count - 1 {
                                    Rectangle().fill(theme.separator.opacity(0.35)).frame(height: 0.5).padding(.leading, 12)
                                }
                            }
                        }
                        .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }

                // 4. Collapsible Precision Offset (±1s / ±50ms / Manual Input)
                DisclosureGroup(isExpanded: $showPrecisionTools) {
                    precisionOffsetControls
                        .padding(.top, 8)
                } label: {
                    HStack {
                        Text(AppStrings.t("Atur Presisi (Detik & Milidetik)", en: "Precision Timing (s & ms)"))
                            .font(.system(size: 12.5, weight: .medium)).foregroundStyle(theme.secondaryInk)
                        Spacer()
                        if cinema.subtitleOffsetSec != 0 {
                            Button("Reset") {
                                Haptics.selection(); cinema.resetSubtitleOffset()
                            }
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(theme.accent)
                            .buttonStyle(.plain)
                        }
                    }
                }
                .tint(theme.mutedInk)
                .padding(12)
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 28)
        .onAppear { draftOffset = CinemaSubtitleTimingParser.formatOffsetMs(cinema.subtitleOffsetSec) }
        .onChange(of: cinema.subtitleOffsetSec) { _, next in
            if !offsetFocused { draftOffset = CinemaSubtitleTimingParser.formatOffsetMs(next) }
        }
    }

    private var precisionOffsetControls: some View {
        HStack(spacing: 8) {
            VStack(spacing: 4) {
                precisionBtn("▲ +1s") { cinema.adjustSubtitleOffset(delta: 1.0) }
                precisionBtn("▼ -1s") { cinema.adjustSubtitleOffset(delta: -1.0) }
            }.frame(width: 72)

            TextField("0.000s", text: $draftOffset)
                .focused($offsetFocused)
                .keyboardType(.numbersAndPunctuation)
                .submitLabel(.done)
                .multilineTextAlignment(.center)
                .font(.system(size: 14, weight: .bold).monospacedDigit())
                .foregroundStyle(cinema.subtitleOffsetSec == 0 ? theme.ink : theme.accent)
                .frame(maxWidth: .infinity).frame(height: 44)
                .background(theme.canvas.opacity(0.65), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .onSubmit {
                    if let parsed = CinemaSubtitleTimingParser.parseManualOffset(draftOffset) {
                        cinema.setSubtitleOffset(parsed)
                    } else {
                        draftOffset = CinemaSubtitleTimingParser.formatOffsetMs(cinema.subtitleOffsetSec)
                    }
                }

            VStack(spacing: 4) {
                precisionBtn("▲ +50") { cinema.adjustSubtitleOffset(delta: 0.05) }
                precisionBtn("▼ -50") { cinema.adjustSubtitleOffset(delta: -0.05) }
            }.frame(width: 72)
        }
    }

    private func precisionBtn(_ label: String, action: @escaping () -> Void) -> some View {
        Button { Haptics.selection(); offsetFocused = false; action() } label: {
            Text(label)
                .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(theme.ink)
                .frame(maxWidth: .infinity).frame(height: 28)
                .background(theme.surface2, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(CinemaQuietPressStyle(scale: 0.94))
    }

    // MARK: - Tab 3: Subtitle Appearance (Netflix Live Preview + Dual Position)

    private var styleTabBody: some View {
        let style = cinema.subtitleStyle
        return VStack(alignment: .leading, spacing: 14) {
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.08, green: 0.10, blue: 0.16), Color(red: 0.16, green: 0.12, blue: 0.18), Color.black],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                CinemaNetflixSubtitleOverlay(
                    cueText: AppStrings.t("Kita nonton bareng malam ini,\nbiar makin seru.", en: "Let's watch together tonight,\nit'll be even better."),
                    secondaryCueText: cinema.secondaryExternalSubtitleId != nil ? "Let's watch together tonight." : "",
                    secondaryPosition: cinema.secondarySubtitlePosition,
                    style: style,
                    isLandscape: false,
                    isHudVisible: false
                )
            }
            .frame(height: 122)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            optionRow(title: "Font", items: CinemaSubtitleFont.allCases, selected: style.font, label: \.label) { next in
                var s = style; s.font = next; cinema.updateSubtitleStyle(s)
            }
            optionRow(title: AppStrings.t("Ukuran", en: "Size"), items: CinemaSubtitleSize.allCases, selected: style.size, label: \.label) { next in
                var s = style; s.size = next; cinema.updateSubtitleStyle(s)
            }
            optionRow(title: AppStrings.t("Warna", en: "Color"), items: CinemaSubtitleColor.allCases, selected: style.color, label: \.label) { next in
                var s = style; s.color = next; cinema.updateSubtitleStyle(s)
            }
            optionRow(title: AppStrings.t("Latar Belakang", en: "Background"), items: CinemaSubtitleBackground.allCases, selected: style.background, label: \.label) { next in
                var s = style; s.background = next; cinema.updateSubtitleStyle(s)
            }
            optionRow(title: AppStrings.t("Posisi Utama", en: "Primary Position"), items: CinemaSubtitlePosition.allCases, selected: style.position, label: \.label) { next in
                var s = style; s.position = next; cinema.updateSubtitleStyle(s)
            }
            optionRow(title: AppStrings.t("Posisi Subtitle Kedua", en: "Secondary Position"), items: SecondarySubtitlePosition.allCases, selected: cinema.secondarySubtitlePosition, label: \.label) { next in
                cinema.setSecondarySubtitlePosition(next)
            }

            if style != .netflixDefault {
                Button { Haptics.tap(); cinema.updateSubtitleStyle(.netflixDefault) } label: {
                    Text(AppStrings.t("Reset Default Netflix", en: "Reset to Netflix Default"))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(theme.accent)
                        .frame(maxWidth: .infinity).frame(height: 38)
                        .background(theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(CinemaQuietPressStyle(scale: 0.97))
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 28)
    }

    // MARK: - Compact UI Atoms

    private func slotPill(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button { Haptics.selection(); action() } label: {
            Text(title)
                .font(.system(size: 12.5, weight: active ? .semibold : .medium))
                .foregroundStyle(active ? theme.accentInk : theme.ink)
                .frame(maxWidth: .infinity).frame(height: 32)
                .background(active ? theme.accent : theme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(CinemaQuietPressStyle(scale: 0.96))
    }

    private func filterChip(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button { Haptics.selection(); action() } label: {
            Text(title)
                .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                .foregroundStyle(active ? theme.accentInk : theme.secondaryInk)
                .padding(.horizontal, 10).frame(height: 28)
                .background(active ? theme.accent : theme.surface, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func subTrackRow(title: String, badge: String?, selected: Bool, action: @escaping () -> Void) -> some View {
        Button { Haptics.selection(); action() } label: {
            HStack(spacing: 10) {
                Text(title)
                    .font(.system(size: 13.5, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? theme.accent : theme.ink)
                    .lineLimit(1)
                if let badge {
                    Text(badge)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(theme.mutedInk)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(theme.surface2, in: Capsule())
                }
                Spacer(minLength: 4)
                if selected {
                    Image(systemName: "checkmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.accent)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func optionRow<T: Identifiable & Equatable>(
        title: String,
        items: [T],
        selected: T,
        label: KeyPath<T, String>,
        onSelect: @escaping (T) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.secondaryInk)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(items) { item in
                        let active = item == selected
                        Button { Haptics.selection(); onSelect(item) } label: {
                            Text(item[keyPath: label])
                                .font(.system(size: 12, weight: active ? .semibold : .medium))
                                .foregroundStyle(active ? theme.accentInk : theme.ink)
                                .padding(.horizontal, 12).frame(height: 30)
                                .background(active ? theme.accent : theme.surface, in: Capsule())
                        }
                        .buttonStyle(CinemaQuietPressStyle(scale: 0.96))
                    }
                }
            }
        }
    }
}
