import SwiftUI

// MARK: - Map 2.0 Layer, Style, Weather & Real-Time Solar Control Sheet

struct MapLayerPickerSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @Binding var mapStyleIndex: Int
    @Binding var is3DMode: Bool
    @Binding var fogDisplayMode: MapFogDisplayMode
    @Binding var layerMode: MapLayerMode

    let onRefreshWeather: () -> Void

    private var theme: ThemeEngine { ThemeEngine.shared }
    private var weatherStore: MapWeatherSolarStore { MapWeatherSolarStore.shared }

    private var togetherCellsCount: Int {
        store.visitedFogCells.filter(\.visitedTogether).count
    }

    var body: some View {
        let _ = theme.palette
        let activeSolar = weatherStore.effectiveSolarPhase(activeProfile: store.activeProfile)

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // 1. Gaya Peta & 3D Camera
                    sectionCard(title: AppStrings.t("Tampilan Peta 3D", en: "3D Map Style")) {
                        HStack(spacing: 10) {
                            styleOption(idx: 0, title: AppStrings.t("Standar 3D", en: "Standard 3D"), icon: "map.fill")
                            styleOption(idx: 1, title: AppStrings.t("Hybrid", en: "Hybrid"), icon: "square.3.layers.3d")
                            styleOption(idx: 2, title: AppStrings.t("Satelit", en: "Satellite"), icon: "globe.asia.australia.fill")
                        }

                        Divider().overlay(theme.separator)

                        Toggle(isOn: $is3DMode) {
                            HStack(spacing: 10) {
                                Image(systemName: "view.3d")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(theme.accent)
                                    .frame(width: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(AppStrings.t("Kamera 3D & Bangunan Timbul", en: "3D Camera & Elevated Buildings"))
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(theme.ink)
                                    Text(AppStrings.t("Sudut pandang miring 48° dengan landmark 3D", en: "48° tilted perspective with 3D landmarks"))
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(theme.secondaryInk)
                                }
                            }
                        }
                        .tint(theme.accent)
                    }

                    // 2. Fog-of-War, Heatmap & Layer Visibility
                    sectionCard(title: AppStrings.t("Fog-of-War & Jejak Berdua", en: "Fog-of-War & Couple Layers")) {
                        HStack(spacing: 8) {
                            ForEach([MapFogDisplayMode.clean, .fogAndHeat, .heatOnly]) { mode in
                                let sel = fogDisplayMode == mode
                                Button {
                                    Haptics.selection()
                                    withAnimation(.easeOut(duration: 0.18)) {
                                        fogDisplayMode = mode
                                    }
                                } label: {
                                    VStack(spacing: 5) {
                                        Image(systemName: mode.systemImage)
                                            .font(.system(size: 16, weight: .semibold))
                                        Text(mode.shortLabel)
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .lineLimit(1)
                                    }
                                    .foregroundStyle(sel ? theme.accentInk : theme.ink)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(sel ? theme.accent : theme.surface2, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        // Compact Fog Stats + Heatmap Color Legend
                        HStack(spacing: 12) {
                            Label("\(store.visitedFogCells.count) \(AppStrings.t("area terbuka", en: "explored"))", systemImage: "sparkles")
                                .font(.system(size: 12, weight: .medium).monospacedDigit())
                                .foregroundStyle(theme.ink)
                            Spacer()
                            Label("\(togetherCellsCount) \(AppStrings.t("berdua", en: "together"))", systemImage: "heart.fill")
                                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                .foregroundStyle(theme.accent)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(theme.surface2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                        if fogDisplayMode != .clean {
                            HStack(spacing: 14) {
                                legendDot(color: SemanticPalette.destructive, label: AppStrings.t("Kencan Berdua", en: "Together"))
                                legendDot(color: SemanticPalette.warning, label: AppStrings.t("Sering", en: "Frequent"))
                                legendDot(color: SemanticPalette.info, label: AppStrings.t("Solo", en: "Solo"))
                            }
                            .padding(.top, 2)
                        }

                        Divider().overlay(theme.separator)

                        VStack(alignment: .leading, spacing: 8) {
                            Text(AppStrings.t("Filter Marker Peta", en: "Visible Map Markers"))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(theme.secondaryInk)

                            HStack(spacing: 6) {
                                ForEach(MapLayerMode.allCases) { mode in
                                    let sel = layerMode == mode
                                    Button {
                                        Haptics.selection()
                                        layerMode = mode
                                    } label: {
                                        Text(mode.title)
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(sel ? theme.accentInk : theme.ink)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 7)
                                            .background(sel ? theme.accent : theme.surface2, in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    // 3. Cuaca Real-Time & Fase Matahari (Open-Meteo)
                    sectionCard(title: AppStrings.t("Cuaca & Waktu Matahari Real-Time", en: "Real-Time Weather & Solar Cycle")) {
                        // Partner vs Me Weather Comparison Cards
                        HStack(spacing: 10) {
                            ForEach(CoupleProfile.allCases, id: \.self) { profile in
                                let snap = weatherStore.weather(for: profile)
                                let name = store.displayName(for: profile)
                                let area = store.resolvedLocationLabel(for: profile)
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 6) {
                                        Image(systemName: snap?.symbolName ?? "cloud.sun.fill")
                                            .font(.system(size: 18, weight: .semibold))
                                            .symbolRenderingMode(.multicolor)
                                        Text(snap?.roundedTempText ?? "—")
                                            .font(.system(size: 18, weight: .bold).monospacedDigit())
                                            .foregroundStyle(theme.ink)
                                        Spacer(minLength: 0)
                                    }
                                    Text(name)
                                        .font(.system(size: 12.5, weight: .bold))
                                        .foregroundStyle(theme.ink)
                                        .lineLimit(1)
                                    Text("\(snap?.kind.shortLabel ?? AppStrings.t("Memuat...", en: "Loading...")) · \(area)")
                                        .font(.system(size: 11))
                                        .foregroundStyle(theme.secondaryInk)
                                        .lineLimit(1)
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(theme.surface2, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                        }

                        Toggle(isOn: Binding(
                            get: { weatherStore.isWeatherEffectsEnabled },
                            set: { weatherStore.isWeatherEffectsEnabled = $0 }
                        )) {
                            HStack(spacing: 10) {
                                Image(systemName: "cloud.rain.fill")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(theme.accent)
                                    .frame(width: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(AppStrings.t("Efek Atmosfer & Hujan", en: "Live Rain & Sky Effects"))
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(theme.ink)
                                    Text(AppStrings.t("Otomatis hemat daya saat suhu HP meningkat", en: "Auto-throttled under thermal load"))
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(theme.secondaryInk)
                                }
                            }
                        }
                        .tint(theme.accent)

                        Divider().overlay(theme.separator)

                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(AppStrings.t("Efek Cuaca", en: "Weather Preview"))
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(theme.secondaryInk)
                                Spacer()
                                Text(weatherStore.effectiveWeatherKind(activeProfile: store.activeProfile).shortLabel)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(theme.accent)
                            }

                            HStack(spacing: 6) {
                                ForEach(WeatherPreviewMode.allCases) { mode in
                                    let sel = weatherStore.weatherOverride == mode
                                    Button {
                                        Haptics.selection()
                                        withAnimation(.easeOut(duration: 0.18)) {
                                            weatherStore.weatherOverride = mode
                                        }
                                    } label: {
                                        HStack(spacing: 4) {
                                            Image(systemName: mode.systemImage)
                                                .font(.system(size: 11, weight: .semibold))
                                            Text(mode.title)
                                                .font(.system(size: 11.5, weight: .semibold))
                                                .lineLimit(1)
                                        }
                                        .foregroundStyle(sel ? theme.accentInk : theme.ink)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 7)
                                        .background(sel ? theme.accent : theme.surface2, in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        Divider().overlay(theme.separator)

                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(AppStrings.t("Pencahayaan Siang / Malam", en: "Day / Night Lighting"))
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(theme.secondaryInk)
                                Spacer()
                                Label(activeSolar.title, systemImage: activeSolar.systemImage)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(theme.accent)
                            }

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(SolarPreviewMode.allCases) { mode in
                                        let sel = weatherStore.solarOverride == mode
                                        Button {
                                            Haptics.selection()
                                            withAnimation(.easeOut(duration: 0.2)) {
                                                weatherStore.solarOverride = mode
                                            }
                                        } label: {
                                            HStack(spacing: 4) {
                                                Image(systemName: mode.systemImage)
                                                    .font(.system(size: 11, weight: .semibold))
                                                Text(mode.title)
                                                    .font(.system(size: 12, weight: .semibold))
                                            }
                                            .foregroundStyle(sel ? theme.accentInk : theme.ink)
                                            .padding(.horizontal, 11)
                                            .padding(.vertical, 7)
                                            .background(sel ? theme.accent : theme.surface2, in: Capsule())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }

                        Button {
                            Haptics.tap()
                            onRefreshWeather()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 12, weight: .semibold))
                                Text(weatherStore.isRefreshing
                                     ? AppStrings.t("Memperbarui Open-Meteo...", en: "Refreshing Open-Meteo...")
                                     : AppStrings.t("Perbarui Cuaca Sekarang", en: "Refresh Weather Now"))
                                    .font(.system(size: 12.5, weight: .semibold))
                            }
                            .foregroundStyle(theme.accent)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(theme.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
            .background(theme.canvas.ignoresSafeArea())
            .navigationTitle(AppStrings.t("Layer & Suasana Peta", en: "Map Layers & Atmosphere"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(AppStrings.done) { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(theme.accent)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .applyAppTheme()
    }

    private func styleOption(idx: Int, title: String, icon: String) -> some View {
        let sel = mapStyleIndex == idx
        return Button {
            Haptics.selection()
            mapStyleIndex = idx
        } label: {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(sel ? theme.accentInk : theme.ink)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(sel ? theme.accent : theme.surface2, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(theme.secondaryInk)
        }
    }

    private func sectionCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(theme.secondaryInk)
                .padding(.leading, 4)

            VStack(alignment: .leading, spacing: 12) {
                content()
            }
            .padding(14)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(theme.separator, lineWidth: 0.65)
            )
        }
    }
}
