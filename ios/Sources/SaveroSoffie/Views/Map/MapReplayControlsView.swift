import SwiftUI

// MARK: - Map 2.0 Interactive Cinematic 3D Putar Jejak Replay Bar

struct MapReplayControlsView: View {
    let currentPin: MemoryPin
    let currentIndex: Int
    let totalCount: Int
    let photoURL: URL?
    let isPaused: Bool
    let speedMultiplier: Double

    let onPrev: () -> Void
    let onTogglePlayPause: () -> Void
    let onNext: () -> Void
    let onToggleSpeed: () -> Void
    let onOpenDetail: () -> Void
    let onStop: () -> Void

    private var theme: ThemeEngine { ThemeEngine.shared }

    private var progressRatio: Double {
        guard totalCount > 1 else { return 1.0 }
        return Double(currentIndex + 1) / Double(totalCount)
    }

    var body: some View {
        let _ = theme.palette

        VStack(spacing: 10) {
            // Top Row: Photo Thumbnail + Title / Date / Story Snippet + Close
            HStack(spacing: 11) {
                ZStack {
                    if let photoURL {
                        CachedRemoteImage(url: photoURL, maxPixelSize: 160) { img in
                            img.resizable().scaledToFill()
                        } placeholder: {
                            theme.surface2
                        }
                    } else {
                        currentPin.category.tintColor.opacity(0.20)
                        Image(systemName: currentPin.category.systemImage)
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(currentPin.category.tintColor)
                    }
                }
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(theme.separator, lineWidth: 0.7)
                )
                .onTapGesture {
                    Haptics.tap()
                    onOpenDetail()
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("\(currentIndex + 1)/\(totalCount)")
                            .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                            .foregroundStyle(theme.accentInk)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2)
                            .background(theme.accent, in: Capsule())

                        Text(JakartaDate.formatDisplay(currentPin.date))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(theme.secondaryInk)
                            .lineLimit(1)
                    }

                    Text(currentPin.title)
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(theme.ink)
                        .lineLimit(1)

                    if !currentPin.description.isEmpty {
                        Text(currentPin.description)
                            .font(.system(size: 11.5))
                            .foregroundStyle(theme.secondaryInk)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                Button {
                    Haptics.tap()
                    onStop()
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(theme.secondaryInk)
                        .frame(width: 32, height: 32)
                        .background(theme.surface2, in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(AppStrings.t("Tutup putar jejak", en: "Stop replay"))
            }

            // Progress Bar
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(theme.surface2)
                        .frame(height: 4)
                    Capsule()
                        .fill(theme.accent)
                        .frame(width: max(8, geo.size.width * progressRatio), height: 4)
                        .animation(.easeOut(duration: 0.25), value: progressRatio)
                }
            }
            .frame(height: 4)

            // Transport Controls: Speed · Prev · Play/Pause · Next · Detail
            HStack(spacing: 10) {
                Button {
                    Haptics.selection()
                    onToggleSpeed()
                } label: {
                    Text(speedMultiplier > 1.5 ? "2×" : "1×")
                        .font(.system(size: 12, weight: .bold).monospacedDigit())
                        .foregroundStyle(theme.ink)
                        .frame(width: 38, height: 34)
                        .background(theme.surface2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.95))

                Spacer(minLength: 4)

                Button {
                    Haptics.tap()
                    onPrev()
                } label: {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(currentIndex > 0 ? theme.ink : theme.mutedInk)
                        .frame(width: 38, height: 34)
                        .background(theme.surface2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .disabled(currentIndex <= 0)
                .buttonStyle(GelatinousPressStyle(scale: 0.95))

                Button {
                    Haptics.tap()
                    onTogglePlayPause()
                } label: {
                    Image(systemName: isPaused ? "play.fill" : "pause.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(theme.accentInk)
                        .frame(width: 48, height: 36)
                        .background(theme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.95))

                Button {
                    Haptics.tap()
                    onNext()
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(currentIndex + 1 < totalCount ? theme.ink : theme.mutedInk)
                        .frame(width: 38, height: 34)
                        .background(theme.surface2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .disabled(currentIndex + 1 >= totalCount)
                .buttonStyle(GelatinousPressStyle(scale: 0.95))

                Spacer(minLength: 4)

                Button {
                    Haptics.tap()
                    onOpenDetail()
                } label: {
                    Text(AppStrings.t("Detail", en: "Info"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.ink)
                        .padding(.horizontal, 11)
                        .frame(height: 34)
                        .background(theme.surface2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.95))
            }
        }
        .padding(14)
        .adaptiveAppChrome(shape: .roundedRect(20), interactive: false, emphasis: .highContrast)
    }
}
