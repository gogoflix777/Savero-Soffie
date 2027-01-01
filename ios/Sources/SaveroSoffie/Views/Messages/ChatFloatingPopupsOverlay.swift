import SwiftUI

// MARK: - Isolated Composer Input State (Shared ONLY Between ChatComposerBarView & ChatFloatingPopupsOverlay)

@MainActor
@Observable
final class ChatComposerInputState {
    @ObservationIgnored let textController = FastChatTextController()
    var activeSlashQuery: String? = nil
    var activeMentionQuery: String? = nil
    var canSend: Bool = false
    var inputHeight: CGFloat = 36
    var isFocused: Bool = false
}

struct MentionCandidate: Identifiable, Equatable {
    let id: String
    let handle: String
    let displayName: String
    let subtitle: String
    let isMimo: Bool
    let profile: CoupleProfile?
    let mood: MoodExpression
}

// MARK: - Detached Floating Popups Overlay (ZERO Composer Layout Resize, ZERO Blur Jump!)

struct ChatFloatingPopupsOverlay: View {
    @Environment(AppStore.self) private var store

    let thread: ChatThreadKind
    let threadId: String
    let inputState: ChatComposerInputState
    var isTrayOpen: Bool = false
    let onSendText: (String) -> Void
    let onOpenSlashManager: () -> Void

    private var theme: ThemeEngine { ThemeEngine.shared }
    private var voice: VoiceNoteService { VoiceNoteService.shared }

    private static let cinemaMallQuickChips: [(label: String, query: String)] = [
        ("Semua Semarang", ""), ("DP Mall", "dp mall"), ("Paragon", "paragon"),
        ("Queen City", "queen city"), ("Tentrem", "tentrem"), ("The Park", "the park"),
        ("Setiabudi", "setiabudi"), ("Java Mall", "java")
    ]

    private var isCinemaMallChipMode: Bool {
        inputState.activeSlashQuery?.hasPrefix("bioskop ") == true
    }

    private var filteredSlashCommands: [SlashCommandMenuItem] {
        guard let sq = inputState.activeSlashQuery, !isCinemaMallChipMode else { return [] }
        let commands = store.chat.allSlashCommandMenuItems
        return sq.isEmpty ? commands : commands.filter { $0.command.lowercased().contains(sq) || $0.title.lowercased().contains(sq) }
    }

    private var mentionCandidates: [MentionCandidate] {
        guard let query = inputState.activeMentionQuery else { return [] }
        let partner = store.activeProfile.partner
        let partnerName = store.partnerDisplayName
        var all: [MentionCandidate] = [
            MentionCandidate(
                id: "mimo", handle: "mimo", displayName: "Mimo",
                subtitle: AppStrings.t("Asisten AI · Jadwal, Peta & Film", en: "AI Assistant · Shifts, Map & Movies"),
                isMimo: true, profile: nil, mood: .bahagia
            )
        ]
        if thread == .partner {
            let cleanHandle = partnerName.components(separatedBy: .whitespaces).first ?? partner.rawValue
            all.append(MentionCandidate(
                id: partner.rawValue, handle: cleanHandle, displayName: partnerName,
                subtitle: partner.rawValue, isMimo: false, profile: partner, mood: store.latestMood(for: partner)
            ))
        }
        return query.isEmpty ? all : all.filter { $0.displayName.lowercased().contains(query) || $0.handle.lowercased().contains(query) }
    }

    var body: some View {
        let _ = theme.palette
        let isRecording = voice.isRecording
        let suppressInputPopups = isRecording || isTrayOpen
        let showMallChips = !suppressInputPopups && isCinemaMallChipMode
        let activeSlashes = suppressInputPopups ? [] : filteredSlashCommands
        let showSlashMenu = !suppressInputPopups && !showMallChips && (!activeSlashes.isEmpty || inputState.activeSlashQuery != nil)
        let activeMentions = (suppressInputPopups || showMallChips || showSlashMenu) ? [] : mentionCandidates
        let showOtwChoices = thread == .partner && !store.pendingOtwChoices.isEmpty
        let showScheduleChoices = store.pendingScheduleThreadId == threadId && !store.pendingScheduleChoices.isEmpty
        let hasAnyPopup = showMallChips || showSlashMenu || !activeMentions.isEmpty || showOtwChoices || showScheduleChoices
        let transitionKey = "\(showMallChips)|\(showSlashMenu)|\(activeSlashes.count)|\(activeMentions.count)|\(showOtwChoices)|\(showScheduleChoices)"

        VStack(spacing: 6) {
            if showOtwChoices { pendingOtwChoicesBar }
            if showScheduleChoices { pendingScheduleChoicesBar }
            if showMallChips {
                cinemaMallChipsBar
            } else if showSlashMenu {
                slashCommandMenuCard(activeSlashes)
            } else if !activeMentions.isEmpty {
                mentionCard(activeMentions)
            }
        }
        .padding(.bottom, hasAnyPopup ? 8 : 0)
        .animation(.easeOut(duration: 0.16), value: transitionKey)
    }

    // MARK: - Shared Floating Card Surface

    private func floatingPopupCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(theme.separator.opacity(0.65), lineWidth: 0.7))
            .shadow(color: .black.opacity(theme.isLight ? 0.10 : 0.36), radius: 14, y: 5)
            .padding(.horizontal, 12)
            .transition(.scale(scale: 0.95, anchor: .bottom).combined(with: .opacity))
    }

    // MARK: - Pending OTW & Schedule Quick Choice Strips

    private var pendingOtwChoicesBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(store.pendingOtwChoices, id: \.self) { choice in
                    Button { Haptics.tap(); onSendText(choice) } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "location.fill").font(.system(size: 10, weight: .semibold)).foregroundStyle(theme.accent)
                            Text(choice).font(.system(size: 12.5, weight: .medium)).foregroundStyle(theme.ink)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 6).liquidGlassPill(interactive: true)
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.93))
                }
                Button {
                    Haptics.tap()
                    withAnimation(GraviMotion.ui) { store.dismissPendingOtwChoices() }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10.5, weight: .semibold)).foregroundStyle(theme.secondaryInk)
                        .frame(width: 28, height: 28).liquidGlassPill(interactive: true)
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.90))
            }
            .padding(.horizontal, 12)
        }
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private var pendingScheduleChoicesBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(store.pendingScheduleChoices, id: \.self) { choice in
                    let isDismiss = choice.lowercased().contains("bukan") || choice.lowercased().contains("not a")
                    Button {
                        Haptics.tap()
                        Task { await store.resolvePendingScheduleChoice(thread: thread, choice: choice) }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: isDismiss ? "xmark" : "calendar.badge.clock")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(isDismiss ? theme.secondaryInk : theme.accent)
                            Text(choice).font(.system(size: 12.5, weight: .medium)).foregroundStyle(isDismiss ? theme.secondaryInk : theme.ink)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 6).liquidGlassPill(interactive: true)
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.93))
                }
            }
            .padding(.horizontal, 12)
        }
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    // MARK: - Telegram-Style Floating `/` Slash Command & Mall Chips Popups

    private var cinemaMallChipsBar: some View {
        floatingPopupCard {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label(AppStrings.t("Bioskop Semarang", en: "Semarang Cinemas"), systemImage: "film")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.secondaryInk)
                    Spacer()
                    Button(AppStrings.t("Tutup", en: "Close")) { inputState.textController.clear() }
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(theme.mutedInk)
                }
                .padding(.horizontal, 14)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(Self.cinemaMallQuickChips, id: \.label) { chip in
                            Button {
                                Haptics.selection()
                                let fullCmd = chip.query.isEmpty ? "/bioskop" : "/bioskop \(chip.query)"
                                inputState.textController.clear()
                                onSendText(fullCmd)
                            } label: {
                                Text(chip.label)
                                    .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.ink)
                                    .padding(.horizontal, 12).padding(.vertical, 7)
                                    .background(theme.surface, in: Capsule())
                                    .overlay(Capsule().strokeBorder(theme.separator.opacity(0.65), lineWidth: 0.7))
                            }
                            .buttonStyle(GelatinousPressStyle(scale: 0.93))
                        }
                    }
                    .padding(.horizontal, 14)
                }
            }
            .padding(.vertical, 10)
        }
    }

    private func slashCommandMenuCard(_ items: [SlashCommandMenuItem]) -> some View {
        floatingPopupCard {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                            Button {
                                Haptics.selection()
                                if item.acceptsArgument {
                                    inputState.textController.setText("/\(item.command) ", focusAfter: true)
                                } else {
                                    inputState.textController.clear()
                                    onSendText("/\(item.command)")
                                }
                            } label: {
                                HStack(spacing: 11) {
                                    Image(systemName: item.iconName)
                                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.accent)
                                        .frame(width: 32, height: 32)
                                        .background(theme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text("/\(item.command)").font(.system(size: 14, weight: .semibold, design: .monospaced)).foregroundStyle(theme.accent)
                                            Text(item.title).font(.system(size: 14, weight: .medium)).foregroundStyle(theme.ink).lineLimit(1)
                                        }
                                        Text(item.subtitle).font(.system(size: 12)).foregroundStyle(theme.secondaryInk).lineLimit(1)
                                    }
                                    Spacer(minLength: 4)
                                }
                                .padding(.horizontal, 14).padding(.vertical, 9).contentShape(Rectangle())
                            }
                            .buttonStyle(GelatinousPressStyle(scale: 0.98))

                            if idx < items.count - 1 {
                                Rectangle().fill(theme.separator.opacity(0.5)).frame(height: 0.5).padding(.leading, 56)
                            }
                        }
                    }
                }
                .frame(maxHeight: 230)

                Rectangle().fill(theme.separator.opacity(0.65)).frame(height: 0.5)

                Button {
                    Haptics.tap()
                    inputState.textController.clear()
                    inputState.textController.blur()
                    onOpenSlashManager()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "slider.horizontal.3").font(.system(size: 12.5, weight: .medium))
                        Text(AppStrings.t("Kelola Command", en: "Manage Commands")).font(.system(size: 13, weight: .medium))
                    }
                    .foregroundStyle(theme.accent).frame(maxWidth: .infinity).padding(.vertical, 10).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - `@` Mention Card

    private func mentionCard(_ activeMentions: [MentionCandidate]) -> some View {
        floatingPopupCard {
            VStack(spacing: 0) {
                ForEach(Array(activeMentions.enumerated()), id: \.element.id) { idx, item in
                    Button { Haptics.selection(); inputState.textController.insertMention(handle: item.handle) } label: {
                        HStack(spacing: 12) {
                            if item.isMimo {
                                MimoBlobView(mode: .mini, size: 34, animated: false)
                            } else if let p = item.profile {
                                BundledImage(item.mood.bundledHeadAssetName(for: p))
                                    .scaledToFit().frame(width: 34, height: 34).clipShape(Circle())
                            }
                            VStack(alignment: .leading, spacing: 1.5) {
                                HStack(spacing: 5) {
                                    Text(item.displayName).font(.system(size: 15.5, weight: .semibold)).foregroundStyle(theme.ink)
                                    if item.isMimo {
                                        Text("AI").font(.system(size: 9.5, weight: .bold)).foregroundStyle(theme.accent)
                                            .padding(.horizontal, 5.5).padding(.vertical, 2)
                                            .background(theme.accent.opacity(0.16), in: Capsule())
                                    }
                                }
                                Text(item.subtitle).font(.system(size: 12)).foregroundStyle(theme.secondaryInk).lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            Text("@\(item.handle)").font(.system(size: 12.5, weight: .bold)).foregroundStyle(theme.accent)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 10).contentShape(Rectangle())
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.97))

                    if idx < activeMentions.count - 1 {
                        Rectangle().fill(theme.separator.opacity(0.55)).frame(height: 0.5).padding(.leading, 60)
                    }
                }
            }
        }
    }
}
