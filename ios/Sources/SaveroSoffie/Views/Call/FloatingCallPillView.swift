import Observation
import SwiftUI

// MARK: - Shared Live Call HUD State (Bridges Persistent CallOverlayView & FloatingCallPillView)

@MainActor
@Observable
final class ActiveCallHUDState {
    static let shared = ActiveCallHUDState()

    var isMinimized: Bool = false
    var elapsedSeconds: Int = 0
    var peer: ChatThreadKind = .partner
    var isVideo: Bool = false
    var isConnected: Bool = false
    var isMuted: Bool = false
    var isSpeakerOn: Bool = true
    var remoteSpeaking: Bool = false
    var localSpeaking: Bool = false
    var partnerDisplayName: String = ""

    var onToggleMute: (() -> Void)? = nil
    var onToggleSpeaker: (() -> Void)? = nil
    var onExpand: (() -> Void)? = nil
    var onEndCall: (() -> Void)? = nil
    var onOpenCinemaPicker: (() -> Void)? = nil
    var onOpenMusicPicker: (() -> Void)? = nil

    private init() {}

    var formattedDuration: String {
        String(format: "%02d:%02d", elapsedSeconds / 60, elapsedSeconds % 60)
    }

    func reset() {
        isMinimized = false
        elapsedSeconds = 0
        peer = .partner
        isVideo = false
        isConnected = false
        isMuted = false
        isSpeakerOn = true
        remoteSpeaking = false
        localSpeaking = false
        partnerDisplayName = ""
        onToggleMute = nil
        onToggleSpeaker = nil
        onExpand = nil
        onEndCall = nil
        onOpenCinemaPicker = nil
        onOpenMusicPicker = nil
    }
}

// MARK: - Draggable Liquid Glass Floating Call Pill (Always Above Cinema Player & Tabs)

private struct FloatingCallPillSizeKey: PreferenceKey {
    static let defaultValue: CGSize = CGSize(width: 286, height: 50)
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        let next = nextValue()
        if next.width > 10 && next.height > 10 { value = next }
    }
}

struct FloatingCallPillView: View {
    @Environment(AppStore.self) private var store

    var onExpand: (() -> Void)? = nil
    var onEndCall: (() -> Void)? = nil

    @State private var settledPosition: CGPoint?
    @State private var dragTranslation: CGSize = .zero
    @State private var pillSize: CGSize = CGSize(width: 286, height: 50)

    private var theme: ThemeEngine { ThemeEngine.shared }
    private var hud: ActiveCallHUDState { ActiveCallHUDState.shared }
    private var isSpeaking: Bool { hud.remoteSpeaking || hud.localSpeaking }

    private var resolvedPeerName: String {
        if hud.peer == .mimo { return "Mimo" }
        return hud.partnerDisplayName.isEmpty ? store.partnerDisplayName : hud.partnerDisplayName
    }

    private var indicatorColor: Color {
        if hud.peer == .mimo { return isSpeaking ? theme.accent : SemanticPalette.callActiveGreen }
        return hud.isConnected ? SemanticPalette.callActiveGreen : SemanticPalette.warning
    }

    var body: some View {
        let _ = theme.palette
        GeometryReader { geo in
            let bounds = safeDragBounds(for: geo.size)
            let anchor = clamped(settledPosition ?? CGPoint(x: geo.size.width * 0.5, y: bounds.minY), within: bounds)
            let livePoint = clamped(
                CGPoint(x: anchor.x + dragTranslation.width, y: anchor.y + dragTranslation.height),
                within: bounds
            )

            pillContent
                .contentShape(Capsule())
                .background(GeometryReader { Color.clear.preference(key: FloatingCallPillSizeKey.self, value: $0.size) })
                .onPreferenceChange(FloatingCallPillSizeKey.self) { pillSize = $0 }
                .gesture(
                    DragGesture(minimumDistance: 6, coordinateSpace: .named("callPillCanvas"))
                        .onChanged { value in
                            withAnimation(GraviMotion.drag) { dragTranslation = value.translation }
                        }
                        .onEnded { value in
                            let predicted = CGPoint(
                                x: anchor.x + value.predictedEndTranslation.width,
                                y: anchor.y + value.predictedEndTranslation.height
                            )
                            let snapped = snappedPosition(for: predicted, containerSize: geo.size, bounds: bounds)
                            withAnimation(GraviMotion.ui) {
                                settledPosition = snapped
                                dragTranslation = .zero
                            }
                            Haptics.selection()
                        }
                )
                .position(livePoint)
        }
        .coordinateSpace(name: "callPillCanvas")
        .ignoresSafeArea(.keyboard)
    }

    private var pillContent: some View {
        HStack(spacing: 8) {
            Button {
                Haptics.tap()
                if let onExpand { onExpand() }
                else if let hudExpand = hud.onExpand { hudExpand() }
                else { withAnimation(GraviMotion.geo) { hud.isMinimized = false } }
            } label: {
                HStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .fill(indicatorColor.opacity(isSpeaking ? 0.28 : 0.0))
                            .frame(width: isSpeaking ? 16 : 9, height: isSpeaking ? 16 : 9)
                        Circle().fill(indicatorColor).frame(width: 8, height: 8)
                    }
                    .frame(width: 16, height: 16)
                    .animation(GraviMotion.ui, value: isSpeaking)

                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4) {
                            Text(resolvedPeerName)
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .foregroundStyle(theme.ink)
                                .lineLimit(1)
                            if hud.isVideo {
                                Image(systemName: "video.fill")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(theme.accent)
                            }
                        }
                        Text(hud.isConnected || hud.elapsedSeconds > 0
                             ? hud.formattedDuration
                             : AppStrings.t("Menyambung...", en: "Connecting..."))
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .foregroundStyle(theme.secondaryInk)
                            .lineLimit(1)
                    }
                }
                .padding(.leading, 4)
                .padding(.trailing, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(AppStrings.t("Buka panggilan layar penuh", en: "Expand call to fullscreen"))

            Rectangle().fill(theme.separator).frame(width: 0.7, height: 22)

            if hud.peer == .partner {
                pillActionButton(
                    icon: hud.isMuted ? "mic.slash.fill" : "mic.fill",
                    isHighlighted: hud.isMuted,
                    label: hud.isMuted ? AppStrings.t("Nyalakan mikrofon", en: "Unmute") : AppStrings.t("Bisukan mikrofon", en: "Mute")
                ) { hud.onToggleMute?() }
            }

            pillActionButton(
                icon: hud.isSpeakerOn ? "speaker.wave.2.fill" : "speaker.fill",
                isHighlighted: hud.isSpeakerOn,
                label: hud.isSpeakerOn ? AppStrings.t("Matikan speaker", en: "Speaker off") : AppStrings.t("Nyalakan speaker", en: "Speaker on")
            ) { hud.onToggleSpeaker?() }

            Button {
                Haptics.warning()
                if let onEndCall { onEndCall() } else { hud.onEndCall?() }
            } label: {
                Image(systemName: "phone.down.fill")
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(SemanticPalette.callEndRed, in: Circle())
            }
            .buttonStyle(GelatinousPressStyle(scale: 0.88))
            .accessibilityLabel(AppStrings.t("Akhiri panggilan", en: "End call"))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .liquidGlassPill(interactive: true)
    }

    private func pillActionButton(icon: String, isHighlighted: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Image(systemName: icon)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(isHighlighted ? theme.accentInk : theme.ink)
                .frame(width: 34, height: 34)
                .background(isHighlighted ? theme.accent : theme.surface2.opacity(0.85), in: Circle())
        }
        .buttonStyle(GelatinousPressStyle(scale: 0.88))
        .accessibilityLabel(label)
    }

    private func safeDragBounds(for size: CGSize) -> CGRect {
        let halfW = min(pillSize.width * 0.5, max(80, size.width * 0.5 - 12))
        let halfH = max(24, pillSize.height * 0.5)
        let minX = min(size.width * 0.5, 12 + halfW)
        let maxX = max(size.width * 0.5, size.width - 12 - halfW)
        let minY = min(size.height * 0.5, 10 + halfH)
        let maxY = max(minY, size.height - 92 - halfH)
        return CGRect(x: minX, y: minY, width: max(0, maxX - minX), height: max(0, maxY - minY))
    }

    private func clamped(_ point: CGPoint, within bounds: CGRect) -> CGPoint {
        CGPoint(x: min(max(point.x, bounds.minX), bounds.maxX), y: min(max(point.y, bounds.minY), bounds.maxY))
    }

    private func snappedPosition(for predicted: CGPoint, containerSize: CGSize, bounds: CGRect) -> CGPoint {
        let clampedY = min(max(predicted.y, bounds.minY), bounds.maxY)
        let snappedX = bounds.width < 28 ? containerSize.width * 0.5 : (predicted.x < containerSize.width * 0.5 ? bounds.minX : bounds.maxX)
        return CGPoint(x: snappedX, y: clampedY)
    }
}
