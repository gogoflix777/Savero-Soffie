import PhotosUI
import SwiftUI
import UIKit

// MARK: - Reusable Chat Wallpaper Renderer (Used in ChatThreadView & Live Preview!)

struct ChatWallpaperBackgroundView: View {
    var presetOverride: ChatWallpaperPreset? = nil
    var dimmingOverride: Double? = nil

    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let activePreset = presetOverride ?? theme.chatWallpaper
        let activeDim = dimmingOverride ?? theme.wallpaperDimming

        ZStack {
            switch activePreset {
            case .none:
                theme.canvas

            case .softDoodle:
                theme.canvas
                Canvas { ctx, sz in
                    let ink = theme.isLight ? Color.black.opacity(0.045) : Color.white.opacity(0.055)
                    let step: CGFloat = 46
                    var row = 0
                    var y: CGFloat = 18
                    while y < sz.height + step {
                        var x: CGFloat = (row % 2 == 0) ? 14 : 36
                        while x < sz.width + step {
                            let sym: String = ((row + Int(x)) % 3 == 0) ? "♡" : (((row + Int(x)) % 3 == 1) ? "✦" : "○")
                            ctx.draw(Text(sym).font(.system(size: 13)).foregroundStyle(ink), at: CGPoint(x: x, y: y))
                            x += step
                        }
                        y += step
                        row += 1
                    }
                }
                .drawingGroup()

            case .twilight:
                LinearGradient(
                    colors: theme.isLight
                        ? [Color(red: 0.92, green: 0.94, blue: 1.0), Color(red: 0.96, green: 0.91, blue: 0.99)]
                        : [Color(red: 0.06, green: 0.08, blue: 0.16), Color(red: 0.14, green: 0.08, blue: 0.22)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

            case .sakuraSilk:
                LinearGradient(
                    colors: theme.isLight
                        ? [Color(red: 1.0, green: 0.94, blue: 0.96), Color(red: 1.0, green: 0.97, blue: 0.93)]
                        : [Color(red: 0.17, green: 0.07, blue: 0.12), Color(red: 0.09, green: 0.06, blue: 0.11)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

            case .oceanMist:
                LinearGradient(
                    colors: theme.isLight
                        ? [Color(red: 0.90, green: 0.97, blue: 1.0), Color(red: 0.93, green: 0.95, blue: 0.99)]
                        : [Color(red: 0.04, green: 0.12, blue: 0.19), Color(red: 0.06, green: 0.07, blue: 0.13)],
                    startPoint: .top,
                    endPoint: .bottom
                )

            case .forestCalm:
                LinearGradient(
                    colors: theme.isLight
                        ? [Color(red: 0.91, green: 0.97, blue: 0.93), Color(red: 0.96, green: 0.98, blue: 0.95)]
                        : [Color(red: 0.05, green: 0.13, blue: 0.10), Color(red: 0.04, green: 0.08, blue: 0.07)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

            case .warmSand:
                LinearGradient(
                    colors: theme.isLight
                        ? [Color(red: 0.97, green: 0.94, blue: 0.89), Color(red: 0.99, green: 0.97, blue: 0.93)]
                        : [Color(red: 0.15, green: 0.11, blue: 0.08), Color(red: 0.09, green: 0.07, blue: 0.06)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

            case .customPhoto:
                if let img = theme.customWallpaperImage {
                    GeometryReader { geo in
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height)
                            .clipped()
                    }
                } else {
                    theme.canvas
                }
            }

            if activePreset != .none {
                let dim = max(0, min(0.75, activeDim))
                (theme.isLight ? Color.white : Color.black)
                    .opacity(theme.isLight ? (0.45 - dim * 0.55).clamped(to: 0...0.55) : dim)
            }
        }
        .ignoresSafeArea()
    }
}

private extension Double {
    func clamped(to range: ClosedRange<Double>) -> Double {
        min(max(self, range.lowerBound), range.upperBound)
    }
}

// MARK: - 3-Tab Studio: Tema | Wallpaper | Avatar Mimo (Clean, Organized, Zero Clutter)

private enum AppearanceStudioTab: Int, CaseIterable, Identifiable {
    case theme = 0
    case wallpaper = 1
    case mimo = 2

    var id: Int { rawValue }
    var title: String {
        switch self {
        case .theme: return AppStrings.t("Tema", en: "Theme")
        case .wallpaper: return "Wallpaper"
        case .mimo: return "Mimo"
        }
    }
}

struct ColorStudioSheetView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var selectedTab: AppearanceStudioTab = .theme
    @State private var isFineTuneExpanded = false
    @State private var activeChannel = 1 // 0 = Background, 1 = Primary, 2 = Secondary, 3 = Card
    @State private var activeMimoChannel = 0 // 0 = Badan, 1 = Mata, 2 = Aksen
    @State private var hue: Double = 211
    @State private var sat: Double = 1
    @State private var val: Double = 1
    @State private var hexInput = "#D64860"
    @State private var mimoHue: Double = 225
    @State private var mimoSat: Double = 0.2
    @State private var mimoVal: Double = 0.14
    @State private var mimoHexInput = "#1A1B20"
    @State private var copiedBanner = false
    @State private var selectedWallpaperPhoto: PhotosPickerItem?
    @State private var previewMimoMode: MimoRenderMode = .idle

    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                LiquidGlassSegmentedControl(
                    items: AppearanceStudioTab.allCases,
                    selection: $selectedTab,
                    title: \.title
                )
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 10)

                ScrollView {
                    VStack(spacing: 16) {
                        switch selectedTab {
                        case .theme:
                            themeStudioSection
                        case .wallpaper:
                            wallpaperStudioSection
                        case .mimo:
                            mimoAvatarStudioSection
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 4)
                    .padding(.bottom, 28)
                }
                .scrollIndicators(.hidden)
                .animation(GraviMotion.alpha, value: selectedTab)
            }
            .background(theme.canvas.ignoresSafeArea())
            .navigationTitle(AppStrings.t("Tampilan", en: "Appearance"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(AppStrings.done) {
                        Haptics.tap()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(theme.accent)
                }
            }
            .onAppear { syncFromTheme() }
            .onChange(of: selectedWallpaperPhoto) { _, item in
                guard let item else { return }
                selectedWallpaperPhoto = nil
                Task {
                    if let raw = try? await item.loadTransferable(type: Data.self),
                       let img = UIImage(data: raw) {
                        theme.saveCustomWallpaper(img)
                        Haptics.success()
                    }
                }
            }
        }
    }

    // MARK: - Tab 1: Theme & Colors

    @ViewBuilder
    private var themeStudioSection: some View {
        @Bindable var bindableTheme = ThemeEngine.shared

        // Compact Live Chat Bubble Preview
        liveChatPreview(height: 122)

        // Grouped Appearance Settings Card (Eliminates Stacked Segmented Bar Pileup!)
        VStack(spacing: 0) {
            HStack {
                Text(AppStrings.t("Mode Sistem", en: "Appearance"))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(theme.ink)
                Spacer()
                Picker("", selection: $bindableTheme.themeMode) {
                    ForEach(ThemeMode.allCases) { option in
                        Text(option.label).tag(option)
                    }
                }
                .pickerStyle(.menu)
                .tint(theme.accent)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider().overlay(theme.separator.opacity(0.6)).padding(.leading, 14)

            HStack {
                Text(AppStrings.t("Efek Tepi Bilah", en: "Bar Edge Effect"))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(theme.ink)
                Spacer()
                Picker("", selection: $bindableTheme.edgeBlurStyle) {
                    ForEach(EdgeBlurStyle.allCases) { option in
                        Text(option.label).tag(option)
                    }
                }
                .pickerStyle(.menu)
                .tint(theme.accent)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .appQuietCard(cornerRadius: 16)

        // Curated Presets
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(AppStrings.t("Preset Warna", en: "Color Presets"))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(theme.secondaryInk)
                Spacer()
                Button {
                    UIPasteboard.general.string = theme.pairCode
                    Haptics.success()
                    copiedBanner = true
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(1400))
                        copiedBanner = false
                    }
                } label: {
                    Text(copiedBanner ? AppStrings.t("Disalin", en: "Copied") : theme.pairCode)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(theme.accent)
                }
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(ThemeEngine.curatedPresets) { preset in
                    let isSelected = theme.primaryRGB == preset.primary && theme.accentRGB == preset.accent
                    Button {
                        Haptics.selection()
                        theme.applyPreset(preset)
                        syncFromTheme()
                    } label: {
                        HStack(spacing: 8) {
                            ZStack {
                                Circle()
                                    .fill(preset.primary.color)
                                    .frame(width: 22, height: 22)
                                    .overlay(Circle().strokeBorder(theme.separator, lineWidth: 1))
                                Circle()
                                    .fill(preset.accent.color)
                                    .frame(width: 10, height: 10)
                            }
                            Text(preset.name)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(isSelected ? theme.accentInk : theme.ink)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(isSelected ? theme.accent : theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.96))
                }
            }
        }

        // Fine-Tune Total Customization Disclosure (Collapsed by Default for Calm Apple Settings Hierarchy!)
        DisclosureGroup(isExpanded: $isFineTuneExpanded) {
            VStack(spacing: 12) {
                HStack(spacing: 4) {
                    channelButton(title: AppStrings.t("Latar", en: "Canvas"), idx: 0)
                    channelButton(title: AppStrings.t("Utama", en: "Primary"), idx: 1)
                    channelButton(title: AppStrings.t("Kedua", en: "Secondary"), idx: 2)
                    channelButton(title: AppStrings.t("Kartu", en: "Card"), idx: 3)
                }
                .padding(4)
                .background(theme.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                if activeChannel == 3 {
                    Toggle(isOn: $bindableTheme.useCustomSurface) {
                        Text(AppStrings.t("Warna kartu manual", en: "Custom card surface"))
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(theme.ink)
                    }
                    .tint(theme.accent)
                }

                svCanvasPicker
                    .frame(height: 120)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(theme.separator, lineWidth: 0.8))

                hueSlider.frame(height: 22)

                HStack(spacing: 8) {
                    TextField("#D64860", text: $hexInput)
                        .font(.subheadline.weight(.semibold).monospaced())
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(theme.canvas, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .foregroundStyle(theme.ink)
                        .onSubmit {
                            if let rgb = RGBColor(hex: hexInput) { applyRGB(rgb) } else { syncFromTheme() }
                        }

                    Button {
                        Haptics.tap()
                        theme.resetToSystemAuto()
                        syncFromTheme()
                    } label: {
                        Text(AppStrings.reset)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(theme.ink)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(theme.canvas, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.95))
                }

                let swatches: [RGBColor] = (activeChannel == 0 || activeChannel == 3)
                    ? ThemeEngine.primarySwatches
                    : ThemeEngine.accentSwatches
                let current = currentChannelRGB()
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 7), spacing: 10) {
                    ForEach(Array(swatches.enumerated()), id: \.offset) { _, swatch in
                        let selected = swatch == current
                        Button {
                            Haptics.selection()
                            applyRGB(swatch)
                        } label: {
                            Circle()
                                .fill(swatch.color)
                                .frame(width: 32, height: 32)
                                .overlay(Circle().strokeBorder(selected ? theme.accent : theme.separator, lineWidth: selected ? 2.5 : 1))
                                .scaleEffect(selected ? 1.10 : 1.0)
                                .animation(GraviMotion.btn, value: selected)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.top, 12)
        } label: {
            Label(AppStrings.t("Sesuaikan Warna Manual", en: "Fine-Tune Custom Colors"), systemImage: "slider.horizontal.3")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.ink)
        }
        .tint(theme.accent)
        .padding(14)
        .appQuietCard(cornerRadius: 16)
    }

    // MARK: - Tab 2: Dedicated Chat Wallpaper Studio

    @ViewBuilder
    private var wallpaperStudioSection: some View {
        @Bindable var bindableTheme = ThemeEngine.shared
        let accentCol = theme.accent

        // Tall Realistic Chat Preview
        liveChatPreview(height: 196)

        // Brightness / Dimming Control Card
        if theme.chatWallpaper != .none {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(AppStrings.t("Kecerahan Wallpaper", en: "Wallpaper Brightness"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.ink)
                    Spacer()
                    Text("\(Int(round((1.0 - theme.wallpaperDimming / 0.72) * 100)))%")
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(theme.secondaryInk)
                }

                HStack(spacing: 12) {
                    Image(systemName: "sun.max")
                        .font(.system(size: 14))
                        .foregroundStyle(theme.secondaryInk)
                    Slider(value: $bindableTheme.wallpaperDimming, in: 0...0.72)
                        .tint(theme.accent)
                    Image(systemName: "moon.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(theme.secondaryInk)
                }
            }
            .padding(14)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }

        // Visual Wallpaper Thumbnail Grid + Choose Own Photo
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(AppStrings.t("Pilih Latar Chat", en: "Chat Background"))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(theme.secondaryInk)
                Spacer()
                PhotosPicker(selection: $selectedWallpaperPhoto, matching: .images) {
                    Label(AppStrings.t("Foto Galeri", en: "Photo Library"), systemImage: "photo.on.rectangle")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(accentCol)
                }
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 12) {
                ForEach(ChatWallpaperPreset.allCases) { wp in
                    let isSel = theme.chatWallpaper == wp
                    Button {
                        Haptics.selection()
                        withAnimation(GraviMotion.ui) { theme.chatWallpaper = wp }
                    } label: {
                        VStack(spacing: 6) {
                            ZStack {
                                ChatWallpaperBackgroundView(presetOverride: wp, dimmingOverride: 0.16)
                                    .frame(height: 82)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .strokeBorder(isSel ? theme.accent : theme.separator, lineWidth: isSel ? 2.5 : 0.8)
                                    )

                                if wp == .customPhoto && theme.customWallpaperImage == nil {
                                    Image(systemName: "photo")
                                        .font(.system(size: 18))
                                        .foregroundStyle(theme.mutedInk)
                                }

                                if isSel {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 18))
                                        .foregroundStyle(theme.accent)
                                        .background(Circle().fill(theme.canvas).padding(2))
                                }
                            }

                            Text(wp.label)
                                .font(.system(size: 11, weight: isSel ? .semibold : .medium))
                                .foregroundStyle(isSel ? theme.ink : theme.secondaryInk)
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.94))
                }
            }
        }
    }

    // MARK: - Tab 3: Dedicated Mimo Avatar Studio (Independent Body/Eye/Glow/Eye Style/Aura!)

    @ViewBuilder
    private var mimoAvatarStudioSection: some View {
        @Bindable var bindableTheme = ThemeEngine.shared

        // Live Interactive Mimo Stage + Custom Vector Glyph Preview
        VStack(spacing: 14) {
            HStack(spacing: 24) {
                MimoBlobView(mode: previewMimoMode, size: 120)
                    .onTapGesture {
                        Haptics.tap()
                        MimoGazeBus.shared.glance(x: Double.random(in: -0.8...0.8), y: Double.random(in: -0.5...0.5))
                    }

                VStack(spacing: 10) {
                    MimoGlyphIcon(size: 32, useThemeMimoColors: true)
                    Text(AppStrings.t("Ikon", en: "Icon"))
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(theme.secondaryInk)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(theme.canvas, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(theme.separator, lineWidth: 0.7))
            }

            HStack(spacing: 6) {
                mimoModeChip(title: AppStrings.t("Santai", en: "Idle"), mode: .idle)
                mimoModeChip(title: AppStrings.t("Senang", en: "Happy"), mode: .happy)
                mimoModeChip(title: AppStrings.t("Ngetik", en: "Typing"), mode: .typing)
                mimoModeChip(title: AppStrings.t("Bicara", en: "Voice"), mode: .speaking)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .padding(.horizontal, 14)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))

        // Eye Style & Aura Controls
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text(AppStrings.t("Bentuk Mata", en: "Eye Style"))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(theme.secondaryInk)

                LiquidGlassSegmentedControl(
                    items: MimoEyeStyle.allCases,
                    selection: $bindableTheme.mimoEyeStyle,
                    title: \.label
                )
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(AppStrings.t("Efek & Aura", en: "Aura & Blush"))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(theme.secondaryInk)

                LiquidGlassSegmentedControl(
                    items: MimoAuraStyle.allCases,
                    selection: $bindableTheme.mimoAuraStyle,
                    title: \.label
                )
            }
        }
        .padding(14)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))

        // Independent Mimo Color Customization (Separate from App Theme!)
        VStack(alignment: .leading, spacing: 14) {
            Toggle(isOn: $bindableTheme.mimoUseCustomColors) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(AppStrings.t("Warna Avatar Mandiri", en: "Custom Avatar Colors"))
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(theme.ink)
                    Text(AppStrings.t("Pisahkan warna Mimo dari warna tema aplikasi", en: "Customize Mimo independently from app theme"))
                        .font(.system(size: 12))
                        .foregroundStyle(theme.secondaryInk)
                }
            }
            .tint(theme.accent)

            if theme.mimoUseCustomColors {
                HStack(spacing: 4) {
                    mimoChannelButton(title: AppStrings.t("Badan", en: "Body"), idx: 0)
                    mimoChannelButton(title: AppStrings.t("Mata", en: "Eyes"), idx: 1)
                    mimoChannelButton(title: AppStrings.t("Aksen", en: "Accent"), idx: 2)
                }
                .padding(4)
                .background(theme.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                mimoSVCanvasPicker
                    .frame(height: 112)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(theme.separator, lineWidth: 0.8))

                mimoHueSlider.frame(height: 20)

                TextField("#1A1B20", text: $mimoHexInput)
                    .font(.footnote.weight(.semibold).monospaced())
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(theme.canvas, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .foregroundStyle(theme.ink)
                    .onSubmit {
                        if let rgb = RGBColor(hex: mimoHexInput) { applyMimoRGB(rgb) } else { syncMimoFromTheme() }
                    }

                let mSwatches: [RGBColor] = activeMimoChannel == 0
                    ? ThemeEngine.mimoBodySwatches
                    : (activeMimoChannel == 1 ? ThemeEngine.mimoEyeSwatches : ThemeEngine.accentSwatches)
                swatchRow(
                    title: activeMimoChannel == 0
                        ? AppStrings.t("Pilihan Cepat Badan", en: "Quick Body Swatches")
                        : (activeMimoChannel == 1
                           ? AppStrings.t("Pilihan Cepat Mata", en: "Quick Eye Swatches")
                           : AppStrings.t("Pilihan Cepat Aksen", en: "Quick Accent Swatches")),
                    swatches: mSwatches,
                    selected: currentMimoChannelRGB()
                ) { rgb in
                    applyMimoRGB(rgb)
                }
            }
        }
        .padding(14)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .animation(GraviMotion.ui, value: theme.mimoUseCustomColors)
    }

    // MARK: - Shared Helpers

    private func liveChatPreview(height: CGFloat) -> some View {
        ZStack {
            ChatWallpaperBackgroundView()

            VStack(spacing: 8) {
                HStack(alignment: .bottom, spacing: 8) {
                    MimoBlobView(mode: .mini, size: 32)
                    Text(AppStrings.t("Nanti ketemu jam berapa?", en: "What time are we meeting?"))
                        .font(.system(size: 13.5))
                        .foregroundStyle(theme.incomingInk)
                        .padding(.leading, 18)
                        .padding(.trailing, 12)
                        .padding(.vertical, 8)
                        .background(theme.incomingBubble, in: ChatBubbleShape(isMine: false, hasTail: true))
                    Spacer()
                }

                HStack(spacing: 8) {
                    MimoGlyphIcon(size: 16, useThemeMimoColors: true)
                    Text("Secondary")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.secondaryAccentInk)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(theme.secondaryAccent, in: Capsule())
                    Spacer()
                    Text(AppStrings.t("Jam 7 di tempat biasa", en: "7 PM at our usual spot"))
                        .font(.system(size: 13.5))
                        .foregroundStyle(theme.accentInk)
                        .padding(.leading, 12)
                        .padding(.trailing, 18)
                        .padding(.vertical, 8)
                        .background(theme.accent, in: ChatBubbleShape(isMine: true, hasTail: true))
                }
            }
            .padding(14)
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(theme.separator, lineWidth: 0.7)
        )
    }

    private func mimoModeChip(title: String, mode: MimoRenderMode) -> some View {
        let active = previewMimoMode == mode
        return Button {
            Haptics.selection()
            withAnimation(GraviMotion.ui) { previewMimoMode = mode }
        } label: {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(active ? theme.accentInk : theme.secondaryInk)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(active ? theme.accent : theme.canvas, in: Capsule())
        }
        .buttonStyle(GelatinousPressStyle(scale: 0.94))
    }

    private func swatchRow(title: String, swatches: [RGBColor], selected: RGBColor, onPick: @escaping (RGBColor) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.secondaryInk)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Array(swatches.enumerated()), id: \.offset) { _, swatch in
                        let isSel = swatch == selected
                        Button {
                            Haptics.selection()
                            onPick(swatch)
                        } label: {
                            Circle()
                                .fill(swatch.color)
                                .frame(width: 34, height: 34)
                                .overlay(Circle().strokeBorder(isSel ? theme.accent : theme.separator, lineWidth: isSel ? 2.8 : 1))
                                .scaleEffect(isSel ? 1.08 : 1.0)
                                .animation(GraviMotion.btn, value: isSel)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private func channelButton(title: String, idx: Int) -> some View {
        let isSelected = activeChannel == idx
        return Button {
            Haptics.selection()
            withAnimation(GraviMotion.ui) { activeChannel = idx }
            syncFromTheme()
        } label: {
            Text(title)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(isSelected ? theme.accentInk : theme.secondaryInk)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(isSelected ? theme.accent : Color.clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var svCanvasPicker: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width), h = max(1, geo.size.height)
            ZStack {
                LinearGradient(colors: [.white, RGBColor.fromHSV(h: hue, s: 1, v: 1).color], startPoint: .leading, endPoint: .trailing)
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                Circle()
                    .strokeBorder(.white, lineWidth: 2.5)
                    .background(Circle().fill(RGBColor.fromHSV(h: hue, s: sat, v: val).color))
                    .frame(width: 22, height: 22)
                    .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
                    .position(x: sat * w, y: (1.0 - val) * h)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        sat = max(0, min(1, value.location.x / w))
                        val = max(0, min(1, 1.0 - value.location.y / h))
                        commitHSV()
                    }
            )
        }
    }

    private var hueSlider: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            ZStack {
                LinearGradient(colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red], startPoint: .leading, endPoint: .trailing)
                    .clipShape(Capsule())
                Circle()
                    .fill(RGBColor.fromHSV(h: hue, s: 1, v: 1).color)
                    .overlay(Circle().strokeBorder(.white, lineWidth: 2.5))
                    .frame(width: 22, height: 22)
                    .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                    .position(x: (hue / 360.0) * w, y: geo.size.height * 0.5)
            }
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        hue = max(0, min(359.5, (value.location.x / w) * 359.5))
                        commitHSV()
                    }
            )
        }
    }

    private func currentChannelRGB() -> RGBColor {
        switch activeChannel {
        case 0: return theme.primaryRGB
        case 1: return theme.accentRGB
        case 2: return theme.secondaryAccentRGB
        default: return theme.useCustomSurface ? theme.customSurfaceRGB : theme.palette.surface
        }
    }

    private func syncFromTheme() {
        let rgb = currentChannelRGB()
        let c = rgb.hsv
        hue = c.h; sat = c.s; val = c.v
        hexInput = rgb.hexString
        syncMimoFromTheme()
    }

    private func applyRGB(_ rgb: RGBColor) {
        switch activeChannel {
        case 0:
            theme.primaryRGB = rgb
        case 1:
            theme.accentRGB = rgb
        case 2:
            theme.secondaryAccentRGB = rgb
        default:
            theme.useCustomSurface = true
            theme.customSurfaceRGB = rgb
        }
        let c = rgb.hsv
        hue = c.h; sat = c.s; val = c.v
        hexInput = rgb.hexString
    }

    private func commitHSV() {
        let rgb = RGBColor.fromHSV(h: hue, s: sat, v: val)
        applyRGB(rgb)
    }

    private func currentMimoChannelRGB() -> RGBColor {
        switch activeMimoChannel {
        case 0: return theme.mimoBodyRGB
        case 1: return theme.mimoEyeRGB
        default: return theme.mimoAccentRGB
        }
    }

    private func syncMimoFromTheme() {
        let rgb = currentMimoChannelRGB()
        let c = rgb.hsv
        mimoHue = c.h; mimoSat = c.s; mimoVal = c.v
        mimoHexInput = rgb.hexString
    }

    private func applyMimoRGB(_ rgb: RGBColor) {
        if !theme.mimoUseCustomColors { theme.mimoUseCustomColors = true }
        switch activeMimoChannel {
        case 0: theme.mimoBodyRGB = rgb
        case 1: theme.mimoEyeRGB = rgb
        default: theme.mimoAccentRGB = rgb
        }
        let c = rgb.hsv
        mimoHue = c.h; mimoSat = c.s; mimoVal = c.v
        mimoHexInput = rgb.hexString
    }

    private func mimoChannelButton(title: String, idx: Int) -> some View {
        let isSelected = activeMimoChannel == idx
        return Button {
            Haptics.selection()
            withAnimation(GraviMotion.ui) { activeMimoChannel = idx }
            syncMimoFromTheme()
        } label: {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isSelected ? theme.accentInk : theme.secondaryInk)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(isSelected ? theme.accent : Color.clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var mimoSVCanvasPicker: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width), h = max(1, geo.size.height)
            ZStack {
                LinearGradient(colors: [.white, RGBColor.fromHSV(h: mimoHue, s: 1, v: 1).color], startPoint: .leading, endPoint: .trailing)
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                Circle()
                    .strokeBorder(.white, lineWidth: 2.5)
                    .background(Circle().fill(RGBColor.fromHSV(h: mimoHue, s: mimoSat, v: mimoVal).color))
                    .frame(width: 22, height: 22)
                    .position(x: mimoSat * w, y: (1.0 - mimoVal) * h)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        mimoSat = max(0, min(1, value.location.x / w))
                        mimoVal = max(0, min(1, 1.0 - value.location.y / h))
                        applyMimoRGB(RGBColor.fromHSV(h: mimoHue, s: mimoSat, v: mimoVal))
                    }
            )
        }
    }

    private var mimoHueSlider: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            ZStack {
                LinearGradient(colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red], startPoint: .leading, endPoint: .trailing)
                    .clipShape(Capsule())
                Circle()
                    .fill(RGBColor.fromHSV(h: mimoHue, s: 1, v: 1).color)
                    .overlay(Circle().strokeBorder(.white, lineWidth: 2.5))
                    .frame(width: 20, height: 20)
                    .position(x: (mimoHue / 360.0) * w, y: geo.size.height * 0.5)
            }
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        mimoHue = max(0, min(359.5, (value.location.x / w) * 359.5))
                        applyMimoRGB(RGBColor.fromHSV(h: mimoHue, s: mimoSat, v: mimoVal))
                    }
            )
        }
    }
}
