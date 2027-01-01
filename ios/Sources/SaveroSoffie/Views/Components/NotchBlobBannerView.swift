import SwiftUI

// MARK: - Gravi Pure-Black Notch-Blob In-App Notification (Liquid Metaball Spring Drop from iPhone Poni)

struct NotchBlobBannerView: View {
    let message: String?
    let onDismiss: () -> Void

    @State private var displayedText: String = ""
    @State private var morphProgress: CGFloat = 0.0
    @State private var dragOffsetY: CGFloat = 0.0
    @State private var isMounted: Bool = false

    private var iconName: String {
        let lower = displayedText.lowercased()
        if lower.contains("gagal") || lower.contains("error") || lower.contains("salah") || lower.contains("belum") {
            return "exclamationmark.circle.fill"
        }
        if lower.contains("hapus") || lower.contains("deleted") || lower.contains("removed") {
            return "trash.fill"
        }
        if lower.contains("salin") || lower.contains("copied") {
            return "doc.on.doc.fill"
        }
        if lower.contains("hati") || lower.contains("heart") || lower.contains("bertemu") || lower.contains("favorit") {
            return "heart.fill"
        }
        if lower.contains("instant") || lower.contains("foto") || lower.contains("memori") {
            return "camera.fill"
        }
        if lower.contains("panggilan") || lower.contains("call") {
            return "phone.fill"
        }
        if lower.contains("sampai") || lower.contains("arrived") || lower.contains("lokasi") {
            return "location.fill"
        }
        return "checkmark.circle.fill"
    }

    private var iconTint: Color {
        let lower = displayedText.lowercased()
        if lower.contains("gagal") || lower.contains("error") || lower.contains("salah") {
            return SemanticPalette.destructive
        }
        if lower.contains("hati") || lower.contains("heart") || lower.contains("bertemu") || lower.contains("favorit") {
            return ThemeEngine.shared.accent
        }
        return Color.white.opacity(0.86)
    }

    var body: some View {
        Group {
            if isMounted {
                VStack(spacing: 0) {
                    NotchBlobMorphStage(
                        progress: morphProgress,
                        dragOffsetY: dragOffsetY,
                        text: displayedText,
                        iconName: iconName,
                        iconTint: iconTint,
                        onDragChanged: { dy in
                            dragOffsetY = dy
                        },
                        onDragEnded: { shouldDismiss in
                            if shouldDismiss {
                                Haptics.tap()
                                retractAndDismiss()
                            } else {
                                withAnimation(.interpolatingSpring(stiffness: 360, damping: 23.6)) {
                                    dragOffsetY = 0
                                }
                            }
                        },
                        onTap: {
                            Haptics.tap()
                            retractAndDismiss()
                        }
                    )
                    Spacer(minLength: 0)
                        .allowsHitTesting(false)
                }
                .ignoresSafeArea(edges: .top)
            }
        }
        .onChange(of: message) { _, next in
            if let next, !next.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                present(text: next)
            } else if isMounted {
                retractToNotch()
            }
        }
        .onAppear {
            if let initial = message, !initial.isEmpty {
                present(text: initial)
            }
        }
    }

    private func present(text: String) {
        let cleaned = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "✓", with: "")
            .replacingOccurrences(of: "★", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        displayedText = cleaned
        dragOffsetY = 0

        if !isMounted {
            morphProgress = 0
            isMounted = true
            Task { @MainActor in
                await Task.yield()
                // Exact Gravi spring constants (k = 360, c = 23.6, ζ ≈ 0.62 -> juicy ~8% overshoot out of iPhone notch!)
                withAnimation(.interpolatingSpring(stiffness: 360, damping: 23.6)) {
                    morphProgress = 1.0
                }
            }
        } else {
            // Subtle spring pulse when a fresh banner replaces an already-visible blob
            withAnimation(.interpolatingSpring(stiffness: 460, damping: 25.2)) {
                morphProgress = 0.88
            }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(70))
                withAnimation(.interpolatingSpring(stiffness: 360, damping: 23.6)) {
                    morphProgress = 1.0
                }
            }
        }
    }

    private func retractAndDismiss() {
        retractToNotch()
        onDismiss()
    }

    private func retractToNotch() {
        withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
            morphProgress = 0.0
            dragOffsetY = 0.0
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(310))
            if morphProgress <= 0.02 && message == nil {
                isMounted = false
            }
        }
    }
}

/// GPU Metal Metaball Canvas + Synchronized Text Layer that organically pours out of the top-center iPhone Notch (poni)
private struct NotchBlobMorphStage: View, Animatable {
    nonisolated var progress: CGFloat
    nonisolated var dragOffsetY: CGFloat
    let text: String
    let iconName: String
    let iconTint: Color
    let onDragChanged: (CGFloat) -> Void
    let onDragEnded: (Bool) -> Void
    let onTap: () -> Void

    nonisolated var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(progress, dragOffsetY) }
        set {
            progress = newValue.first
            dragOffsetY = newValue.second
        }
    }

    var body: some View {
        let safeTop = ScreenSafeAreaMetrics.topInset
        let p = progress
        let clampedP = max(0.0, min(1.15, p))
        let contentAlpha = max(0.0, min(1.0, (p - 0.34) / 0.42))
        let contentScale = 0.86 + 0.14 * max(0.0, min(1.0, (p - 0.18) / 0.65))
        let detachedRimAlpha = max(0.0, min(1.0, (p - 0.60) / 0.30))

        // Estimate compact pill width based on message length (tucked cleanly under Notch / Dynamic Island without colliding with headers)
        let targetWidth = min(292.0, max(156.0, CGFloat(text.count) * 7.1 + 48.0))
        let targetHeight: CGFloat = text.count > 34 ? 44.0 : 34.0

        // Morph from hidden notch size (120x24) to compact pill size
        let pillHeight = 24.0 + (targetHeight - 24.0) * max(0.0, min(1.10, clampedP))

        // Vertical drop directly out of the center of the iPhone poni — hugs status-bar seam tightly
        let startCenterY: CGFloat = 12.0
        let restCenterY: CGFloat = max(safeTop - 2.0, 42.0) + targetHeight * 0.5
        let currentCenterY = startCenterY + (restCenterY - startCenterY) * p + dragOffsetY
        let stageHeight = restCenterY + targetHeight + 28.0

        // Liquid metaball neck fades smoothly once the blob drops clear of the notch,
        // and re-engages organically when user swipes the blob back up toward the poni.
        let dragProgressDelta = dragOffsetY / max(1.0, restCenterY - startCenterY)
        let effectiveP = p + dragProgressDelta
        let notchSeedOpacity = max(0.0, min(1.0, 1.35 - effectiveP * 1.05))

        GeometryReader { geo in
            let maxWidth = max(220.0, min(332.0, geo.size.width - 36.0))
            let clampedTargetW = min(maxWidth, targetWidth)
            let responsivePillW = 122.0 + (clampedTargetW - 122.0) * max(0.0, min(1.12, clampedP))

            ZStack(alignment: .top) {
                // 1. Metal GPU Liquid Metaball Canvas: Organic Pure-Black #000000 Blob Emerging from Notch
                Canvas { ctx, size in
                    let cx = size.width * 0.5
                    ctx.addFilter(.alphaThreshold(min: 0.48, color: .black))
                    ctx.addFilter(.blur(radius: 9.5))
                    ctx.drawLayer { layer in
                        // Fixed black anchor inside iPhone hardware poni (creates gooey liquid bridge while emerging/retracting)
                        if notchSeedOpacity > 0.01 {
                            let notchW: CGFloat = 124.0
                            let notchH: CGFloat = 28.0
                            let notchRect = CGRect(x: cx - notchW * 0.5, y: -4.0, width: notchW, height: notchH)
                            layer.fill(
                                Path(roundedRect: notchRect, cornerRadius: 14.0),
                                with: .color(.black.opacity(notchSeedOpacity))
                            )
                        }

                        // Emerging matte-black Dynamic Island blob capsule
                        let pillRect = CGRect(
                            x: cx - responsivePillW * 0.5,
                            y: currentCenterY - pillHeight * 0.5,
                            width: responsivePillW,
                            height: pillHeight
                        )
                        layer.fill(
                            Path(roundedRect: pillRect, cornerRadius: pillHeight * 0.5),
                            with: .color(.black)
                        )
                    }
                }
                .frame(width: geo.size.width, height: stageHeight)
                .shadow(color: .black.opacity(0.28 * Double(detachedRimAlpha)), radius: 14, y: 6)
                .allowsHitTesting(false)

                // 2. Crisp Specular Micro-Rim + Clean /unslop White Label Inside the Pure-Black Blob
                // Gestures & contentShape MUST stay BEFORE .position() so surrounding header buttons remain 100% tappable!
                HStack(spacing: 8) {
                    Image(systemName: iconName)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(iconTint)

                    Text(text)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 15)
                .frame(width: max(120, responsivePillW), height: max(26, pillHeight))
                .overlay(
                    Capsule()
                        .strokeBorder(Color.white.opacity(0.11 * Double(detachedRimAlpha)), lineWidth: 0.6)
                )
                .contentShape(Capsule())
                .onTapGesture {
                    onTap()
                }
                .gesture(
                    DragGesture(minimumDistance: 6, coordinateSpace: .global)
                        .onChanged { value in
                            let dy = value.translation.height
                            if dy < 0 {
                                onDragChanged(max(-56.0, dy))
                            } else {
                                onDragChanged(min(18.0, dy * 0.25))
                            }
                        }
                        .onEnded { value in
                            let shouldDismiss = value.translation.height < -14.0 || value.predictedEndTranslation.height < -32.0
                            onDragEnded(shouldDismiss)
                        }
                )
                .opacity(Double(contentAlpha))
                .scaleEffect(contentScale)
                .position(x: geo.size.width * 0.5, y: currentCenterY)
            }
            .frame(width: geo.size.width, height: stageHeight, alignment: .top)
        }
        .frame(height: stageHeight)
    }
}
