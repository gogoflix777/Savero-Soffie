import SwiftUI
import UIKit

// MARK: - Authentic Curved-Tail Apple iMessage / WhatsApp Bubble Shape

struct ChatBubbleShape: InsettableShape {
    let isMine: Bool
    let hasTail: Bool
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> ChatBubbleShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        let tailW: CGFloat = 6
        let radius: CGFloat = min(19, min(r.width - tailW, r.height) / 2)

        if !hasTail {
            let bodyRect = isMine
                ? CGRect(x: r.minX, y: r.minY, width: max(1, r.width - tailW), height: r.height)
                : CGRect(x: r.minX + tailW, y: r.minY, width: max(1, r.width - tailW), height: r.height)
            return Path(roundedRect: bodyRect, cornerRadius: radius, style: .continuous)
        }

        var path = Path()
        if isMine {
            let left = r.minX
            let top = r.minY
            let right = r.maxX - tailW
            let bottom = r.maxY

            path.move(to: CGPoint(x: left + radius, y: top))
            path.addLine(to: CGPoint(x: right - radius, y: top))
            path.addQuadCurve(to: CGPoint(x: right, y: top + radius), control: CGPoint(x: right, y: top))
            path.addLine(to: CGPoint(x: right, y: bottom - 13))
            path.addCurve(
                to: CGPoint(x: r.maxX, y: bottom - 0.5),
                control1: CGPoint(x: right, y: bottom - 5),
                control2: CGPoint(x: r.maxX - 1.5, y: bottom - 1.5)
            )
            path.addCurve(
                to: CGPoint(x: right - 10, y: bottom - 3.5),
                control1: CGPoint(x: r.maxX - 3.5, y: bottom + 0.5),
                control2: CGPoint(x: right - 5, y: bottom - 0.5)
            )
            path.addQuadCurve(to: CGPoint(x: right - 17, y: bottom), control: CGPoint(x: right - 13, y: bottom))
            path.addLine(to: CGPoint(x: left + radius, y: bottom))
            path.addQuadCurve(to: CGPoint(x: left, y: bottom - radius), control: CGPoint(x: left, y: bottom))
            path.addLine(to: CGPoint(x: left, y: top + radius))
            path.addQuadCurve(to: CGPoint(x: left + radius, y: top), control: CGPoint(x: left, y: top))
            path.closeSubpath()
        } else {
            let left = r.minX + tailW
            let top = r.minY
            let right = r.maxX
            let bottom = r.maxY

            path.move(to: CGPoint(x: left + radius, y: top))
            path.addLine(to: CGPoint(x: right - radius, y: top))
            path.addQuadCurve(to: CGPoint(x: right, y: top + radius), control: CGPoint(x: right, y: top))
            path.addLine(to: CGPoint(x: right, y: bottom - radius))
            path.addQuadCurve(to: CGPoint(x: right - radius, y: bottom), control: CGPoint(x: right, y: bottom))
            path.addLine(to: CGPoint(x: left + 17, y: bottom))
            path.addQuadCurve(to: CGPoint(x: left + 10, y: bottom - 3.5), control: CGPoint(x: left + 13, y: bottom))
            path.addCurve(
                to: CGPoint(x: r.minX, y: bottom - 0.5),
                control1: CGPoint(x: left + 5, y: bottom - 0.5),
                control2: CGPoint(x: r.minX + 3.5, y: bottom + 0.5)
            )
            path.addCurve(
                to: CGPoint(x: left, y: bottom - 13),
                control1: CGPoint(x: r.minX + 1.5, y: bottom - 1.5),
                control2: CGPoint(x: left, y: bottom - 5)
            )
            path.addLine(to: CGPoint(x: left, y: top + radius))
            path.addQuadCurve(to: CGPoint(x: left + radius, y: top), control: CGPoint(x: left, y: top))
            path.closeSubpath()
        }

        return path
    }
}

// MARK: - Springy Bubble Entrance Modifier

struct BubbleSpringEntrance: ViewModifier {
    let isMine: Bool
    let animateOnAppear: Bool
    @State private var shown: Bool

    init(isMine: Bool, animateOnAppear: Bool) {
        self.isMine = isMine
        self.animateOnAppear = animateOnAppear
        _shown = State(initialValue: !animateOnAppear)
    }

    func body(content: Content) -> some View {
        content
            .offset(y: shown ? 0 : 4)
            .opacity(shown ? 1.0 : 0.0)
            .onAppear {
                guard animateOnAppear, !shown else { return }
                withAnimation(.easeOut(duration: 0.14)) {
                    shown = true
                }
            }
    }
}

// MARK: - Zero-Gesture-Conflict Row Driven by Pure UIKit Window-Level ChatCanvasGestureBridge
// ZERO SwiftUI DragGesture or onLongPressGesture on chat rows -> 100% 120Hz vertical scroll on full-text bubbles,
// 0ms Swipe-to-Reply, AND 100% reliable 0.28s Hold for Tapback Reactions!

struct SwipeableChatBubbleRow<Content: View>: View {
    let messageId: String
    let isMine: Bool
    let isHighlighted: Bool
    let gestureStore: ChatRowGestureStore
    @ViewBuilder let content: () -> Content

    private var theme: ThemeEngine { ThemeEngine.shared }
    private let replyThreshold: CGFloat = 34
    private let infoThreshold: CGFloat = -30

    private var dragOffset: CGFloat {
        gestureStore.activeSwipeMessageId == messageId ? gestureStore.activeSwipeOffset : 0
    }

    var body: some View {
        ZStack {
            if dragOffset > 4 {
                let progress = min(1.0, dragOffset / replyThreshold)
                let crossed = dragOffset >= replyThreshold
                HStack {
                    Image(systemName: "arrowshape.turn.up.left.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(theme.accentInk)
                        .frame(width: 30, height: 30)
                        .background(theme.accent, in: Circle())
                        .scaleEffect(crossed ? 1.12 : (0.55 + progress * 0.45))
                        .opacity(Double(progress))
                        .offset(x: -18 + progress * 22)
                        .animation(.spring(response: 0.22, dampingFraction: 0.65), value: crossed)
                    Spacer()
                }
            }

            if isMine && dragOffset < -4 {
                let progress = min(1.0, abs(dragOffset) / abs(infoThreshold))
                let crossed = dragOffset <= infoThreshold
                HStack {
                    Spacer()
                    Image(systemName: "info.circle.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(theme.secondaryInk)
                        .scaleEffect(crossed ? 1.14 : (0.60 + progress * 0.40))
                        .opacity(Double(progress))
                        .offset(x: 16 - progress * 20)
                        .animation(.spring(response: 0.22, dampingFraction: 0.65), value: crossed)
                }
            }

            content()
                .offset(x: dragOffset)
                .background(
                    isHighlighted ? theme.accent.opacity(0.16) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
        }
        .background(
            ChatRowAnchorView(
                store: gestureStore,
                messageId: messageId,
                isMine: isMine,
                isBubble: false
            )
        )
    }
}

// MARK: - Native Apple iOS Messages Vertical Floating `+` Menu (Full Reverse-Cascade Spring Exit!)

struct IOSPlusMenuItem: Identifiable {
    let id: String
    let icon: String
    let title: String
    let tint: Color
    let action: () -> Void
}

struct IOSPlusMenuOverlay: View {
    let isExpanded: Bool
    let onCamera: () -> Void
    let onPhotos: () -> Void
    let onVideoNote: () -> Void
    let onStickers: () -> Void
    let onDocument: () -> Void
    let onPoll: () -> Void
    let onSchedule: () -> Void
    let onEvent: () -> Void
    let onWallpaper: () -> Void
    let onDismiss: () -> Void

    private var theme: ThemeEngine { ThemeEngine.shared }

    private var items: [IOSPlusMenuItem] {
        [
            IOSPlusMenuItem(id: "camera", icon: "camera.fill", title: AppStrings.t("Kamera", en: "Camera"), tint: Color(red: 0.44, green: 0.46, blue: 0.52), action: onCamera),
            IOSPlusMenuItem(id: "photos", icon: "photo.fill", title: AppStrings.t("Foto & Video", en: "Photos"), tint: Color(red: 0.14, green: 0.54, blue: 1.0), action: onPhotos),
            IOSPlusMenuItem(id: "videonote", icon: "video.circle.fill", title: "Video Note", tint: Color(red: 0.16, green: 0.74, blue: 0.44), action: onVideoNote),
            IOSPlusMenuItem(id: "schedule", icon: "calendar.badge.clock", title: AppStrings.t("Jadwal", en: "Schedule"), tint: Color(red: 0.49, green: 0.36, blue: 0.96), action: onSchedule),
            IOSPlusMenuItem(id: "stickers", icon: "face.smiling.fill", title: AppStrings.t("Stiker", en: "Stickers"), tint: Color(red: 0.76, green: 0.34, blue: 0.92), action: onStickers),
            IOSPlusMenuItem(id: "document", icon: "doc.fill", title: AppStrings.t("Dokumen", en: "Document"), tint: Color(red: 0.35, green: 0.45, blue: 0.94), action: onDocument),
            IOSPlusMenuItem(id: "poll", icon: "chart.bar.doc.horizontal.fill", title: AppStrings.t("Polling", en: "Poll"), tint: Color(red: 0.95, green: 0.60, blue: 0.12), action: onPoll),
            IOSPlusMenuItem(id: "event", icon: "calendar.badge.plus", title: AppStrings.t("Acara", en: "Event"), tint: Color(red: 0.94, green: 0.30, blue: 0.38), action: onEvent),
            IOSPlusMenuItem(id: "wallpaper", icon: "paintpalette.fill", title: AppStrings.t("Wallpaper", en: "Wallpaper"), tint: Color(red: 0.12, green: 0.70, blue: 0.65), action: onWallpaper)
        ]
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Rectangle()
                .fill(.ultraThinMaterial)
                .opacity(isExpanded ? 1.0 : 0.0)
                .overlay(Color.black.opacity(isExpanded ? (theme.isLight ? 0.14 : 0.42) : 0.0))
                .ignoresSafeArea()
                .animation(.easeInOut(duration: 0.22), value: isExpanded)
                .onTapGesture {
                    Haptics.tap()
                    onDismiss()
                }

            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                    let fromBottomIdx = (items.count - 1) - idx
                    let delay = isExpanded
                        ? Double(fromBottomIdx) * 0.018
                        : Double(idx) * 0.012
                    Button {
                        Haptics.tap()
                        item.action()
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: item.icon)
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 42, height: 42)
                                .background(item.tint, in: Circle())
                                .shadow(color: .black.opacity(0.18), radius: 6, y: 2)

                            Text(item.title)
                                .font(.system(size: 18, weight: .medium))
                                .foregroundStyle(theme.ink)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.94))
                    .opacity(isExpanded ? 1.0 : 0.0)
                    .offset(y: isExpanded ? 0 : CGFloat(24 + fromBottomIdx * 8))
                    .scaleEffect(isExpanded ? 1.0 : 0.76, anchor: .bottomLeading)
                    .animation(
                        (isExpanded
                            ? Animation.spring(response: 0.34, dampingFraction: 0.76)
                            : Animation.spring(response: 0.24, dampingFraction: 0.88)
                        ).delay(delay),
                        value: isExpanded
                    )
                }

                // Crisp floating Close (`×` rotated from `+`) aligned directly above composer's `+` slot!
                Button {
                    Haptics.tap()
                    onDismiss()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(theme.ink)
                        .rotationEffect(.degrees(isExpanded ? 45 : 0))
                        .frame(width: 38, height: 38)
                        .liquidGlassPill(interactive: true)
                        .animation(.spring(response: 0.28, dampingFraction: 0.76), value: isExpanded)
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.88))
                .padding(.top, 4)
                .padding(.leading, -6)
            }
            .padding(.leading, 18)
            .padding(.bottom, 8)
        }
    }
}

// MARK: - Authentic Apple iMessage Tapback Pop-Out Overlay (Silky Spring Exit on ALL Actions & Cancel!)

struct MessageActionOverlayView: View {
    let message: ChatMessageRecord
    let isMine: Bool
    let activeProfile: CoupleProfile

    let onReact: (String) -> Void
    let onReply: () -> Void
    let onPin: () -> Void
    let onStar: () -> Void
    let onCopy: () -> Void
    let onToggleSaveMemory: (() -> Void)?
    let onAskMimo: () -> Void
    let onInfo: () -> Void
    let onDelete: () -> Void
    let onDismiss: () -> Void

    @State private var appeared = false
    @State private var isDismissing = false
    @State private var isChoosingCustomEmoji = false
    @State private var customEmojiQuery = ""
    private var theme: ThemeEngine { ThemeEngine.shared }

    private let reactionSet = [
        "❤️", "👍", "👎", "😂", "‼️", "❓",
        "🔥", "🥰", "😮", "😢", "🙏", "🎉", "👏", "😭", "🥺", "😍", "💯", "✨"
    ]

    private let emojiDeck: [String] = [
        "❤️", "😂", "🥰", "😍", "🥹", "😭", "🔥", "👍", "👎", "😮", "😢", "🙏",
        "🎉", "👏", "💯", "✨", "🤣", "🥺", "😘", "🤗", "🫶", "💕", "💖", "🌹",
        "😊", "😁", "🤭", "🤔", "😴", "🤯", "😤", "🫠", "🫡", "🫣", "🥳", "🤩",
        "🍿", "🎬", "☕️", "🍜", "🍰", "🚗", "🛵", "✈️", "🌙", "⭐️", "👌", "✌️"
    ]

    var body: some View {
        ZStack(alignment: .bottom) {
            Rectangle()
                .fill(.ultraThinMaterial)
                .opacity(appeared ? 1.0 : 0.0)
                .overlay(Color.black.opacity(appeared ? 0.34 : 0.0))
                .ignoresSafeArea()
                .animation(.easeInOut(duration: 0.20), value: appeared)
                .onTapGesture { dismissAnimated() }

            VStack(spacing: 0) {
                Spacer(minLength: 24)

                VStack(alignment: isMine ? .trailing : .leading, spacing: 10) {
                    if !message.isDeletedForEveryone {
                        if isChoosingCustomEmoji {
                            ZStack(alignment: .topTrailing) {
                                ZStack {
                                    Circle()
                                        .fill(Color.white.opacity(0.18))
                                        .frame(width: 72, height: 72)
                                        .blur(radius: 14)

                                    Circle()
                                        .fill(theme.isLight ? Color.white.opacity(0.95) : Color(red: 0.22, green: 0.23, blue: 0.26))
                                        .frame(width: 58, height: 58)
                                        .overlay {
                                            Image(systemName: "face.smiling")
                                                .font(.system(size: 26, weight: .light))
                                                .foregroundStyle(theme.mutedInk)
                                        }
                                        .shadow(color: .black.opacity(0.24), radius: 12, y: 4)
                                }

                                Button {
                                    Haptics.tap()
                                    KeyboardManager.shared.dismiss()
                                    withAnimation(.spring(response: 0.30, dampingFraction: 0.80)) {
                                        isChoosingCustomEmoji = false
                                    }
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(.white)
                                        .frame(width: 22, height: 22)
                                        .background(Color(white: 0.32), in: Circle())
                                }
                                .offset(x: 4, y: -2)
                            }
                            .scaleEffect(appeared ? 1.0 : 0.55)
                            .opacity(appeared ? 1.0 : 0.0)
                            .transition(.scale(scale: 0.5).combined(with: .opacity))
                        } else {
                            VStack(alignment: isMine ? .trailing : .leading, spacing: 3) {
                                HStack(spacing: 0) {
                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: 4) {
                                            ForEach(Array(reactionSet.enumerated()), id: \.offset) { idx, emoji in
                                                let selected = message.reactions?[activeProfile.rawValue] == emoji
                                                Button {
                                                    Haptics.selection()
                                                    dismissAnimated { onReact(emoji) }
                                                } label: {
                                                    Text(emoji)
                                                        .font(.system(size: 26))
                                                        .frame(width: 40, height: 40)
                                                        .background(selected ? theme.accent.opacity(0.24) : Color.clear, in: Circle())
                                                        .scaleEffect(appeared ? (selected ? 1.12 : 1.0) : 0.35)
                                                        .animation(
                                                            (appeared
                                                                ? GraviMotion.pop.delay(min(Double(idx) * 0.018, 0.14))
                                                                : .spring(response: 0.22, dampingFraction: 0.88)
                                                            ),
                                                            value: appeared
                                                        )
                                                }
                                                .buttonStyle(GelatinousPressStyle(scale: 0.80))
                                            }
                                        }
                                        .padding(.leading, 8)
                                        .padding(.trailing, 6)
                                    }
                                    .frame(maxWidth: 264, maxHeight: 46)

                                    Rectangle()
                                        .fill(theme.separator)
                                        .frame(width: 0.5, height: 24)
                                        .padding(.horizontal, 4)

                                    Button {
                                        Haptics.tap()
                                        withAnimation(.spring(response: 0.30, dampingFraction: 0.78)) {
                                            isChoosingCustomEmoji = true
                                        }
                                    } label: {
                                        Image(systemName: "face.smiling")
                                            .font(.system(size: 18, weight: .medium))
                                            .foregroundStyle(theme.ink)
                                            .overlay(alignment: .topTrailing) {
                                                Image(systemName: "plus.circle.fill")
                                                    .font(.system(size: 10, weight: .bold))
                                                    .foregroundStyle(theme.accent)
                                                    .offset(x: 4, y: -3)
                                            }
                                            .frame(width: 34, height: 34)
                                            .background(theme.surface.opacity(0.88), in: Circle())
                                    }
                                    .buttonStyle(GelatinousPressStyle(scale: 0.84))
                                    .padding(.trailing, 8)
                                }
                                .padding(.vertical, 5)
                                .liquidGlassPill(interactive: false)

                                HStack(spacing: 4) {
                                    if isMine { Spacer().frame(width: 0) }
                                    Circle()
                                        .fill(theme.isLight ? Color.white.opacity(0.92) : Color(red: 0.24, green: 0.25, blue: 0.28))
                                        .frame(width: 11, height: 11)
                                    Circle()
                                        .fill(theme.isLight ? Color.white.opacity(0.88) : Color(red: 0.24, green: 0.25, blue: 0.28))
                                        .frame(width: 6, height: 6)
                                        .offset(y: 4)
                                }
                                .padding(.horizontal, 24)
                            }
                            .scaleEffect(appeared ? 1.0 : 0.72, anchor: isMine ? .bottomTrailing : .bottomLeading)
                            .opacity(appeared ? 1.0 : 0.0)
                            .transition(.scale(scale: 0.8).combined(with: .opacity))
                        }
                    }

                    Text(message.previewSnippet)
                        .font(.system(size: 15.5))
                        .foregroundStyle(isMine ? theme.accentInk : theme.incomingInk)
                        .lineLimit(5)
                        .padding(.leading, isMine ? 14 : 20)
                        .padding(.trailing, isMine ? 20 : 14)
                        .padding(.vertical, 10)
                        .background(
                            isMine ? theme.accent : theme.incomingBubble,
                            in: ChatBubbleShape(isMine: isMine, hasTail: true)
                        )
                        .shadow(color: .black.opacity(0.22), radius: 14, y: 6)
                        .scaleEffect(appeared ? 1.0 : 0.92)
                        .opacity(appeared ? 1.0 : 0.0)

                    if !isChoosingCustomEmoji {
                        VStack(spacing: 0) {
                            if !message.isDeletedForEveryone {
                                menuRow(title: AppStrings.t("Balas", en: "Reply"), icon: "arrowshape.turn.up.left") { dismissAnimated(then: onReply) }
                                rowDiv
                                menuRow(
                                    title: message.isCurrentlyPinned ? AppStrings.t("Lepas Semat", en: "Unpin") : AppStrings.t("Sematkan", en: "Pin"),
                                    icon: message.isCurrentlyPinned ? "pin.slash" : "pin"
                                ) { dismissAnimated(then: onPin) }
                                rowDiv
                                menuRow(
                                    title: message.isStarred(by: activeProfile) ? AppStrings.t("Hapus Bintang", en: "Unstar") : AppStrings.t("Bintang", en: "Star"),
                                    icon: message.isStarred(by: activeProfile) ? "star.slash" : "star"
                                ) { dismissAnimated(then: onStar) }
                                rowDiv
                                menuRow(title: AppStrings.t("Salin", en: "Copy"), icon: "doc.on.doc") { dismissAnimated(then: onCopy) }
                                if let onToggleSaveMemory {
                                    rowDiv
                                    menuRow(
                                        title: message.isSavedToGallery
                                            ? AppStrings.t("Batal Simpan Memori", en: "Unsave Memory")
                                            : AppStrings.t("Simpan ke Memori", en: "Save to Memories"),
                                        icon: message.isSavedToGallery ? "heart.slash" : "heart"
                                    ) { dismissAnimated(then: onToggleSaveMemory) }
                                }
                                rowDiv
                                menuRow(title: AppStrings.t("Tanya Mimo", en: "Ask Mimo"), icon: "sparkles") { dismissAnimated(then: onAskMimo) }
                                if isMine {
                                    rowDiv
                                    menuRow(title: AppStrings.t("Info Pesan", en: "Message info"), icon: "info.circle") { dismissAnimated(then: onInfo) }
                                }
                                rowDiv
                            }
                            menuRow(title: AppStrings.t("Hapus", en: "Delete"), icon: "trash", isDestructive: true) { dismissAnimated(then: onDelete) }
                        }
                        .frame(width: 224)
                        .background(theme.canvas.opacity(0.96), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(theme.separator, lineWidth: 0.6))
                        .shadow(color: .black.opacity(0.22), radius: 18, y: 8)
                        .scaleEffect(appeared ? 1.0 : 0.84, anchor: isMine ? .topTrailing : .topLeading)
                        .opacity(appeared ? 1.0 : 0.0)
                        .transition(.scale(scale: 0.9).combined(with: .opacity))
                    }
                }
                .padding(.horizontal, 18)

                Spacer(minLength: 16)

                if isChoosingCustomEmoji {
                    VStack(spacing: 12) {
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 13))
                                .foregroundStyle(theme.mutedInk)
                            TextField(AppStrings.t("Ketik emoji apa saja", en: "Type any emoji"), text: $customEmojiQuery)
                                .font(.system(size: 15))
                                .foregroundStyle(theme.ink)
                                .onChange(of: customEmojiQuery) { _, newVal in
                                    let trimmed = newVal.trimmingCharacters(in: .whitespacesAndNewlines)
                                    if let first = trimmed.first,
                                       first.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation || $0.properties.isEmoji }) {
                                        Haptics.selection()
                                        KeyboardManager.shared.dismiss()
                                        dismissAnimated { onReact(String(first)) }
                                    }
                                }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .padding(.horizontal, 16)
                        .keyboardProtectedZone("custom-emoji-search")

                        ScrollView {
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 8), spacing: 10) {
                                ForEach(emojiDeck, id: \.self) { emoji in
                                    Button {
                                        Haptics.selection()
                                        KeyboardManager.shared.dismiss()
                                        dismissAnimated { onReact(emoji) }
                                    } label: {
                                        Text(emoji)
                                            .font(.system(size: 29))
                                            .frame(width: 38, height: 38)
                                    }
                                    .buttonStyle(GelatinousPressStyle(scale: 0.80))
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.bottom, 20)
                        }
                        .frame(height: 215)
                    }
                    .padding(.top, 14)
                    .background(theme.canvas.opacity(0.98), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(theme.separator, lineWidth: 0.6))
                    .shadow(color: .black.opacity(0.28), radius: 22, y: -4)
                    .offset(y: appeared ? 0 : 120)
                    .opacity(appeared ? 1.0 : 0.0)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .onAppear {
            withAnimation(.spring(response: 0.30, dampingFraction: 0.78)) {
                appeared = true
            }
        }
    }

    private func menuRow(title: String, icon: String, isDestructive: Bool = false, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            HStack {
                Text(title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(isDestructive ? Color.red : theme.ink)
                Spacer()
                Image(systemName: icon)
                    .font(.system(size: 15))
                    .foregroundStyle(isDestructive ? Color.red : theme.secondaryInk)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12.5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var rowDiv: some View {
        Rectangle().fill(theme.separator).frame(height: 0.5)
    }

    private func dismissAnimated(then action: (() -> Void)? = nil) {
        guard !isDismissing else { return }
        isDismissing = true
        KeyboardManager.shared.dismiss()
        withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
            appeared = false
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.17) {
            onDismiss()
            action?()
        }
    }
}
