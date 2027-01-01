import CoreLocation
import Foundation
import Observation
import UIKit
import UserNotifications

/// Owns chat timelines, pagination, ephemeral items, typing indicators, partner nicknames, couple notes,
/// Mimo core memory, daily token usage, audio/video call signaling, smart OTW/schedule prompts, and chat actions.
@MainActor
@Observable
final class ChatStore {
    var partnerNicknames: [CoupleProfile: String] = [:]
    var chatMessages: [String: [ChatMessageRecord]] = [:]
    var hasMoreOlderMessages: [String: Bool] = [:]
    var isLoadingOlderMessages: [String: Bool] = [:]
    var ephemeralItems: [String: [EphemeralChatItem]] = [:]
    var isMimoTyping: Bool = false
    var mimoStreamingThreadId: String? = nil
    var mimoStreamingText: String = ""
    var mimoStreamingStatus: String? = nil
    var isGeneratingBriefing: Bool = false
    var dismissedBriefingDateYMD: String = UserDefaults.standard.string(forKey: "mimo_dismissed_briefing_ymd") ?? ""
    var isImportingSchedule: Bool = false
    var isDreaming: Bool = false
    var latestFloTokenResponse: FloSyncTokenResponse?
    var mimoCoreMemory: MimoCoreMemoryRecord?
    var coupleNotes: [CoupleProfile: CoupleNoteRecord] = [:]
    var todayTokenUsage: MimoTokenUsageRecord?
    var customStickers: [CustomStickerRecord] = []
    var customSlashCommands: [ChatSlashCommandRecord] = []

    @ObservationIgnored private var didLoadCustomStickers = false
    @ObservationIgnored private var didLoadSlashCommands = false

    // Real-Time Audio/Video Call Signaling & History
    var activeCallPeer: ChatThreadKind? = nil
    var activeCallIsVideo: Bool = true
    var activeCallSession: CallSessionRecord? = nil
    var incomingCallSession: CallSessionRecord? = nil
    var callHistory: [CallSessionRecord] = []

    @ObservationIgnored private var loggedCallSessionIds: Set<UUID> = []
    @ObservationIgnored private var activeCallElapsedSeconds: Int = 0
    @ObservationIgnored private var activeCallDidConnect: Bool = false

    // Smart Context-Aware OTW & On-Device Schedule Detection Prompts
    var pendingOtwContext: String? = nil
    var pendingOtwAskedAt: Date? = nil
    var pendingOtwChoices: [String] = []
    var pendingScheduleThreadId: String? = nil
    var pendingSchedulePhotoData: Data? = nil
    var pendingScheduleAskedAt: Date? = nil
    var pendingScheduleChoices: [String] = []

    @ObservationIgnored private let session: AppSessionStore
    @ObservationIgnored private let locationMap: LocationMapStore
    @ObservationIgnored private let coupleHub: CoupleHubStore
    @ObservationIgnored private let agendaCycle: AgendaCycleStore

    @ObservationIgnored private var didCheckDailyDream = false
    @ObservationIgnored private var didRunPhotoCleanup = false
    @ObservationIgnored private var recentVisionPhotoCache: [String: (data: Data, at: Date)] = [:]
    @ObservationIgnored var onBroadcastEphemeral: ((EphemeralChatItem) -> Void)?

    init(
        session: AppSessionStore,
        locationMap: LocationMapStore,
        coupleHub: CoupleHubStore,
        agendaCycle: AgendaCycleStore
    ) {
        self.session = session
        self.locationMap = locationMap
        self.coupleHub = coupleHub
        self.agendaCycle = agendaCycle
    }

    // MARK: - Partner Display Name & Timeline Queries

    var partnerDisplayName: String {
        let custom = partnerNicknames[session.activeProfile]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return custom.isEmpty ? session.activeProfile.partner.rawValue : custom
    }

    func displayName(for profile: CoupleProfile) -> String {
        if profile == session.activeProfile.partner {
            return partnerDisplayName
        }
        return profile.rawValue
    }

    /// Hides messages deleted for me, deleted slash-card tombstones, and transient slash utility cards older than 24h.
    /// Intentional couple shares (`slash:share_movie`, `slash:share_place`) stay visible in history.
    func isMessageVisibleInTimeline(_ msg: ChatMessageRecord, now: Date = Date()) -> Bool {
        if msg.isHidden(for: session.activeProfile) { return false }
        if let tag = msg.thoughtSummary, tag.hasPrefix("slash:") {
            if msg.isDeletedForEveryone { return false }
            let isPersistentShare = (tag == "slash:share_movie" || tag == "slash:share_place")
            if !isPersistentShare && now.timeIntervalSince(msg.createdDate) > 86_400 {
                return false
            }
        }
        return true
    }

    func lastVisibleMessage(for thread: ChatThreadKind) -> ChatMessageRecord? {
        let tid = thread.dbThreadId(for: session.activeProfile)
        let now = Date()
        return (chatMessages[tid] ?? []).last { isMessageVisibleInTimeline($0, now: now) }
    }

    func timeline(for thread: ChatThreadKind) -> [ChatTimelineEntry] {
        let tid = thread.dbThreadId(for: session.activeProfile)
        let now = Date()
        let persisted = (chatMessages[tid] ?? [])
            .filter { isMessageVisibleInTimeline($0, now: now) }
            .map(ChatTimelineEntry.persisted)
        let ephemeral = ephemeralItems[tid] ?? []
        if ephemeral.isEmpty { return persisted }
        return (persisted + ephemeral.map(ChatTimelineEntry.ephemeral)).sorted { $0.createdDate < $1.createdDate }
    }

    func pinnedMessage(for thread: ChatThreadKind) -> ChatMessageRecord? {
        let tid = thread.dbThreadId(for: session.activeProfile)
        return (chatMessages[tid] ?? [])
            .filter { $0.isCurrentlyPinned && !$0.isDeletedForEveryone && !$0.isHidden(for: session.activeProfile) }
            .sorted { ($0.pinnedAt ?? $0.createdAt) > ($1.pinnedAt ?? $1.createdAt) }
            .first
    }

    func starredMessages(for thread: ChatThreadKind) -> [ChatMessageRecord] {
        let tid = thread.dbThreadId(for: session.activeProfile)
        return (chatMessages[tid] ?? [])
            .filter { $0.isStarred(by: session.activeProfile) && !$0.isDeletedForEveryone && !$0.isHidden(for: session.activeProfile) }
            .reversed()
    }

    func sharedDocuments(for thread: ChatThreadKind) -> [ChatMessageRecord] {
        let tid = thread.dbThreadId(for: session.activeProfile)
        return (chatMessages[tid] ?? [])
            .filter { $0.effectiveKind == "document" && !$0.isDeletedForEveryone && !$0.isHidden(for: session.activeProfile) }
            .reversed()
    }

    func sharedLinks(for thread: ChatThreadKind) -> [SharedLinkItem] {
        let tid = thread.dbThreadId(for: session.activeProfile)
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        var results: [SharedLinkItem] = []
        for msg in (chatMessages[tid] ?? []).reversed() where !msg.isDeletedForEveryone && !msg.isHidden(for: session.activeProfile) {
            let text = msg.body
            guard let detector, !text.isEmpty else { continue }
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            for match in detector.matches(in: text, options: [], range: range) {
                if let url = match.url {
                    results.append(SharedLinkItem(
                        id: "\(msg.id)-\(url.absoluteString)",
                        url: url,
                        host: url.host ?? url.absoluteString,
                        messageBody: text,
                        senderRole: msg.senderRole,
                        createdAt: msg.createdDate
                    ))
                }
            }
        }
        return results
    }

    func localChatPhotos(for thread: ChatThreadKind) -> [EphemeralChatItem] {
        let tid = thread.dbThreadId(for: session.activeProfile)
        return (ephemeralItems[tid] ?? []).filter { $0.kind == .localPhoto }.reversed()
    }

    var allChatEventMessages: [ChatMessageRecord] {
        var seen = Set<String>()
        var result: [ChatMessageRecord] = []
        for msgs in chatMessages.values {
            for msg in msgs where msg.effectiveKind == "event" && !msg.isDeletedForEveryone && msg.eventJson != nil {
                if seen.insert(msg.id).inserted {
                    result.append(msg)
                }
            }
        }
        return result.sorted { ($0.eventJson?.startsAt ?? "") < ($1.eventJson?.startsAt ?? "") }
    }

    // MARK: - Sync & Pagination Helpers

    func mergeLatestMessages(threadId: String, latestBatch: [ChatMessageRecord]) {
        let existing = chatMessages[threadId] ?? []
        if existing.isEmpty {
            chatMessages[threadId] = latestBatch
            hasMoreOlderMessages[threadId] = latestBatch.count >= 30
            return
        }
        var byId: [String: ChatMessageRecord] = [:]
        for msg in existing { byId[msg.id] = msg }
        for msg in latestBatch { byId[msg.id] = msg }
        let merged = byId.values.sorted { a, b in
            if a.createdDate != b.createdDate { return a.createdDate < b.createdDate }
            return a.id < b.id
        }
        chatMessages[threadId] = merged
        if hasMoreOlderMessages[threadId] == nil {
            hasMoreOlderMessages[threadId] = latestBatch.count >= 30
        }
    }

    func appendPersistedMessage(_ inserted: ChatMessageRecord) {
        var list = chatMessages[inserted.threadId] ?? []
        if !list.contains(where: { $0.id == inserted.id }) {
            list.append(inserted)
            chatMessages[inserted.threadId] = list
        }
    }

    func receiveBroadcastEphemeral(_ item: EphemeralChatItem) {
        var list = ephemeralItems[item.threadId] ?? []
        if !list.contains(where: { $0.id == item.id }) {
            list.append(item)
            if list.count > 40 { list.removeFirst(list.count - 40) }
            ephemeralItems[item.threadId] = list
        }
    }

    func clearSavedGalleryLink(galleryId: String) {
        for (tid, msgs) in chatMessages {
            if let idx = msgs.firstIndex(where: { $0.savedGalleryId == galleryId }) {
                var copy = msgs
                copy[idx].savedGalleryId = nil
                chatMessages[tid] = copy
                let linkedMsgId = copy[idx].id
                Task { try? await SupabaseService.shared.updateMessageSavedGallery(messageId: linkedMsgId, galleryId: nil) }
            }
        }
    }

    func refreshChatMessagesOnly() async {
        let coupleTid = ChatThreadKind.partner.dbThreadId(for: session.activeProfile)
        let mimoTid = ChatThreadKind.mimo.dbThreadId(for: session.activeProfile)
        async let coupleChatTask = SupabaseService.shared.loadChatMessages(threadId: coupleTid, limit: 30)
        async let mimoChatTask = SupabaseService.shared.loadChatMessages(threadId: mimoTid, limit: 30)
        if let c = try? await coupleChatTask { mergeLatestMessages(threadId: coupleTid, latestBatch: c) }
        if let m = try? await mimoChatTask { mergeLatestMessages(threadId: mimoTid, latestBatch: m) }
    }

    func runStartupMaintenanceIfNeeded() {
        maybeTriggerDailyAutoDream()
        if !didRunPhotoCleanup {
            didRunPhotoCleanup = true
            Task { await SupabaseService.shared.triggerExpiredChatPhotoCleanup() }
        }
    }

    @discardableResult
    func loadOlderMessages(for thread: ChatThreadKind) async -> Int {
        let tid = thread.dbThreadId(for: session.activeProfile)
        guard isLoadingOlderMessages[tid] != true else { return 0 }
        guard hasMoreOlderMessages[tid] != false else { return 0 }
        guard let oldest = chatMessages[tid]?.first?.createdAt else {
            hasMoreOlderMessages[tid] = false
            return 0
        }

        isLoadingOlderMessages[tid] = true
        defer { isLoadingOlderMessages[tid] = false }

        do {
            let older = try await SupabaseService.shared.loadChatMessages(
                threadId: tid,
                limit: 30,
                beforeCreatedAt: oldest
            )
            if older.count < 30 {
                hasMoreOlderMessages[tid] = false
            }
            guard !older.isEmpty else { return 0 }
            let current = chatMessages[tid] ?? []
            let existingIds = Set(current.map(\.id))
            let freshOlder = older.filter { !existingIds.contains($0.id) }
            if !freshOlder.isEmpty {
                chatMessages[tid] = freshOlder + current
            }
            return freshOlder.count
        } catch {
            return 0
        }
    }

    // MARK: - Real-Time Audio/Video Call & Incoming Signaling

    func startOutgoingCall(peer: ChatThreadKind, isVideo: Bool) async {
        activeCallElapsedSeconds = 0
        activeCallDidConnect = false
        if peer == .mimo {
            incomingCallSession = nil
            activeCallSession = nil
            activeCallIsVideo = false
            activeCallPeer = .mimo
            return
        }

        do {
            let callSession = try await CallService.shared.createCallSession(
                caller: session.activeProfile,
                callerDisplayName: session.activeProfile.rawValue,
                isVideo: isVideo
            )
            incomingCallSession = nil
            activeCallSession = callSession
            activeCallIsVideo = isVideo
            activeCallPeer = .partner
        } catch {
            Haptics.error()
            session.showBanner(AppStrings.t("Gagal memulai panggilan: \(error.localizedDescription)", en: "Failed to start call: \(error.localizedDescription)"))
        }
    }

    func acceptIncomingCall() async {
        guard var incoming = incomingCallSession else { return }
        activeCallElapsedSeconds = 0
        activeCallDidConnect = true
        incoming.status = "active"
        incomingCallSession = nil
        activeCallSession = incoming
        activeCallIsVideo = incoming.isVideo
        activeCallPeer = .partner
        await CallService.shared.updateSession(id: incoming.id, status: "active")
    }

    func declineIncomingCall() async {
        guard let incoming = incomingCallSession else { return }
        incomingCallSession = nil
        await CallService.shared.updateSession(id: incoming.id, status: "declined")
        await recordCallLogInChat(sessionRecord: incoming, finalStatus: "declined", durationSeconds: 0)
        await loadCallHistory()
    }

    func recordActiveCallOutcome(durationSeconds: Int, didConnect: Bool) {
        activeCallElapsedSeconds = max(activeCallElapsedSeconds, durationSeconds)
        activeCallDidConnect = activeCallDidConnect || didConnect
    }

    func endActiveCall() async {
        let ending = activeCallSession
        let duration = activeCallElapsedSeconds
        let connected = activeCallDidConnect
        activeCallElapsedSeconds = 0
        activeCallDidConnect = false
        activeCallPeer = nil
        activeCallSession = nil
        incomingCallSession = nil
        if let ending {
            let finalStatus: String = {
                if !connected && ending.status == "ringing" && ending.callerProfile == session.activeProfile.rawValue {
                    return "missed"
                }
                return "ended"
            }()
            await CallService.shared.updateSession(id: ending.id, status: finalStatus)
            await recordCallLogInChat(sessionRecord: ending, finalStatus: finalStatus, durationSeconds: connected ? duration : 0)
            await loadCallHistory()
        }
    }

    func loadCallHistory() async {
        callHistory = await CallService.shared.fetchCallHistory(limit: 60)
    }

    func recordCallLogInChat(sessionRecord: CallSessionRecord, finalStatus: String, durationSeconds: Int) async {
        let marker = "call_log:\(sessionRecord.id.uuidString.lowercased())"
        guard loggedCallSessionIds.insert(sessionRecord.id).inserted else { return }
        let coupleTid = ChatThreadKind.partner.dbThreadId(for: session.activeProfile)
        if (chatMessages[coupleTid] ?? []).contains(where: { $0.thoughtSummary == marker }) {
            return
        }

        let isVideo = sessionRecord.isVideo
        let kindTitle = isVideo
            ? AppStrings.t("Video Call", en: "Video Call")
            : AppStrings.t("Panggilan Suara", en: "Voice Call")

        let title: String
        let subtitle: String
        let statusTag: String
        switch finalStatus {
        case "missed":
            title = isVideo
                ? AppStrings.t("Video Call Tak Terjawab", en: "Missed Video Call")
                : AppStrings.t("Panggilan Tak Terjawab", en: "Missed Voice Call")
            subtitle = AppStrings.t("Ketuk untuk panggil balik", en: "Tap to call back")
            statusTag = "missed"
        case "declined":
            title = isVideo
                ? AppStrings.t("Video Call Ditolak", en: "Declined Video Call")
                : AppStrings.t("Panggilan Ditolak", en: "Declined Voice Call")
            subtitle = AppStrings.t("Ketuk untuk panggil ulang", en: "Tap to call again")
            statusTag = "declined"
        default:
            title = kindTitle
            if durationSeconds > 0 {
                let m = durationSeconds / 60
                let s = durationSeconds % 60
                subtitle = m > 0
                    ? AppStrings.t("\(m) mnt \(s) dtk", en: "\(m)m \(s)s")
                    : AppStrings.t("\(s) detik", en: "\(s)s")
            } else {
                subtitle = AppStrings.t("Panggilan selesai", en: "Call ended")
            }
            statusTag = "ended"
        }

        let card = ChatRichCard(
            kind: "call_log",
            kickerLeft: isVideo ? "video" : "audio",
            kickerRight: statusTag,
            title: title,
            subtitle: subtitle,
            actionLabel: AppStrings.t("Panggil", en: "Call"),
            actionTarget: isVideo ? "call_video" : "call_audio",
            actionURL: nil
        )
        let summaryBody = "\(isVideo ? "📹" : "📞") \(title) · \(subtitle)"

        if let saved = try? await SupabaseService.shared.sendChatMessage(
            threadId: coupleTid,
            senderRole: sessionRecord.callerProfile,
            body: summaryBody,
            thoughtSummary: marker,
            card: card,
            kind: "card"
        ) {
            appendPersistedMessage(saved)
        }
    }

    func handleCallDeepLink(sessionId: UUID?, peer: ChatThreadKind, isVideo: Bool) async {
        if peer == .mimo {
            await startOutgoingCall(peer: .mimo, isVideo: false)
            return
        }
        var target: CallSessionRecord?
        if let sessionId {
            target = await CallService.shared.fetchSession(id: sessionId)
        }
        if target == nil {
            target = await CallService.shared.fetchLatestOpenSession()
        }
        guard var callSession = target, callSession.status == "ringing" || callSession.status == "active" else {
            session.showBanner(AppStrings.t("Panggilan dari \(partnerDisplayName) sudah berakhir.", en: "Call from \(partnerDisplayName) has already ended."))
            return
        }
        callSession.status = "active"
        incomingCallSession = nil
        activeCallSession = callSession
        activeCallIsVideo = callSession.isVideo || isVideo
        activeCallPeer = .partner
        await CallService.shared.updateSession(id: callSession.id, status: "active")
    }

    func applySyncedCallSession(_ latest: CallSessionRecord?) {
        if activeCallPeer == .partner, let current = activeCallSession {
            if let latest, latest.id == current.id {
                activeCallSession = latest
                if ["ended", "declined", "missed"].contains(latest.status) {
                    let wasDeclined = latest.status == "declined"
                    activeCallPeer = nil
                    activeCallSession = nil
                    incomingCallSession = nil
                    session.showBanner(
                        wasDeclined
                            ? AppStrings.t("\(partnerDisplayName) sedang tidak bisa mengangkat", en: "\(partnerDisplayName) declined the call")
                            : AppStrings.t("Panggilan berakhir", en: "Call ended")
                    )
                }
            } else if latest == nil {
                Task { [weak self] in
                    guard let self, let sid = self.activeCallSession?.id else { return }
                    if let exact = await CallService.shared.fetchSession(id: sid),
                       ["ended", "declined", "missed"].contains(exact.status) {
                        let wasDeclined = exact.status == "declined"
                        self.activeCallPeer = nil
                        self.activeCallSession = nil
                        self.incomingCallSession = nil
                        self.session.showBanner(
                            wasDeclined
                                ? AppStrings.t("\(self.partnerDisplayName) sedang tidak bisa mengangkat", en: "\(self.partnerDisplayName) declined the call")
                                : AppStrings.t("Panggilan berakhir", en: "Call ended")
                        )
                    }
                }
            }
            return
        }

        if let latest,
           latest.status == "ringing",
           latest.calleeProfile == session.activeProfile.rawValue {
            if incomingCallSession?.id != latest.id {
                incomingCallSession = latest
                Haptics.heavy()
            }
        } else if incomingCallSession != nil {
            incomingCallSession = nil
        }
    }

    // MARK: - Couple Notes & Partner Rename

    func saveCoupleNote(text: String, music: ItunesMusicTrack?) async {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty || music != nil else {
            await clearCoupleNote()
            return
        }
        do {
            let saved = try await SupabaseService.shared.saveCoupleNote(
                profile: session.activeProfile,
                text: clean,
                music: music
            )
            coupleNotes[session.activeProfile] = saved
            Haptics.success()
            session.showBanner(AppStrings.t("Catatan dibagikan", en: "Note shared"))

            let sender = session.activeProfile
            let preview = !clean.isEmpty ? clean : (music.map { "♪ \($0.title)" } ?? "Catatan baru")
            Task {
                await PushNotifyService.shared.notifyPartner(
                    sender: sender,
                    title: "\(sender.rawValue) · Catatan",
                    body: preview,
                    deepLink: "saverosoffie://chat?thread=partner",
                    group: "SaveroSoffie-Note"
                )
            }
        } catch {
            Haptics.error()
            session.showBanner(AppStrings.t("Gagal membagikan catatan", en: "Failed to share note"))
        }
    }

    func clearCoupleNote() async {
        coupleNotes.removeValue(forKey: session.activeProfile)
        try? await SupabaseService.shared.deleteCoupleNote(profile: session.activeProfile)
        Haptics.tap()
        session.showBanner(AppStrings.t("Catatan dihapus", en: "Note removed"))
    }

    func replyToCoupleNote(author: CoupleProfile, note: CoupleNoteRecord, replyText: String) async {
        let clean = replyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let coupleTid = ChatThreadKind.partner.dbThreadId(for: session.activeProfile)
        let summaryParts = [
            note.noteText.isEmpty ? nil : "\"\(note.noteText)\"",
            note.musicTitle.map { "♪ \($0)" }
        ].compactMap { $0 }
        let quoteText = summaryParts.isEmpty ? "Catatan \(author.rawValue)" : summaryParts.joined(separator: " · ")
        let syntheticQuote = ChatMessageRecord(
            id: UUID().uuidString.lowercased(),
            threadId: coupleTid,
            senderRole: author.rawValue,
            body: quoteText,
            thoughtSummary: nil,
            cardJson: nil,
            createdAt: ISO8601Cache.nowString()
        )
        do {
            let inserted = try await SupabaseService.shared.sendChatMessage(
                threadId: coupleTid,
                senderRole: session.activeProfile.rawValue,
                body: clean,
                replyTo: syntheticQuote
            )
            appendPersistedMessage(inserted)
            let sender = session.activeProfile
            Task {
                await PushNotifyService.shared.notifyPartner(
                    sender: sender,
                    title: sender.rawValue,
                    body: clean,
                    deepLink: "saverosoffie://chat?thread=partner",
                    group: "SaveroSoffie-Chat"
                )
            }
            Haptics.success()
            session.showBanner(AppStrings.t("Balasan catatan masuk ke chat", en: "Note reply sent to chat"))
        } catch {
            Haptics.error()
            session.showBanner(AppStrings.t("Gagal membalas catatan", en: "Failed to reply to note"))
        }
    }

    func replyToMapProfile(target: CoupleProfile, locationLabel: String, replyText: String) async {
        let clean = replyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let coupleTid = ChatThreadKind.partner.dbThreadId(for: session.activeProfile)
        let locSummary = locationLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        let quoteText = locSummary.isEmpty
            ? AppStrings.t("Lokasi \(target.rawValue)", en: "\(target.rawValue)'s location")
            : AppStrings.t("Lokasi · \(locSummary)", en: "Location · \(locSummary)")
        let syntheticQuote = ChatMessageRecord(
            id: UUID().uuidString.lowercased(),
            threadId: coupleTid,
            senderRole: target.rawValue,
            body: quoteText,
            thoughtSummary: nil,
            cardJson: nil,
            createdAt: ISO8601Cache.nowString()
        )
        do {
            let inserted = try await SupabaseService.shared.sendChatMessage(
                threadId: coupleTid,
                senderRole: session.activeProfile.rawValue,
                body: clean,
                replyTo: syntheticQuote
            )
            appendPersistedMessage(inserted)
            let sender = session.activeProfile
            Task {
                await PushNotifyService.shared.notifyPartner(
                    sender: sender,
                    title: sender.rawValue,
                    body: clean,
                    deepLink: "saverosoffie://chat?thread=partner",
                    group: "SaveroSoffie-Chat"
                )
            }
            Haptics.success()
            SoundEngine.shared.playTap()
            session.showBanner(AppStrings.t("Balasan terkirim ke chat", en: "Reply sent to chat"))
        } catch {
            Haptics.error()
            session.showBanner(AppStrings.t("Gagal mengirim balasan", en: "Failed to send reply"))
        }
    }

    func renamePartner(to newName: String) async {
        let clean = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        partnerNicknames[session.activeProfile] = clean
        try? await SupabaseService.shared.savePartnerNickname(owner: session.activeProfile, partnerDisplayName: clean)
        Haptics.success()
        session.showBanner(AppStrings.t("Nama diubah jadi \(clean)", en: "Renamed to \(clean)"))
    }

    func markThreadAsRead(_ thread: ChatThreadKind) async {
        let tid = thread.dbThreadId(for: session.activeProfile)
        let nowIso = ISO8601Cache.nowString()
        if var list = chatMessages[tid] {
            var changed = false
            for idx in list.indices {
                if list[idx].senderRole != session.activeProfile.rawValue && list[idx].readAt == nil {
                    list[idx].readAt = nowIso
                    changed = true
                }
            }
            if changed { chatMessages[tid] = list }
        }
        try? await SupabaseService.shared.markIncomingMessagesRead(threadId: tid, myProfile: session.activeProfile)
    }

    // MARK: - Chat Sending (Text, Video, Voice, Document, Event, Poll, GIPHY, Photo)

    func sendTextMessage(thread: ChatThreadKind, text: String, replyTo: ChatMessageRecord? = nil) async {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let tid = thread.dbThreadId(for: session.activeProfile)
        Haptics.tap()
        MimoGazeBus.shared.glance(x: 0.2, y: 0.35, duration: 0.8)

        // 0-AI-Token Telegram-Style Slash Command Handler (`/streak`, `/heart`, `/bioskop`, `/shift`, `/posisi`, `/wishlist`, + Custom!)
        if clean.hasPrefix("/") {
            let parts = clean.dropFirst().split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            let cmd = parts.first.map { String($0).lowercased() } ?? ""
            let arg = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines) : ""
            if !cmd.isEmpty && isKnownSlashCommand(cmd) {
                await executeSlashCommand(thread: thread, command: cmd, argument: arg, rawText: clean, replyTo: replyTo)
                return
            }
        }

        do {
            let inserted = try await SupabaseService.shared.sendChatMessage(
                threadId: tid,
                senderRole: session.activeProfile.rawValue,
                body: clean,
                replyTo: replyTo
            )
            appendPersistedMessage(inserted)

            if thread == .partner {
                let sender = session.activeProfile
                let previewText = clean
                Task {
                    await PushNotifyService.shared.notifyPartner(
                        sender: sender,
                        title: sender.rawValue,
                        body: previewText,
                        deepLink: "saverosoffie://chat?thread=partner",
                        group: "SaveroSoffie-Chat"
                    )
                }
            }

            let lowered = clean.lowercased()
            let isReplyingToMimo = (replyTo?.senderRole == "Mimo")
            if pendingScheduleThreadId == tid,
               let pendingPhoto = pendingSchedulePhotoData,
               let askedAt = pendingScheduleAskedAt,
               Date().timeIntervalSince(askedAt) <= 300 {
                let isCancel = ["bukan", "nggak", "enggak", "gak", "tidak", "skip", "abaikan", "no", "nope", "cancel"].contains { lowered == $0 || lowered.hasPrefix($0 + " ") }
                dismissPendingSchedulePrompt()
                if !isCancel {
                    let visionData = Self.downscaleForMimoVision(pendingPhoto)
                    let att = MimoAttachmentPayload(
                        kind: "image",
                        mimeType: "image/jpeg",
                        fileName: "jadwal-chat.jpg",
                        base64Data: visionData.base64EncodedString(),
                        storagePath: nil,
                        textContent: nil
                    )
                    let wantsReminder = !lowered.contains("tanpa pengingat") && !lowered.contains("jangan ingatkan") && !lowered.contains("no reminder")
                    let isSoffieShift = lowered.contains("soffie") || lowered.contains("sofi") || lowered.contains("shift") || lowered.contains("stase") || lowered.contains("dinas")
                    await askMimoAgent(
                        threadId: tid,
                        prompt: "Pengguna menjawab tentang foto jadwal tadi: \"\(clean)\". Tolong rapikan jadwal ini menjadi Kartu Jadwal Rapi di chat, simpan ke sistem sesuai pemiliknya, dan \(wantsReminder ? "aktifkan pengingat otomatisnya" : "tidak perlu pasang pengingat").",
                        attachment: att,
                        forceScheduleImport: isSoffieShift,
                        enableReminders: wantsReminder,
                        reminderLeadMinutes: 60
                    )
                }
            } else if thread == .partner && !lowered.contains("@mimo") && !isReplyingToMimo && shouldEvaluateSmartOtw(for: lowered) {
                await handleSmartOtwFromChat(threadId: tid, text: clean)
            } else if thread == .mimo || lowered.contains("@mimo") || isReplyingToMimo {
                let recentPhoto = recentEphemeralPhotoAttachment(for: tid, prompt: clean)
                let looksSchedule = recentPhoto != nil && (lowered.contains("jadwal") || lowered.contains("shift") || lowered.contains("stase") || lowered.contains("dinas") || lowered.contains("catat") || lowered.contains("roster"))
                let contextualPrompt: String
                if isReplyingToMimo, let rep = replyTo {
                    let prevSnippet = String(rep.previewSnippet.prefix(240))
                    contextualPrompt = "[Membalas pesan Mimo sebelumnya: \"\(prevSnippet)\"]\n\(clean)"
                } else {
                    contextualPrompt = clean
                }
                await askMimoAgent(
                    threadId: tid,
                    prompt: contextualPrompt,
                    attachment: recentPhoto,
                    forceScheduleImport: looksSchedule
                )
            }
        } catch {
            session.showBanner(AppStrings.t("Pesan gagal terkirim", en: "Failed to send message"))
        }
    }

    func sendVideoMessage(
        thread: ChatThreadKind,
        videoData: Data,
        duration: TimeInterval,
        isVideoNote: Bool,
        caption: String = "",
        replyTo: ChatMessageRecord? = nil,
        posterThumbData: Data? = nil,
        thumbHash: String? = nil
    ) async {
        let tid = thread.dbThreadId(for: session.activeProfile)
        guard !videoData.isEmpty else {
            Haptics.error()
            session.showBanner(AppStrings.t("Video kosong, coba rekam ulang", en: "Empty video, please record again"))
            return
        }
        guard videoData.count <= 40 * 1024 * 1024 else {
            session.showBanner(AppStrings.t("Ukuran video maksimal 40 MB", en: "Max video size is 40 MB"))
            return
        }
        session.showBanner(isVideoNote ? AppStrings.t("Mengirim Video Note...", en: "Sending Video Note...") : AppStrings.t("Mengirim video...", en: "Sending video..."))
        do {
            async let videoPathTask = SupabaseService.shared.uploadChatAttachment(
                data: videoData,
                fileExtension: "mp4",
                contentType: "video/mp4"
            )
            var uploadedThumbPath: String? = nil
            if let posterThumbData, !posterThumbData.isEmpty {
                uploadedThumbPath = try? await SupabaseService.shared.uploadChatAttachment(
                    data: posterThumbData,
                    fileExtension: "jpg",
                    contentType: "image/jpeg"
                )
            }
            let path = try await videoPathTask
            let inserted = try await SupabaseService.shared.sendChatMessage(
                threadId: tid,
                senderRole: session.activeProfile.rawValue,
                body: caption.trimmingCharacters(in: .whitespacesAndNewlines),
                kind: isVideoNote ? "video_note" : "video",
                replyTo: replyTo,
                attachmentPath: path,
                attachmentName: isVideoNote ? "Video Note.mp4" : "Video.mp4",
                attachmentMime: "video/mp4",
                attachmentSize: videoData.count,
                attachmentDuration: duration,
                thumbPath: uploadedThumbPath,
                thumbHash: thumbHash
            )
            if let posterThumbData, let tURL = inserted.thumbURL {
                RemoteImageCache.shared.warmCache(fullData: posterThumbData, fullURL: tURL, thumbData: posterThumbData, thumbURL: tURL)
            }
            appendPersistedMessage(inserted)
            Haptics.success()
            if thread == .partner {
                let sender = session.activeProfile
                let label = isVideoNote ? "Video Note baru" : "Video baru"
                Task {
                    await PushNotifyService.shared.notifyPartner(
                        sender: sender,
                        title: sender.rawValue,
                        body: caption.isEmpty ? label : "\(label): \(caption)",
                        deepLink: "saverosoffie://chat?thread=partner",
                        group: "SaveroSoffie-Chat"
                    )
                }
            }
        } catch {
            Haptics.error()
            session.showBanner(AppStrings.t("Gagal mengirim video: \(error.localizedDescription)", en: "Failed to send video: \(error.localizedDescription)"))
        }
    }

    func sendVoiceNote(thread: ChatThreadKind, audioData: Data, duration: TimeInterval, replyTo: ChatMessageRecord? = nil) async {
        let tid = thread.dbThreadId(for: session.activeProfile)
        do {
            let path = try await SupabaseService.shared.uploadChatAttachment(
                data: audioData,
                fileExtension: "m4a",
                contentType: "audio/mp4"
            )
            let inserted = try await SupabaseService.shared.sendChatMessage(
                threadId: tid,
                senderRole: session.activeProfile.rawValue,
                body: "",
                kind: "voice",
                replyTo: replyTo,
                attachmentPath: path,
                attachmentName: "Voice Note.m4a",
                attachmentMime: "audio/mp4",
                attachmentSize: audioData.count,
                attachmentDuration: duration
            )
            appendPersistedMessage(inserted)
            Haptics.success()
            if thread == .partner {
                let sender = session.activeProfile
                let sec = max(1, Int(round(duration)))
                Task {
                    await PushNotifyService.shared.notifyPartner(
                        sender: sender,
                        title: sender.rawValue,
                        body: "Pesan suara (\(sec) dtk)",
                        deepLink: "saverosoffie://chat?thread=partner",
                        group: "SaveroSoffie-Chat"
                    )
                }
            }
        } catch {
            Haptics.error()
            session.showBanner(AppStrings.t("Gagal mengirim pesan suara", en: "Failed to send voice note"))
        }
    }

    func sendDocumentFile(thread: ChatThreadKind, fileURL: URL, replyTo: ChatMessageRecord? = nil) async {
        let tid = thread.dbThreadId(for: session.activeProfile)
        let scoped = fileURL.startAccessingSecurityScopedResource()
        defer { if scoped { fileURL.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: fileURL) else {
            session.showBanner(AppStrings.t("Gagal membaca file", en: "Could not read file"))
            return
        }
        guard data.count <= 20 * 1024 * 1024 else {
            session.showBanner(AppStrings.t("Ukuran file maksimal 20 MB", en: "Max file size is 20 MB"))
            return
        }
        let name = fileURL.lastPathComponent
        let ext = fileURL.pathExtension.lowercased()
        let mime: String = {
            switch ext {
            case "pdf": return "application/pdf"
            case "txt": return "text/plain"
            case "csv": return "text/csv"
            case "tsv": return "text/tab-separated-values"
            case "zip": return "application/zip"
            case "doc": return "application/msword"
            case "docx": return "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
            case "xls": return "application/vnd.ms-excel"
            case "xlsx": return "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
            case "ppt": return "application/vnd.ms-powerpoint"
            case "pptx": return "application/vnd.openxmlformats-officedocument.presentationml.presentation"
            default: return "application/octet-stream"
            }
        }()

        do {
            let path = try await SupabaseService.shared.uploadChatAttachment(
                data: data,
                fileExtension: ext.isEmpty ? "bin" : ext,
                contentType: mime
            )
            let inserted = try await SupabaseService.shared.sendChatMessage(
                threadId: tid,
                senderRole: session.activeProfile.rawValue,
                body: name,
                kind: "document",
                replyTo: replyTo,
                attachmentPath: path,
                attachmentName: name,
                attachmentMime: mime,
                attachmentSize: data.count
            )
            appendPersistedMessage(inserted)
            Haptics.success()
            if thread == .partner {
                let sender = session.activeProfile
                let docName = name
                Task {
                    await PushNotifyService.shared.notifyPartner(
                        sender: sender,
                        title: sender.rawValue,
                        body: "📄 \(docName)",
                        deepLink: "saverosoffie://chat?thread=partner",
                        group: "SaveroSoffie-Chat"
                    )
                }
            }

            let lowerName = name.lowercased()
            let looksLikeSchedule = lowerName.contains("jadwal") || lowerName.contains("shift") || lowerName.contains("stase") || lowerName.contains("dinas") || lowerName.contains("roster") || lowerName.contains("soffie")
            if thread == .mimo || looksLikeSchedule {
                let kind: String = {
                    if ext == "pdf" { return "pdf" }
                    if ["xlsx", "xls", "csv", "tsv", "ods"].contains(ext) { return "excel" }
                    if ext == "docx" { return "docx" }
                    if ["jpg", "jpeg", "png", "webp"].contains(ext) { return "image" }
                    return "text"
                }()
                let att = MimoAttachmentPayload(
                    kind: kind,
                    mimeType: mime,
                    fileName: name,
                    base64Data: nil,
                    storagePath: path,
                    textContent: nil
                )
                await askMimoAgent(
                    threadId: tid,
                    prompt: "Tolong baca file \(name) ini. Kalau ini jadwal shift/stase, ekstrak dan simpan HANYA bagian Soffie ya.",
                    attachment: att,
                    forceScheduleImport: looksLikeSchedule
                )
            }
        } catch {
            Haptics.error()
            session.showBanner(AppStrings.t("Gagal mengunggah dokumen", en: "Failed to upload document"))
        }
    }

    func sendEventMessage(thread: ChatThreadKind, event: ChatEventPayload) async {
        let tid = thread.dbThreadId(for: session.activeProfile)
        do {
            let inserted = try await SupabaseService.shared.sendChatMessage(
                threadId: tid,
                senderRole: session.activeProfile.rawValue,
                body: event.title,
                kind: "event",
                eventPayload: event
            )
            appendPersistedMessage(inserted)
            Haptics.success()
            SoundEngine.shared.playSuccess()

            if let remindMin = event.reminderMinutes,
               let startsDate = ChatMessageRecord.parseISO(event.startsAt) {
                let fireDate = startsDate.addingTimeInterval(Double(-remindMin * 60))
                if fireDate > Date() {
                    scheduleLocalNotification(
                        id: "event-\(inserted.id)",
                        title: "📅 \(event.title)",
                        body: event.location ?? AppStrings.t("Acara berdua sebentar lagi dimulai!", en: "Your event starts soon!"),
                        fireDate: fireDate
                    )
                    if let added = try? await SupabaseService.shared.addReminder(
                        title: event.title,
                        fireAt: fireDate,
                        targetProfile: "Berdua",
                        createdBy: session.activeProfile.rawValue
                    ) {
                        agendaCycle.reminders.append(added)
                        agendaCycle.reminders.sort { $0.fireAt < $1.fireAt }
                    }
                }
            }
            agendaCycle.syncDeviceSchedules()
        } catch {
            Haptics.error()
            session.showBanner(AppStrings.t("Gagal membuat event", en: "Failed to create event"))
        }
    }

    func rsvpEvent(message: ChatMessageRecord, status: String) async {
        guard var ev = message.eventJson else { return }
        ev.rsvp[session.activeProfile.rawValue] = status
        mutateLocalMessage(threadId: message.threadId, messageId: message.id) { msg in
            msg.eventJson = ev
        }
        Haptics.selection()
        try? await SupabaseService.shared.updateMessageEvent(messageId: message.id, event: ev)
    }

    func sendPollMessage(thread: ChatThreadKind, poll: ChatPollPayload, replyTo: ChatMessageRecord? = nil) async {
        let tid = thread.dbThreadId(for: session.activeProfile)
        do {
            let inserted = try await SupabaseService.shared.sendChatMessage(
                threadId: tid,
                senderRole: session.activeProfile.rawValue,
                body: poll.question,
                kind: "poll",
                replyTo: replyTo,
                pollPayload: poll
            )
            appendPersistedMessage(inserted)
            Haptics.success()
        } catch {
            Haptics.error()
            session.showBanner(AppStrings.t("Gagal mengirim polling", en: "Failed to send poll"))
        }
    }

    func votePoll(message: ChatMessageRecord, optionId: String) async {
        guard var poll = message.pollJson else { return }
        let me = session.activeProfile.rawValue
        var current = poll.votes[optionId] ?? []
        let alreadyVoted = current.contains(me)

        if poll.allowMultiple {
            if alreadyVoted {
                current.removeAll { $0 == me }
            } else {
                current.append(me)
            }
            poll.votes[optionId] = current
        } else {
            for key in poll.votes.keys {
                poll.votes[key]?.removeAll { $0 == me }
            }
            if !alreadyVoted {
                var targetList = poll.votes[optionId] ?? []
                targetList.append(me)
                poll.votes[optionId] = targetList
            }
        }

        mutateLocalMessage(threadId: message.threadId, messageId: message.id) { msg in
            msg.pollJson = poll
        }
        Haptics.selection()
        try? await SupabaseService.shared.updateMessagePoll(messageId: message.id, poll: poll)
    }

    func toggleReaction(message: ChatMessageRecord, emoji: String) async {
        var map = message.reactions ?? [:]
        if map[session.activeProfile.rawValue] == emoji {
            map.removeValue(forKey: session.activeProfile.rawValue)
        } else {
            map[session.activeProfile.rawValue] = emoji
        }
        mutateLocalMessage(threadId: message.threadId, messageId: message.id) { msg in
            msg.reactions = map
        }
        Haptics.selection()
        try? await SupabaseService.shared.updateMessageReactions(messageId: message.id, reactions: map)
    }

    func togglePin(message: ChatMessageRecord) async {
        let next = !message.isCurrentlyPinned
        let nowIso = next ? ISO8601Cache.nowString() : nil
        mutateLocalMessage(threadId: message.threadId, messageId: message.id) { msg in
            msg.isPinned = next
            msg.pinnedAt = nowIso
        }
        Haptics.medium()
        try? await SupabaseService.shared.updateMessagePinned(messageId: message.id, isPinned: next)
        session.showBanner(next ? AppStrings.t("Pesan disematkan", en: "Message pinned") : AppStrings.t("Semat dilepas", en: "Unpinned"))
    }

    func toggleStar(message: ChatMessageRecord) async {
        var stars = Set(message.starredBy ?? [])
        let adding = !stars.contains(session.activeProfile.rawValue)
        if adding { stars.insert(session.activeProfile.rawValue) } else { stars.remove(session.activeProfile.rawValue) }
        let updated = Array(stars)
        mutateLocalMessage(threadId: message.threadId, messageId: message.id) { msg in
            msg.starredBy = updated
        }
        Haptics.selection()
        try? await SupabaseService.shared.updateMessageStarred(messageId: message.id, starredBy: updated)
        session.showBanner(adding ? AppStrings.t("Pesan dibintangi", en: "Message starred") : AppStrings.t("Bintang dihapus", en: "Star removed"))
    }

    func deleteMessageForMe(_ message: ChatMessageRecord) async {
        var list = Set(message.deletedFor ?? [])
        list.insert(session.activeProfile.rawValue)
        let updated = Array(list)
        mutateLocalMessage(threadId: message.threadId, messageId: message.id) { msg in
            msg.deletedFor = updated
        }
        Haptics.tap()
        try? await SupabaseService.shared.updateMessageDeletedFor(messageId: message.id, deletedFor: updated)
    }

    func clearThreadForMe(_ thread: ChatThreadKind) async {
        let tid = thread.dbThreadId(for: session.activeProfile)
        let me = session.activeProfile.rawValue
        let existing = chatMessages[tid] ?? []
        var updates: [(id: String, deletedFor: [String])] = []

        for msg in existing where !(msg.deletedFor ?? []).contains(me) {
            var list = Set(msg.deletedFor ?? [])
            list.insert(me)
            let updated = Array(list)
            updates.append((id: msg.id, deletedFor: updated))
            mutateLocalMessage(threadId: tid, messageId: msg.id) { m in
                m.deletedFor = updated
            }
        }
        Haptics.warning()
        let label = thread == .mimo ? "Mimo" : session.activeProfile.partner.rawValue
        session.showBanner(AppStrings.t("Riwayat chat \(label) dihapus", en: "\(label) chat cleared"))

        for entry in updates {
            try? await SupabaseService.shared.updateMessageDeletedFor(messageId: entry.id, deletedFor: entry.deletedFor)
        }
    }

    func deleteMessageForEveryone(_ message: ChatMessageRecord) async {
        let oldPath = message.attachmentPath
        let oldThumbPath = message.thumbPath
        mutateLocalMessage(threadId: message.threadId, messageId: message.id) { msg in
            msg.deletedForEveryone = true
            msg.body = ""
            msg.isPinned = false
            msg.attachmentPath = nil
            msg.attachmentURL = nil
            msg.attachmentName = nil
            msg.thumbPath = nil
            msg.thumbURL = nil
        }
        Haptics.warning()
        try? await SupabaseService.shared.markMessageDeletedForEveryone(messageId: message.id)
        if let oldPath, !oldPath.isEmpty {
            await SupabaseService.shared.deleteChatAttachment(path: oldPath, thumbPath: oldThumbPath)
        }
    }

    func toggleSaveChatPhotoToGallery(_ message: ChatMessageRecord) async {
        if let existingGalleryId = message.savedGalleryId, !existingGalleryId.isEmpty {
            let matchingItem = coupleHub.galleryMemories.first(where: { $0.id == existingGalleryId })
            mutateLocalMessage(threadId: message.threadId, messageId: message.id) { msg in
                msg.savedGalleryId = nil
            }
            coupleHub.galleryMemories.removeAll { $0.id == existingGalleryId }
            do {
                try await SupabaseService.shared.deleteGalleryMemory(
                    id: existingGalleryId,
                    photoPath: matchingItem?.photoPath,
                    thumbPath: matchingItem?.thumbPath
                )
                try await SupabaseService.shared.updateMessageSavedGallery(messageId: message.id, galleryId: nil)
                Haptics.tap()
                session.showBanner(AppStrings.t("Batal disimpan dari Memori", en: "Removed from Memories"))
            } catch {
                Haptics.error()
                session.showBanner(AppStrings.t("Gagal membatalkan simpan memori", en: "Failed to remove memory"))
            }
            return
        }

        guard let url = message.attachmentURL else {
            session.showBanner(AppStrings.t("Foto sudah kadaluarsa atau tidak tersedia", en: "Photo unavailable"))
            return
        }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let saved = try await SupabaseService.shared.promoteChatPhotoToGallery(
                jpegData: data,
                caption: message.body.isEmpty ? AppStrings.t("Momen dari Chat", en: "Chat Memory") : message.body,
                locationLabel: SmartLocationEngine.shared.currentAreaLabel,
                savedBy: session.activeProfile
            )
            coupleHub.galleryMemories.insert(saved, at: 0)
            mutateLocalMessage(threadId: message.threadId, messageId: message.id) { msg in
                msg.savedGalleryId = saved.id
            }
            try await SupabaseService.shared.updateMessageSavedGallery(messageId: message.id, galleryId: saved.id)
            Haptics.success()
            SoundEngine.shared.playSuccess()
            session.showBanner(AppStrings.t("Tersimpan permanen di Galeri Memori ✓", en: "Saved permanently to Memories ✓"))
        } catch {
            Haptics.error()
            session.showBanner(AppStrings.t("Gagal menyimpan ke Memori", en: "Failed to save memory"))
        }
    }

    func askMimoAboutMessage(thread: ChatThreadKind, message: ChatMessageRecord) async {
        let tid = thread.dbThreadId(for: session.activeProfile)
        await askMimoAgent(threadId: tid, prompt: "Mengenai pesan \"\(message.previewSnippet)\"")
    }

    func updateMimoCoreMemory(_ text: String) async {
        do {
            try await SupabaseService.shared.updateMimoCoreMemory(text)
            if var core = mimoCoreMemory {
                core.frozenCoreMd = text
                mimoCoreMemory = core
            }
            Haptics.success()
            session.showBanner(AppStrings.t("Memori inti Mimo diperbarui", en: "Mimo core memory updated"))
        } catch {
            session.showBanner(AppStrings.t("Gagal memperbarui memori", en: "Failed to update memory"))
        }
    }

    func dismissPendingOtwChoices() {
        pendingOtwContext = nil
        pendingOtwAskedAt = nil
        pendingOtwChoices = []
    }

    func dismissPendingSchedulePrompt() {
        pendingScheduleThreadId = nil
        pendingSchedulePhotoData = nil
        pendingScheduleAskedAt = nil
        pendingScheduleChoices = []
    }

    // MARK: - Mimo Agent, Dreaming, Flo Token & Multi-Format Schedule Import/Edit

    func askMimoAgent(
        threadId: String,
        prompt: String,
        attachment: MimoAttachmentPayload? = nil,
        forceScheduleImport: Bool = false,
        enableReminders: Bool = true,
        reminderLeadMinutes: Int? = 60
    ) async {
        isMimoTyping = true
        mimoStreamingThreadId = threadId
        mimoStreamingText = ""
        mimoStreamingStatus = nil
        defer {
            isMimoTyping = false
            mimoStreamingThreadId = nil
            mimoStreamingText = ""
            mimoStreamingStatus = nil
        }

        do {
            @MainActor final class StreamBox {
                var response: MimoAgentResponse?
                var errorMessage: String?
            }
            let box = StreamBox()

            try await MimoService.shared.streamAskMimo(
                threadId: threadId,
                senderProfile: session.activeProfile,
                partnerDisplayName: partnerDisplayName,
                prompt: prompt,
                attachment: attachment,
                forceScheduleImport: forceScheduleImport,
                skipPersist: false,
                enableReminders: enableReminders,
                reminderLeadMinutes: reminderLeadMinutes
            ) { event in
                await MainActor.run {
                    switch event {
                    case .delta(let chunk):
                        self.mimoStreamingStatus = nil
                        self.mimoStreamingText.append(chunk)
                    case .status(let label):
                        self.mimoStreamingStatus = label
                    case .reset:
                        self.mimoStreamingText = ""
                    case .done(let res):
                        box.response = res
                    case .error(let err):
                        box.errorMessage = err
                    }
                }
            }

            if let errMsg = box.errorMessage, box.response == nil {
                throw NSError(domain: "MimoService", code: 502, userInfo: [NSLocalizedDescriptionKey: errMsg])
            }

            // Graceful fallback to non-streaming call if SSE closed without done payload
            let res: MimoAgentResponse
            if let done = box.response {
                res = done
            } else {
                res = try await MimoService.shared.askMimo(
                    threadId: threadId,
                    senderProfile: session.activeProfile,
                    partnerDisplayName: partnerDisplayName,
                    prompt: prompt,
                    attachment: attachment,
                    forceScheduleImport: forceScheduleImport,
                    skipPersist: false,
                    enableReminders: enableReminders,
                    reminderLeadMinutes: reminderLeadMinutes
                )
            }

            if let msg = res.message {
                appendPersistedMessage(msg)
            } else if let text = res.reply, !text.isEmpty {
                if let fallbackMsg = try? await SupabaseService.shared.sendChatMessage(
                    threadId: threadId,
                    senderRole: "Mimo",
                    body: text,
                    thoughtSummary: res.thoughtSummary,
                    card: res.card,
                    kind: res.card != nil ? "card" : "text"
                ) {
                    appendPersistedMessage(fallbackMsg)
                }
            }

            if let tok = res.tokenUsage {
                todayTokenUsage = tok
            }

            let tools = Set(res.toolsUsed ?? [])
            if tools.contains("shift_manage") || (res.shiftsImportedCount ?? 0) > 0 {
                if let s = try? await SupabaseService.shared.loadWorkShifts() { agendaCycle.workShifts = s }
                if let r = try? await SupabaseService.shared.loadReminders() { agendaCycle.reminders = r }
            }
            if tools.contains("wishlist_manage") {
                if let w = try? await SupabaseService.shared.loadWishlistPlaces() { agendaCycle.wishlistPlaces = w }
            }
            if tools.contains("reminder_schedule") {
                if let r = try? await SupabaseService.shared.loadReminders() { agendaCycle.reminders = r }
            }
            if tools.contains("cycle_summary") {
                if let c = try? await SupabaseService.shared.loadCycleRecords() { agendaCycle.cycleRecords = c }
                if let d = try? await SupabaseService.shared.loadCycleDailyLogs() { agendaCycle.cycleDailyLogs = d }
            }
            if tools.contains("couple_action_log") {
                if let kp = try? await SupabaseService.shared.loadKnownPlaces() { locationMap.applyKnownPlaces(kp) }
                if let cm = try? await SupabaseService.shared.loadMimoCoreMemory() { mimoCoreMemory = cm }
            }

            if !tools.isEmpty {
                agendaCycle.syncDeviceSchedules()
            }
            Haptics.tap()
        } catch {
            let fallbackText = AppStrings.t(
                "Maaf, koneksi ke otak Mimo lagi terganggu sebentar (\(error.localizedDescription)). Coba kirim ulang ya.",
                en: "Sorry, Mimo's brain hit a brief snag (\(error.localizedDescription)). Please try again."
            )
            if let errMsg = try? await SupabaseService.shared.sendChatMessage(
                threadId: threadId,
                senderRole: "Mimo",
                body: fallbackText
            ) {
                appendPersistedMessage(errMsg)
            }
        }
    }

    var todayMorningBriefing: ChatMessageRecord? {
        let tid = ChatThreadKind.mimo.dbThreadId(for: session.activeProfile)
        let today = session.todayJakarta
        return (chatMessages[tid] ?? []).last { msg in
            !msg.isDeletedForEveryone
                && msg.senderRole == "Mimo"
                && msg.cardJson?.kind == "briefing"
                && JakartaDate.todayString(from: msg.createdDate) == today
        }
    }

    var shouldShowInboxMorningBriefingCard: Bool {
        dismissedBriefingDateYMD != session.todayJakarta && todayMorningBriefing != nil
    }

    func dismissTodayMorningBriefingCard() {
        let today = session.todayJakarta
        dismissedBriefingDateYMD = today
        UserDefaults.standard.set(today, forKey: "mimo_dismissed_briefing_ymd")
    }

    func triggerMorningBriefingNow(force: Bool = true) async {
        guard !isGeneratingBriefing else { return }
        isGeneratingBriefing = true
        defer { isGeneratingBriefing = false }

        do {
            let res = try await MimoService.shared.triggerMorningBriefing(
                for: session.activeProfile,
                force: force,
                sendPush: false
            )
            let tid = ChatThreadKind.mimo.dbThreadId(for: session.activeProfile)
            if let fresh = try? await SupabaseService.shared.loadChatMessages(threadId: tid, limit: 30) {
                chatMessages[tid] = fresh
            }
            // Un-dismiss so user sees the freshly generated card on Inbox too!
            if dismissedBriefingDateYMD == session.todayJakarta {
                dismissedBriefingDateYMD = ""
                UserDefaults.standard.removeObject(forKey: "mimo_dismissed_briefing_ymd")
            }
            if res.ok == true {
                Haptics.success()
                session.showBanner(AppStrings.t("Briefing pagi Mimo sudah siap ☀️", en: "Mimo morning briefing is ready ☀️"))
            }
        } catch {
            session.showBanner(AppStrings.t("Gagal membuat briefing pagi", en: "Failed to create morning briefing"))
        }
    }

    func importSoffieScheduleFromImage(jpegData: Data) async {
        isImportingSchedule = true
        defer { isImportingSchedule = false }
        let att = MimoAttachmentPayload(
            kind: "image",
            mimeType: "image/jpeg",
            fileName: "jadwal-soffie.jpg",
            base64Data: jpegData.base64EncodedString(),
            storagePath: nil,
            textContent: nil
        )
        await runDirectScheduleImport(attachment: att, label: AppStrings.t("foto jadwal", en: "schedule photo"))
    }

    func importSoffieScheduleFromFile(fileURL: URL) async {
        isImportingSchedule = true
        defer { isImportingSchedule = false }
        let scoped = fileURL.startAccessingSecurityScopedResource()
        defer { if scoped { fileURL.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: fileURL), data.count <= 15 * 1024 * 1024 else {
            session.showBanner(AppStrings.t("File tidak terbaca atau > 15 MB", en: "File unreadable or > 15 MB"))
            return
        }
        let name = fileURL.lastPathComponent
        let ext = fileURL.pathExtension.lowercased()
        let kind: String = {
            if ext == "pdf" { return "pdf" }
            if ["xlsx", "xls", "csv", "tsv", "ods"].contains(ext) { return "excel" }
            if ext == "docx" { return "docx" }
            if ["jpg", "jpeg", "png", "webp"].contains(ext) { return "image" }
            return "text"
        }()
        let mime: String = {
            switch ext {
            case "pdf": return "application/pdf"
            case "xlsx": return "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
            case "xls": return "application/vnd.ms-excel"
            case "csv": return "text/csv"
            case "docx": return "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
            case "jpg", "jpeg": return "image/jpeg"
            case "png": return "image/png"
            default: return "text/plain"
            }
        }()
        let att = MimoAttachmentPayload(
            kind: kind,
            mimeType: mime,
            fileName: name,
            base64Data: kind == "text" ? nil : data.base64EncodedString(),
            storagePath: nil,
            textContent: kind == "text" ? String(data: data, encoding: .utf8) : nil
        )
        await runDirectScheduleImport(attachment: att, label: name)
    }

    func importSoffieScheduleFromText(_ rawText: String) async {
        let clean = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        isImportingSchedule = true
        defer { isImportingSchedule = false }
        let att = MimoAttachmentPayload(
            kind: "text",
            mimeType: "text/plain",
            fileName: "jadwal-soffie.txt",
            base64Data: nil,
            storagePath: nil,
            textContent: clean
        )
        await runDirectScheduleImport(attachment: att, label: AppStrings.t("teks jadwal", en: "schedule text"))
    }

    private func runDirectScheduleImport(attachment: MimoAttachmentPayload, label: String) async {
        do {
            let res = try await MimoService.shared.askMimo(
                threadId: ChatThreadKind.mimo.dbThreadId(for: session.activeProfile),
                senderProfile: session.activeProfile,
                partnerDisplayName: partnerDisplayName,
                prompt: "Ekstrak dan simpan HANYA jadwal shift milik Soffie dari \(label) ini.",
                attachment: attachment,
                forceScheduleImport: true,
                skipPersist: true
            )
            if let tok = res.tokenUsage { todayTokenUsage = tok }
            if let s = try? await SupabaseService.shared.loadWorkShifts() { agendaCycle.workShifts = s }
            agendaCycle.syncDeviceSchedules()
            Haptics.success()
            let cnt = res.shiftsImportedCount ?? 0
            if cnt > 0 {
                session.showBanner(AppStrings.t("Mimo menyimpan \(cnt) hari shift Soffie ✓", en: "Mimo imported \(cnt) Soffie shifts ✓"))
            } else {
                session.showBanner(res.reply ?? AppStrings.t("Analisis jadwal selesai", en: "Schedule analyzed"))
            }
        } catch {
            Haptics.error()
            session.showBanner(AppStrings.t("Gagal import jadwal: \(error.localizedDescription)", en: "Schedule import failed"))
        }
    }

    func runMimoDream(force: Bool = true) async {
        guard !isDreaming else { return }
        isDreaming = true
        defer { isDreaming = false }
        do {
            let res = try await MimoService.shared.runDreaming(force: force)
            if let core = try? await SupabaseService.shared.loadMimoCoreMemory() {
                mimoCoreMemory = core
            }
            if let tok = try? await SupabaseService.shared.loadTodayTokenUsage(dateYMD: session.todayJakarta) {
                todayTokenUsage = tok
            }
            if force || (res.photoStoriesWritten ?? 0) > 0 {
                if let g = try? await SupabaseService.shared.loadGalleryMemories() {
                    coupleHub.applyGalleryMemories(g)
                }
                if let daily = try? await SupabaseService.shared.loadCoupleDaily() {
                    coupleHub.dailyCheckins = daily.logs
                }
            }
            if force {
                Haptics.success()
                session.showBanner(res.summary ?? AppStrings.t("Dreaming Mimo selesai ✓", en: "Mimo dreaming complete ✓"))
            }
        } catch {
            if force {
                Haptics.error()
                session.showBanner(AppStrings.t("Dreaming gagal dijalankan", en: "Dreaming failed"))
            }
        }
    }

    private func maybeTriggerDailyAutoDream() {
        guard !didCheckDailyDream else { return }
        didCheckDailyDream = true
        let lastDream = mimoCoreMemory?.lastDreamAt.flatMap(ChatMessageRecord.parseISO)
        let shouldRun = lastDream.map { Date().timeIntervalSince($0) > 20 * 3600 } ?? true
        guard shouldRun else { return }
        Task {
            await runMimoDream(force: false)
        }
    }

    func generateFloSyncToken() async {
        do {
            let res = try await MimoService.shared.createFloSyncToken()
            latestFloTokenResponse = res
            Haptics.success()
            session.showBanner(AppStrings.t("Token Flo Shortcuts siap disalin ✓", en: "Flo Shortcuts token ready ✓"))
        } catch {
            Haptics.error()
            session.showBanner(AppStrings.t("Gagal membuat token Flo", en: "Failed to generate Flo token"))
        }
    }

    func sendGiphySticker(thread: ChatThreadKind, sticker: GiphyStickerItem) async {
        let tid = thread.dbThreadId(for: session.activeProfile)
        let item = EphemeralChatItem(
            id: UUID().uuidString.lowercased(),
            threadId: tid,
            senderRole: session.activeProfile.rawValue,
            kind: .giphy,
            giphyUrl: sticker.url,
            giphyTitle: sticker.title,
            photoBase64: nil,
            caption: nil,
            ignoreByAI: true,
            savedToGallery: false,
            createdAt: ISO8601Cache.nowString()
        )
        appendAndBroadcastEphemeral(item)
        Haptics.tap()
        if thread == .partner {
            let sender = session.activeProfile
            Task {
                await PushNotifyService.shared.notifyPartner(
                    sender: sender,
                    title: sender.rawValue,
                    body: "✨ Mengirim stiker",
                    deepLink: "saverosoffie://chat?thread=partner",
                    group: "SaveroSoffie-Chat"
                )
            }
        }
    }

    func sendEphemeralPhoto(
        thread: ChatThreadKind,
        jpegData: Data,
        caption: String = "",
        profile: PhotoCompressionProfile = .standard
    ) async {
        let tid = thread.dbThreadId(for: session.activeProfile)
        let bundle = await Task.detached(priority: .userInitiated) {
            MediaCompressionEngine.preparePhoto(from: jpegData, profile: profile)
        }.value
        let compactData = bundle?.fullJPEG ?? Self.downscaleForMimoVision(jpegData, maxSide: 1600)
        recentVisionPhotoCache[tid] = (compactData, Date())
        Haptics.tap()

        let photoCap = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        let expiresIso = ISO8601Cache.string(from: Date().addingTimeInterval(72 * 3600))

        do {
            async let fullPathTask = SupabaseService.shared.uploadChatAttachment(
                data: compactData,
                fileExtension: "jpg",
                contentType: "image/jpeg"
            )
            var thumbPath: String? = nil
            if let thumbData = bundle?.thumbJPEG {
                thumbPath = try? await SupabaseService.shared.uploadChatAttachment(
                    data: thumbData,
                    fileExtension: "jpg",
                    contentType: "image/jpeg"
                )
            }
            let path = try await fullPathTask
            let inserted = try await SupabaseService.shared.sendChatMessage(
                threadId: tid,
                senderRole: session.activeProfile.rawValue,
                body: photoCap,
                kind: "photo",
                attachmentPath: path,
                attachmentName: "photo.jpg",
                attachmentMime: "image/jpeg",
                attachmentSize: compactData.count,
                thumbPath: thumbPath,
                thumbHash: bundle?.thumbHash,
                expiresAt: expiresIso
            )
            RemoteImageCache.shared.warmCache(
                fullData: compactData,
                fullURL: inserted.attachmentURL,
                thumbData: bundle?.thumbJPEG,
                thumbURL: inserted.thumbURL
            )
            appendPersistedMessage(inserted)
        } catch {
            let fallbackItem = EphemeralChatItem(
                id: UUID().uuidString.lowercased(),
                threadId: tid,
                senderRole: session.activeProfile.rawValue,
                kind: .localPhoto,
                giphyUrl: nil,
                giphyTitle: nil,
                photoBase64: compactData.base64EncodedString(),
                caption: photoCap.isEmpty ? nil : photoCap,
                ignoreByAI: false,
                savedToGallery: false,
                createdAt: ISO8601Cache.nowString()
            )
            appendAndBroadcastEphemeral(fallbackItem)
        }

        if thread == .partner {
            let sender = session.activeProfile
            Task {
                await PushNotifyService.shared.notifyPartner(
                    sender: sender,
                    title: sender.rawValue,
                    body: photoCap.isEmpty ? "📷 Mengirim foto" : "📷 \(photoCap)",
                    deepLink: "saverosoffie://chat?thread=partner",
                    group: "SaveroSoffie-Chat"
                )
            }
        }

        let lowerCap = photoCap.lowercased()
        let scheduleHint = lowerCap.contains("jadwal") || lowerCap.contains("shift") || lowerCap.contains("stase") || lowerCap.contains("dinas") || lowerCap.contains("roster")
        if thread == .mimo || lowerCap.contains("@mimo") || scheduleHint {
            let visionData = Self.downscaleForMimoVision(jpegData)
            let att = MimoAttachmentPayload(
                kind: "image",
                mimeType: "image/jpeg",
                fileName: "chat-photo.jpg",
                base64Data: visionData.base64EncodedString(),
                storagePath: nil,
                textContent: nil
            )
            let userPrompt = photoCap.isEmpty
                ? "Tolong lihat foto ini. Kalau ini jadwal shift/stase, ekstrak dan simpan HANYA bagian Soffie ya."
                : photoCap
            await askMimoAgent(
                threadId: tid,
                prompt: userPrompt,
                attachment: att,
                forceScheduleImport: scheduleHint
            )
        } else if thread == .partner {
            let capturedData = jpegData
            let capturedTid = tid
            let nearbyNow = locationMap.isCoupleNearbyNow
            let capText = photoCap
            Task { [weak self] in
                let scan = await OnDeviceScheduleDetector.scan(jpegData: capturedData)
                guard let self else { return }
                if scan.isLikelySchedule {
                    await self.promptUserAboutDetectedSchedulePhoto(threadId: capturedTid, jpegData: capturedData, scan: scan)
                } else if nearbyNow {
                    await self.locationMap.autoLogTogetherPhotoMemory(jpegData: capturedData, caption: capText)
                }
            }
        }
    }

    func resolvePendingScheduleChoice(thread: ChatThreadKind, choice: String) async {
        let lower = choice.lowercased()
        guard let photoData = pendingSchedulePhotoData else {
            dismissPendingSchedulePrompt()
            return
        }
        dismissPendingSchedulePrompt()

        if lower.contains("bukan") || lower.contains("not a") {
            Haptics.tap()
            return
        }

        let owner: ScheduleOwnerScope
        let kind: ScheduleImportKind
        if lower.contains("soffie") {
            owner = .soffie
            kind = .shift
        } else if lower.contains("savero") {
            owner = .savero
            kind = .kuliah
        } else {
            owner = .berdua
            kind = .berdua
        }

        let compact = Self.downscaleForMimoVision(photoData)
        let att = MimoAttachmentPayload(
            kind: "image",
            mimeType: "image/jpeg",
            fileName: "jadwal-chat.jpg",
            base64Data: compact.base64EncodedString(),
            storagePath: nil,
            textContent: nil
        )
        await importChatScheduleWithMimo(
            thread: thread,
            attachment: att,
            kind: kind,
            owner: owner,
            enableReminders: true,
            leadMinutes: 60,
            customNote: "",
            echoPhotoInChat: false
        )
    }

    func importChatScheduleWithMimo(
        thread: ChatThreadKind,
        attachment: MimoAttachmentPayload,
        kind: ScheduleImportKind,
        owner: ScheduleOwnerScope,
        enableReminders: Bool,
        leadMinutes: Int,
        customNote: String,
        echoPhotoInChat: Bool = true
    ) async {
        let tid = thread.dbThreadId(for: session.activeProfile)

        if echoPhotoInChat,
           attachment.kind == "image",
           let rawB64 = attachment.base64Data,
           let rawData = Data(base64Encoded: rawB64) {
            let bundle = await Task.detached(priority: .userInitiated) {
                MediaCompressionEngine.preparePhoto(from: rawData, profile: .standard)
            }.value
            let previewData = bundle?.fullJPEG ?? Self.downscaleForMimoVision(rawData, maxSide: 1400)
            let capLabel = "\(kind.shortLabel) · \(owner.rawValue)"
            let expiresIso = ISO8601Cache.string(from: Date().addingTimeInterval(72 * 3600))
            let thumbPath: String? = if let td = bundle?.thumbJPEG {
                try? await SupabaseService.shared.uploadChatAttachment(data: td, fileExtension: "jpg", contentType: "image/jpeg")
            } else { nil }
            if let path = try? await SupabaseService.shared.uploadChatAttachment(data: previewData, fileExtension: "jpg", contentType: "image/jpeg"),
               let inserted = try? await SupabaseService.shared.sendChatMessage(
                    threadId: tid,
                    senderRole: session.activeProfile.rawValue,
                    body: capLabel,
                    kind: "photo",
                    attachmentPath: path,
                    attachmentName: "jadwal.jpg",
                    attachmentMime: "image/jpeg",
                    attachmentSize: previewData.count,
                    thumbPath: thumbPath,
                    thumbHash: bundle?.thumbHash,
                    expiresAt: expiresIso
               ) {
                RemoteImageCache.shared.warmCache(
                    fullData: previewData,
                    fullURL: inserted.attachmentURL,
                    thumbData: bundle?.thumbJPEG,
                    thumbURL: inserted.thumbURL
                )
                appendPersistedMessage(inserted)
            }
            if thread == .partner {
                let sender = session.activeProfile
                Task {
                    await PushNotifyService.shared.notifyPartner(
                        sender: sender,
                        title: sender.rawValue,
                        body: "📅 Mengirim \(capLabel)",
                        deepLink: "saverosoffie://chat?thread=partner",
                        group: "SaveroSoffie-Chat"
                    )
                }
            }
        }

        let noteSegment = customNote.isEmpty ? "" : " Catatan: \(customNote)."
        let reminderSegment = enableReminders
            ? "Pasang pengingat otomatis \(leadMinutes) menit sebelum tiap jadwal mulai."
            : "Jangan pasang pengingat."
        let toolInstruction: String
        if owner == .soffie && kind == .shift {
            toolInstruction = "Ini adalah \(kind.rawValue) khusus untuk Soffie. Ekstrak HANYA baris milik Soffie, simpan dengan `shift_manage(action: \"import_soffie_schedule\")`, lalu balas 1-2 kalimat pendek hangat saja tanpa tabel markdown karena Kartu Jadwal rapi sudah tampil di bawah. \(reminderSegment)\(noteSegment)"
        } else {
            toolInstruction = "Ini adalah \(kind.rawValue) untuk \(owner.rawValue). Ekstrak daftar jadwalnya secara rapi dan panggil `reminder_schedule(action: \"create_schedule_batch\")` (target_profile: \"\(owner.rawValue)\"), lalu balas 1-2 kalimat pendek hangat tanpa tabel markdown. \(reminderSegment)\(noteSegment)"
        }

        await askMimoAgent(
            threadId: tid,
            prompt: toolInstruction,
            attachment: attachment,
            forceScheduleImport: owner == .soffie && kind == .shift,
            enableReminders: enableReminders,
            reminderLeadMinutes: leadMinutes
        )
    }

    func saveEditedShiftSchedule(
        sourceMessage: ChatMessageRecord,
        title: String,
        note: String,
        entries: [EditableScheduleShiftRow],
        deletedDates: [String]
    ) async {
        let sorted = entries.sorted { $0.shiftDate < $1.shiftDate }
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanNote = note.trimmingCharacters(in: .whitespacesAndNewlines)

        do {
            for delDate in deletedDates {
                try? await SupabaseService.shared.deleteWorkShift(profile: .soffie, shiftDate: delDate)
            }
            for item in sorted {
                _ = try await SupabaseService.shared.saveWorkShift(
                    profile: .soffie,
                    shiftDate: item.shiftDate,
                    shiftCode: item.shiftCode,
                    startTime: item.startTime.isEmpty ? nil : item.startTime,
                    endTime: item.endTime.isEmpty ? nil : item.endTime,
                    notes: cleanNote.isEmpty ? nil : cleanNote,
                    rotationLabel: cleanTitle.isEmpty ? nil : cleanTitle
                )
            }
            if let reloaded = try? await SupabaseService.shared.loadWorkShifts() {
                agendaCycle.workShifts = reloaded
            }

            var lines = sorted.map { item -> String in
                let shortDate = Self.shortIndonesianDate(item.shiftDate)
                let label = Self.prettyShiftName(item.shiftCode)
                let timePart = (!item.startTime.isEmpty && !item.endTime.isEmpty && item.shiftCode != "libur" && item.shiftCode != "lepas_jaga")
                    ? " · \(item.startTime)–\(item.endTime)"
                    : ""
                return "\(shortDate)|\(label)\(timePart)"
            }
            if !cleanNote.isEmpty {
                lines.append("NOTE|\(cleanNote)")
            }

            let firstDate = sorted.first?.shiftDate ?? ""
            let lastDate = sorted.last?.shiftDate ?? ""
            let updatedCard = ChatRichCard(
                kind: "schedule",
                kickerLeft: "Jadwal Soffie · \(sorted.count) hari",
                kickerRight: sourceMessage.cardJson?.kickerRight ?? "Diperbarui ✓",
                title: cleanTitle.isEmpty ? (sourceMessage.cardJson?.title ?? "Jadwal Shift Soffie") : cleanTitle,
                subtitle: lines.joined(separator: "\n"),
                actionLabel: "Buka Agenda",
                actionTarget: (!firstDate.isEmpty && !lastDate.isEmpty) ? "agenda|\(firstDate)|\(lastDate)" : "agenda",
                actionURL: nil
            )

            mutateLocalMessage(threadId: sourceMessage.threadId, messageId: sourceMessage.id) { msg in
                msg.cardJson = updatedCard
            }
            try await SupabaseService.shared.updateMessageCard(messageId: sourceMessage.id, card: updatedCard)

            agendaCycle.syncDeviceSchedules()
            Haptics.success()
            session.showBanner(AppStrings.t("Jadwal diperbarui & tersinkron ✓", en: "Schedule updated & synced ✓"))
        } catch {
            Haptics.error()
            session.showBanner(AppStrings.t("Gagal menyimpan perubahan jadwal", en: "Failed to save schedule changes"))
        }
    }

    func saveEditedGenericSchedule(
        sourceMessage: ChatMessageRecord,
        title: String,
        note: String,
        rows: [EditableGenericScheduleRow]
    ) async {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        var lines = rows
            .map { ($0.dateLabel.trimmingCharacters(in: .whitespacesAndNewlines), $0.detail.trimmingCharacters(in: .whitespacesAndNewlines)) }
            .filter { !$0.0.isEmpty || !$0.1.isEmpty }
            .map { left, right in left.isEmpty ? right : "\(left)|\(right)" }
        if !cleanNote.isEmpty {
            lines.append("NOTE|\(cleanNote)")
        }
        guard !lines.isEmpty else { return }

        let oldKicker = sourceMessage.cardJson?.kickerLeft ?? "Jadwal"
        let prefix = oldKicker.components(separatedBy: "·").first?.trimmingCharacters(in: .whitespaces) ?? "Jadwal"
        let updatedCard = ChatRichCard(
            kind: "schedule",
            kickerLeft: "\(prefix) · \(rows.count) item",
            kickerRight: sourceMessage.cardJson?.kickerRight ?? "Diperbarui ✓",
            title: cleanTitle.isEmpty ? (sourceMessage.cardJson?.title ?? "Jadwal") : cleanTitle,
            subtitle: lines.joined(separator: "\n"),
            actionLabel: "Buka Agenda",
            actionTarget: "agenda",
            actionURL: nil
        )
        mutateLocalMessage(threadId: sourceMessage.threadId, messageId: sourceMessage.id) { msg in
            msg.cardJson = updatedCard
        }
        do {
            try await SupabaseService.shared.updateMessageCard(messageId: sourceMessage.id, card: updatedCard)
            Haptics.success()
            session.showBanner(AppStrings.t("Kartu jadwal diperbarui ✓", en: "Schedule card updated ✓"))
        } catch {
            Haptics.error()
            session.showBanner(AppStrings.t("Gagal memperbarui jadwal", en: "Failed to update schedule"))
        }
    }

    func promoteEphemeralPhotoToGallery(_ item: EphemeralChatItem) async {
        guard let b64 = item.photoBase64, let data = Data(base64Encoded: b64) else { return }
        do {
            let saved = try await SupabaseService.shared.promoteChatPhotoToGallery(
                jpegData: data,
                caption: item.caption ?? AppStrings.t("Momen dari Chat", en: "Chat Memory"),
                locationLabel: SmartLocationEngine.shared.currentAreaLabel,
                savedBy: session.activeProfile
            )
            coupleHub.galleryMemories.insert(saved, at: 0)
            if var list = ephemeralItems[item.threadId],
               let idx = list.firstIndex(where: { $0.id == item.id }) {
                list[idx].savedToGallery = true
                ephemeralItems[item.threadId] = list
            }
            Haptics.success()
            SoundEngine.shared.playSuccess()
            session.showBanner(AppStrings.t("Tersimpan di Galeri", en: "Saved to Gallery"))
        } catch {
            Haptics.error()
            session.showBanner(AppStrings.t("Gagal menyimpan memori", en: "Failed to save memory"))
        }
    }

    // MARK: - Private Chat Helpers

    private func mutateLocalMessage(threadId: String, messageId: String, edit: (inout ChatMessageRecord) -> Void) {
        guard var list = chatMessages[threadId],
              let idx = list.firstIndex(where: { $0.id == messageId }) else { return }
        edit(&list[idx])
        chatMessages[threadId] = list
    }

    private func appendAndBroadcastEphemeral(_ item: EphemeralChatItem) {
        var list = ephemeralItems[item.threadId] ?? []
        list.append(item)
        if list.count > 40 { list.removeFirst(list.count - 40) }
        ephemeralItems[item.threadId] = list
        onBroadcastEphemeral?(item)
    }

    private func scheduleLocalNotification(id: String, title: String, body: String, fireDate: Date) {
        Task { @MainActor in
            let center = UNUserNotificationCenter.current()
            let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        }
    }

    private func shouldEvaluateSmartOtw(for lowered: String) -> Bool {
        if let askedAt = pendingOtwAskedAt,
           pendingOtwContext != nil,
           Date().timeIntervalSince(askedAt) <= 300 {
            return true
        }
        if pendingOtwContext != nil {
            pendingOtwContext = nil
            pendingOtwAskedAt = nil
            pendingOtwChoices = []
        }

        let nonTravelIdioms = [
            "otw tidur", "otw mimpi", "otw mandi", "otw makan", "otw belajar",
            "otw nangis", "otw bobo", "otw rebahan", "otw kaya", "otw sukses", "otw nikah"
        ]
        if nonTravelIdioms.contains(where: { lowered.contains($0) }) {
            return false
        }

        let travelTriggers = [
            "otw", "on the way", "meluncur", "berangkat", "di jalan", "dijalan",
            "pulang", "balik kos", "balik rumah", "jemput", "menuju",
            "ke kafe", "ke cafe", "ke gym", "ke kos", "ke rumah", "ke mall", "ke kampus"
        ]
        return travelTriggers.contains(where: { lowered.contains($0) })
    }

    private func handleSmartOtwFromChat(threadId: String, text: String) async {
        let senderLoc = SmartLocationEngine.shared.currentLocation
            ?? locationMap.liveLocations[session.activeProfile].map { CLLocation(latitude: $0.lat, longitude: $0.lng) }
        let activePending = (pendingOtwAskedAt.map { Date().timeIntervalSince($0) <= 300 } ?? false) ? pendingOtwContext : nil

        do {
            let res = try await MimoService.shared.resolveOtwContext(
                threadId: threadId,
                senderProfile: session.activeProfile,
                partnerDisplayName: partnerDisplayName,
                messageText: text,
                pendingOtwContext: activePending,
                senderLat: senderLoc?.coordinate.latitude,
                senderLng: senderLoc?.coordinate.longitude,
                senderSpeedMps: senderLoc.map { max(0, $0.speed) }
            )

            switch res.status {
            case "resolved":
                pendingOtwContext = nil
                pendingOtwAskedAt = nil
                pendingOtwChoices = []

                guard let destLat = res.lat,
                      let destLng = res.lng,
                      let destLabel = res.destinationLabel,
                      !destLabel.isEmpty else { return }

                let destCoord = CLLocationCoordinate2D(latitude: destLat, longitude: destLng)
                let originCoord = senderLoc?.coordinate ?? CLLocationCoordinate2D(latitude: -7.0505, longitude: 110.3910)

                if let route = await SmartLocationEngine.shared.computeRoadRoute(
                    for: session.activeProfile,
                    from: originCoord,
                    to: destCoord,
                    destinationLabel: destLabel,
                    force: true
                ) {
                    SmartLocationEngine.shared.setActiveOtwDestination(
                        label: destLabel,
                        coordinate: destCoord,
                        etaMinutes: route.etaMinutes
                    )

                    let distStr = SmartLocationEngine.formatDistanceKm(route.distanceMeters)
                    let card = ChatRichCard(
                        kind: "route",
                        kickerLeft: AppStrings.t("Rute Langsung", en: "Live Route"),
                        kickerRight: "\(route.etaMinutes) \(AppStrings.t("mnt", en: "min"))",
                        title: "OTW \(destLabel) · \(distStr)",
                        subtitle: res.address ?? AppStrings.t("Garis rute aktif di Peta berdua", en: "Live route active on both maps"),
                        actionLabel: AppStrings.t("Buka Peta", en: "Open Map"),
                        actionTarget: "peta",
                        actionURL: nil
                    )
                    let body = AppStrings.t(
                        "\(session.activeProfile.rawValue) menuju \(destLabel) (\(distStr), sekitar \(route.etaMinutes) menit)",
                        en: "\(session.activeProfile.rawValue) heading to \(destLabel) (\(distStr), ~\(route.etaMinutes) min)"
                    )
                    if let reply = try? await SupabaseService.shared.sendChatMessage(
                        threadId: threadId,
                        senderRole: "Mimo",
                        body: body,
                        thoughtSummary: "Smart OTW · \(destLabel)",
                        card: card,
                        kind: "card"
                    ) {
                        appendPersistedMessage(reply)
                    }
                }

            case "needs_clarification":
                let q = (res.questionText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let finalQ = q.isEmpty ? AppStrings.t("OTW ke mana nih?", en: "Heading where?") : q
                pendingOtwContext = "\(text) | \(finalQ)"
                pendingOtwAskedAt = Date()
                pendingOtwChoices = res.suggestedChoices ?? []

                if let reply = try? await SupabaseService.shared.sendChatMessage(
                    threadId: threadId,
                    senderRole: "Mimo",
                    body: finalQ,
                    thoughtSummary: "Tanya tujuan OTW"
                ) {
                    appendPersistedMessage(reply)
                }

            default:
                if activePending != nil {
                    pendingOtwContext = nil
                    pendingOtwAskedAt = nil
                    pendingOtwChoices = []
                }
            }
        } catch {
            // Silent graceful fallback on transient network issues
        }
    }

    private func promptUserAboutDetectedSchedulePhoto(
        threadId: String,
        jpegData: Data,
        scan: OnDeviceScheduleScanResult
    ) async {
        pendingScheduleThreadId = threadId
        pendingSchedulePhotoData = jpegData
        pendingScheduleAskedAt = Date()
        pendingScheduleChoices = [
            AppStrings.t("Shift Soffie + Pengingat", en: "Soffie Shift + Reminders"),
            AppStrings.t("Jadwal Savero + Pengingat", en: "Savero Schedule + Reminders"),
            AppStrings.t("Jadwal Berdua + Pengingat", en: "Couple Plan + Reminders"),
            AppStrings.t("Bukan jadwal", en: "Not a schedule")
        ]

        let q = AppStrings.t(
            "Ini foto \(scan.suggestedKind.lowercased()) ya? Buat siapa nih — mau sekalian Mimo rapikan jadi jadwal di chat + pasang pengingat?",
            en: "Looks like a \(scan.suggestedKind.lowercased()) photo! Who is it for — want Mimo to organize it into a neat schedule card with reminders?"
        )
        if let msg = try? await SupabaseService.shared.sendChatMessage(
            threadId: threadId,
            senderRole: "Mimo",
            body: q,
            thoughtSummary: "Deteksi Jadwal (On-Device)"
        ) {
            appendPersistedMessage(msg)
        }
    }

    private func recentEphemeralPhotoAttachment(for threadId: String, prompt: String) -> MimoAttachmentPayload? {
        let lowered = prompt.lowercased()
        let explicitRef = ["foto", "gambar", "photo", "image", "pic", "jadwal", "shift", "stase", "dinas", "roster", "lihat", "baca", "catat", "cek ini", "di atas", "diatas", "tadi", "ini"].contains { lowered.contains($0) }
        let onlyMention = lowered.replacingOccurrences(of: "@mimo", with: "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        if let cached = recentVisionPhotoCache[threadId] {
            let age = Date().timeIntervalSince(cached.at)
            if age <= 300 && (age <= 120 || explicitRef || onlyMention) {
                return MimoAttachmentPayload(
                    kind: "image",
                    mimeType: "image/jpeg",
                    fileName: "recent-chat-photo.jpg",
                    base64Data: cached.data.base64EncodedString(),
                    storagePath: nil,
                    textContent: nil
                )
            }
        }

        guard let list = ephemeralItems[threadId], !list.isEmpty else { return nil }
        guard let latestPhoto = list.last(where: { $0.kind == .localPhoto && !$0.ignoreByAI && ($0.photoBase64?.isEmpty == false) }) else {
            return nil
        }
        let age = Date().timeIntervalSince(latestPhoto.createdDate)
        guard age <= 300 else { return nil }
        guard age <= 120 || explicitRef || onlyMention else { return nil }

        guard let rawB64 = latestPhoto.photoBase64, let rawData = Data(base64Encoded: rawB64) else { return nil }
        let compact = Self.downscaleForMimoVision(rawData)
        return MimoAttachmentPayload(
            kind: "image",
            mimeType: "image/jpeg",
            fileName: "recent-chat-photo.jpg",
            base64Data: compact.base64EncodedString(),
            storagePath: nil,
            textContent: nil
        )
    }

    // MARK: - Synced Custom Stickers (Couple-Wide)

    func loadCustomStickersIfNeeded(force: Bool = false) async {
        guard force || !didLoadCustomStickers else { return }
        if let rows = try? await SupabaseService.shared.loadCustomStickers() {
            customStickers = rows
            didLoadCustomStickers = true
        }
    }

    func uploadAndAddCustomSticker(_ asset: PreparedStickerAsset) async -> Bool {
        do {
            let saved = try await SupabaseService.shared.uploadCustomSticker(
                asset: asset,
                createdBy: session.activeProfile
            )
            customStickers.insert(saved, at: 0)
            didLoadCustomStickers = true
            return true
        } catch {
            return false
        }
    }

    func deleteCustomSticker(_ sticker: CustomStickerRecord) async {
        do {
            try await SupabaseService.shared.deleteCustomSticker(sticker)
            customStickers.removeAll { $0.id == sticker.id }
            Haptics.tap()
        } catch {
            session.showBanner(AppStrings.t("Gagal menghapus stiker", en: "Failed to delete sticker"))
        }
    }

    func addGiphyToFavorites(_ sticker: GiphyStickerItem) async {
        if let existing = customStickers.first(where: { $0.publicUrl == sticker.url }) {
            if !existing.effectiveIsFavorite {
                await updateCustomSticker(
                    existing,
                    title: existing.title,
                    packName: existing.packName,
                    emoji: existing.emoji,
                    isFavorite: true
                )
            }
            Haptics.success()
            session.showBanner(AppStrings.t("Sudah ada di Favorit", en: "Saved to Favorites"))
            return
        }
        do {
            let saved = try await SupabaseService.shared.saveExternalUrlSticker(
                url: sticker.url,
                title: sticker.title.isEmpty ? "GIF Favorit" : sticker.title,
                packName: "Favorit GIPHY",
                emoji: "⭐",
                isFavorite: true,
                createdBy: session.activeProfile
            )
            customStickers.insert(saved, at: 0)
            didLoadCustomStickers = true
            Haptics.success()
            session.showBanner(AppStrings.t("Disimpan ke Stiker Favorit", en: "Added to Favorite Stickers"))
        } catch {
            Haptics.error()
            session.showBanner(AppStrings.t("Gagal menyimpan ke favorit", en: "Failed to save favorite"))
        }
    }

    func sendGiphyAsSticker(thread: ChatThreadKind, sticker: GiphyStickerItem, replyTo: ChatMessageRecord? = nil) async {
        let tid = thread.dbThreadId(for: session.activeProfile)
        Haptics.tap()
        do {
            let saved = try await SupabaseService.shared.sendStickerChatMessage(
                threadId: tid,
                senderRole: session.activeProfile.rawValue,
                stickerUrl: sticker.url,
                title: sticker.title.isEmpty ? "Stiker" : sticker.title,
                mimeType: "image/gif",
                replyTo: replyTo
            )
            appendPersistedMessage(saved)
            if thread == .partner {
                let sender = session.activeProfile
                Task {
                    await PushNotifyService.shared.notifyPartner(
                        sender: sender,
                        title: sender.rawValue,
                        body: "Mengirim stiker",
                        deepLink: "saverosoffie://chat?thread=partner",
                        group: "SaveroSoffie-Chat"
                    )
                }
            }
        } catch {
            session.showBanner(AppStrings.t("Stiker gagal terkirim", en: "Failed to send sticker"))
        }
    }

    func updateCustomSticker(
        _ sticker: CustomStickerRecord,
        title: String,
        packName: String,
        emoji: String,
        isFavorite: Bool
    ) async {
        do {
            let updated = try await SupabaseService.shared.updateCustomSticker(
                id: sticker.id,
                title: title,
                packName: packName,
                emoji: emoji,
                isFavorite: isFavorite,
                sortOrder: sticker.effectiveSortOrder
            )
            if let idx = customStickers.firstIndex(where: { $0.id == sticker.id }) {
                customStickers[idx] = updated
            }
            Haptics.success()
        } catch {
            Haptics.error()
            session.showBanner(AppStrings.t("Gagal mengubah stiker", en: "Failed to update sticker"))
        }
    }

    func moveCustomStickerToTop(_ sticker: CustomStickerRecord) async {
        let topOrder = max(
            Int(Date().timeIntervalSince1970),
            (customStickers.map(\.effectiveSortOrder).max() ?? 0) + 1
        )
        do {
            let updated = try await SupabaseService.shared.updateCustomSticker(
                id: sticker.id,
                title: sticker.title,
                packName: sticker.packName,
                emoji: sticker.emoji,
                isFavorite: sticker.effectiveIsFavorite,
                sortOrder: topOrder
            )
            customStickers.removeAll { $0.id == sticker.id }
            customStickers.insert(updated, at: 0)
            Haptics.success()
        } catch {
            Haptics.error()
            session.showBanner(AppStrings.t("Gagal memindahkan urutan stiker", en: "Failed to reorder sticker"))
        }
    }

    func sendCustomSticker(thread: ChatThreadKind, sticker: CustomStickerRecord, replyTo: ChatMessageRecord? = nil) async {
        let tid = thread.dbThreadId(for: session.activeProfile)
        Haptics.tap()
        do {
            let saved = try await SupabaseService.shared.sendStickerChatMessage(
                threadId: tid,
                senderRole: session.activeProfile.rawValue,
                stickerUrl: sticker.publicUrl,
                title: sticker.title,
                mimeType: sticker.mimeType,
                replyTo: replyTo
            )
            appendPersistedMessage(saved)
            if thread == .partner {
                let sender = session.activeProfile
                Task {
                    await PushNotifyService.shared.notifyPartner(
                        sender: sender,
                        title: sender.rawValue,
                        body: "Mengirim stiker",
                        deepLink: "saverosoffie://chat?thread=partner",
                        group: "SaveroSoffie-Chat"
                    )
                }
            }
        } catch {
            session.showBanner(AppStrings.t("Stiker gagal terkirim", en: "Failed to send sticker"))
        }
    }

    // MARK: - Telegram-Style 0-AI-Token Slash Commands (Built-in + Fully Customizable Synced!)

    static let builtInSlashCommands: [SlashCommandMenuItem] = [
        SlashCommandMenuItem(
            id: "builtin-streak",
            command: "streak",
            title: AppStrings.t("Cek Streak", en: "Streak Status"),
            subtitle: AppStrings.t("Status Instant, Isi Hati & ping pasangan", en: "Instant, Fill Heart status & partner ping"),
            iconName: "flame",
            isBuiltIn: true,
            acceptsArgument: false,
            customRecord: nil
        ),
        SlashCommandMenuItem(
            id: "builtin-heart",
            command: "heart",
            title: AppStrings.t("Isi Hati", en: "Fill Heart"),
            subtitle: AppStrings.t("Progres hati hari ini & tombol isi", en: "Today's heart progress & quick jump"),
            iconName: "heart",
            isBuiltIn: true,
            acceptsArgument: false,
            customRecord: nil
        ),
        SlashCommandMenuItem(
            id: "builtin-bioskop",
            command: "bioskop",
            title: AppStrings.t("Jadwal Bioskop", en: "Cinema Showtimes"),
            subtitle: AppStrings.t("Buka panel jadwal 16 studio Semarang", en: "Open live Semarang showtimes tray"),
            iconName: "film",
            isBuiltIn: true,
            acceptsArgument: false,
            customRecord: nil
        ),
        SlashCommandMenuItem(
            id: "builtin-nonton",
            command: "nonton",
            title: AppStrings.t("Nonton & Riwayat", en: "Watch & History"),
            subtitle: AppStrings.t("Cari film/serial/anime, lihat riwayat & nonton bareng", en: "Search movies/series/anime, history & watch together"),
            iconName: "play.tv.fill",
            isBuiltIn: true,
            acceptsArgument: false,
            customRecord: nil
        ),
        SlashCommandMenuItem(
            id: "builtin-shift",
            command: "shift",
            title: AppStrings.t("Shift Soffie", en: "Soffie's Shifts"),
            subtitle: AppStrings.t("Jadwal dinas 7 hari ke depan", en: "Upcoming 7-day shift schedule"),
            iconName: "calendar",
            isBuiltIn: true,
            acceptsArgument: false,
            customRecord: nil
        ),
        SlashCommandMenuItem(
            id: "builtin-posisi",
            command: "posisi",
            title: AppStrings.t("Posisi & Jarak", en: "Live Location"),
            subtitle: AppStrings.t("Area, baterai & jarak saat ini", en: "Current area, battery & distance"),
            iconName: "location",
            isBuiltIn: true,
            acceptsArgument: false,
            customRecord: nil
        ),
        SlashCommandMenuItem(
            id: "builtin-wishlist",
            command: "wishlist",
            title: AppStrings.t("Wishlist Tempat", en: "Place Wishlist"),
            subtitle: AppStrings.t("Daftar tujuan yang belum dikunjungi", en: "Unvisited places list"),
            iconName: "star",
            isBuiltIn: true,
            acceptsArgument: false,
            customRecord: nil
        )
    ]

    var allSlashCommandMenuItems: [SlashCommandMenuItem] {
        let customItems = customSlashCommands.map { rec in
            SlashCommandMenuItem(
                id: "custom-\(rec.id)",
                command: rec.command,
                title: rec.title,
                subtitle: rec.description.isEmpty ? rec.messageTemplate : rec.description,
                iconName: rec.iconName,
                isBuiltIn: false,
                acceptsArgument: false,
                customRecord: rec
            )
        }
        return Self.builtInSlashCommands + customItems
    }

    func loadSlashCommandsIfNeeded(force: Bool = false) async {
        guard force || !didLoadSlashCommands else { return }
        if let rows = try? await SupabaseService.shared.loadSlashCommands() {
            customSlashCommands = rows
            didLoadSlashCommands = true
        }
    }

    func saveCustomSlashCommand(
        command: String,
        title: String,
        description: String,
        iconName: String,
        actionKind: String,
        messageTemplate: String,
        targetRoute: String?,
        sendPush: Bool
    ) async -> Bool {
        do {
            let saved = try await SupabaseService.shared.upsertSlashCommand(
                command: command,
                title: title,
                description: description,
                iconName: iconName,
                actionKind: actionKind,
                messageTemplate: messageTemplate,
                targetRoute: targetRoute,
                sendPush: sendPush,
                createdBy: session.activeProfile
            )
            if let idx = customSlashCommands.firstIndex(where: { $0.id == saved.id || $0.command == saved.command }) {
                customSlashCommands[idx] = saved
            } else {
                customSlashCommands.append(saved)
                customSlashCommands.sort { $0.command < $1.command }
            }
            didLoadSlashCommands = true
            Haptics.success()
            return true
        } catch {
            Haptics.error()
            session.showBanner(AppStrings.t("Gagal menyimpan command", en: "Failed to save command"))
            return false
        }
    }

    func deleteCustomSlashCommand(_ item: ChatSlashCommandRecord) async {
        do {
            try await SupabaseService.shared.deleteSlashCommand(id: item.id)
            customSlashCommands.removeAll { $0.id == item.id }
            Haptics.tap()
        } catch {
            session.showBanner(AppStrings.t("Gagal menghapus command", en: "Failed to delete command"))
        }
    }

    private func isKnownSlashCommand(_ cmd: String) -> Bool {
        if Self.builtInSlashCommands.contains(where: { $0.command == cmd }) { return true }
        return customSlashCommands.contains(where: { $0.command == cmd })
    }

    /// Replaces previous active slash reminder cards (`slash:streak`, `slash:heart`, etc.) so chat never stacks duplicates.
    private func replacePreviousSlashCards(threadId: String, marker: String) async {
        let stale = (chatMessages[threadId] ?? []).filter {
            !$0.isDeletedForEveryone && $0.thoughtSummary == marker
        }
        guard !stale.isEmpty else { return }
        for old in stale {
            mutateLocalMessage(threadId: threadId, messageId: old.id) { msg in
                msg.deletedForEveryone = true
                msg.body = ""
                msg.isPinned = false
            }
            try? await SupabaseService.shared.markMessageDeletedForEveryone(messageId: old.id)
        }
    }

    func dismissSlashCard(_ message: ChatMessageRecord) async {
        if message.senderRole == session.activeProfile.rawValue || message.senderRole == "Mimo" {
            mutateLocalMessage(threadId: message.threadId, messageId: message.id) { msg in
                msg.deletedForEveryone = true
                msg.body = ""
                msg.isPinned = false
            }
            Haptics.tap()
            try? await SupabaseService.shared.markMessageDeletedForEveryone(messageId: message.id)
        } else {
            await deleteMessageForMe(message)
        }
    }

    func shareSingleCinemaMovie(thread: ChatThreadKind, movie: CinemaCardMovie) async {
        let tid = thread.dbThreadId(for: session.activeProfile)
        let sender = session.activeProfile
        let today = session.todayJakarta
        let studioCount = movie.showtimes.count
        let card = ChatRichCard(
            kind: "cinema",
            kickerLeft: "Bioskop Semarang · \(String(today.dropFirst(5)))",
            kickerRight: studioCount > 0 ? "\(studioCount) studio" : "TIX ID",
            title: movie.title,
            subtitle: "MOVIE|\(movie.title)|\(movie.details)|\(movie.inWatchlist ? "WATCHLIST" : "")",
            actionLabel: AppStrings.t("Lihat Kursi & Beli", en: "Seats & Tickets"),
            actionTarget: "tixid_web",
            actionURL: movie.resolvedTixWebURL?.absoluteString,
            cinemaMovies: [movie]
        )
        if let saved = try? await SupabaseService.shared.sendChatMessage(
            threadId: tid,
            senderRole: sender.rawValue,
            body: "Film · \(movie.title)",
            thoughtSummary: "slash:share_movie",
            card: card,
            kind: "card"
        ) {
            appendPersistedMessage(saved)
            Haptics.success()
            if thread == .partner {
                Task {
                    await PushNotifyService.shared.notifyPartner(
                        sender: sender,
                        title: sender.rawValue,
                        body: "Mengajak cek film \(movie.title)",
                        deepLink: "saverosoffie://chat",
                        group: "SaveroSoffie-Chat"
                    )
                }
            }
        }
    }

    func shareWishlistPlace(thread: ChatThreadKind, place: WishlistPlace) async {
        let tid = thread.dbThreadId(for: session.activeProfile)
        let sender = session.activeProfile
        let card = ChatRichCard(
            kind: "wishlist",
            kickerLeft: "Wishlist",
            kickerRight: place.area,
            title: place.name,
            subtitle: place.notes?.isEmpty == false ? (place.notes ?? place.area) : "Tujuan wishlist berdua di \(place.area)",
            actionLabel: AppStrings.t("Buka Wishlist", en: "Open Wishlist"),
            actionTarget: "wishlist",
            actionURL: nil
        )
        if let saved = try? await SupabaseService.shared.sendChatMessage(
            threadId: tid,
            senderRole: sender.rawValue,
            body: "Wishlist · \(place.name)",
            thoughtSummary: "slash:share_place",
            card: card,
            kind: "card"
        ) {
            appendPersistedMessage(saved)
            Haptics.success()
        }
    }

    func shareShiftSummary(thread: ChatThreadKind) async {
        await executeSlashCommand(thread: thread, command: "shift", argument: "", rawText: "/shift", replyTo: nil)
    }

    func sharePosisiSummary(thread: ChatThreadKind) async {
        await executeSlashCommand(thread: thread, command: "posisi", argument: "", rawText: "/posisi", replyTo: nil)
    }

    private func executeSlashCommand(
        thread: ChatThreadKind,
        command: String,
        argument: String,
        rawText: String,
        replyTo: ChatMessageRecord?
    ) async {
        let tid = thread.dbThreadId(for: session.activeProfile)
        let sender = session.activeProfile
        let today = session.todayJakarta

        switch command {
        case "streak":
            let sInstant = coupleHub.dailyCheckins.contains { $0.profile == .savero && $0.logDate == today }
            let fInstant = coupleHub.dailyCheckins.contains { $0.profile == .soffie && $0.logDate == today }
            let sHeart = Int(round(coupleHub.heartProgress[.savero] ?? 0))
            let fHeart = Int(round(coupleHub.heartProgress[.soffie] ?? 0))
            let streakCount = coupleHub.streakDays

            let sStatus = "Savero · Instant \(sInstant ? "sudah" : "belum") · Hati \(sHeart)%"
            let fStatus = "Soffie · Instant \(fInstant ? "sudah" : "belum") · Hati \(fHeart)%"
            let allDone = sInstant && fInstant && sHeart >= 100 && fHeart >= 100

            let card = ChatRichCard(
                kind: "streak",
                kickerLeft: "Streak",
                kickerRight: "\(streakCount) hari",
                title: allDone ? "Streak hari ini aman" : "Lengkapi streak hari ini",
                subtitle: "\(sStatus)\n\(fStatus)",
                actionLabel: allDone ? "Buka Kita" : "Lengkapi Sekarang",
                actionTarget: "kita",
                actionURL: nil
            )

            await replacePreviousSlashCards(threadId: tid, marker: "slash:streak")
            if let saved = try? await SupabaseService.shared.sendChatMessage(
                threadId: tid,
                senderRole: sender.rawValue,
                body: "Streak \(streakCount) hari · Savero \(sHeart)%, Soffie \(fHeart)%",
                thoughtSummary: "slash:streak",
                card: card,
                kind: "card",
                replyTo: replyTo
            ) {
                appendPersistedMessage(saved)
            }
            if thread == .partner && !allDone {
                Task {
                    await PushNotifyService.shared.notifyPartner(
                        sender: sender,
                        title: "Pengingat Streak · \(streakCount) hari",
                        body: "\(sender.rawValue) mengingatkan Instant & Isi Hati hari ini",
                        deepLink: "saverosoffie://kita",
                        group: "SaveroSoffie-Streak"
                    )
                }
            }

        case "heart":
            let sHeart = Int(round(coupleHub.heartProgress[.savero] ?? 0))
            let fHeart = Int(round(coupleHub.heartProgress[.soffie] ?? 0))

            let card = ChatRichCard(
                kind: "heart",
                kickerLeft: "Isi Hati",
                kickerRight: "\(min(sHeart, fHeart))%",
                title: min(sHeart, fHeart) >= 100 ? "Hati hari ini penuh" : "Progres hati hari ini",
                subtitle: "Savero · \(sHeart)%\nSoffie · \(fHeart)%",
                actionLabel: "Buka Kita",
                actionTarget: "fill_heart",
                actionURL: nil
            )

            await replacePreviousSlashCards(threadId: tid, marker: "slash:heart")
            if let saved = try? await SupabaseService.shared.sendChatMessage(
                threadId: tid,
                senderRole: sender.rawValue,
                body: "Isi Hati · Savero \(sHeart)%, Soffie \(fHeart)%",
                thoughtSummary: "slash:heart",
                card: card,
                kind: "card",
                replyTo: replyTo
            ) {
                appendPersistedMessage(saved)
            }
            if thread == .partner {
                Task {
                    await PushNotifyService.shared.notifyPartner(
                        sender: sender,
                        title: "Pengingat Isi Hati",
                        body: "\(sender.rawValue) · Savero \(sHeart)%, Soffie \(fHeart)%",
                        deepLink: "saverosoffie://kita",
                        group: "SaveroSoffie-Heart"
                    )
                }
            }

        case "bioskop":
            isMimoTyping = true
            mimoStreamingThreadId = tid
            mimoStreamingStatus = AppStrings.t("Memuat jadwal bioskop...", en: "Loading showtimes...")
            defer {
                isMimoTyping = false
                mimoStreamingThreadId = nil
                mimoStreamingStatus = nil
            }
            do {
                let res = try await SupabaseService.shared.fetchCinemaDirect(query: argument, senderProfile: sender)
                let preview = argument.isEmpty ? "Jadwal Bioskop Semarang" : "Jadwal Bioskop · \(argument)"
                if let botMsg = try? await SupabaseService.shared.sendChatMessage(
                    threadId: tid,
                    senderRole: "Mimo",
                    body: res.card != nil ? preview : res.reply,
                    thoughtSummary: res.card != nil ? "slash:bioskop" : nil,
                    card: res.card,
                    kind: res.card != nil ? "card" : "text"
                ) {
                    appendPersistedMessage(botMsg)
                }
            } catch {
                session.showBanner(AppStrings.t("Gagal memuat jadwal bioskop", en: "Failed to load showtimes"))
            }

        case "shift":
            let upcoming = agendaCycle.workShifts
                .filter { $0.shiftDate >= today }
                .sorted { $0.shiftDate < $1.shiftDate }
                .prefix(7)
            let rows = upcoming.map { sh -> String in
                let dateLbl = Self.shortIndonesianDate(sh.shiftDate)
                let shiftLbl = Self.prettyShiftName(sh.shiftCode)
                let timeRange: String
                if let s = sh.startTime, let e = sh.endTime, !s.isEmpty, !e.isEmpty {
                    timeRange = " (\(s)–\(e))"
                } else {
                    timeRange = ""
                }
                return "ROW|\(dateLbl)|\(shiftLbl)\(timeRange)"
            }
            let card = ChatRichCard(
                kind: "shift",
                kickerLeft: "Shift Soffie",
                kickerRight: "\(upcoming.count) hari",
                title: upcoming.isEmpty ? "Belum ada jadwal shift" : "Jadwal 7 hari ke depan",
                subtitle: rows.isEmpty ? "Tambahkan lewat + → Jadwal" : rows.joined(separator: "\n"),
                actionLabel: "Buka Agenda",
                actionTarget: "agenda",
                actionURL: nil
            )
            await replacePreviousSlashCards(threadId: tid, marker: "slash:shift")
            if let saved = try? await SupabaseService.shared.sendChatMessage(
                threadId: tid,
                senderRole: sender.rawValue,
                body: "Shift Soffie · \(upcoming.count) hari",
                thoughtSummary: "slash:shift",
                card: card,
                kind: "card",
                replyTo: replyTo
            ) {
                appendPersistedMessage(saved)
            }

        case "posisi":
            let partner = sender.partner
            let pLoc = locationMap.liveLocations[partner]
            let dist = locationMap.partnerDistanceText
            let area = pLoc?.areaLabel ?? AppStrings.t("Lokasi tidak tersedia", en: "Location unavailable")
            let batt = pLoc.map { "\($0.batteryPct)%\($0.isCharging ? " (cas)" : "")" } ?? "—"
            let otwInfo = (pLoc?.destinationLabel).map { " · OTW \($0)" } ?? ""

            let card = ChatRichCard(
                kind: "route",
                kickerLeft: "Lokasi",
                kickerRight: dist,
                title: "\(partnerDisplayName) · \(area)",
                subtitle: "Baterai \(batt)\(otwInfo)",
                actionLabel: "Buka Peta",
                actionTarget: "peta",
                actionURL: nil
            )
            await replacePreviousSlashCards(threadId: tid, marker: "slash:posisi")
            if let saved = try? await SupabaseService.shared.sendChatMessage(
                threadId: tid,
                senderRole: sender.rawValue,
                body: "\(partnerDisplayName) · \(area) (\(dist))",
                thoughtSummary: "slash:posisi",
                card: card,
                kind: "card",
                replyTo: replyTo
            ) {
                appendPersistedMessage(saved)
            }

        case "wishlist":
            let unvisited = agendaCycle.wishlistPlaces.filter { !($0.isVisited ?? false) }.prefix(6)
            let listText = unvisited.isEmpty
                ? "Belum ada tempat tersimpan"
                : unvisited.map { "• \($0.name) — \($0.area)" }.joined(separator: "\n")
            let card = ChatRichCard(
                kind: "wishlist",
                kickerLeft: "Wishlist",
                kickerRight: "\(unvisited.count) tempat",
                title: "Tujuan belum dikunjungi",
                subtitle: listText,
                actionLabel: "Buka Wishlist",
                actionTarget: "wishlist",
                actionURL: nil
            )
            if let saved = try? await SupabaseService.shared.sendChatMessage(
                threadId: tid,
                senderRole: sender.rawValue,
                body: "Wishlist · \(unvisited.count) tempat",
                thoughtSummary: "slash:wishlist",
                card: card,
                kind: "card",
                replyTo: replyTo
            ) {
                appendPersistedMessage(saved)
            }

        default:
            guard let custom = customSlashCommands.first(where: { $0.command == command }) else { return }
            if custom.actionKind == "remind_streak" {
                await executeSlashCommand(thread: thread, command: "streak", argument: argument, rawText: rawText, replyTo: replyTo)
                return
            }
            if custom.actionKind == "remind_heart" {
                await executeSlashCommand(thread: thread, command: "heart", argument: argument, rawText: rawText, replyTo: replyTo)
                return
            }

            let resolvedBody: String = {
                let base = custom.messageTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
                if base.isEmpty { return argument.isEmpty ? "/\(custom.command)" : argument }
                return argument.isEmpty ? base : "\(base) \(argument)"
            }()

            let customCard: ChatRichCard? = {
                guard custom.actionKind == "open_route", let route = custom.targetRoute, !route.isEmpty else { return nil }
                return ChatRichCard(
                    kind: "custom",
                    kickerLeft: "/\(custom.command)",
                    kickerRight: nil,
                    title: custom.title,
                    subtitle: resolvedBody,
                    actionLabel: AppStrings.t("Buka", en: "Open"),
                    actionTarget: route,
                    actionURL: nil
                )
            }()

            if let saved = try? await SupabaseService.shared.sendChatMessage(
                threadId: tid,
                senderRole: sender.rawValue,
                body: resolvedBody,
                thoughtSummary: customCard != nil ? "slash:\(custom.command)" : nil,
                card: customCard,
                kind: customCard != nil ? "card" : "text",
                replyTo: replyTo
            ) {
                appendPersistedMessage(saved)
            }
            if thread == .partner && custom.sendPush {
                Task {
                    await PushNotifyService.shared.notifyPartner(
                        sender: sender,
                        title: "\(sender.rawValue) · \(custom.title)",
                        body: resolvedBody,
                        deepLink: "saverosoffie://chat?thread=partner",
                        group: "SaveroSoffie-Chat"
                    )
                }
            }
        }
    }

    private static func shortIndonesianDate(_ ymd: String) -> String {
        let months = ["Jan", "Feb", "Mar", "Apr", "Mei", "Jun", "Jul", "Agu", "Sep", "Okt", "Nov", "Des"]
        let parts = ymd.split(separator: "-")
        guard parts.count == 3, let m = Int(parts[1]), let d = Int(parts[2]), (1...12).contains(m) else { return ymd }
        return "\(d) \(months[m - 1])"
    }

    private static func prettyShiftName(_ code: String) -> String {
        switch code {
        case "pagi": return "Pagi"
        case "siang": return "Siang"
        case "malam": return "Malam"
        case "lepas_jaga": return "Lepas Jaga"
        case "libur": return "Libur"
        default: return "Shift"
        }
    }

    private static func downscaleForMimoVision(_ jpegData: Data, maxSide: CGFloat = 1280) -> Data {
        guard jpegData.count > 260_000, let img = UIImage(data: jpegData) else { return jpegData }
        let size = img.size
        let longest = max(size.width, size.height)
        guard longest > maxSide, longest > 0 else {
            return img.jpegData(compressionQuality: 0.78) ?? jpegData
        }
        let ratio = maxSide / longest
        let target = CGSize(width: round(size.width * ratio), height: round(size.height * ratio))
        let renderer = UIGraphicsImageRenderer(size: target)
        let scaled = renderer.image { _ in
            img.draw(in: CGRect(origin: .zero, size: target))
        }
        return scaled.jpegData(compressionQuality: 0.78) ?? jpegData
    }
}
