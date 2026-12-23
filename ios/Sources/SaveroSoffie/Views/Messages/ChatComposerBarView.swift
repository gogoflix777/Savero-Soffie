import SwiftUI
import UIKit

// MARK: - Native UIKit 0.0ms Latency Auto-Sizing Chat Input (Live @Tag & /Command Highlight + Zero SwiftUI Keystroke Re-Renders!)

@MainActor
final class FastChatTextController {
    weak var textView: UITextView?
    weak var placeholderLabel: UILabel?
    var onProgrammaticChange: (() -> Void)?

    var currentText: String {
        textView?.text ?? ""
    }

    func focus() {
        textView?.becomeFirstResponder()
    }

    func blur() {
        textView?.resignFirstResponder()
    }

    func clear() {
        guard let tv = textView else { return }
        tv.text = ""
        placeholderLabel?.isHidden = false
        onProgrammaticChange?()
    }

    func setText(_ value: String, focusAfter: Bool = true) {
        guard let tv = textView else { return }
        tv.text = value
        tv.selectedRange = NSRange(location: (value as NSString).length, length: 0)
        placeholderLabel?.isHidden = !value.isEmpty
        onProgrammaticChange?()
        if focusAfter {
            tv.becomeFirstResponder()
        }
    }

    func insertMention(handle: String) {
        guard let tv = textView else { return }
        let current = tv.text ?? ""
        guard let atIdx = current.lastIndex(of: "@") else { return }
        if atIdx > current.startIndex {
            let prev = current[current.index(before: atIdx)]
            guard prev.isWhitespace else { return }
        }
        var updated = current
        updated.replaceSubrange(atIdx..<updated.endIndex, with: "@\(handle) ")
        setText(updated, focusAfter: true)
    }
}

private struct FastChatTextView: UIViewRepresentable {
    let controller: FastChatTextController
    let placeholder: String
    let textColor: UIColor
    let placeholderColor: UIColor
    let tintColor: UIColor
    let isLight: Bool
    let minHeight: CGFloat
    let maxHeight: CGFloat
    let onHasTextChanged: (Bool) -> Void
    let onHeightChanged: (CGFloat) -> Void
    let onMentionQueryChanged: (String?) -> Void
    let onSlashQueryChanged: (String?) -> Void
    let onFocusChanged: (Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> ContainerView {
        let container = ContainerView()
        container.backgroundColor = .clear

        let tv = UITextView()
        tv.backgroundColor = .clear
        tv.font = .systemFont(ofSize: 15.5)
        tv.textColor = textColor
        tv.tintColor = tintColor
        tv.keyboardAppearance = isLight ? .light : .dark
        tv.returnKeyType = .default
        tv.autocorrectionType = .default
        tv.autocapitalizationType = .sentences
        tv.isScrollEnabled = false
        tv.showsVerticalScrollIndicator = false
        tv.showsHorizontalScrollIndicator = false
        tv.textContainerInset = UIEdgeInsets(top: 8, left: 12, bottom: 8, right: 2)
        tv.textContainer.lineFragmentPadding = 0
        tv.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        tv.delegate = context.coordinator
        tv.translatesAutoresizingMaskIntoConstraints = false

        let ph = UILabel()
        ph.text = placeholder
        ph.font = .systemFont(ofSize: 15.5)
        ph.textColor = placeholderColor
        ph.numberOfLines = 1
        ph.isUserInteractionEnabled = false
        ph.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(tv)
        container.addSubview(ph)
        NSLayoutConstraint.activate([
            tv.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            tv.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            tv.topAnchor.constraint(equalTo: container.topAnchor),
            tv.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            ph.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
            ph.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -2),
            ph.topAnchor.constraint(equalTo: container.topAnchor, constant: 8)
        ])

        container.textView = tv
        container.placeholderLabel = ph
        container.onWidthChanged = { [weak coord = context.coordinator] in
            coord?.recalculateHeightIfNeeded()
        }

        controller.textView = tv
        controller.placeholderLabel = ph
        controller.onProgrammaticChange = { [weak coord = context.coordinator] in
            coord?.syncDerivedState()
        }
        context.coordinator.textView = tv
        context.coordinator.placeholderLabel = ph

        return container
    }

    func updateUIView(_ container: ContainerView, context: Context) {
        context.coordinator.parent = self
        guard let tv = container.textView, let ph = container.placeholderLabel else { return }

        let themeChanged = (tv.tintColor != tintColor || tv.textColor != textColor)
        if tv.textColor != textColor { tv.textColor = textColor }
        if tv.tintColor != tintColor { tv.tintColor = tintColor }
        let desiredAppearance: UIKeyboardAppearance = isLight ? .light : .dark
        if tv.keyboardAppearance != desiredAppearance {
            tv.keyboardAppearance = desiredAppearance
        }
        if ph.text != placeholder { ph.text = placeholder }
        if ph.textColor != placeholderColor { ph.textColor = placeholderColor }
        ph.isHidden = !(tv.text?.isEmpty ?? true)
        if themeChanged {
            context.coordinator.applyInlineSyntaxHighlightingIfNeeded()
        }
    }

    final class ContainerView: UIView {
        weak var textView: UITextView?
        weak var placeholderLabel: UILabel?
        var onWidthChanged: (() -> Void)?
        private var lastWidth: CGFloat = 0

        override func layoutSubviews() {
            super.layoutSubviews()
            let w = bounds.width
            if abs(w - lastWidth) >= 1.0 && w > 40 {
                lastWidth = w
                onWidthChanged?()
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: FastChatTextView
        weak var textView: UITextView?
        weak var placeholderLabel: UILabel?

        private var lastHasText = false
        private var lastHeight: CGFloat
        private var lastMentionQuery: String? = nil
        private var lastSlashQuery: String? = nil
        private var isApplyingAttributes = false

        private static let mentionRegex = try? NSRegularExpression(pattern: #"(?:^|\s)(@[A-Za-z0-9_]+)"#)
        private static let slashRegex = try? NSRegularExpression(pattern: #"^(/[a-zA-Z0-9_]+)"#)

        init(parent: FastChatTextView) {
            self.parent = parent
            self.lastHeight = parent.minHeight
        }

        func textViewDidBeginEditing(_ textView: UITextView) {
            parent.onFocusChanged(true)
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            parent.onFocusChanged(false)
        }

        func textViewDidChange(_ textView: UITextView) {
            guard !isApplyingAttributes else { return }
            placeholderLabel?.isHidden = !textView.text.isEmpty
            syncDerivedState()
        }

        func syncDerivedState() {
            guard let tv = textView else { return }
            let raw = tv.text ?? ""
            let hasText = !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if hasText != lastHasText {
                lastHasText = hasText
                parent.onHasTextChanged(hasText)
            }

            let slashQuery = Self.extractSlashQuery(from: raw)
            if slashQuery != lastSlashQuery {
                lastSlashQuery = slashQuery
                parent.onSlashQueryChanged(slashQuery)
            }

            let mentionQuery = slashQuery == nil ? Self.extractTrailingMentionQuery(from: raw) : nil
            if mentionQuery != lastMentionQuery {
                lastMentionQuery = mentionQuery
                parent.onMentionQueryChanged(mentionQuery)
            }

            applyInlineSyntaxHighlightingIfNeeded()
            recalculateHeightIfNeeded()
        }

        func applyInlineSyntaxHighlightingIfNeeded() {
            guard let tv = textView, tv.markedTextRange == nil else { return }
            let text = tv.text ?? ""
            guard text.contains("@") || text.hasPrefix("/") else {
                // Fast exit for plain text -> zero attribute churn per keystroke!
                tv.typingAttributes = [
                    .font: UIFont.systemFont(ofSize: 15.5),
                    .foregroundColor: parent.textColor
                ]
                return
            }

            let nsText = text as NSString
            let fullRange = NSRange(location: 0, length: nsText.length)
            let attr = NSMutableAttributedString(
                string: text,
                attributes: [
                    .font: UIFont.systemFont(ofSize: 15.5),
                    .foregroundColor: parent.textColor
                ]
            )

            let accentAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 15.5, weight: .bold),
                .foregroundColor: parent.tintColor
            ]

            if let matches = Self.mentionRegex?.matches(in: text, range: fullRange) {
                for m in matches where m.numberOfRanges > 1 {
                    attr.addAttributes(accentAttrs, range: m.range(at: 1))
                }
            }
            if let matches = Self.slashRegex?.matches(in: text, range: fullRange) {
                for m in matches where m.numberOfRanges > 1 {
                    attr.addAttributes(accentAttrs, range: m.range(at: 1))
                }
            }

            let savedRange = tv.selectedRange
            isApplyingAttributes = true
            tv.attributedText = attr
            let safeLoc = min(savedRange.location, nsText.length)
            let safeLen = min(savedRange.length, max(0, nsText.length - safeLoc))
            tv.selectedRange = NSRange(location: safeLoc, length: safeLen)
            tv.typingAttributes = [
                .font: UIFont.systemFont(ofSize: 15.5),
                .foregroundColor: parent.textColor
            ]
            isApplyingAttributes = false
        }

        func recalculateHeightIfNeeded() {
            guard let tv = textView else { return }
            let width = tv.bounds.width
            guard width > 40 else { return }
            let fitted = tv.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
            let clamped = min(parent.maxHeight, max(parent.minHeight, ceil(fitted)))
            let shouldScroll = fitted > parent.maxHeight + 1.0
            if tv.isScrollEnabled != shouldScroll {
                tv.isScrollEnabled = shouldScroll
            }
            if abs(clamped - lastHeight) >= 1.5 {
                lastHeight = clamped
                parent.onHeightChanged(clamped)
            }
        }

        private static func extractTrailingMentionQuery(from text: String) -> String? {
            guard !text.isEmpty, let atIdx = text.lastIndex(of: "@") else { return nil }
            if atIdx > text.startIndex {
                let prev = text[text.index(before: atIdx)]
                guard prev.isWhitespace else { return nil }
            }
            let afterAt = text.index(after: atIdx)
            let tail = text[afterAt...]
            guard !tail.contains(where: { $0.isWhitespace }) else { return nil }
            return String(tail).lowercased()
        }

        private static func extractSlashQuery(from text: String) -> String? {
            guard text.hasPrefix("/") else { return nil }
            let tail = String(text.dropFirst())
            // Keep menu open for `/bioskop ...` mall quick chips, or while typing command name without space
            let lower = tail.lowercased()
            if lower.hasPrefix("bioskop ") {
                return lower
            }
            guard !tail.contains(where: { $0.isWhitespace }) else { return nil }
            return lower
        }
    }
}

// MARK: - Adaptive iOS 26 Liquid Glass vs iOS 18 Crisp Composer Surfaces (Zero Double-Blur!)

private struct AdaptiveComposerFieldSurface: ViewModifier {
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let theme = ThemeEngine.shared
        let _ = theme.palette
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
        } else {
            legacySurface(content, theme: theme)
        }
        #else
        legacySurface(content, theme: theme)
        #endif
    }

    @ViewBuilder
    private func legacySurface(_ content: Content, theme: ThemeEngine) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(theme.surface, in: shape)
            .overlay(shape.strokeBorder(theme.separator.opacity(theme.isLight ? 0.85 : 0.65), lineWidth: 0.7))
    }
}

private struct AdaptiveComposerCircleSurface: ViewModifier {
    func body(content: Content) -> some View {
        let theme = ThemeEngine.shared
        let _ = theme.palette
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular.interactive(), in: .circle)
        } else {
            legacyCircle(content, theme: theme)
        }
        #else
        legacyCircle(content, theme: theme)
        #endif
    }

    @ViewBuilder
    private func legacyCircle(_ content: Content, theme: ThemeEngine) -> some View {
        content
            .background(theme.surface, in: Circle())
            .overlay(Circle().strokeBorder(theme.separator.opacity(theme.isLight ? 0.80 : 0.60), lineWidth: 0.65))
    }
}

// MARK: - Declarative Zero-Reset Bottom Dock Surface (Extends Cleanly Into Bottom Safe Area, Zero Hairline!)

struct BottomDockSurface: View {
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            theme.canvas.opacity(theme.isLight ? 0.74 : 0.78)
        } else {
            legacySurface
        }
        #else
        legacySurface
        #endif
    }

    private var legacySurface: some View {
        Rectangle()
            .fill(.ultraThinMaterial)
            .overlay(theme.canvas.opacity(theme.isLight ? 0.86 : 0.90))
    }
}

// MARK: - Isolated 0.0ms Latency Chat Composer Bar (Single-Spring Morph, Zero Embedded Popups!)

struct ChatComposerBarView: View {
    let placeholder: String
    let inputState: ChatComposerInputState
    let replyingTo: ChatMessageRecord?
    let replyAuthorName: String
    let plusMenuExpanded: Bool
    let isStickerTrayOpen: Bool

    let onClearReply: () -> Void
    let onSendText: (String) -> Void
    let onSendVoiceNote: (Data, TimeInterval) -> Void
    let onMicPermissionDenied: () -> Void
    let onTapPlus: () -> Void
    let onHoldPlus: () -> Void
    let onSetStickerTrayOpen: (Bool) -> Void
    let onTapCamera: () -> Void
    let onHoldCamera: () -> Void
    let onFocusChanged: (Bool) -> Void
    let onPrepareVoiceRecord: () -> Void

    @State private var plusLongPressed = false

    private var theme: ThemeEngine { ThemeEngine.shared }
    private var voice: VoiceNoteService { VoiceNoteService.shared }
    private var textController: FastChatTextController { inputState.textController }

    var body: some View {
        let _ = theme.palette

        VStack(spacing: 6) {
            if let rep = replyingTo {
                replyBanner(rep)
            }

            if voice.isRecording {
                recordingRow
            } else {
                inputRow
            }
        }
        .padding(.top, 6)
        .animation(.easeOut(duration: 0.16), value: replyingTo?.id)
        .animation(.easeOut(duration: 0.16), value: voice.isRecording)
    }

    // MARK: - Reply Banner & Voice Recording Row

    private func replyBanner(_ rep: ChatMessageRecord) -> some View {
        HStack(spacing: 10) {
            Capsule()
                .fill(theme.accent)
                .frame(width: 3, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(replyAuthorName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.accent)
                Text(rep.previewSnippet)
                    .font(.system(size: 12.5))
                    .foregroundStyle(theme.secondaryInk)
                    .lineLimit(1)
            }
            Spacer()
            Button(action: onClearReply) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(theme.mutedInk)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(theme.surface.opacity(0.95), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.6))
        .padding(.horizontal, 12)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private var recordingRow: some View {
        HStack(spacing: 9) {
            Button {
                voice.cancelRecording()
            } label: {
                Image(systemName: "trash.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(SemanticPalette.destructive)
                    .frame(width: 38, height: 38)
                    .modifier(AdaptiveComposerCircleSurface())
            }
            .buttonStyle(GelatinousPressStyle(scale: 0.90))

            HStack(spacing: 8) {
                Circle()
                    .fill(SemanticPalette.destructive)
                    .frame(width: 8, height: 8)
                Text(String(format: "%d:%02d", Int(voice.recordingDuration) / 60, Int(voice.recordingDuration) % 60))
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .foregroundStyle(theme.ink)

                HStack(spacing: 2.5) {
                    ForEach(Array(voice.waveformSamples.enumerated()), id: \.offset) { _, level in
                        Capsule()
                            .fill(theme.accent)
                            .frame(width: 2.5, height: max(4, level * 22))
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 14)
            .frame(height: 40)
            .modifier(AdaptiveComposerFieldSurface(cornerRadius: 20))

            Button {
                if let rec = voice.finishRecording() {
                    onSendVoiceNote(rec.data, rec.duration)
                }
            } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(theme.accentInk)
                    .frame(width: 38, height: 38)
                    .background(theme.accent, in: Circle())
            }
            .buttonStyle(GelatinousPressStyle(scale: 0.90))
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
        .transition(.scale(scale: 0.94).combined(with: .opacity))
    }

    // MARK: - WhatsApp-Grade Input Row (1 Deterministic Spring for Camera Collapse + Field Stretch + Mic/Send Morph)

    private var inputRow: some View {
        let canSend = inputState.canSend

        return LiquidGlassGroup(spacing: 8) {
            HStack(alignment: .bottom, spacing: 8) {
                // 1. Native `+` Attachment Trigger
                Image(systemName: "plus")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(theme.ink)
                    .rotationEffect(.degrees(plusMenuExpanded ? 45 : 0))
                    .scaleEffect(plusLongPressed ? 0.86 : 1.0)
                    .frame(width: 38, height: 38)
                    .modifier(AdaptiveComposerCircleSurface())
                    .animation(GraviMotion.btn, value: plusLongPressed)
                    .animation(.spring(response: 0.28, dampingFraction: 0.78), value: plusMenuExpanded)
                    .onTapGesture {
                        Haptics.tap()
                        textController.blur()
                        onTapPlus()
                    }
                    .onLongPressGesture(minimumDuration: 0.34, pressing: { pressing in
                        plusLongPressed = pressing
                    }) {
                        Haptics.medium()
                        textController.blur()
                        onHoldPlus()
                    }

                // 2. Fixed-radius 20pt RoundedRectangle Field (Stretches smoothly when Camera hides)
                HStack(alignment: .bottom, spacing: 2) {
                    FastChatTextView(
                        controller: textController,
                        placeholder: placeholder,
                        textColor: UIColor(theme.ink),
                        placeholderColor: UIColor(theme.mutedInk),
                        tintColor: UIColor(theme.accent),
                        isLight: theme.isLight,
                        minHeight: 36,
                        maxHeight: 100,
                        onHasTextChanged: { next in
                            inputState.canSend = next
                        },
                        onHeightChanged: { nextH in
                            inputState.inputHeight = nextH
                        },
                        onMentionQueryChanged: { nextQuery in
                            inputState.activeMentionQuery = nextQuery
                        },
                        onSlashQueryChanged: { nextSlash in
                            inputState.activeSlashQuery = nextSlash
                        },
                        onFocusChanged: { focused in
                            inputState.isFocused = focused
                            MimoGazeBus.shared.isComposerFocused = focused
                            onFocusChanged(focused)
                        }
                    )
                    .frame(height: inputState.inputHeight)

                    // Telegram-style 1-Tap `/` Command Menu shortcut when input is empty
                    if !canSend {
                        Button {
                            Haptics.tap()
                            textController.setText("/", focusAfter: true)
                        } label: {
                            Text("/")
                                .font(.system(size: 15, weight: .bold, design: .monospaced))
                                .foregroundStyle(theme.secondaryInk)
                                .frame(width: 26, height: 34)
                        }
                        .buttonStyle(GelatinousPressStyle(scale: 0.86))
                        .transition(.scale(scale: 0.5).combined(with: .opacity))
                    }

                    Button {
                        Haptics.tap()
                        onSetStickerTrayOpen(!isStickerTrayOpen)
                    } label: {
                        Image(systemName: isStickerTrayOpen ? "keyboard" : "face.smiling")
                            .font(.system(size: 18, weight: .regular))
                            .foregroundStyle(isStickerTrayOpen ? theme.accent : theme.secondaryInk)
                            .frame(width: 30, height: 34)
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.88))
                }
                .padding(.trailing, 6)
                .padding(.vertical, 2)
                .modifier(AdaptiveComposerFieldSurface(cornerRadius: 20))
                .layoutPriority(1)

                // 3. Separate Camera Circle (Collapses smoothly as field expands when typing starts)
                if !canSend {
                    Image(systemName: "camera")
                        .font(.system(size: 16.5, weight: .medium))
                        .foregroundStyle(theme.ink)
                        .frame(width: 38, height: 38)
                        .modifier(AdaptiveComposerCircleSurface())
                        .contentShape(Circle())
                        .onTapGesture {
                            Haptics.tap()
                            textController.blur()
                            onTapCamera()
                        }
                        .onLongPressGesture(minimumDuration: 0.34) {
                            Haptics.medium()
                            textController.blur()
                            onHoldCamera()
                        }
                        .transition(.asymmetric(
                            insertion: .scale(scale: 0.45).combined(with: .opacity),
                            removal: .scale(scale: 0.35).combined(with: .opacity)
                        ))
                }

                // 4. Smooth Morphing Trailing Button (Mic <-> Send driven by the single canSend spring)
                Button {
                    if canSend {
                        triggerSend()
                    } else {
                        onPrepareVoiceRecord()
                        Task {
                            let ok = await voice.startRecording()
                            if !ok { onMicPermissionDenied() }
                        }
                    }
                } label: {
                    ZStack {
                        Image(systemName: "mic.fill")
                            .font(.system(size: 15.5, weight: .semibold))
                            .foregroundStyle(theme.accentInk)
                            .scaleEffect(canSend ? 0.35 : 1.0)
                            .rotationEffect(.degrees(canSend ? -50 : 0))
                            .opacity(canSend ? 0 : 1)

                        Image(systemName: "arrow.up")
                            .font(.system(size: 15.5, weight: .bold))
                            .foregroundStyle(theme.accentInk)
                            .scaleEffect(canSend ? 1.0 : 0.35)
                            .rotationEffect(.degrees(canSend ? 0 : 50))
                            .opacity(canSend ? 1 : 0)
                    }
                    .frame(width: 38, height: 38)
                    .background(theme.accent, in: Circle())
                    .scaleEffect(canSend ? 1.02 : 1.0)
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.86))
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 6)
            .animation(.spring(response: 0.28, dampingFraction: 0.78), value: canSend)
        }
    }

    private func triggerSend() {
        let clean = textController.currentText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        textController.clear()
        onSendText(clean)
    }
}
