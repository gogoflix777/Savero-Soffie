import SwiftUI

// MARK: - 8-Provider Source, Backend & Mirror Picker Sheet (Strict /unslop)

struct CinemaSourcePickerSheet: View {
    @Environment(\.dismiss) private var dismiss

    private var cinema: CinemaWatchStore { CinemaWatchStore.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let item = cinema.activeItem {
                        Text(AppStrings.t(
                            "Pilih server pemutar. Server Live Sync mendukung sinkronisasi otomatis saat Nonton Bareng.",
                            en: "Choose a playback server. Live Sync servers support automatic Watch Together sync."
                        ))
                        .font(.system(size: 12.5))
                        .foregroundStyle(theme.secondaryInk)
                        .padding(.horizontal, 4)

                        ForEach(EmbedProviderID.orderedProviders(for: item.mediaType, isWatchTogether: cinema.isWatchTogetherActive)) { provider in
                            providerRow(provider, item: item)
                        }
                    }
                }
                .padding(16)
            }
            .background(theme.canvas.ignoresSafeArea())
            .navigationTitle(AppStrings.t("Pilih Server", en: "Select Server"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(AppStrings.done) { dismiss() }.foregroundStyle(theme.accent)
                }
            }
        }
        .applyAppTheme()
    }

    private func providerRow(_ provider: EmbedProviderID, item: CinemaPlaybackItem) -> some View {
        let isSelected = cinema.activeProvider == provider
        let isSupported = EmbedProviderRegistry.buildURL(provider: provider, item: item, accentColor: theme.accent, secondaryColor: theme.surface) != nil

        return VStack(alignment: .leading, spacing: 10) {
            Button {
                guard isSupported else { return }
                Haptics.selection()
                cinema.switchProvider(provider, mirrorIndex: 0)
                if provider != .embedwave && provider != .vidsrcSh { dismiss() }
            } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(provider.displayName)
                                .font(.system(size: 14.5, weight: .semibold))
                                .foregroundStyle(isSupported ? theme.ink : theme.mutedInk)
                            capabilityBadge(provider.capability)
                            if item.mediaType == .anime && provider.supportsAnimeNative {
                                pillTag("Anime", fg: theme.accentInk, bg: theme.accent)
                            }
                        }
                        HStack(spacing: 8) {
                            Text(provider.badge).font(.system(size: 12)).foregroundStyle(theme.secondaryInk)
                            if provider == .vidfast, let avail = cinema.vidFastAvailable {
                                HStack(spacing: 4) {
                                    Image(systemName: avail ? "checkmark.circle" : "exclamationmark.triangle").font(.system(size: 10.5))
                                    Text(avail ? AppStrings.t("Tersedia", en: "Available") : AppStrings.t("Belum terindeks", en: "Unindexed"))
                                        .font(.system(size: 11, weight: .medium))
                                }
                                .foregroundStyle(avail ? SemanticPalette.success : SemanticPalette.warning)
                            }
                        }
                        if !isSupported {
                            Text(AppStrings.t("Butuh TMDB/IMDb ID", en: "Requires TMDB/IMDb ID"))
                                .font(.system(size: 11)).foregroundStyle(theme.mutedInk)
                        }
                    }
                    Spacer(minLength: 8)
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 18, weight: .regular))
                        .foregroundStyle(isSelected ? theme.accent : theme.mutedInk.opacity(0.6))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!isSupported)

            if isSupported && provider == .embedwave && isSelected { embedWaveSelector }
            if isSupported && provider == .vidsrcSh && isSelected { vidSrcMirrorSelector }
        }
        .padding(12)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isSelected ? theme.accent : theme.separator.opacity(0.6), lineWidth: isSelected ? 1.0 : 0.5)
        )
    }

    private var embedWaveSelector: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(AppStrings.t("Backend EmbedWave", en: "EmbedWave Backend"))
                .font(.system(size: 11.5, weight: .medium)).foregroundStyle(theme.secondaryInk)
            HStack(spacing: 8) {
                ForEach(EmbedWaveServer.allCases) { srv in
                    let active = cinema.embedWaveServer == srv
                    Button { Haptics.selection(); cinema.switchProvider(.embedwave, waveServer: srv); dismiss() } label: {
                        Text(srv.label).font(.system(size: 11.5, weight: active ? .semibold : .medium))
                            .foregroundStyle(active ? theme.accentInk : theme.ink)
                            .padding(.horizontal, 10).frame(height: 28)
                            .background(active ? theme.accent : theme.surface2, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var vidSrcMirrorSelector: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(AppStrings.t("Mirror Resmi VidSrc.sh", en: "Official VidSrc.sh Mirrors"))
                .font(.system(size: 11.5, weight: .medium)).foregroundStyle(theme.secondaryInk)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(EmbedProviderRegistry.vidSrcShHosts.enumerated()), id: \.offset) { idx, host in
                        let active = cinema.vidSrcMirrorIndex == idx
                        Button { Haptics.selection(); cinema.switchProvider(.vidsrcSh, mirrorIndex: idx); dismiss() } label: {
                            Text("#\(idx + 1) \(host)").font(.system(size: 11.5, weight: active ? .semibold : .medium).monospacedDigit())
                                .foregroundStyle(active ? theme.accentInk : theme.ink)
                                .padding(.horizontal, 10).frame(height: 28)
                                .background(active ? theme.accent : theme.surface2, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func capabilityBadge(_ cap: ProviderSyncCapability) -> some View {
        switch cap {
        case .twoWayLiveSync: return pillTag(cap.label, fg: .white, bg: SemanticPalette.success)
        case .telemetryAndStartAt: return pillTag(cap.label, fg: theme.accent, bg: theme.accent.opacity(0.14))
        case .roomStateOnly: return pillTag(cap.label, fg: theme.secondaryInk, bg: theme.surface2)
        }
    }

    private func pillTag(_ text: String, fg: Color, bg: Color) -> some View {
        Text(text)
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(fg)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(bg, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
    }
}
