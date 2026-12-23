import SwiftUI

// MARK: - Global Floating Mini-Player Pill (Liquid Glass, Sits Cleanly Above Tab Bar)

struct FloatingMusicMiniPlayerView: View {
    private var music: MusicPlayerEngine { MusicPlayerEngine.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        if let track = music.currentTrack {
            VStack(spacing: 0) {
                HStack(spacing: 11) {
                    // Album Cover + Live Jam Dot
                    ZStack(alignment: .bottomTrailing) {
                        Group {
                            if let artURL = track.resolvedArtworkURL {
                                CachedRemoteImage(url: artURL, maxPixelSize: 160) { img in
                                    img.resizable().scaledToFill()
                                } placeholder: {
                                    artworkPlaceholder
                                }
                            } else {
                                artworkPlaceholder
                            }
                        }
                        .frame(width: 40, height: 40)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                        if music.isJamActive {
                            Circle()
                                .fill(SemanticPalette.success)
                                .frame(width: 10, height: 10)
                                .overlay(Circle().strokeBorder(theme.surface, lineWidth: 1.5))
                                .offset(x: 2, y: 2)
                        }
                    }

                    // Track Title + Subtitle
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(theme.ink)
                            .lineLimit(1)
                        HStack(spacing: 4) {
                            if music.isJamActive {
                                Text(AppStrings.t("Dengar Bareng", en: "Listening Together"))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(ThemeEngine.shared.accent)
                                Text("·")
                                    .font(.system(size: 11))
                                    .foregroundStyle(theme.mutedInk)
                            }
                            Text(track.artist)
                                .font(.system(size: 11.5))
                                .foregroundStyle(theme.secondaryInk)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    // Transport Controls
                    HStack(spacing: 4) {
                        Button {
                            Haptics.tap()
                            music.togglePlayPause()
                        } label: {
                            Group {
                                if music.isLoadingStream {
                                    ProgressView()
                                        .controlSize(.small)
                                        .tint(theme.ink)
                                } else {
                                    Image(systemName: music.isPlaying ? "pause.fill" : "play.fill")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(theme.ink)
                                        .contentTransition(.symbolEffect(.replace.downUp.byLayer))
                                }
                            }
                            .frame(width: 34, height: 34)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(GelatinousPressStyle(scale: 0.90))

                        Button {
                            Haptics.tap()
                            music.nextTrack(userInitiated: true)
                        } label: {
                            Image(systemName: "forward.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(theme.ink.opacity(0.85))
                                .frame(width: 32, height: 34)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(GelatinousPressStyle(scale: 0.90))

                        Button {
                            Haptics.tap()
                            withAnimation(GraviMotion.ui) {
                                music.stopAndClear()
                            }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundStyle(theme.mutedInk)
                                .frame(width: 26, height: 34)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
                .onTapGesture {
                    Haptics.tap()
                    music.isFullPlayerPresented = true
                }

                // Crisp 2pt progress hairline isolated in leaf view (only this 2pt bar redraws at 10Hz!)
                MiniPlayerProgressHairline(
                    fillColor: music.isJamActive ? theme.accent : theme.accent,
                    trackColor: theme.ink.opacity(0.08)
                )
                .padding(.horizontal, 14)
            }
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(theme.separator.opacity(0.75), lineWidth: 0.65)
            )
            .shadow(color: Color.black.opacity(theme.isLight ? 0.10 : 0.34), radius: 14, y: 5)
            .padding(.horizontal, 14)
        }
    }

    private var artworkPlaceholder: some View {
        ZStack {
            theme.surface2
            Image(systemName: "music.note")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(theme.accent)
        }
    }
}

private struct MiniPlayerProgressHairline: View {
    let fillColor: Color
    let trackColor: Color
    private var clock: MusicPlaybackClock { MusicPlaybackClock.shared }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(trackColor)
                Rectangle()
                    .fill(fillColor)
                    .frame(width: geo.size.width * CGFloat(clock.progressRatio))
            }
        }
        .frame(height: 2)
    }
}
