import SwiftUI

// MARK: - Isolated Anti-Blank & Anti-Gap Bottom-Anchored Chat Timeline

struct ChatTimelineScrollView<RowContent: View, TypingContent: View>: View {
    @Environment(AppStore.self) private var store

    let thread: ChatThreadKind
    let threadId: String
    let recipientName: String
    let rowGestureStore: ChatRowGestureStore
    let canvasGestureEnabled: Bool
    let isReplying: Bool
    @Binding var isSearching: Bool
    @Binding var searchQuery: String
    @Binding var jumpToMessageId: String?

    let onClose: () -> Void
    let onOpenContactOrMimoBrain: () -> Void
    let onStartCall: (ChatThreadKind, Bool) -> Void
    let onSendQuickPrompt: (String) -> Void
    let onSwipeReply: (String) -> Void
    let onSwipeInfo: (String) -> Void
    let onLongPress: (String) -> Void
    let onJumpHighlight: (String, ScrollViewProxy) -> Void
    let onDismissKeyboardAndTray: () -> Void
    @ViewBuilder let rowContent: (ChatTimelineEntry, Bool, Bool, ScrollViewProxy) -> RowContent
    @ViewBuilder let typingContent: () -> TypingContent

    @State private var localViewportHeight: CGFloat = 0
    @State private var localTopInsetHeight: CGFloat = 60
    @State private var isNearBottom: Bool = true
    @State private var unreadWhileScrolledUp: Int = 0
    @State private var lastLoadedOldestId: String?
    @State private var hasPerformedInitialScroll: Bool = false
    @State private var isTopPaginationArmed: Bool = false
    @State private var pendingBottomScrollTask: Task<Void, Never>?

    private var theme: ThemeEngine { ThemeEngine.shared }

    private struct DisplayRow: Identifiable {
        let id: String
        let entry: ChatTimelineEntry
        let isGroupStart: Bool
        let isGroupEnd: Bool
    }

    private var displayedEntries: [ChatTimelineEntry] {
        let all = store.timeline(for: thread)
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard isSearching, !q.isEmpty else { return all }
        return all.filter { entry in
            switch entry {
            case .persisted(let m):
                return m.body.lowercased().contains(q)
                    || (m.attachmentName?.lowercased().contains(q) ?? false)
                    || (m.eventJson?.title.lowercased().contains(q) ?? false)
                    || (m.pollJson?.question.lowercased().contains(q) ?? false)
            case .ephemeral(let e):
                return (e.caption?.lowercased().contains(q) ?? false)
            }
        }
    }

    private func isSameBubbleGroup(_ a: ChatTimelineEntry?, _ b: ChatTimelineEntry?) -> Bool {
        guard let a, let b else { return false }
        return a.senderRole == b.senderRole && abs(b.createdDate.timeIntervalSince(a.createdDate)) < 180
    }

    private func buildDisplayRows(from entries: [ChatTimelineEntry]) -> [DisplayRow] {
        entries.indices.map { idx in
            let entry = entries[idx]
            let prev: ChatTimelineEntry? = idx > 0 ? entries[idx - 1] : nil
            let next: ChatTimelineEntry? = idx < entries.count - 1 ? entries[idx + 1] : nil
            return DisplayRow(id: entry.id, entry: entry, isGroupStart: !isSameBubbleGroup(prev, entry), isGroupEnd: !isSameBubbleGroup(entry, next))
        }
    }

    var body: some View {
        let _ = theme.palette
        let entries = displayedEntries
        let displayRows = buildDisplayRows(from: entries)
        let pinnedMsg = isSearching ? nil : store.pinnedMessage(for: thread)
        let showOlderLoader = !isSearching && entries.count >= 25 && store.hasMoreOlderMessages[threadId] == true
        let showMimoTyping = store.isMimoTyping && (store.mimoStreamingThreadId == nil || store.mimoStreamingThreadId == threadId)
        let showQuickChips = thread == .mimo && !store.isMimoTyping && !store.isGeneratingBriefing && !isReplying && !isSearching
        let contentMinHeight = max(1, localViewportHeight - localTopInsetHeight - 4)

        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 3) {
                    Spacer(minLength: 0)
                    if showOlderLoader { olderMessagesLoaderRow(entries: entries, proxy: proxy) }
                    if displayRows.isEmpty {
                        ChatEmptyStateHintView(thread: thread).padding(.vertical, 48)
                        if !showMimoTyping { Spacer(minLength: 0) }
                    }
                    ForEach(displayRows) { row in
                        rowContent(row.entry, row.isGroupStart, row.isGroupEnd, proxy).id(row.id)
                    }
                    if showMimoTyping {
                        typingContent()
                            .id("mimo-typing-anchor")
                            .transition(.asymmetric(
                                insertion: .scale(scale: 0.90, anchor: .bottomLeading).combined(with: .opacity).combined(with: .offset(y: 8)),
                                removal: .opacity
                            ))
                    }
                    if showQuickChips {
                        MimoQuickPromptChipsView(onSendQuickPrompt: onSendQuickPrompt).padding(.top, 10)
                    }
                    bottomSentinel
                }
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .frame(maxWidth: .infinity, minHeight: contentMinHeight, alignment: .bottom)
                .background {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { onDismissKeyboardAndTray() }
                }
            }
            .coordinateSpace(name: "chatScroll")
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { h in
                guard h > 100 else { return }
                let previous = localViewportHeight
                if abs(previous - h) > 2 {
                    let shrankForKeyboardOrTray = previous > 100 && h < previous - 50
                    let keepPinnedAtBottom = shrankForKeyboardOrTray && isNearBottom
                    localViewportHeight = h
                    if keepPinnedAtBottom { scrollToBottom(proxy, animated: false) }
                }
            }
            .modifier(ChatScrollEdgeEffectModifier())
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .overlay(alignment: .bottomTrailing) {
                if !isNearBottom && !entries.isEmpty { scrollToBottomButton(proxy: proxy) }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(spacing: 6) {
                    floatingHeader
                    if isSearching {
                        searchBar.keyboardProtectedZone("chat-search").transition(.move(edge: .top).combined(with: .opacity))
                    } else if let pinned = pinnedMsg {
                        pinnedBanner(pinned, proxy: proxy).transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { h in
                    if h > 20 && abs(localTopInsetHeight - h) > 2 { localTopInsetHeight = h }
                }
                .background(ChatExcludedBarAnchorView(store: rowGestureStore, isHeader: true))
                .background { ChatTopBarSurface() }
            }
            .background(ChatViewportAnchorView(store: rowGestureStore))
            .background(
                ChatCanvasGestureBridge(
                    store: rowGestureStore,
                    isEnabled: canvasGestureEnabled,
                    onSwipeReply: onSwipeReply,
                    onSwipeInfo: onSwipeInfo,
                    onLongPress: onLongPress
                )
            )
            .task(id: threadId) {
                lastLoadedOldestId = nil
                hasPerformedInitialScroll = false
                isTopPaginationArmed = false
                isNearBottom = true
                unreadWhileScrolledUp = 0

                if displayedEntries.isEmpty { await store.chat.refreshChatMessagesOnly() }
                async let loadSlash: Void = store.chat.loadSlashCommandsIfNeeded()
                if !displayedEntries.isEmpty {
                    hasPerformedInitialScroll = true
                    await performInitialBottomLock(proxy)
                }
                await store.markThreadAsRead(thread)
                _ = await loadSlash
                try? await Task.sleep(for: .milliseconds(250))
                if !Task.isCancelled { isTopPaginationArmed = true }
            }
            .onChange(of: entries.isEmpty) { wasEmpty, isNowEmpty in
                if wasEmpty && !isNowEmpty && !hasPerformedInitialScroll {
                    hasPerformedInitialScroll = true
                    Task { @MainActor in
                        await performInitialBottomLock(proxy)
                        try? await Task.sleep(for: .milliseconds(250))
                        isTopPaginationArmed = true
                    }
                }
            }
            .onChange(of: entries.last?.id) { oldId, newId in
                guard let newId, oldId != newId else { return }
                guard oldId != nil else {
                    if !hasPerformedInitialScroll {
                        hasPerformedInitialScroll = true
                        Task { @MainActor in await performInitialBottomLock(proxy) }
                    }
                    return
                }
                let isMyNewMessage = entries.last?.senderRole == store.activeProfile.rawValue
                if isMyNewMessage || isNearBottom {
                    scheduleScrollToBottom(proxy, delayMs: 30, animated: true)
                } else {
                    unreadWhileScrolledUp += 1
                }
                Task { await store.markThreadAsRead(thread) }
            }
            .onChange(of: store.isMimoTyping) { _, typing in
                if typing && isNearBottom { scheduleScrollToBottom(proxy, delayMs: 30, animated: true) }
            }
            .onChange(of: store.mimoStreamingText) { _, nextText in
                if !nextText.isEmpty && isNearBottom { scheduleScrollToBottom(proxy, delayMs: 50, animated: false) }
            }
            .onChange(of: jumpToMessageId) { _, target in
                guard let target else { return }
                jumpToMessageId = nil
                onJumpHighlight(target, proxy)
            }
            .onDisappear {
                pendingBottomScrollTask?.cancel()
                pendingBottomScrollTask = nil
            }
        }
    }

    // MARK: - Bottom Sentinel, Scroll-To-Bottom & Top Pagination

    private var bottomSentinel: some View {
        let viewportH = localViewportHeight > 100 ? localViewportHeight : 600
        return Color.clear
            .frame(height: 10)
            .id("chat-bottom-sentinel")
            .onGeometryChange(for: Bool.self) { geo in
                geo.frame(in: .named("chatScroll")).maxY <= viewportH + 130
            } action: { near in
                if isNearBottom != near {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) { isNearBottom = near }
                }
                if near && unreadWhileScrolledUp > 0 { unreadWhileScrolledUp = 0 }
            }
    }

    private func scrollToBottomButton(proxy: ScrollViewProxy) -> some View {
        Button {
            Haptics.tap()
            unreadWhileScrolledUp = 0
            scrollToBottom(proxy, animated: true, duration: 0.28)
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(theme.ink)
                    .frame(width: 38, height: 38)
                    .background(theme.surface.opacity(theme.isLight ? 0.96 : 0.94), in: Circle())
                    .overlay(Circle().strokeBorder(theme.separator.opacity(0.75), lineWidth: 0.6))
                    .shadow(color: .black.opacity(theme.isLight ? 0.10 : 0.34), radius: 8, y: 3)
                if unreadWhileScrolledUp > 0 {
                    Text("\(min(unreadWhileScrolledUp, 99))")
                        .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                        .foregroundStyle(theme.accentInk)
                        .padding(.horizontal, 5.5)
                        .frame(minWidth: 18, minHeight: 18)
                        .background(theme.accent, in: Capsule())
                        .offset(x: 4, y: -6)
                }
            }
        }
        .buttonStyle(GelatinousPressStyle(scale: 0.90))
        .padding(.trailing, 14).padding(.bottom, 12)
        .transition(.scale(scale: 0.72).combined(with: .opacity))
        .accessibilityLabel(AppStrings.t("Ke pesan terbaru", en: "Scroll to latest"))
    }

    private func olderMessagesLoaderRow(entries: [ChatTimelineEntry], proxy: ScrollViewProxy) -> some View {
        let isLoading = store.isLoadingOlderMessages[threadId] == true
        let topInset = localTopInsetHeight
        return HStack(spacing: 8) {
            if isLoading {
                ProgressView().scaleEffect(0.8).tint(theme.secondaryInk)
                Text(AppStrings.t("Memuat pesan lama...", en: "Loading older messages..."))
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(theme.secondaryInk)
            }
        }
        .frame(maxWidth: .infinity).frame(height: 36)
        .onGeometryChange(for: Bool.self) { geo in
            let frame = geo.frame(in: .named("chatScroll"))
            return frame.maxY >= topInset - 20 && frame.minY <= topInset + 120
        } action: { isVisible in
            guard isVisible, isTopPaginationArmed, !isLoading,
                  let oldestId = entries.first?.id, oldestId != lastLoadedOldestId else { return }
            lastLoadedOldestId = oldestId
            Task { @MainActor in
                let loadedCount = await store.loadOlderMessages(for: thread)
                if loadedCount > 0 {
                    await Task.yield()
                    proxy.scrollTo(oldestId, anchor: .top)
                }
            }
        }
    }

    // MARK: - Floating Header, Pinned Banner & Search Bar

    private var floatingHeader: some View {
        LiquidGlassGroup(spacing: 8) {
            HStack(spacing: 8) {
                headerIconButton(systemName: "chevron.left", size: 38, iconSize: 16, weight: .semibold, pill: true) {
                    onDismissKeyboardAndTray(); onClose()
                }
                Button {
                    Haptics.tap(); onDismissKeyboardAndTray(); onOpenContactOrMimoBrain()
                } label: {
                    HStack(spacing: 9) {
                        ChatHeaderAvatarView(
                            thread: thread,
                            partnerProfile: store.activeProfile.partner,
                            partnerMood: store.latestMood(for: store.activeProfile.partner)
                        )
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 5) {
                                Text(recipientName)
                                    .font(.system(size: 14.5, weight: .semibold))
                                    .foregroundStyle(theme.ink)
                                    .lineLimit(1)
                                if thread == .partner && store.streakDays > 0 {
                                    StreakFlameBadgePill(
                                        days: store.streakDays,
                                        tier: store.currentStreakTier,
                                        isLit: store.isTodayQualified,
                                        compact: true
                                    )
                                }
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(theme.mutedInk)
                            }
                            Text(headerSubtitle).font(.system(size: 11, weight: .medium).monospacedDigit()).foregroundStyle(theme.secondaryInk).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.leading, 6).padding(.trailing, 12).frame(height: 44)
                    .modifier(AdaptiveChatHeaderPillModifier())
                }
                .buttonStyle(.plain)

                if thread == .mimo {
                    headerIconButton(systemName: "phone.fill", size: 42, iconSize: 15, weight: .semibold, pill: true) {
                        onDismissKeyboardAndTray(); onStartCall(.mimo, false)
                    }
                } else {
                    HStack(spacing: 2) {
                        headerIconButton(systemName: "phone", size: 40, iconSize: 15, weight: .medium, pill: false) {
                            onDismissKeyboardAndTray(); onStartCall(.partner, false)
                        }
                        headerIconButton(systemName: "video", size: 40, iconSize: 15, weight: .medium, pill: false) {
                            onDismissKeyboardAndTray(); onStartCall(.partner, true)
                        }
                    }
                    .padding(.horizontal, 4).frame(height: 42)
                    .modifier(AdaptiveChatHeaderPillModifier())
                }
            }
        }
        .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 6)
    }

    @ViewBuilder
    private func headerIconButton(systemName: String, size: CGFloat, iconSize: CGFloat, weight: Font.Weight, pill: Bool, action: @escaping () -> Void) -> some View {
        Button { Haptics.tap(); action() } label: {
            let base = Image(systemName: systemName).font(.system(size: iconSize, weight: weight)).foregroundStyle(theme.ink).frame(width: size, height: size).contentShape(Circle())
            if pill { base.modifier(AdaptiveChatHeaderPillModifier()) } else { base }
        }
        .buttonStyle(GelatinousPressStyle(scale: 0.88))
    }

    private var headerSubtitle: String {
        if thread == .mimo { return AppStrings.active }
        return store.streakDays > 0
            ? store.partnerDistanceText
            : "\(store.partnerDistanceText) · \(store.streakDays) \(AppStrings.days.lowercased())"
    }

    private func pinnedBanner(_ pinned: ChatMessageRecord, proxy: ScrollViewProxy) -> some View {
        Button { Haptics.tap(); onJumpHighlight(pinned.id, proxy) } label: {
            HStack(spacing: 8) {
                Image(systemName: "pin.fill").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.accent)
                Text(pinned.previewSnippet).font(.system(size: 12.5, weight: .medium)).foregroundStyle(theme.ink).lineLimit(1)
                Spacer()
                Button { Task { await store.togglePin(message: pinned) } } label: {
                    Image(systemName: "xmark").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(theme.mutedInk).frame(width: 24, height: 24)
                }
            }
            .padding(.leading, 14).padding(.trailing, 8).padding(.vertical, 6)
            .liquidGlassPill(interactive: false)
            .padding(.horizontal, 14)
        }
        .buttonStyle(.plain)
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(theme.mutedInk)
            TextField(AppStrings.t("Cari", en: "Search"), text: $searchQuery).font(.system(size: 14)).foregroundStyle(theme.ink)
            Button(AppStrings.done) {
                KeyboardManager.shared.forceDismiss()
                withAnimation(GraviMotion.ui) { searchQuery = ""; isSearching = false }
            }
            .font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.accent)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .liquidGlassPill(interactive: false)
        .padding(.horizontal, 14)
    }

    // MARK: - Deterministic Scroll Helpers

    private func performInitialBottomLock(_ proxy: ScrollViewProxy) async {
        proxy.scrollTo("chat-bottom-sentinel", anchor: .bottom)
        await Task.yield()
        guard !Task.isCancelled else { return }
        proxy.scrollTo("chat-bottom-sentinel", anchor: .bottom)
    }

    private func scheduleScrollToBottom(_ proxy: ScrollViewProxy, delayMs: Int, animated: Bool, duration: Double = 0.20) {
        pendingBottomScrollTask?.cancel()
        pendingBottomScrollTask = Task { @MainActor in
            if delayMs > 0 { try? await Task.sleep(for: .milliseconds(delayMs)) }
            guard !Task.isCancelled else { return }
            scrollToBottom(proxy, animated: animated, duration: duration)
        }
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy, animated: Bool = true, duration: Double = 0.20) {
        let target: AnyHashable = "chat-bottom-sentinel"
        if animated {
            withAnimation(.easeOut(duration: duration)) { proxy.scrollTo(target, anchor: .bottom) }
        } else {
            proxy.scrollTo(target, anchor: .bottom)
        }
    }
}
