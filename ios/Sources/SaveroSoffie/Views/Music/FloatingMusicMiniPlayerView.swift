import SwiftUI

// MARK: - Spotify-Exact Floating Mini-Player (Artwork-Tinted Rounded-Rect + Flush 2pt Progress Hairline + Swipe Prev/Next)

struct FloatingMusicMiniPlayerView: View {
    private var music: MusicPlayerEngine { MusicPlayerEngine.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }

    @State private var swipeOffsetX: CGFloat = 0

    private var palette: VinylPalette {
        music.cachedVinylPalette
    }

    var body: some View {
        let _ = theme.palette
        if let track = music.currentTrack {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    // Tappable Artwork + Title/Artist -> Opens Full-Screen Spotify Now Playing Sheet
                    Button {
                        Haptics.tap()
                        music.isFullPlayerPresented = true
                    } label: {
                        HStack(spacing: 10) {
                            ZStack(alignment: .bottomTrailing) {
                                ZStack {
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
                                    .clipped()

                                    if music.isPlaying {
                                        Color.black.opacity(0.32)
                                        MusicMiniEqualizerBars(isPlaying: true, tint: .white, barWidth: 2.0, maxHeight: 11)
                                    }
                                }
                                .frame(width: 40, height: 40)
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                                if music.isJamActive {
                                    Circle()
                                        .fill(SemanticPalette.success)
                                        .frame(width: 9, height: 9)
                                        .overlay(Circle().strokeBorder(Color.black.opacity(0.65), lineWidth: 1.5))
                                        .offset(x: 2, y: 2)
                                        .accessibilityHidden(true)
                                }
                            }

                            VStack(alignment: .leading, spacing: 2) {
                                Text(track.title)
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)

                                HStack(spacing: 4) {
                                    if music.isJamActive {
                                        Text(AppStrings.t("Dengar Bareng", en: "Together"))
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(SemanticPalette.callActiveGreen)
                                        Text("·")
                                            .font(.caption2)
                                            .foregroundStyle(.white.opacity(0.55))
                                    }
                                    Text(track.artist)
                                        .font(.caption2)
                                        .foregroundStyle(.white.opacity(0.76))
                                        .lineLimit(1)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .offset(x: swipeOffsetX * 0.28)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(track.title), \(track.artist). \(AppStrings.t("Ketuk untuk buka pemutar penuh", en: "Tap to open full player"))")

                    // Clean Spotify Transport Controls (44pt HIG targets)
                    HStack(spacing: -4) {
                        Button {
                            Haptics.tap()
                            music.togglePlayPause()
                        } label: {
                            Group {
                                if music.isLoadingStream {
                                    ProgressView()
                                        .controlSize(.small)
                                        .tint(.white)
                                } else {
                                    Image(systemName: music.isPlaying ? "pause.fill" : "play.fill")
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .contentTransition(.symbolEffect(.replace.downUp.byLayer))
                                }
                            }
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(GelatinousPressStyle(scale: 0.90))
                        .accessibilityLabel(music.isPlaying ? AppStrings.t("Jeda", en: "Pause") : AppStrings.t("Putar", en: "Play"))

                        Button {
                            Haptics.tap()
                            music.nextTrack(userInitiated: true)
                        } label: {
                            Image(systemName: "forward.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.86))
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(GelatinousPressStyle(scale: 0.90))
                        .accessibilityLabel(AppStrings.t("Lagu berikutnya", en: "Next track"))

                        Button {
                            Haptics.tap()
                            withAnimation(GraviMotion.ui) {
                                music.stopAndClear()
                            }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.white.opacity(0.62))
                                .frame(width: 38, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(AppStrings.t("Tutup pemutar mini", en: "Close mini player"))
                    }
                }
                .padding(.leading, 8)
                .padding(.trailing, 6)
                .padding(.top, 6)
                .padding(.bottom, 5)

                // Spotify-Exact Flush Bottom 2pt Progress Bar
                MiniPlayerProgressHairline(
                    fillColor: .white,
                    trackColor: .white.opacity(0.22)
                )
                .padding(.horizontal, 10)
                .padding(.bottom, 2)
            }
            .frame(minHeight: MusicDesignTokens.miniPlayerHeight)
            .background {
                RoundedRectangle(cornerRadius: MusicDesignTokens.miniPlayerRadius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                palette.waxDark.opacity(0.96),
                                palette.bgDeep.opacity(0.98)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }
            .overlay(
                RoundedRectangle(cornerRadius: MusicDesignTokens.miniPlayerRadius, style: .continuous)
                    .strokeBorder(
                        music.isJamActive ? SemanticPalette.callActiveGreen.opacity(0.45) : Color.white.opacity(0.14),
                        lineWidth: music.isJamActive ? 0.9 : 0.55
                    )
            )
            .shadow(color: .black.opacity(theme.isLight ? 0.16 : 0.38), radius: 12, y: 5)
            .padding(.horizontal, 10)
            .simultaneousGesture(
                DragGesture(minimumDistance: 18)
                    .onChanged { value in
                        guard abs(value.translation.width) > abs(value.translation.height) * 1.4 else { return }
                        swipeOffsetX = max(-42, min(42, value.translation.width))
                    }
                    .onEnded { value in
                        let dx = value.translation.width
                        let dy = value.translation.height
                        withAnimation(MusicDesignTokens.springMotion) {
                            swipeOffsetX = 0
                        }
                        guard abs(dx) > abs(dy) * 1.4 else { return }
                        if dx <= -36 {
                            Haptics.selection()
                            music.nextTrack(userInitiated: true)
                        } else if dx >= 36 {
                            Haptics.selection()
                            music.previousTrack()
                        }
                    }
            )
        }
    }

    private var artworkPlaceholder: some View {
        ZStack {
            Color.white.opacity(0.12)
            Image(systemName: "music.note")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white.opacity(0.75))
                .accessibilityHidden(true)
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
                Capsule()
                    .fill(trackColor)
                Capsule()
                    .fill(fillColor)
                    .frame(width: max(0, geo.size.width * CGFloat(clock.progressRatio)))
            }
        }
        .frame(height: 2)
        .accessibilityHidden(true)
    }
}
