@preconcurrency import AVFoundation
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Transferable Video Helper for PhotosPicker (.images + .videos)

private struct ChatPickedVideo: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let dst = FileManager.default.temporaryDirectory
                .appendingPathComponent("picked_\(UUID().uuidString.lowercased()).\(received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension)")
            try? FileManager.default.removeItem(at: dst)
            try FileManager.default.copyItem(at: received.file, to: dst)
            return Self(url: dst)
        }
    }
}

// MARK: - Unified Sheet & FullScreenCover Enums (Zero Stacked Presentation Collisions!)

enum ChatFullScreenCover: Identifiable {
    case camera(WhatsAppCameraMode)
    case mediaEditor(PendingChatMedia)
    case videoPlayer(URL)
    case photoViewer(ChatMessageRecord)

    var id: String {
        switch self {
        case .camera(let m): return "cam-\(m.rawValue)"
        case .mediaEditor(let media): return "edit-\(media.id.uuidString)"
        case .videoPlayer(let url): return "vid-\(url.absoluteString)"
        case .photoViewer(let msg): return "photo-\(msg.id)"
        }
    }
}

enum ChatActiveSheet: Identifiable {
    case contact
    case giphy
    case editSticker(CustomStickerRecord)
    case slashCommands
    case createEvent
    case createPoll
    case importSchedule
    case editSchedule(ChatMessageRecord)
    case messageInfo(ChatMessageRecord)
    case cinemaMovie(CinemaCardMovie)
    case tixBrowser(URL, String)

    var id: String {
        switch self {
        case .contact: return "contact"
        case .giphy: return "giphy"
        case .editSticker(let s): return "edit-sticker-\(s.id)"
        case .slashCommands: return "slash-commands"
        case .createEvent: return "event"
        case .createPoll: return "poll"
        case .importSchedule: return "schedule"
        case .editSchedule(let msg): return "edit-schedule-\(msg.id)"
        case .messageInfo(let msg): return "info-\(msg.id)"
        case .cinemaMovie(let m): return "cinema-\(m.id)"
        case .tixBrowser(let u, _): return "tix-web-\(u.absoluteString)"
        }
    }
}

// MARK: - Top Bar Surfaces & Isolated Header Avatar (Zero Timeline Re-Renders on Composer Focus!)

struct ChatScrollEdgeEffectModifier: ViewModifier {
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.scrollEdgeEffectStyle(.soft, for: [.top, .bottom])
        } else {
            content
        }
        #else
        content
        #endif
    }
}

struct ChatTopBarSurface: View {
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            LinearGradient(
                stops: [
                    .init(color: theme.canvas.opacity(theme.isLight ? 0.92 : 0.90), location: 0.00),
                    .init(color: theme.canvas.opacity(theme.isLight ? 0.78 : 0.76), location: 0.48),
                    .init(color: theme.canvas.opacity(0.00), location: 1.00)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea(.container, edges: .top)
            .allowsHitTesting(false)
        } else {
            legacyTopBar
        }
        #else
        legacyTopBar
        #endif
    }

    private var legacyTopBar: some View {
        Rectangle()
            .fill(.ultraThinMaterial)
            .overlay(theme.canvas.opacity(theme.isLight ? 0.88 : 0.90))
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(theme.separator.opacity(0.55))
                    .frame(height: 0.5)
            }
            .ignoresSafeArea(.container, edges: .top)
            .allowsHitTesting(false)
    }
}

struct AdaptiveChatHeaderPillModifier: ViewModifier {
    func body(content: Content) -> some View {
        let theme = ThemeEngine.shared
        let _ = theme.palette
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular.interactive(), in: .capsule)
        } else {
            legacyPill(content, theme: theme)
        }
        #else
        legacyPill(content, theme: theme)
        #endif
    }

    @ViewBuilder
    private func legacyPill(_ content: Content, theme: ThemeEngine) -> some View {
        content
            .background(theme.surface.opacity(theme.isLight ? 0.94 : 0.90), in: Capsule())
            .overlay(Capsule().strokeBorder(theme.separator.opacity(theme.isLight ? 0.75 : 0.55), lineWidth: 0.6))
    }
}

struct ChatHeaderAvatarView: View {
    let thread: ChatThreadKind
    let partnerProfile: CoupleProfile
    let partnerMood: MoodExpression

    var body: some View {
        let isComposerFocused = MimoGazeBus.shared.isComposerFocused
        if thread == .partner {
            AnimatedChibiView(profile: partnerProfile, mood: partnerMood, size: 32, interactive: false)
                .environment(\.isSceneTimelineActive, !isComposerFocused)
        } else {
            MimoBlobView(mode: .mini, size: 30, animated: !isComposerFocused)
        }
    }
}

struct ChatEmptyStateHintView: View {
    @Environment(AppStore.self) private var store
    let thread: ChatThreadKind
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        VStack(spacing: 10) {
            if thread == .partner {
                AnimatedChibiView(
                    profile: store.activeProfile.partner,
                    mood: store.latestMood(for: store.activeProfile.partner),
                    size: 84,
                    showParticles: true
                )
                Text(store.partnerDisplayName)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(theme.ink)
            } else {
                MimoBlobView(mode: .idle, size: 84)
                Text("Mimo")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(theme.ink)
                Text(AppStrings.t("Tanya apa saja", en: "Ask anything"))
                    .font(.system(size: 13.5))
                    .foregroundStyle(theme.secondaryInk)
            }
        }
    }
}

struct MimoQuickPromptChipsView: View {
    @Environment(AppStore.self) private var store
    let onSendQuickPrompt: (String) -> Void
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        let prompts: [(String, String, String)] = [
            ("calendar", AppStrings.t("Shift Soffie", en: "Soffie's shift"), AppStrings.t("Cek jadwal shift Soffie 5 hari ke depan dong", en: "Check Soffie's shift schedule for the next 5 days")),
            ("heart.circle", AppStrings.t("Kapan ketemu?", en: "Free slot?"), AppStrings.t("Kapan jadwal kosong terbaik buat kita ketemu minggu ini?", en: "When is the best free slot for us to meet this week?")),
            ("cup.and.saucer", AppStrings.t("Cari tempat", en: "Find spot"), AppStrings.t("Rekomendasiin kafe santai di Semarang buat kita berdua dong", en: "Recommend a cozy cafe in Semarang for us"))
        ]
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                chip(icon: "sun.horizon.fill", iconColor: SemanticPalette.warning, label: AppStrings.t("Briefing pagi", en: "Morning briefing")) {
                    Task { await store.triggerMorningBriefingNow(force: true) }
                }
                ForEach(prompts, id: \.1) { icon, label, prompt in
                    chip(icon: icon, iconColor: theme.accent, label: label) { onSendQuickPrompt(prompt) }
                }
            }
            .padding(.horizontal, 14)
        }
    }

    private func chip(icon: String, iconColor: Color, label: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(iconColor)
                Text(label).font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.ink)
            }
            .padding(.horizontal, 11).padding(.vertical, 6.5)
            .liquidGlassPill(interactive: true)
        }
        .buttonStyle(GelatinousPressStyle(scale: 0.94))
    }
}

// MARK: - Single-Tree Native SwiftUI Chat Room Coordinator (Zero Nested UIHostingControllers!)

struct ChatThreadView: View {
    @Environment(AppStore.self) var store

    let thread: ChatThreadKind
    let onClose: () -> Void
    let onOpenTheme: () -> Void
    let onOpenMimoBrain: () -> Void

    // Internal properties shared with ChatMessageBubbles.swift (extension ChatThreadView)
    @State var replyingTo: ChatMessageRecord?
    @State var actionOverlayMsg: ChatMessageRecord?
    @State var deleteTargetMsg: ChatMessageRecord?
    @State var highlightedMessageId: String?
    @State var activeTray: ChatBottomTrayMode = .none
    @State var rowGestureStore = ChatRowGestureStore()
    @State var activeCover: ChatFullScreenCover?
    @State var activeSheet: ChatActiveSheet?
    @State var addingCinemaTitles: Set<String> = []
    @State var expandedCinemaCardIds: Set<String> = []

    // Isolated composer & popups input state (NEVER read in ChatThreadView.body or ChatTimelineScrollView!)
    @State private var composerInputState = ChatComposerInputState()
    @State private var jumpToMessageId: String?

    // Native Keyboard <-> Tray State Machine
    @State private var isGiphySearchFocused: Bool = false
    @State private var pendingTrayCloseOnKeyboardShow: Bool = false
    @State private var trayCloseFallbackTask: Task<Void, Never>?
    @State private var didSuspendExternalDismiss: Bool = false

    // Floating iOS `+` Menu (2-phase mount + expand for silky reverse-cascade close) & System Pickers
    @State private var plusMenuMounted = false
    @State private var plusMenuExpanded = false
    @State private var showPhotoPicker = false
    @State private var showDocumentImporter = false
    @State private var selectedMediaItem: PhotosPickerItem?

    // In-Chat Search
    @State private var isSearching = false
    @State private var searchQuery = ""

    var theme: ThemeEngine { ThemeEngine.shared }
    var voice: VoiceNoteService { VoiceNoteService.shared }
    var threadId: String { thread.dbThreadId(for: store.activeProfile) }
    var recipientName: String { thread == .partner ? store.partnerDisplayName : "Mimo" }

    private var shouldIgnoreKeyboardForTray: Bool {
        activeTray.isOpen && !isGiphySearchFocused
    }

    private var resolvedTrayContentHeight: CGFloat {
        if isGiphySearchFocused {
            return 204
        }
        let safeBottom = KeyboardManager.shared.currentBottomSafeArea
        return max(230, KeyboardManager.shared.lastMeasuredKeyboardHeight - safeBottom)
    }

    private var canvasGestureEnabled: Bool {
        actionOverlayMsg == nil
            && !plusMenuMounted
            && activeCover == nil
            && activeSheet == nil
            && deleteTargetMsg == nil
            && !showPhotoPicker
            && !showDocumentImporter
    }

    var body: some View {
        let _ = theme.palette

        ZStack {
            // [Layer 1] Live Customizable Chat Wallpaper (Edge-to-Edge Behind Safe Areas)
            ChatWallpaperBackgroundView()
                .ignoresSafeArea()

            // [Layer 2] Single-Tree Native Chat Column (Zero Nested UIHostingControllers!)
            VStack(spacing: 0) {
                ChatTimelineScrollView(
                    thread: thread,
                    threadId: threadId,
                    recipientName: recipientName,
                    rowGestureStore: rowGestureStore,
                    canvasGestureEnabled: canvasGestureEnabled,
                    isReplying: replyingTo != nil,
                    isSearching: $isSearching,
                    searchQuery: $searchQuery,
                    jumpToMessageId: $jumpToMessageId,
                    onClose: {
                        voice.stopPlayback()
                        onClose()
                    },
                    onOpenContactOrMimoBrain: {
                        if thread == .partner {
                            activeSheet = .contact
                        } else {
                            onOpenMimoBrain()
                        }
                    },
                    onStartCall: { peer, isVideo in
                        Task { await store.startOutgoingCall(peer: peer, isVideo: isVideo) }
                    },
                    onSendQuickPrompt: { prompt in
                        sendDraftText(prompt)
                    },
                    onSwipeReply: { msgId in
                        guard let msg = findPersistedMessage(id: msgId), !msg.isDeletedForEveryone else { return }
                        Haptics.medium()
                        withAnimation(.easeOut(duration: 0.16)) { replyingTo = msg }
                        focusComposerForReply()
                    },
                    onSwipeInfo: { msgId in
                        guard let msg = findPersistedMessage(id: msgId),
                              msg.senderRole == store.activeProfile.rawValue,
                              !msg.isDeletedForEveryone else { return }
                        Haptics.tap()
                        dismissKeyboardAndTray()
                        activeSheet = .messageInfo(msg)
                    },
                    onLongPress: { msgId in
                        guard let msg = findPersistedMessage(id: msgId) else { return }
                        Haptics.medium()
                        dismissKeyboardAndTray()
                        actionOverlayMsg = msg
                    },
                    onJumpHighlight: { msgId, proxy in
                        jumpHighlight(messageId: msgId, proxy: proxy)
                    },
                    onDismissKeyboardAndTray: {
                        dismissKeyboardAndTray()
                    },
                    rowContent: { entry, isGroupStart, isGroupEnd, proxy in
                        chatEntryRow(entry: entry, isGroupStart: isGroupStart, isGroupEnd: isGroupEnd, proxy: proxy)
                    },
                    typingContent: {
                        mimoTypingRow
                    }
                )
                .overlay(alignment: .bottom) {
                    ChatFloatingPopupsOverlay(
                        thread: thread,
                        threadId: threadId,
                        inputState: composerInputState,
                        isTrayOpen: activeTray.isOpen,
                        onSendText: { text in
                            sendDraftText(text)
                        },
                        onOpenSlashManager: {
                            dismissKeyboardAndTray()
                            if plusMenuMounted { closePlusMenu() }
                            activeSheet = .slashCommands
                        }
                    )
                }

                // Bottom Dock (Composer + Inline Tray on ONE Unified Surface Extending Into Safe Area)
                VStack(spacing: 0) {
                    ChatComposerBarView(
                        placeholder: thread == .partner ? AppStrings.chatPlaceholderCouple : AppStrings.chatPlaceholderMimo,
                        inputState: composerInputState,
                        replyingTo: replyingTo,
                        replyAuthorName: replyingTo.map { replyAuthorLabel($0.senderRole) } ?? "",
                        plusMenuExpanded: plusMenuExpanded,
                        isStickerTrayOpen: activeTray.isOpen,
                        onClearReply: {
                            Haptics.tap()
                            withAnimation(.easeOut(duration: 0.16)) { replyingTo = nil }
                        },
                        onSendText: { text in
                            sendDraftText(text)
                        },
                        onSendVoiceNote: { data, duration in
                            let rep = replyingTo
                            withAnimation(.easeOut(duration: 0.16)) { replyingTo = nil }
                            Task { await store.sendVoiceNote(thread: thread, audioData: data, duration: duration, replyTo: rep) }
                        },
                        onMicPermissionDenied: {
                            store.showBanner(AppStrings.t("Aktifkan izin Mikrofon di Pengaturan", en: "Enable Microphone in Settings"))
                        },
                        onTapPlus: {
                            closeTrayAnimated()
                            dismissKeyboard()
                            if plusMenuMounted { closePlusMenu() } else { openPlusMenu() }
                        },
                        onHoldPlus: {
                            closeTrayAnimated()
                            dismissKeyboard()
                            if plusMenuMounted { closePlusMenu() }
                            showPhotoPicker = true
                        },
                        onSetStickerTrayOpen: { shouldOpen in
                            if plusMenuMounted { closePlusMenu() }
                            if shouldOpen {
                                openTray(.stickers)
                            } else {
                                transitionTrayToKeyboard()
                            }
                        },
                        onTapCamera: {
                            closeTrayAnimated()
                            dismissKeyboard()
                            if plusMenuMounted { closePlusMenu() }
                            activeCover = .camera(.photo)
                        },
                        onHoldCamera: {
                            closeTrayAnimated()
                            dismissKeyboard()
                            if plusMenuMounted { closePlusMenu() }
                            activeCover = .camera(.videoNote)
                        },
                        onFocusChanged: { focused in
                            if focused {
                                if plusMenuMounted { closePlusMenu() }
                                if activeTray.isOpen && !pendingTrayCloseOnKeyboardShow {
                                    transitionTrayToKeyboard()
                                }
                            }
                        },
                        onPrepareVoiceRecord: {
                            if plusMenuMounted { closePlusMenu() }
                            closeTrayAnimated()
                            dismissKeyboard()
                        }
                    )

                    if activeTray.isOpen {
                        bottomTraySection
                            .frame(height: resolvedTrayContentHeight)
                            .clipped()
                    }
                }
                .keyboardProtectedZone("chat-composer")
                .background(ChatExcludedBarAnchorView(store: rowGestureStore, isHeader: false))
                .background {
                    BottomDockSurface()
                        .ignoresSafeArea(.container, edges: .bottom)
                }
            }
            .ignoresSafeArea(.keyboard, edges: shouldIgnoreKeyboardForTray ? .bottom : [])

            // [Layer 3] Native Apple iOS Vertical Floating `+` Menu (Reverse-Cascade Spring Exit)
            if plusMenuMounted {
                IOSPlusMenuOverlay(
                    isExpanded: plusMenuExpanded,
                    onCamera: { closePlusMenu(then: { activeCover = .camera(.photo) }) },
                    onPhotos: { closePlusMenu(then: { showPhotoPicker = true }) },
                    onVideoNote: { closePlusMenu(then: { activeCover = .camera(.videoNote) }) },
                    onStickers: { closePlusMenu(then: { openTray(.stickers) }) },
                    onDocument: { closePlusMenu(then: { showDocumentImporter = true }) },
                    onPoll: { closePlusMenu(then: { activeSheet = .createPoll }) },
                    onSchedule: { closePlusMenu(then: { activeSheet = .importSchedule }) },
                    onEvent: { closePlusMenu(then: { activeSheet = .createEvent }) },
                    onWallpaper: { closePlusMenu(then: { onOpenTheme() }) },
                    onDismiss: { closePlusMenu() }
                )
                .zIndex(55)
            }

            // [Layer 4] Apple iMessage Tapback Pop-Out Overlay
            if let target = actionOverlayMsg {
                MessageActionOverlayView(
                    message: target,
                    isMine: target.senderRole == store.activeProfile.rawValue,
                    activeProfile: store.activeProfile,
                    onReact: { emoji in
                        Task { await store.toggleReaction(message: target, emoji: emoji) }
                    },
                    onReply: {
                        withAnimation(.easeOut(duration: 0.16)) { replyingTo = target }
                        focusComposerForReply()
                    },
                    onPin: {
                        Task { await store.togglePin(message: target) }
                    },
                    onStar: {
                        Task { await store.toggleStar(message: target) }
                    },
                    onCopy: {
                        UIPasteboard.general.string = target.previewSnippet
                        Haptics.success()
                        store.showBanner(AppStrings.t("Pesan disalin", en: "Copied"))
                    },
                    onToggleSaveMemory: target.effectiveKind == "photo" ? {
                        Task { await store.toggleSaveChatPhotoToGallery(target) }
                    } : nil,
                    onAskMimo: {
                        Task { await store.askMimoAboutMessage(thread: thread, message: target) }
                    },
                    onInfo: {
                        activeSheet = .messageInfo(target)
                    },
                    onDelete: {
                        deleteTargetMsg = target
                    },
                    onDismiss: { actionOverlayMsg = nil }
                )
                .zIndex(75)
            }
        }
        .onAppear {
            if !didSuspendExternalDismiss {
                didSuspendExternalDismiss = true
                KeyboardManager.shared.suspendExternalTapDismiss()
            }
        }
        .onDisappear {
            if didSuspendExternalDismiss {
                didSuspendExternalDismiss = false
                KeyboardManager.shared.resumeExternalTapDismiss()
            }
            trayCloseFallbackTask?.cancel()
            trayCloseFallbackTask = nil
            rowGestureStore.targets.removeAll()
            voice.stopPlayback()
            if voice.isRecording { voice.cancelRecording() }
        }
        .onChange(of: KeyboardManager.shared.keyboardDidShowSeq) { _, _ in
            handleKeyboardDidShow()
        }
        .onChange(of: activeTray) { _, next in
            if next.isOpen {
                composerInputState.activeSlashQuery = nil
                composerInputState.activeMentionQuery = nil
            } else {
                isGiphySearchFocused = false
                pendingTrayCloseOnKeyboardShow = false
                trayCloseFallbackTask?.cancel()
                trayCloseFallbackTask = nil
            }
        }
        .photosPicker(
            isPresented: $showPhotoPicker,
            selection: $selectedMediaItem,
            matching: .any(of: [.images, .videos])
        )
        .onChange(of: selectedMediaItem) { _, newItem in
            guard let newItem else { return }
            selectedMediaItem = nil
            Task { await loadPickedMediaForEditor(newItem) }
        }
        .fullScreenCover(item: $activeCover) { cover in
            fullScreenCoverContent(cover)
                .applyAppTheme()
        }
        .sheet(item: $activeSheet) { sheet in
            activeSheetContent(sheet)
                .applyAppTheme()
        }
        .fileImporter(
            isPresented: $showDocumentImporter,
            allowedContentTypes: [.pdf, .plainText, .commaSeparatedText, .spreadsheet, .text, .data, .zip, .content],
            allowsMultipleSelection: false
        ) { result in
            if case let .success(urls) = result, let first = urls.first {
                let rep = replyingTo
                withAnimation(.easeOut(duration: 0.16)) { replyingTo = nil }
                Task { await store.sendDocumentFile(thread: thread, fileURL: first, replyTo: rep) }
            }
        }
        .confirmationDialog(
            AppStrings.t("Hapus pesan?", en: "Delete message?"),
            isPresented: Binding(get: { deleteTargetMsg != nil }, set: { if !$0 { deleteTargetMsg = nil } }),
            titleVisibility: .visible
        ) {
            if let msg = deleteTargetMsg {
                if msg.senderRole == store.activeProfile.rawValue && !msg.isDeletedForEveryone {
                    Button(AppStrings.t("Hapus untuk semua orang", en: "Delete for everyone"), role: .destructive) {
                        deleteTargetMsg = nil
                        Task { await store.deleteMessageForEveryone(msg) }
                    }
                }
                Button(AppStrings.t("Hapus untuk saya", en: "Delete for me"), role: .destructive) {
                    deleteTargetMsg = nil
                    Task { await store.deleteMessageForMe(msg) }
                }
                Button(AppStrings.cancel, role: .cancel) {
                    deleteTargetMsg = nil
                }
            }
        }
    }

    // MARK: - Zero-Jump Keyboard <-> Tray State Machine (All 6 Transitions)

    private func openTray(_ target: ChatBottomTrayMode) {
        guard target.isOpen else {
            closeTrayAnimated()
            return
        }
        trayCloseFallbackTask?.cancel()
        trayCloseFallbackTask = nil
        pendingTrayCloseOnKeyboardShow = false
        isGiphySearchFocused = false

        let wasKeyboardOpen = KeyboardManager.shared.isKeyboardVisible || composerInputState.isFocused
        if wasKeyboardOpen {
            // Transition 3: Typing -> Tray (atomic disablesAnimations handoff, 0.0pt jump!)
            var tx = Transaction()
            tx.disablesAnimations = true
            withTransaction(tx) {
                activeTray = target
            }
            composerInputState.textController.blur()
            KeyboardManager.shared.forceDismiss()
        } else if activeTray.isOpen {
            withAnimation(.easeOut(duration: 0.16)) {
                activeTray = target
            }
        } else {
            // Transition 2: Idle -> Tray (1-spring slide-up)
            withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
                activeTray = target
            }
        }
    }

    private func transitionTrayToKeyboard() {
        guard activeTray.isOpen else {
            composerInputState.textController.focus()
            return
        }
        isGiphySearchFocused = false
        trayCloseFallbackTask?.cancel()
        trayCloseFallbackTask = nil

        if KeyboardManager.shared.isKeyboardFullyShown && KeyboardManager.shared.keyboardHeight >= 200 {
            pendingTrayCloseOnKeyboardShow = false
            withAnimation(.easeOut(duration: 0.20)) {
                activeTray = .none
            }
            composerInputState.textController.focus()
            return
        }

        // Transition 4: Tray -> Typing (hold tray until keyboardDidShowSeq covers exact height -> 0.0pt drop!)
        pendingTrayCloseOnKeyboardShow = true
        composerInputState.textController.focus()

        trayCloseFallbackTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled, pendingTrayCloseOnKeyboardShow else { return }
            pendingTrayCloseOnKeyboardShow = false
            trayCloseFallbackTask = nil
            if KeyboardManager.shared.isKeyboardVisible && KeyboardManager.shared.keyboardHeight >= 200 {
                var tx = Transaction()
                tx.disablesAnimations = true
                withTransaction(tx) {
                    activeTray = .none
                }
            } else {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.90)) {
                    activeTray = .none
                }
            }
        }
    }

    private func handleKeyboardDidShow() {
        guard pendingTrayCloseOnKeyboardShow else { return }
        trayCloseFallbackTask?.cancel()
        trayCloseFallbackTask = nil
        pendingTrayCloseOnKeyboardShow = false

        if KeyboardManager.shared.keyboardHeight >= 200 {
            var tx = Transaction()
            tx.disablesAnimations = true
            withTransaction(tx) {
                activeTray = .none
            }
        } else {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.90)) {
                activeTray = .none
            }
        }
    }

    private func closeTrayAnimated() {
        trayCloseFallbackTask?.cancel()
        trayCloseFallbackTask = nil
        pendingTrayCloseOnKeyboardShow = false
        isGiphySearchFocused = false
        guard activeTray.isOpen else { return }
        // Transition 5: Tray -> Idle (smooth 1-spring slide-down)
        withAnimation(.spring(response: 0.24, dampingFraction: 0.90)) {
            activeTray = .none
        }
    }

    private func dismissKeyboardAndTray() {
        trayCloseFallbackTask?.cancel()
        trayCloseFallbackTask = nil
        pendingTrayCloseOnKeyboardShow = false
        isGiphySearchFocused = false
        composerInputState.textController.blur()
        KeyboardManager.shared.forceDismiss()
        if activeTray.isOpen {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.90)) {
                activeTray = .none
            }
        }
    }

    private func focusComposerForReply() {
        if activeTray.isOpen {
            transitionTrayToKeyboard()
        } else {
            composerInputState.textController.focus()
        }
    }

    // MARK: - Inline Bottom Tray Content (Slash Utility + Stickers/GIF)

    @ViewBuilder
    private var bottomTraySection: some View {
        switch activeTray {
        case .slashUtility(let utilityCommand):
            SlashUtilityTrayView(
                command: utilityCommand,
                onOpenMovieDetail: { movie in
                    activeSheet = .cinemaMovie(movie)
                },
                onShareMovieToChat: { movie in
                    closeTrayAnimated()
                    Task { await store.chat.shareSingleCinemaMovie(thread: thread, movie: movie) }
                },
                onShareShiftToChat: {
                    closeTrayAnimated()
                    Task { await store.chat.shareShiftSummary(thread: thread) }
                },
                onSharePosisiToChat: {
                    closeTrayAnimated()
                    Task { await store.chat.sharePosisiSummary(thread: thread) }
                },
                onShareWishlistPlaceToChat: { place in
                    closeTrayAnimated()
                    Task { await store.chat.shareWishlistPlace(thread: thread, place: place) }
                },
                onOpenTixWeb: {
                    activeSheet = .tixBrowser(TixIdLauncher.webHomeURL, "TIX ID")
                },
                onOpenAgenda: {
                    closeTrayAnimated()
                    onClose()
                    store.selectedTab = .agenda
                    store.agendaSubTab = .jadwal
                },
                onOpenMap: {
                    closeTrayAnimated()
                    onClose()
                    store.selectedTab = .peta
                    store.mapModeIndex = 0
                },
                onOpenWishlist: {
                    closeTrayAnimated()
                    onClose()
                    store.selectedTab = .agenda
                    store.agendaSubTab = .wishlist
                },
                onClose: {
                    closeTrayAnimated()
                },
                onOpenCinemaTab: {
                    closeTrayAnimated()
                    onClose()
                    store.router.openCinemaTab()
                },
                onSearchFocusChanged: { focused in
                    withAnimation(.easeOut(duration: 0.20)) {
                        isGiphySearchFocused = focused
                    }
                }
            )
            .environment(store)

        case .stickers, .none:
            InlineStickerGifTrayView(
                onSendGiphyGif: { item in
                    Task { await store.sendGiphySticker(thread: thread, sticker: item) }
                },
                onSendGiphyAsSticker: { item in
                    let rep = replyingTo
                    withAnimation(.easeOut(duration: 0.16)) { replyingTo = nil }
                    Task { await store.chat.sendGiphyAsSticker(thread: thread, sticker: item, replyTo: rep) }
                },
                onSendCustomSticker: { custom in
                    let rep = replyingTo
                    withAnimation(.easeOut(duration: 0.16)) { replyingTo = nil }
                    Task { await store.chat.sendCustomSticker(thread: thread, sticker: custom, replyTo: rep) }
                },
                onEditCustomSticker: { custom in
                    activeSheet = .editSticker(custom)
                },
                onSwitchToKeyboard: {
                    transitionTrayToKeyboard()
                },
                onSearchFocusChanged: { focused in
                    withAnimation(.easeOut(duration: 0.22)) {
                        isGiphySearchFocused = focused
                    }
                }
            )
            .environment(store)
        }
    }

    // MARK: - Modal Builders (4 FullScreenCovers & 11 Sheets)

    @ViewBuilder
    private func fullScreenCoverContent(_ cover: ChatFullScreenCover) -> some View {
        switch cover {
        case .camera(let initialMode):
            WhatsAppUnifiedCameraView(
                initialMode: initialMode,
                recipientName: recipientName,
                onOpenLibrary: { showPhotoPicker = true },
                onCapturedPhoto: { img in
                    activeCover = .mediaEditor(.photo(id: UUID(), image: img))
                },
                onCapturedVideo: { url, duration in
                    activeCover = .mediaEditor(.video(id: UUID(), url: url, duration: duration))
                },
                onSendVideoNote: { data, duration in
                    let rep = replyingTo
                    withAnimation(.easeOut(duration: 0.16)) { replyingTo = nil }
                    Task {
                        await store.sendVideoMessage(
                            thread: thread,
                            videoData: data,
                            duration: duration,
                            isVideoNote: true,
                            replyTo: rep
                        )
                    }
                }
            )
        case .mediaEditor(let media):
            MediaPreSendEditorView(
                media: media,
                recipientName: recipientName,
                onSendPhoto: { finalImage, caption, profile in
                    Task {
                        let encoded = await Task.detached(priority: .userInitiated) {
                            MediaCompressionEngine.encodeOptimizedJPEG(finalImage, quality: profile.fullQuality)
                                ?? finalImage.jpegData(compressionQuality: profile.fullQuality)
                        }.value
                        if let encoded {
                            await store.sendEphemeralPhoto(
                                thread: thread,
                                jpegData: encoded,
                                caption: caption,
                                profile: profile
                            )
                        }
                    }
                },
                onSendVideo: { result, caption in
                    let rep = replyingTo
                    withAnimation(.easeOut(duration: 0.16)) { replyingTo = nil }
                    Task {
                        await store.sendVideoMessage(
                            thread: thread,
                            videoData: result.mp4Data,
                            duration: result.duration,
                            isVideoNote: false,
                            caption: caption,
                            replyTo: rep,
                            posterThumbData: result.posterThumbJPEG,
                            thumbHash: result.thumbHash
                        )
                    }
                }
            )
        case .videoPlayer(let url):
            ChatVideoPlayerSheet(url: url)
        case .photoViewer(let msg):
            let latestMsg = store.chatMessages[msg.threadId]?.first(where: { $0.id == msg.id }) ?? msg
            OriginalRatioPhotoLightbox(
                url: latestMsg.attachmentURL,
                thumbURL: latestMsg.thumbURL,
                thumbHash: latestMsg.thumbHash,
                caption: latestMsg.body,
                subtitle: "\(latestMsg.senderRole) · \(Self.fullDateTime(latestMsg.createdDate)) · \(AppStrings.t("Auto-hapus 72 jam kecuali disimpan", en: "Auto-clears in 72h unless saved"))",
                isSavedToMemory: latestMsg.isSavedToGallery,
                onToggleSaveMemory: {
                    Task { await store.toggleSaveChatPhotoToGallery(latestMsg) }
                },
                onDelete: {
                    Task { await store.deleteMessageForEveryone(latestMsg) }
                }
            )
        }
    }

    @ViewBuilder
    private func activeSheetContent(_ sheet: ChatActiveSheet) -> some View {
        switch sheet {
        case .contact:
            ContactInfoSheetView(
                thread: thread,
                onStartSearch: {
                    withAnimation(GraviMotion.ui) { isSearching = true }
                },
                onOpenTheme: onOpenTheme,
                onJumpToMessage: { msgId in
                    jumpToMessageId = msgId
                }
            )
            .environment(store)
        case .giphy:
            GiphyPickerSheetView(
                onSelectGiphy: { sticker in
                    Task { await store.sendGiphySticker(thread: thread, sticker: sticker) }
                },
                onSelectCustom: { custom in
                    let rep = replyingTo
                    withAnimation(.easeOut(duration: 0.16)) { replyingTo = nil }
                    Task { await store.chat.sendCustomSticker(thread: thread, sticker: custom, replyTo: rep) }
                }
            )
            .environment(store)
        case .editSticker(let custom):
            EditCustomStickerSheet(sticker: custom)
                .environment(store)
        case .slashCommands:
            SlashCommandManagerSheetView()
                .environment(store)
        case .createEvent:
            CreateEventSheetView(activeProfile: store.activeProfile) { payload in
                Task { await store.sendEventMessage(thread: thread, event: payload) }
            }
        case .createPoll:
            CreatePollSheetView { payload in
                let rep = replyingTo
                withAnimation(.easeOut(duration: 0.16)) { replyingTo = nil }
                Task { await store.sendPollMessage(thread: thread, poll: payload, replyTo: rep) }
            }
        case .importSchedule:
            ScheduleImportSheetView(
                partnerDisplayName: store.partnerDisplayName,
                activeProfile: store.activeProfile
            ) { attachment, kind, owner, enableRem, leadMin, note in
                Task {
                    await store.importChatScheduleWithMimo(
                        thread: thread,
                        attachment: attachment,
                        kind: kind,
                        owner: owner,
                        enableReminders: enableRem,
                        leadMinutes: leadMin,
                        customNote: note
                    )
                }
            }
        case .editSchedule(let msg):
            ScheduleEditorSheetView(message: msg)
                .environment(store)
        case .messageInfo(let msg):
            messageInfoSheet(msg)
        case .cinemaMovie(let cinemaMovie):
            CinemaMovieDetailSheet(
                cinemaMovie: cinemaMovie,
                onOpenCinemaTab: {
                    activeSheet = nil
                    onClose()
                    store.router.openCinemaTab()
                },
                onShareToChat: { sharedMovie in
                    closeTrayAnimated()
                    Task { await store.chat.shareSingleCinemaMovie(thread: thread, movie: sharedMovie) }
                }
            )
            .environment(store)
        case .tixBrowser(let url, let title):
            TixInAppBrowserSheet(url: url, title: title)
        }
    }

    // MARK: - Media Routing, Actions & Formatting Helpers

    private func loadPickedMediaForEditor(_ item: PhotosPickerItem) async {
        let isVideo = item.supportedContentTypes.contains { $0.conforms(to: .movie) || $0.conforms(to: .video) }
        if isVideo, let picked = try? await item.loadTransferable(type: ChatPickedVideo.self) {
            let asset = AVURLAsset(url: picked.url)
            let cm = (try? await asset.load(.duration)) ?? .zero
            let dur = CMTimeGetSeconds(cm)
            activeCover = .mediaEditor(.video(id: UUID(), url: picked.url, duration: dur.isFinite ? max(1, dur) : 3))
            return
        }

        if let raw = try? await item.loadTransferable(type: Data.self),
           let uiImg = UIImage(data: raw) {
            activeCover = .mediaEditor(.photo(id: UUID(), image: uiImg))
        }
    }

    func dismissKeyboard() {
        composerInputState.textController.blur()
        KeyboardManager.shared.forceDismiss()
    }

    private func openPlusMenu() {
        plusMenuMounted = true
        Task { @MainActor in
            await Task.yield()
            withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
                plusMenuExpanded = true
            }
        }
    }

    private func closePlusMenu(then action: (() -> Void)? = nil) {
        withAnimation(.spring(response: 0.25, dampingFraction: 0.88)) {
            plusMenuExpanded = false
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(210))
            if !plusMenuExpanded {
                plusMenuMounted = false
            }
            action?()
        }
    }

    func findPersistedMessage(id: String) -> ChatMessageRecord? {
        store.chatMessages[threadId]?.first(where: { $0.id == id })
    }

    private func sendDraftText(_ rawText: String) {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        // Ephemeral Keyboard-Height Slash Utility Tray (0 DB writes, 0 chat clutter, 0px jump!)
        if text.hasPrefix("/") {
            let parts = text.dropFirst().split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            let cmd = parts.first.map { String($0).lowercased() } ?? ""
            let arg = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines) : ""
            switch cmd {
            case "bioskop":
                Haptics.tap()
                if plusMenuMounted { closePlusMenu() }
                openTray(.slashUtility(.bioskop(query: arg)))
                return
            case "nonton":
                Haptics.tap()
                if plusMenuMounted { closePlusMenu() }
                openTray(.slashUtility(.nonton(query: arg)))
                return
            case "shift":
                Haptics.tap()
                if plusMenuMounted { closePlusMenu() }
                openTray(.slashUtility(.shift))
                return
            case "posisi":
                Haptics.tap()
                if plusMenuMounted { closePlusMenu() }
                openTray(.slashUtility(.posisi))
                return
            case "wishlist":
                Haptics.tap()
                if plusMenuMounted { closePlusMenu() }
                openTray(.slashUtility(.wishlist))
                return
            default:
                break
            }
        }

        let rep = replyingTo
        withAnimation(.easeOut(duration: 0.16)) { replyingTo = nil }
        Task { await store.sendTextMessage(thread: thread, text: text, replyTo: rep) }
    }

    func jumpHighlight(messageId: String, proxy: ScrollViewProxy) {
        withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
            proxy.scrollTo("p-\(messageId)", anchor: .center)
            highlightedMessageId = messageId
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1200))
            withAnimation(.easeOut(duration: 0.35)) {
                if highlightedMessageId == messageId { highlightedMessageId = nil }
            }
        }
    }

    func handleCardAction(_ card: ChatRichCard) {
        let baseTarget = card.actionTarget?.components(separatedBy: "|").first ?? card.actionTarget
        if baseTarget == "tixid_web" {
            let url = CinemaCardMovie.normalizeSemarangTixURL(raw: card.actionURL) ?? TixIdLauncher.webHomeURL
            activeSheet = .tixBrowser(url, "TIX ID")
            return
        }
        if baseTarget == "tixid_app" || baseTarget == "tixid" || baseTarget == "cinema_web" {
            let webFallback: URL? = {
                if let raw = card.actionURL, !raw.contains("s.tix.id") {
                    return CinemaCardMovie.normalizeSemarangTixURL(raw: raw)
                }
                return TixIdLauncher.webHomeURL
            }()
            TixIdLauncher.openPreferredApp(movieWebURL: webFallback) { fallbackURL in
                activeSheet = .tixBrowser(fallbackURL, "TIX ID")
            }
            return
        }
        if let raw = card.actionURL, let url = URL(string: raw) {
            UIApplication.shared.open(url)
            return
        }
        switch baseTarget {
        case "peta":
            onClose()
            store.selectedTab = .peta
            store.mapModeIndex = 0
        case "wishlist":
            onClose()
            store.selectedTab = .agenda
            store.agendaSubTab = .wishlist
        case "agenda", "shift":
            onClose()
            store.selectedTab = .agenda
            store.agendaSubTab = .jadwal
        case "siklus", "cycle":
            onClose()
            store.selectedTab = .agenda
            store.agendaSubTab = store.settings.isGuestMode ? .jadwal : .siklus
        case "kita", "streak", "fill_heart":
            onClose()
            store.selectedTab = .kita
        case "call_audio":
            dismissKeyboardAndTray()
            Task { await store.startOutgoingCall(peer: .partner, isVideo: false) }
        case "call_video":
            dismissKeyboardAndTray()
            Task { await store.startOutgoingCall(peer: .partner, isVideo: true) }
        default: break
        }
    }

    func replyAuthorLabel(_ sender: String?) -> String {
        guard let sender else { return "" }
        if sender == store.activeProfile.rawValue { return AppStrings.t("Kamu", en: "You") }
        if sender == store.activeProfile.partner.rawValue { return store.partnerDisplayName }
        return sender
    }

    private static let cachedTimeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.timeZone = TimeZone(identifier: "Asia/Jakarta")
        df.dateFormat = "HH:mm"
        return df
    }()

    private static let cachedEventFormatter: DateFormatter = {
        let df = DateFormatter()
        df.timeZone = TimeZone(identifier: "Asia/Jakarta")
        df.dateFormat = "d MMM yyyy · HH:mm"
        return df
    }()

    private static let cachedFullDateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.timeZone = TimeZone(identifier: "Asia/Jakarta")
        df.dateFormat = "d MMM · HH:mm"
        return df
    }()

    static func timeString(_ date: Date) -> String {
        cachedTimeFormatter.string(from: date)
    }

    static func eventDateString(_ date: Date) -> String {
        cachedEventFormatter.locale = Locale(identifier: AppStrings.localeTag)
        return cachedEventFormatter.string(from: date)
    }

    static func fullDateTime(_ date: Date) -> String {
        cachedFullDateFormatter.locale = Locale(identifier: AppStrings.localeTag)
        return cachedFullDateFormatter.string(from: date)
    }
}
