import SwiftUI
import UIKit

// MARK: - Global App-Wide Keyboard Manager (WhatsApp / iMessage Tap-Outside + Fast Flick Up/Down Dismiss Across ALL Pages & Sheets!)

@MainActor
@Observable
final class KeyboardManager {
    static let shared = KeyboardManager()

    @ObservationIgnored private static let measuredHeightKey = "savero.measuredKeyboardHeight"

    var isKeyboardVisible: Bool = false
    var isKeyboardFullyShown: Bool = false
    var keyboardHeight: CGFloat = 0
    var lastMeasuredKeyboardHeight: CGFloat
    var keyboardDidShowSeq: Int = 0

    /// Reference count to temporarily suspend global window tap/flick dismiss (e.g. while inside ChatThreadView).
    @ObservationIgnored var externalTapDismissSuspendCount: Int = 0

    /// Global window-coordinate rects of active input/composer bars where tapping Send/Sticker/Clear shouldn't dismiss keyboard.
    @ObservationIgnored var protectedZones: [String: CGRect] = [:]

    var isExternalTapDismissSuspended: Bool {
        externalTapDismissSuspendCount > 0
    }

    var currentBottomSafeArea: CGFloat {
        Self.activeKeyWindow()?.safeAreaInsets.bottom ?? 0
    }

    private static func activeWindowScene() -> UIWindowScene? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    }

    private static func activeKeyWindow() -> UIWindow? {
        let scene = activeWindowScene()
        return scene?.windows.first(where: \.isKeyWindow) ?? scene?.windows.first
    }

    private static func defaultKeyboardHeight() -> CGFloat {
        if let win = activeKeyWindow() {
            return win.safeAreaInsets.bottom > 0 ? 325 : 260
        }
        let screenHeight = activeWindowScene()?.screen.bounds.height ?? 844
        return screenHeight >= 812 ? 325 : 260
    }

    private init() {
        let saved = UserDefaults.standard.double(forKey: Self.measuredHeightKey)
        if saved >= 220 {
            self.lastMeasuredKeyboardHeight = min(max(CGFloat(saved), 240), 390)
        } else {
            self.lastMeasuredKeyboardHeight = Self.defaultKeyboardHeight()
        }

        NotificationCenter.default.addObserver(
            forName: UIResponder.keyboardWillShowNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let frame = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect) ?? .zero
            MainActor.assumeIsolated {
                guard let self else { return }
                let visibleHeight = self.computeVisibleHeight(from: frame)
                let resolvedHeight = visibleHeight > 0 ? visibleHeight : frame.height
                self.isKeyboardVisible = true
                self.keyboardHeight = resolvedHeight
                self.recordMeasuredHeightIfValid(resolvedHeight)
            }
        }

        NotificationCenter.default.addObserver(
            forName: UIResponder.keyboardDidShowNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let frame = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect) ?? .zero
            MainActor.assumeIsolated {
                guard let self else { return }
                let visibleHeight = self.computeVisibleHeight(from: frame)
                if visibleHeight > 40 {
                    self.isKeyboardVisible = true
                    self.keyboardHeight = visibleHeight
                    self.recordMeasuredHeightIfValid(visibleHeight)
                }
                self.isKeyboardFullyShown = true
                self.keyboardDidShowSeq &+= 1
            }
        }

        NotificationCenter.default.addObserver(
            forName: UIResponder.keyboardWillChangeFrameNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let frame = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect) ?? .zero
            MainActor.assumeIsolated {
                guard let self else { return }
                let visibleHeight = self.computeVisibleHeight(from: frame)
                if visibleHeight > 40 {
                    self.isKeyboardVisible = true
                    self.keyboardHeight = visibleHeight
                    self.recordMeasuredHeightIfValid(visibleHeight)
                } else {
                    self.isKeyboardVisible = false
                    self.isKeyboardFullyShown = false
                    self.keyboardHeight = 0
                }
            }
        }

        NotificationCenter.default.addObserver(
            forName: UIResponder.keyboardWillHideNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.isKeyboardVisible = false
                self?.isKeyboardFullyShown = false
                self?.keyboardHeight = 0
            }
        }

        NotificationCenter.default.addObserver(
            forName: UIResponder.keyboardDidHideNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.isKeyboardVisible = false
                self?.isKeyboardFullyShown = false
                self?.keyboardHeight = 0
            }
        }
    }

    private func computeVisibleHeight(from frame: CGRect) -> CGFloat {
        guard !frame.isEmpty else { return 0 }
        let screenHeight = Self.activeWindowScene()?.screen.bounds.height ?? 844
        return max(0, screenHeight - frame.minY)
    }

    private func recordMeasuredHeightIfValid(_ visibleHeight: CGFloat) {
        guard visibleHeight >= 220 else { return }
        let clamped = min(max(visibleHeight, 240), 390)
        if abs(lastMeasuredKeyboardHeight - clamped) >= 0.5 {
            lastMeasuredKeyboardHeight = clamped
            UserDefaults.standard.set(Double(clamped), forKey: Self.measuredHeightKey)
        }
    }

    func suspendExternalTapDismiss() {
        externalTapDismissSuspendCount += 1
    }

    func resumeExternalTapDismiss() {
        externalTapDismissSuspendCount = max(0, externalTapDismissSuspendCount - 1)
    }

    func dismiss() {
        guard isKeyboardVisible else { return }
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    func forceDismiss() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    func isPointInProtectedZone(_ point: CGPoint) -> Bool {
        for rect in protectedZones.values where !rect.isEmpty {
            if rect.insetBy(dx: -4, dy: -4).contains(point) {
                return true
            }
        }
        return false
    }
}

// MARK: - Protected Input Zone Modifier (Keeps Keyboard Alive When Tapping Send / Sticker / Input Padding!)

private struct KeyboardProtectedZoneModifier: ViewModifier {
    let id: String

    func body(content: Content) -> some View {
        content
            .background(
                GeometryReader { geo in
                    let frame = geo.frame(in: .global)
                    Color.clear
                        .onAppear {
                            KeyboardManager.shared.protectedZones[id] = frame
                        }
                        .onChange(of: frame) { _, newFrame in
                            KeyboardManager.shared.protectedZones[id] = newFrame
                        }
                        .onDisappear {
                            KeyboardManager.shared.protectedZones.removeValue(forKey: id)
                        }
                }
            )
    }
}

extension View {
    /// Marks an input bar (composer / search bar / caption bar) so tapping its Send/Clear/Sticker buttons won't auto-dismiss the keyboard.
    func keyboardProtectedZone(_ id: String) -> some View {
        modifier(KeyboardProtectedZoneModifier(id: id))
    }
}

// MARK: - Window-Level Smart Keyboard Dismiss Installer (Covers EVERY Page, Sheet, & FullScreenCover Automatically!)

struct WindowKeyboardDismissInstaller: UIViewRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> InstallerView {
        let v = InstallerView()
        v.backgroundColor = .clear
        v.isUserInteractionEnabled = false
        v.onWindowChanged = { [weak coord = context.coordinator] window in
            coord?.attach(to: window)
        }
        return v
    }

    func updateUIView(_ uiView: InstallerView, context: Context) {
        context.coordinator.attach(to: uiView.window)
    }

    static func dismantleUIView(_ uiView: InstallerView, coordinator: Coordinator) {
        coordinator.detach()
    }

    final class InstallerView: UIView {
        var onWindowChanged: ((UIWindow?) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            onWindowChanged?(window)
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        private weak var attachedWindow: UIWindow?
        private var tapGesture: UITapGestureRecognizer?
        private var flickGesture: UIPanGestureRecognizer?

        func attach(to window: UIWindow?) {
            guard let window else {
                detach()
                return
            }
            guard attachedWindow !== window else { return }
            detach()
            attachedWindow = window

            let tap = UITapGestureRecognizer(target: self, action: #selector(handleWindowTap(_:)))
            tap.cancelsTouchesInView = false
            tap.delaysTouchesBegan = false
            tap.delaysTouchesEnded = false
            tap.delegate = self
            window.addGestureRecognizer(tap)
            tapGesture = tap

            let pan = UIPanGestureRecognizer(target: self, action: #selector(handleWindowFlick(_:)))
            pan.cancelsTouchesInView = false
            pan.delaysTouchesBegan = false
            pan.delaysTouchesEnded = false
            pan.delegate = self
            window.addGestureRecognizer(pan)
            flickGesture = pan
        }

        func detach() {
            if let tap = tapGesture {
                attachedWindow?.removeGestureRecognizer(tap)
                tapGesture = nil
            }
            if let pan = flickGesture {
                attachedWindow?.removeGestureRecognizer(pan)
                flickGesture = nil
            }
            attachedWindow = nil
        }

        @objc private func handleWindowTap(_ gesture: UITapGestureRecognizer) {
            guard !KeyboardManager.shared.isExternalTapDismissSuspended,
                  gesture.state == .ended,
                  KeyboardManager.shared.isKeyboardVisible else { return }
            let loc = gesture.location(in: nil)
            guard !KeyboardManager.shared.isPointInProtectedZone(loc) else { return }
            KeyboardManager.shared.dismiss()
        }

        @objc private func handleWindowFlick(_ gesture: UIPanGestureRecognizer) {
            guard !KeyboardManager.shared.isExternalTapDismissSuspended,
                  gesture.state == .changed,
                  KeyboardManager.shared.isKeyboardVisible,
                  let win = gesture.view else { return }
            let vel = gesture.velocity(in: win)
            let trans = gesture.translation(in: win)
            // Only fast downward flick outside UIScrollView dismisses keyboard — scrolling UP must NEVER kill keyboard!
            guard abs(vel.y) > abs(vel.x) * 1.45 else { return }
            let fastFlickDown = (vel.y > 420 && trans.y > 28)
            if fastFlickDown {
                KeyboardManager.shared.dismiss()
            }
        }

        nonisolated func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            MainActor.assumeIsolated {
                guard !KeyboardManager.shared.isExternalTapDismissSuspended,
                      KeyboardManager.shared.isKeyboardVisible,
                      let win = attachedWindow,
                      touch.window === win else { return false }

                if gestureRecognizer === tapGesture {
                    let pt = touch.location(in: nil)
                    if KeyboardManager.shared.isPointInProtectedZone(pt) {
                        return false
                    }
                }

                // Fast pointer-type superview check (ZERO String(describing:) runtime reflection per keystroke!)
                var current: UIView? = touch.view
                var depth = 0
                while let v = current, depth < 8 {
                    if gestureRecognizer === tapGesture {
                        if v is UITextField || v is UITextView || v is UIControl {
                            return false
                        }
                    } else if gestureRecognizer === flickGesture {
                        // Let UIScrollView's native `.scrollDismissesKeyboard(.interactively)` handle 1:1 finger-tracked dismiss!
                        if v is UISlider || v is UITextView || v is UIScrollView {
                            return false
                        }
                    }
                    current = v.superview
                    depth += 1
                }
                return true
            }
        }

        nonisolated func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }
}

// MARK: - 100% Pure UIKit Window-Level Chat Row Gesture Engine
// ZERO SwiftUI DragGesture or onLongPressGesture on chat bubbles -> 120Hz vertical scroll works EVERYWHERE (even on full-screen text!),
// AND Swipe-to-Reply triggers at 0ms lag + Hold-to-React fires 100% reliably on every iOS version (17, 18, 26+)!

struct ChatRowHitTarget {
    let messageId: String
    let isMine: Bool
    weak var rowView: UIView?
    weak var bubbleView: UIView?
}

@MainActor
@Observable
final class ChatRowGestureStore {
    var activeSwipeMessageId: String?
    var activeSwipeOffset: CGFloat = 0

    /// Live weak UIView anchors -> 0 GeometryReader overhead and 100% live hit-test coords at every pixel of scroll!
    @ObservationIgnored weak var viewportView: UIView?
    @ObservationIgnored weak var headerBarView: UIView?
    @ObservationIgnored weak var composerBarView: UIView?
    @ObservationIgnored var targets: [String: ChatRowHitTarget] = [:]

    func registerRowView(messageId: String, isMine: Bool, view: UIView) {
        if var existing = targets[messageId] {
            existing.rowView = view
            targets[messageId] = existing
        } else {
            targets[messageId] = ChatRowHitTarget(
                messageId: messageId,
                isMine: isMine,
                rowView: view,
                bubbleView: nil
            )
        }
    }

    func registerBubbleView(messageId: String, isMine: Bool, view: UIView) {
        if var existing = targets[messageId] {
            existing.bubbleView = view
            targets[messageId] = existing
        } else {
            targets[messageId] = ChatRowHitTarget(
                messageId: messageId,
                isMine: isMine,
                rowView: nil,
                bubbleView: view
            )
        }
    }

    func unregister(messageId: String, view: UIView) {
        guard var existing = targets[messageId] else { return }
        if existing.rowView === view { existing.rowView = nil }
        if existing.bubbleView === view { existing.bubbleView = nil }
        if existing.rowView == nil && existing.bubbleView == nil {
            targets.removeValue(forKey: messageId)
        } else {
            targets[messageId] = existing
        }
    }

    func isInsideViewport(_ windowPoint: CGPoint, in window: UIWindow) -> Bool {
        guard let vp = viewportView, vp.window === window else { return false }
        let liveVP = vp.convert(vp.bounds, to: window)
        guard liveVP.contains(windowPoint) else { return false }
        if let hdr = headerBarView, hdr.window === window {
            let hdrRect = hdr.convert(hdr.bounds, to: window)
            if hdrRect.contains(windowPoint) { return false }
        }
        if let cmp = composerBarView, cmp.window === window {
            let cmpRect = cmp.convert(cmp.bounds, to: window)
            if cmpRect.contains(windowPoint) { return false }
        }
        return true
    }

    func hitRow(at windowPoint: CGPoint, in window: UIWindow) -> ChatRowHitTarget? {
        guard isInsideViewport(windowPoint, in: window) else { return nil }
        for target in targets.values {
            guard let v = target.rowView, v.window === window, !v.isHidden else { continue }
            let liveRect = v.convert(v.bounds, to: window)
            if liveRect.insetBy(dx: 0, dy: -2).contains(windowPoint) {
                return target
            }
        }
        return nil
    }

    func hitBubble(at windowPoint: CGPoint, in window: UIWindow) -> ChatRowHitTarget? {
        guard isInsideViewport(windowPoint, in: window) else { return nil }
        for target in targets.values {
            guard let v = target.bubbleView ?? target.rowView, v.window === window, !v.isHidden else { continue }
            let liveRect = v.convert(v.bounds, to: window)
            if liveRect.insetBy(dx: -8, dy: -4).contains(windowPoint) {
                return target
            }
        }
        return nil
    }
}

struct ChatViewportAnchorView: UIViewRepresentable {
    let store: ChatRowGestureStore

    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.backgroundColor = .clear
        v.isUserInteractionEnabled = false
        store.viewportView = v
        return v
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        store.viewportView = uiView
    }
}

struct ChatExcludedBarAnchorView: UIViewRepresentable {
    let store: ChatRowGestureStore
    let isHeader: Bool

    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.backgroundColor = .clear
        v.isUserInteractionEnabled = false
        if isHeader { store.headerBarView = v } else { store.composerBarView = v }
        return v
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        if isHeader { store.headerBarView = uiView } else { store.composerBarView = uiView }
    }
}

struct ChatRowAnchorView: UIViewRepresentable {
    let store: ChatRowGestureStore
    let messageId: String
    let isMine: Bool
    let isBubble: Bool

    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.backgroundColor = .clear
        v.isUserInteractionEnabled = false
        if isBubble {
            store.registerBubbleView(messageId: messageId, isMine: isMine, view: v)
        } else {
            store.registerRowView(messageId: messageId, isMine: isMine, view: v)
        }
        return v
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        if isBubble {
            store.registerBubbleView(messageId: messageId, isMine: isMine, view: uiView)
        } else {
            store.registerRowView(messageId: messageId, isMine: isMine, view: uiView)
        }
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: ()) {
        // Weak references auto-clear cleanly when row leaves hierarchy
    }
}

struct ChatCanvasGestureBridge: UIViewRepresentable {
    let store: ChatRowGestureStore
    let isEnabled: Bool
    let onSwipeReply: (String) -> Void
    let onSwipeInfo: (String) -> Void
    let onLongPress: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            store: store,
            isEnabled: isEnabled,
            onSwipeReply: onSwipeReply,
            onSwipeInfo: onSwipeInfo,
            onLongPress: onLongPress
        )
    }

    func makeUIView(context: Context) -> BridgeView {
        let v = BridgeView()
        v.backgroundColor = .clear
        v.isUserInteractionEnabled = false
        v.onWindowChanged = { [weak coord = context.coordinator] win in
            coord?.attach(to: win)
        }
        return v
    }

    func updateUIView(_ uiView: BridgeView, context: Context) {
        let coord = context.coordinator
        coord.isEnabled = isEnabled
        coord.onSwipeReply = onSwipeReply
        coord.onSwipeInfo = onSwipeInfo
        coord.onLongPress = onLongPress
        coord.attach(to: uiView.window)
    }

    static func dismantleUIView(_ uiView: BridgeView, coordinator: Coordinator) {
        coordinator.detach()
    }

    final class BridgeView: UIView {
        var onWindowChanged: ((UIWindow?) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            onWindowChanged?(window)
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        let store: ChatRowGestureStore
        var isEnabled: Bool
        var onSwipeReply: (String) -> Void
        var onSwipeInfo: (String) -> Void
        var onLongPress: (String) -> Void

        private weak var attachedWindow: UIWindow?
        private var panGesture: UIPanGestureRecognizer?
        private var longPressGesture: UILongPressGestureRecognizer?

        private var pendingPanTarget: ChatRowHitTarget?
        private var pendingLongPressTarget: ChatRowHitTarget?
        private var swipingTarget: ChatRowHitTarget?
        private var swipeResetTask: Task<Void, Never>?
        private var firedHaptic = false
        private let replyThreshold: CGFloat = 34
        private let infoThreshold: CGFloat = -30

        init(
            store: ChatRowGestureStore,
            isEnabled: Bool,
            onSwipeReply: @escaping (String) -> Void,
            onSwipeInfo: @escaping (String) -> Void,
            onLongPress: @escaping (String) -> Void
        ) {
            self.store = store
            self.isEnabled = isEnabled
            self.onSwipeReply = onSwipeReply
            self.onSwipeInfo = onSwipeInfo
            self.onLongPress = onLongPress
        }

        func attach(to window: UIWindow?) {
            guard let window else {
                detach()
                return
            }
            guard attachedWindow !== window else { return }
            detach()
            attachedWindow = window

            let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
            pan.maximumNumberOfTouches = 1
            pan.cancelsTouchesInView = false
            pan.delaysTouchesBegan = false
            pan.delaysTouchesEnded = false
            pan.delegate = self
            window.addGestureRecognizer(pan)
            panGesture = pan

            let lp = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
            lp.minimumPressDuration = 0.28
            lp.allowableMovement = 11
            lp.cancelsTouchesInView = false
            lp.delaysTouchesBegan = false
            lp.delaysTouchesEnded = false
            lp.delegate = self
            window.addGestureRecognizer(lp)
            longPressGesture = lp
        }

        func detach() {
            if let pan = panGesture {
                attachedWindow?.removeGestureRecognizer(pan)
                panGesture = nil
            }
            if let lp = longPressGesture {
                attachedWindow?.removeGestureRecognizer(lp)
                longPressGesture = nil
            }
            swipeResetTask?.cancel()
            swipeResetTask = nil
            attachedWindow = nil
            swipingTarget = nil
            firedHaptic = false
            store.activeSwipeMessageId = nil
            store.activeSwipeOffset = 0
        }

        @objc private func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
            guard isEnabled, gesture.state == .began, let win = attachedWindow else { return }
            let loc = gesture.location(in: win)
            if let target = pendingLongPressTarget ?? store.hitBubble(at: loc, in: win) {
                pendingLongPressTarget = nil
                onLongPress(target.messageId)
            }
        }

        @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
            guard isEnabled, let win = attachedWindow else {
                resetSwipe(animated: false)
                return
            }

            let trans = gesture.translation(in: win)

            switch gesture.state {
            case .began:
                let startLoc = gesture.location(in: win)
                guard let target = pendingPanTarget ?? store.hitRow(at: startLoc, in: win) else {
                    swipingTarget = nil
                    return
                }
                swipingTarget = target
                firedHaptic = false
                store.activeSwipeMessageId = target.messageId
                applySwipeOffset(tx: trans.x, isMine: target.isMine)

            case .changed:
                guard let target = swipingTarget else { return }
                // If user changes mind and scrolls steeply vertically, cancel horizontal slide smoothly
                if abs(trans.y) > abs(trans.x) * 1.45 && abs(trans.y) > 22 && abs(store.activeSwipeOffset) < 22 {
                    resetSwipe(animated: true)
                    return
                }
                applySwipeOffset(tx: trans.x, isMine: target.isMine)

            case .ended:
                guard let target = swipingTarget else {
                    resetSwipe(animated: true)
                    return
                }
                let finalOffset = store.activeSwipeOffset
                let shouldReply = finalOffset >= replyThreshold
                let shouldInfo = target.isMine && finalOffset <= infoThreshold
                let targetId = target.messageId
                resetSwipe(animated: true)
                if shouldReply {
                    onSwipeReply(targetId)
                } else if shouldInfo {
                    onSwipeInfo(targetId)
                }

            case .cancelled, .failed:
                resetSwipe(animated: true)

            default:
                break
            }
        }

        private func applySwipeOffset(tx: CGFloat, isMine: Bool) {
            let mapped: CGFloat
            if tx > 0 {
                let linear = tx * 0.82
                mapped = linear <= 44 ? linear : min(66, 44 + (linear - 44) * 0.28)
            } else if isMine && tx < 0 {
                let linear = abs(tx) * 0.74
                mapped = linear <= 36 ? -linear : -min(52, 36 + (linear - 36) * 0.25)
            } else {
                mapped = 0
            }

            store.activeSwipeOffset = mapped
            if (mapped >= replyThreshold || (isMine && mapped <= infoThreshold)) && !firedHaptic {
                firedHaptic = true
                Haptics.selection()
            } else if abs(mapped) < 12 {
                firedHaptic = false
            }
        }

        private func resetSwipe(animated: Bool) {
            swipeResetTask?.cancel()
            swipeResetTask = nil
            swipingTarget = nil
            firedHaptic = false
            if animated {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                    store.activeSwipeOffset = 0
                }
                swipeResetTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(220))
                    guard !Task.isCancelled, let self else { return }
                    if self.swipingTarget == nil && self.store.activeSwipeOffset == 0 {
                        self.store.activeSwipeMessageId = nil
                    }
                }
            } else {
                store.activeSwipeOffset = 0
                store.activeSwipeMessageId = nil
            }
        }

        nonisolated func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            MainActor.assumeIsolated {
                guard isEnabled, let win = attachedWindow, touch.window === win else { return false }
                let pt = touch.location(in: win)
                // Fast-reject composer & protected input bars before scanning viewport/rows!
                guard !KeyboardManager.shared.isPointInProtectedZone(pt) else { return false }
                guard store.isInsideViewport(pt, in: win) else { return false }

                if gestureRecognizer === panGesture {
                    // Keep left 28pt exclusively for native NavigationStack swipe-back!
                    guard pt.x >= 28 else {
                        pendingPanTarget = nil
                        return false
                    }
                    let hit = store.hitRow(at: pt, in: win)
                    pendingPanTarget = hit
                    return hit != nil
                } else if gestureRecognizer === longPressGesture {
                    let hit = store.hitBubble(at: pt, in: win)
                    pendingLongPressTarget = hit
                    return hit != nil
                }
                return false
            }
        }

        nonisolated func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            MainActor.assumeIsolated {
                guard isEnabled else { return false }
                if gestureRecognizer === panGesture,
                   let pan = gestureRecognizer as? UIPanGestureRecognizer,
                   let win = attachedWindow {
                    let loc = pan.location(in: win)
                    guard let target = pendingPanTarget ?? store.hitRow(at: loc, in: win) else { return false }
                    let vel = pan.velocity(in: win)
                    // Strict horizontal dominance check -> vertical scrolling ALWAYS passes cleanly to UIScrollView!
                    guard abs(vel.x) > abs(vel.y) * 1.15 else { return false }
                    if vel.x > 0 { return true }
                    if target.isMine && vel.x < 0 { return true }
                    return false
                }
                return true
            }
        }

        nonisolated func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            // Simultaneous with UIScrollView -> NEVER blocks vertical scroll or button taps!
            true
        }
    }
}
