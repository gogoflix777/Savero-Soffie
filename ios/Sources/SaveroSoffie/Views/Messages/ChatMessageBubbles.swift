import SwiftUI
import UIKit

extension ChatThreadView {
    // MARK: - Chat Entry Row

    @ViewBuilder
    func chatEntryRow(entry: ChatTimelineEntry, isGroupStart: Bool, isGroupEnd: Bool, proxy: ScrollViewProxy) -> some View {
        let isMine = entry.senderRole == store.activeProfile.rawValue
        let isMimo = entry.senderRole == "Mimo"
        let isFresh = abs(Date().timeIntervalSince(entry.createdDate)) < 5.0

        switch entry {
        case .persisted(let msg):
            let hasReactions = (msg.reactions?.isEmpty == false) && !msg.isDeletedForEveryone
            SwipeableChatBubbleRow(
                messageId: msg.id,
                isMine: isMine,
                isHighlighted: highlightedMessageId == msg.id,
                gestureStore: rowGestureStore
            ) {
                HStack(alignment: .bottom, spacing: 6) {
                    if isMine { Spacer(minLength: 56) }

                    if !isMine {
                        avatarSlot(isMimo: isMimo, visible: isGroupEnd)
                    }

                    VStack(alignment: isMine ? .trailing : .leading, spacing: 3) {
                        if isMimo && thread == .partner && isGroupStart {
                            Text("Mimo")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(theme.mutedInk)
                                .padding(.leading, 14)
                        }

                        let isWatchTogetherCard = !msg.isDeletedForEveryone
                            && msg.effectiveKind == "card"
                            && msg.cardJson?.kind == "watch_together"
                        let isCinemaShareCard = !msg.isDeletedForEveryone
                            && msg.effectiveKind == "card"
                            && msg.cardJson?.kind == "cinema_share"
                        let isStandaloneSlashCard = !msg.isDeletedForEveryone
                            && msg.effectiveKind == "card"
                            && msg.cardJson != nil
                            && (msg.thoughtSummary?.hasPrefix("slash:") == true)
                        let isStandaloneRichCard = isStandaloneSlashCard || isWatchTogetherCard || isCinemaShareCard

                        if !isStandaloneRichCard {
                            ZStack(alignment: isMine ? .topLeading : .topTrailing) {
                                persistedBubbleBody(msg: msg, isMine: isMine, isGroupEnd: isGroupEnd, proxy: proxy)
                                    .background(
                                        ChatRowAnchorView(
                                            store: rowGestureStore,
                                            messageId: msg.id,
                                            isMine: isMine,
                                            isBubble: true
                                        )
                                    )

                                if hasReactions, let reactions = msg.reactions {
                                    iMessageTapbackBadge(reactions: Array(reactions.values), isMine: isMine)
                                        .offset(x: isMine ? -10 : 10, y: -14)
                                        .transition(
                                            .asymmetric(
                                                insertion: .scale(scale: 0.25, anchor: isMine ? .bottomTrailing : .bottomLeading).combined(with: .opacity),
                                                removal: .scale(scale: 0.18, anchor: isMine ? .bottomTrailing : .bottomLeading).combined(with: .opacity)
                                            )
                                        )
                                }
                            }
                            .padding(.top, hasReactions ? 14 : 0)
                            .animation(.spring(response: 0.30, dampingFraction: 0.72), value: hasReactions)
                            .animation(.spring(response: 0.28, dampingFraction: 0.70), value: msg.reactions ?? [:])
                        }

                        if let card = msg.cardJson, !msg.isDeletedForEveryone, card.kind != "call_log" {
                            ZStack(alignment: isMine ? .topLeading : .topTrailing) {
                                richCardView(card, sourceMessage: msg)
                                    .background(
                                        ChatRowAnchorView(
                                            store: rowGestureStore,
                                            messageId: msg.id,
                                            isMine: isMine,
                                            isBubble: true
                                        )
                                    )

                                if isStandaloneRichCard && hasReactions, let reactions = msg.reactions {
                                    iMessageTapbackBadge(reactions: Array(reactions.values), isMine: isMine)
                                        .offset(x: isMine ? -10 : 10, y: -14)
                                        .transition(
                                            .asymmetric(
                                                insertion: .scale(scale: 0.25, anchor: isMine ? .bottomTrailing : .bottomLeading).combined(with: .opacity),
                                                removal: .scale(scale: 0.18, anchor: isMine ? .bottomTrailing : .bottomLeading).combined(with: .opacity)
                                            )
                                        )
                                }
                            }
                            .padding(.top, (isStandaloneRichCard && hasReactions) ? 14 : 0)
                            .padding(.leading, isMine ? 0 : 6)
                            .padding(.trailing, isMine ? 6 : 0)
                        }
                    }

                    if !isMine { Spacer(minLength: 52) }
                }
            }
            .modifier(BubbleSpringEntrance(isMine: isMine, animateOnAppear: isFresh))
            .padding(.top, isGroupStart ? 8 : 1)

        case .ephemeral(let item):
            HStack(alignment: .bottom, spacing: 6) {
                if isMine { Spacer(minLength: 56) }
                if !isMine { avatarSlot(isMimo: false, visible: isGroupEnd) }
                ephemeralBubble(item, isMine: isMine)
                if !isMine { Spacer(minLength: 52) }
            }
            .modifier(BubbleSpringEntrance(isMine: isMine, animateOnAppear: isFresh))
            .padding(.top, isGroupStart ? 8 : 1)
        }
    }

    private func iMessageTapbackBadge(reactions: [String], isMine: Bool) -> some View {
        ZStack(alignment: isMine ? .bottomTrailing : .bottomLeading) {
            HStack(spacing: 2) {
                ForEach(Array(reactions.enumerated()), id: \.offset) { _, emoji in
                    Text(emoji).font(.system(size: 14.5))
                }
            }
            .padding(.horizontal, reactions.count > 1 ? 8 : 7)
            .padding(.vertical, 4)
            .background(theme.isLight ? Color.white : Color(red: 0.22, green: 0.23, blue: 0.26), in: Capsule())
            .overlay(Capsule().strokeBorder(theme.separator, lineWidth: 0.6))
            .shadow(color: .black.opacity(0.18), radius: 5, y: 2)

            Circle()
                .fill(theme.isLight ? Color.white : Color(red: 0.22, green: 0.23, blue: 0.26))
                .frame(width: 6, height: 6)
                .overlay(Circle().strokeBorder(theme.separator, lineWidth: 0.4))
                .offset(x: isMine ? 1 : -1, y: 3)
        }
    }

    @ViewBuilder
    private func avatarSlot(isMimo: Bool, visible: Bool) -> some View {
        if visible {
            if isMimo {
                // Zero-TimelineView crisp static Mimo badge inside scrolling rows -> pure 120Hz scroll!
                MimoBlobView(mode: .mini, size: 28, animated: false)
            } else {
                // RAM-cached static chibi head inside scrolling rows (header stays live-animated!) -> 0 background ticks during scroll!
                BundledImage(
                    store.latestMood(for: store.activeProfile.partner)
                        .bundledHeadAssetName(for: store.activeProfile.partner)
                )
                .scaledToFit()
                .frame(width: 28, height: 28)
                .clipShape(Circle())
            }
        } else {
            Color.clear.frame(width: 28, height: 28)
        }
    }

    // MARK: - Curved-Tail Compact Bubble Body

    @ViewBuilder
    private func persistedBubbleBody(msg: ChatMessageRecord, isMine: Bool, isGroupEnd: Bool, proxy: ScrollViewProxy) -> some View {
        if !msg.isDeletedForEveryone && msg.effectiveKind == "video_note" {
            VStack(alignment: isMine ? .trailing : .leading, spacing: 4) {
                CircularVideoNoteBubble(
                    url: msg.attachmentURL,
                    duration: msg.attachmentDuration ?? 0,
                    isMine: isMine,
                    onOpenFull: { url in activeCover = .videoPlayer(url) }
                )
                bubbleMetaCluster(msg: msg, isMine: false)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(theme.surface.opacity(0.85), in: Capsule())
            }
        } else if !msg.isDeletedForEveryone && msg.effectiveKind == "sticker",
                  let stickerURL = msg.attachmentURL ?? msg.attachmentPath.flatMap(URL.init(string:)) {
            VStack(alignment: isMine ? .trailing : .leading, spacing: 4) {
                AnimatedGIFView(url: stickerURL, maxPixelSize: 280)
                    .frame(width: 156, height: 156)
                bubbleMetaCluster(msg: msg, isMine: false)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(theme.surface.opacity(0.82), in: Capsule())
            }
        } else if !msg.isDeletedForEveryone, let callCard = msg.cardJson, callCard.kind == "call_log" {
            callLogBubble(msg: msg, card: callCard, isMine: isMine, isGroupEnd: isGroupEnd)
        } else {
            let bubbleShape = ChatBubbleShape(isMine: isMine, hasTail: isGroupEnd)
            let tailLeading: CGFloat = isMine ? 13 : 19
            let tailTrailing: CGFloat = isMine ? 19 : 13

            if msg.isDeletedForEveryone {
                HStack(spacing: 6) {
                    Image(systemName: "nosign")
                        .font(.system(size: 12))
                    Text(AppStrings.t("Pesan ini telah dihapus", en: "This message was deleted"))
                        .font(.system(size: 14))
                }
                .foregroundStyle(theme.mutedInk)
                .padding(.leading, tailLeading)
                .padding(.trailing, tailTrailing)
                .padding(.vertical, 9)
                .background(theme.surface.opacity(0.92), in: bubbleShape)
                .overlay(bubbleShape.strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.5))
            } else {
                let hasReply = (msg.replyPreviewBody?.isEmpty == false)

                Group {
                    if !hasReply && msg.effectiveKind == "text" {
                        // Single-pass O(1) inline vs stacked check (eliminates 2x ViewThatFits measurement per bubble!)
                        let isShortSingleLine = msg.body.count <= 26 && !msg.body.contains("\n")
                        if isShortSingleLine {
                            HStack(alignment: .lastTextBaseline, spacing: 8) {
                                bubbleTextLabel(msg: msg, isMine: isMine)
                                    .fixedSize(horizontal: true, vertical: false)

                                bubbleMetaCluster(msg: msg, isMine: isMine)
                                    .fixedSize()
                            }
                        } else {
                            VStack(alignment: .trailing, spacing: 3) {
                                bubbleTextLabel(msg: msg, isMine: isMine)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(alignment: .leading)

                                bubbleMetaCluster(msg: msg, isMine: isMine)
                            }
                        }
                    } else {
                        VStack(alignment: .trailing, spacing: 5) {
                            VStack(alignment: .leading, spacing: 6) {
                                if let rBody = msg.replyPreviewBody, !rBody.isEmpty {
                                    Button {
                                        if let rid = msg.replyToId {
                                            jumpHighlight(messageId: rid, proxy: proxy)
                                        }
                                    } label: {
                                        HStack(spacing: 6) {
                                            Capsule()
                                                .fill(isMine ? theme.accentInk.opacity(0.85) : theme.accent)
                                                .frame(width: 3)
                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(replyAuthorLabel(msg.replyPreviewSender))
                                                    .font(.system(size: 11, weight: .semibold))
                                                    .foregroundStyle(isMine ? theme.accentInk : theme.accent)
                                                Text(rBody)
                                                    .font(.system(size: 12))
                                                    .foregroundStyle(isMine ? theme.accentInk.opacity(0.84) : theme.secondaryInk)
                                                    .lineLimit(2)
                                            }
                                        }
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 6)
                                        .background(
                                            (isMine ? Color.black.opacity(0.16) : theme.canvas.opacity(0.72)),
                                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }

                                switch msg.effectiveKind {
                                case "photo":
                                    persistedPhotoContent(msg: msg, isMine: isMine)
                                case "voice":
                                    voiceNoteContent(msg: msg, isMine: isMine)
                                case "video":
                                    videoMessageContent(msg: msg, isMine: isMine)
                                case "document":
                                    documentContent(msg: msg, isMine: isMine)
                                case "event":
                                    if let ev = msg.eventJson {
                                        eventContent(msg: msg, event: ev, isMine: isMine)
                                    }
                                case "poll":
                                    if let poll = msg.pollJson {
                                        pollContent(msg: msg, poll: poll, isMine: isMine)
                                    }
                                default:
                                    if !msg.body.isEmpty {
                                        bubbleTextLabel(msg: msg, isMine: isMine)
                                            .multilineTextAlignment(.leading)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }

                            bubbleMetaCluster(msg: msg, isMine: isMine)
                        }
                    }
                }
                .padding(.leading, tailLeading)
                .padding(.trailing, tailTrailing)
                .padding(.top, 9)
                .padding(.bottom, 7)
                .background {
                    bubbleShape.fill(isMine ? theme.accent : theme.incomingBubble)
                }
                .overlay {
                    if !isMine {
                        bubbleShape.strokeBorder(theme.separator.opacity(0.55), lineWidth: 0.5)
                    }
                }
                .shadow(color: .black.opacity(theme.isLight ? 0.05 : 0.14), radius: 4, y: 1.5)
            }
        }
    }

    @ViewBuilder
    private func persistedPhotoContent(msg: ChatMessageRecord, isMine: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let url = msg.attachmentURL {
                Button {
                    Haptics.tap()
                    dismissKeyboard()
                    activeCover = .photoViewer(msg)
                } label: {
                    ZStack(alignment: .topTrailing) {
                        Color.clear
                            .frame(width: 224, height: 224)
                            .overlay {
                                CachedRemoteImage(
                                    url: url,
                                    thumbURL: msg.thumbURL,
                                    maxPixelSize: 600,
                                    thumbHash: msg.thumbHash
                                ) { img in
                                    img.resizable().scaledToFill()
                                } placeholder: {
                                    ZStack {
                                        theme.surface
                                        ProgressView().scaleEffect(0.8)
                                    }
                                }
                            }
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))

                        if msg.isSavedToGallery {
                            HStack(spacing: 3) {
                                Image(systemName: "heart.fill")
                                    .font(.system(size: 9, weight: .bold))
                                Text(AppStrings.t("Memori", en: "Saved"))
                                    .font(.system(size: 10, weight: .bold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3.5)
                            .background(ThemeEngine.shared.accent.opacity(0.92), in: Capsule())
                            .padding(8)
                        }
                    }
                }
                .buttonStyle(.plain)
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "clock.badge.checkmark")
                        .font(.system(size: 13))
                    Text(AppStrings.t("Foto sementara telah dihapus otomatis (72 jam)", en: "Temporary photo auto-cleared (72h)"))
                        .font(.system(size: 12.5))
                }
                .foregroundStyle(isMine ? theme.accentInk.opacity(0.82) : theme.secondaryInk)
            }

            if !msg.body.isEmpty {
                Text(verbatim: msg.body)
                    .font(.system(size: 14.5))
                    .foregroundStyle(isMine ? theme.accentInk : theme.incomingInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private func bubbleTextLabel(msg: ChatMessageRecord, isMine: Bool) -> some View {
        // Skip expensive Markdown parsing on regular human chat bubbles -> 5-10x faster layout!
        if msg.senderRole == "Mimo" {
            let hasScheduleCard = msg.cardJson?.kind == "schedule" || msg.cardJson?.kind == "shift"
            let cleaned = Self.formatCleanMimoText(msg.body, hasScheduleCard: hasScheduleCard)
            Text(LocalizedStringKey(cleaned))
                .font(.system(size: 15.5))
                .foregroundStyle(isMine ? theme.accentInk : theme.incomingInk)
        } else if msg.body.contains("@") || msg.body.hasPrefix("/") {
            Text(Self.styledChatAttributedString(
                msg.body,
                isMine: isMine,
                baseColor: isMine ? theme.accentInk : theme.incomingInk,
                accentColor: theme.accent,
                isLight: theme.isLight
            ))
            .font(.system(size: 15.5))
        } else {
            Text(verbatim: msg.body)
                .font(.system(size: 15.5))
                .foregroundStyle(isMine ? theme.accentInk : theme.incomingInk)
        }
    }

    private static let bubbleMentionRegex = try? NSRegularExpression(pattern: #"(?:^|\s)(@[A-Za-z0-9_]+)"#)
    private static let bubbleSlashRegex = try? NSRegularExpression(pattern: #"^(/[a-zA-Z0-9_]+)"#)

    private static func styledChatAttributedString(
        _ raw: String,
        isMine: Bool,
        baseColor: Color,
        accentColor: Color,
        isLight: Bool
    ) -> AttributedString {
        var attributed = AttributedString(raw)
        attributed.foregroundColor = baseColor

        let nsRange = NSRange(raw.startIndex..<raw.endIndex, in: raw)
        var highlightNSRanges: [NSRange] = []

        if let matches = bubbleMentionRegex?.matches(in: raw, range: nsRange) {
            for m in matches where m.numberOfRanges > 1 {
                highlightNSRanges.append(m.range(at: 1))
            }
        }
        if let matches = bubbleSlashRegex?.matches(in: raw, range: nsRange) {
            for m in matches where m.numberOfRanges > 1 {
                highlightNSRanges.append(m.range(at: 1))
            }
        }

        for r in highlightNSRanges {
            guard let swiftRange = Range(r, in: raw),
                  let attrRange = Range(swiftRange, in: attributed) else { continue }
            attributed[attrRange].font = .system(size: 15.5, weight: .bold)
            if isMine {
                // Outgoing bubble already uses theme.accent background -> high-contrast bold + subtle highlight tint!
                attributed[attrRange].foregroundColor = baseColor
                attributed[attrRange].backgroundColor = Color.white.opacity(isLight ? 0.24 : 0.18)
            } else {
                // Incoming bubble uses theme.accent + bold (exact WhatsApp mention aesthetic!)
                attributed[attrRange].foregroundColor = accentColor
            }
        }
        return attributed
    }

    private static func formatCleanMimoText(_ raw: String, hasScheduleCard: Bool) -> String {
        let lines = raw.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var out: [String] = []
        for line in lines {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t == "***" || t == "---" || t == "___" { continue }
            if t.hasPrefix("|") && t.contains("---") { continue }
            if hasScheduleCard && t.hasPrefix("|") && t.hasSuffix("|") { continue }

            var s = line
            // Strip leading markdown headings (#, ##, ###)
            if let headingRange = s.range(of: #"^\s*#{1,6}\s+"#, options: .regularExpression) {
                s.removeSubrange(headingRange)
            }
            // Convert raw markdown bullet (* / -) to clean bullet dot (•)
            if let bulletRange = s.range(of: #"^\s*[\*\-]\s+"#, options: .regularExpression) {
                s.replaceSubrange(bulletRange, with: "• ")
            }
            // Convert non-card markdown table rows cleanly if any remain
            let trimmedNow = s.trimmingCharacters(in: .whitespaces)
            if !hasScheduleCard && trimmedNow.hasPrefix("|") && trimmedNow.hasSuffix("|") {
                let cells = trimmedNow
                    .trimmingCharacters(in: CharacterSet(charactersIn: "|"))
                    .components(separatedBy: "|")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                s = cells.joined(separator: " · ")
            }
            out.append(s)
        }
        var joined = out.joined(separator: "\n")
        while joined.contains("\n\n\n") {
            joined = joined.replacingOccurrences(of: "\n\n\n", with: "\n\n")
        }
        return joined.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func bubbleMetaCluster(msg: ChatMessageRecord, isMine: Bool) -> some View {
        HStack(spacing: 3.5) {
            if msg.isCurrentlyPinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 8.5))
                    .foregroundStyle(isMine ? theme.accentInk.opacity(0.76) : theme.mutedInk)
            }
            if msg.isStarred(by: store.activeProfile) {
                Image(systemName: "star.fill")
                    .font(.system(size: 8.5))
                    .foregroundStyle(isMine ? theme.accentInk.opacity(0.88) : SemanticPalette.warning)
            }
            Text(Self.timeString(msg.createdDate))
                .font(.system(size: 10.5).monospacedDigit())
                .foregroundStyle(isMine ? theme.accentInk.opacity(0.76) : theme.mutedInk)

            if isMine {
                readReceiptIcon(for: msg)
            }
        }
    }

    @ViewBuilder
    private func readReceiptIcon(for msg: ChatMessageRecord) -> some View {
        let isRead = msg.readAt != nil
        let isDelivered = msg.deliveredAt != nil
        if isRead {
            HStack(spacing: -5) {
                Image(systemName: "checkmark")
                Image(systemName: "checkmark")
            }
            .font(.system(size: 9.5, weight: .bold))
            .foregroundStyle(Color(red: 0.56, green: 0.96, blue: 1.0))
        } else if isDelivered {
            HStack(spacing: -5) {
                Image(systemName: "checkmark")
                Image(systemName: "checkmark")
            }
            .font(.system(size: 9.5, weight: .semibold))
            .foregroundStyle(theme.accentInk.opacity(0.74))
        } else {
            Image(systemName: "checkmark")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(theme.accentInk.opacity(0.66))
        }
    }

    // MARK: - Rich Bubble Contents

    private func videoMessageContent(msg: ChatMessageRecord, isMine: Bool) -> some View {
        let sec = Int(round(msg.attachmentDuration ?? 0))
        return VStack(alignment: .leading, spacing: 6) {
            Button {
                Haptics.tap()
                if let url = msg.attachmentURL {
                    activeCover = .videoPlayer(url)
                }
            } label: {
                ZStack {
                    if msg.thumbURL != nil || msg.thumbHash != nil {
                        CachedRemoteImage(
                            url: msg.thumbURL,
                            thumbURL: msg.thumbURL,
                            maxPixelSize: 480,
                            thumbHash: msg.thumbHash
                        ) { img in
                            img.resizable().scaledToFill()
                        } placeholder: {
                            Color.black.opacity(0.75)
                        }
                        .frame(width: 218, height: 148)
                        .clipped()
                        .overlay(Color.black.opacity(0.24))
                    } else {
                        Color.black.opacity(0.75)
                            .frame(width: 218, height: 148)
                    }

                    Image(systemName: "play.fill")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 52, height: 52)
                        .background(.ultraThinMaterial, in: Circle())

                    VStack {
                        Spacer()
                        HStack {
                            HStack(spacing: 4) {
                                Image(systemName: "video.fill")
                                    .font(.system(size: 10))
                                Text(String(format: "%d:%02d", sec / 60, sec % 60))
                                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.black.opacity(0.55), in: Capsule())
                            Spacer()
                        }
                        .padding(8)
                    }
                }
                .frame(width: 218, height: 148)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(GelatinousPressStyle(scale: 0.96))

            if !msg.body.isEmpty {
                Text(msg.body)
                    .font(.system(size: 15))
                    .foregroundStyle(isMine ? theme.accentInk : theme.incomingInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 218, alignment: .leading)
            }
        }
    }

    private func voiceNoteContent(msg: ChatMessageRecord, isMine: Bool) -> some View {
        let isPlaying = voice.playingMessageId == msg.id
        let progress = isPlaying ? voice.playbackProgress : 0.0
        let totalSec = Int(round(msg.attachmentDuration ?? 0))

        return HStack(spacing: 10) {
            Button {
                if let url = msg.attachmentURL {
                    voice.togglePlayback(messageId: msg.id, remoteURL: url)
                }
            } label: {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(isMine ? theme.accent : theme.accentInk)
                    .frame(width: 34, height: 34)
                    .background(isMine ? theme.accentInk : theme.accent, in: Circle())
            }
            .buttonStyle(GelatinousPressStyle(scale: 0.88))

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 2.5) {
                    ForEach(0..<18, id: \.self) { i in
                        let norm = Double(i) / 18.0
                        let barH: CGFloat = 6 + CGFloat((abs(msg.id.hashValue &+ i * 17) % 14))
                        Capsule()
                            .fill(
                                norm <= progress
                                    ? (isMine ? theme.accentInk : theme.accent)
                                    : (isMine ? theme.accentInk.opacity(0.36) : theme.mutedInk.opacity(0.42))
                            )
                            .frame(width: 3, height: barH)
                    }
                }
                .frame(height: 22)

                Text(String(format: "%d:%02d", totalSec / 60, totalSec % 60))
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(isMine ? theme.accentInk.opacity(0.8) : theme.secondaryInk)
            }
        }
        .frame(minWidth: 186)
    }

    private func documentContent(msg: ChatMessageRecord, isMine: Bool) -> some View {
        Button {
            Haptics.tap()
            if let url = msg.attachmentURL { UIApplication.shared.open(url) }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "doc.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(isMine ? theme.accent : ThemeEngine.shared.accent)
                    .frame(width: 38, height: 42)
                    .background(isMine ? theme.accentInk.opacity(0.92) : theme.canvas, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(msg.attachmentName ?? msg.body)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(isMine ? theme.accentInk : theme.ink)
                        .lineLimit(2)
                    Text(ChatMediaDocsView.formatSize(msg.attachmentSize ?? 0))
                        .font(.system(size: 11.5))
                        .foregroundStyle(isMine ? theme.accentInk.opacity(0.78) : theme.secondaryInk)
                }
            }
            .frame(minWidth: 196, alignment: .leading)
        }
        .buttonStyle(.plain)
    }

    private func eventContent(msg: ChatMessageRecord, event: ChatEventPayload, isMine: Bool) -> some View {
        let myRSVP = event.rsvp[store.activeProfile.rawValue]
        let goingCount = event.rsvp.values.filter { $0 == "going" }.count
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "calendar")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(isMine ? theme.accent : theme.accentInk)
                    .frame(width: 36, height: 36)
                    .background(isMine ? theme.accentInk : theme.accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(event.title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(isMine ? theme.accentInk : theme.ink)
                    if let d = ChatMessageRecord.parseISO(event.startsAt) {
                        Text(Self.eventDateString(d))
                            .font(.system(size: 12).monospacedDigit())
                            .foregroundStyle(isMine ? theme.accentInk.opacity(0.84) : theme.secondaryInk)
                    }
                    if let loc = event.location, !loc.isEmpty {
                        HStack(spacing: 3) {
                            Image(systemName: "mappin")
                                .font(.system(size: 10))
                            Text(loc)
                                .font(.system(size: 11.5))
                        }
                        .foregroundStyle(isMine ? theme.accentInk.opacity(0.82) : theme.secondaryInk)
                    }
                }
            }

            if let desc = event.description, !desc.isEmpty {
                Text(desc)
                    .font(.system(size: 12.5))
                    .foregroundStyle(isMine ? theme.accentInk.opacity(0.86) : theme.secondaryInk)
            }

            HStack(spacing: 8) {
                Button {
                    Task { await store.rsvpEvent(message: msg, status: "going") }
                } label: {
                    Text(myRSVP == "going" ? AppStrings.t("Hadir", en: "Going") : AppStrings.t("Ikut", en: "Going"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(myRSVP == "going" ? (isMine ? theme.accent : theme.accentInk) : (isMine ? theme.accentInk : theme.ink))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(
                            myRSVP == "going" ? (isMine ? theme.accentInk : theme.accent) : (isMine ? Color.white.opacity(0.18) : theme.canvas),
                            in: Capsule()
                        )
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.94))

                Button {
                    Task { await store.rsvpEvent(message: msg, status: "declined") }
                } label: {
                    Text(AppStrings.t("Tidak bisa", en: "Can't go"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(myRSVP == "declined" ? (isMine ? theme.accent : theme.accentInk) : (isMine ? theme.accentInk : theme.secondaryInk))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(
                            myRSVP == "declined" ? (isMine ? theme.accentInk : theme.accent) : (isMine ? Color.white.opacity(0.14) : theme.canvas.opacity(0.8)),
                            in: Capsule()
                        )
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.94))
            }

            Text("\(goingCount) \(AppStrings.t("hadir", en: "going"))")
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(isMine ? theme.accentInk.opacity(0.75) : theme.mutedInk)
        }
        .frame(width: 232, alignment: .leading)
    }

    private func pollContent(msg: ChatMessageRecord, poll: ChatPollPayload, isMine: Bool) -> some View {
        let total = max(1, poll.uniqueVoterCount)
        let me = store.activeProfile.rawValue

        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(poll.question)
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundStyle(isMine ? theme.accentInk : theme.ink)
                    .fixedSize(horizontal: false, vertical: true)

                Text(poll.allowMultiple
                     ? AppStrings.t("Pilih satu atau lebih", en: "Select one or more")
                     : AppStrings.t("Pilih satu", en: "Select one"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(isMine ? theme.accentInk.opacity(0.76) : theme.secondaryInk)
            }

            VStack(spacing: 9) {
                ForEach(poll.options) { opt in
                    let voters = poll.voters(for: opt.id)
                    let isSelected = voters.contains(me)
                    let ratio = poll.uniqueVoterCount > 0 ? CGFloat(voters.count) / CGFloat(total) : 0

                    Button {
                        Task { await store.votePoll(message: msg, optionId: opt.id) }
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 8) {
                                Image(systemName: isSelected
                                      ? (poll.allowMultiple ? "checkmark.circle.fill" : "largecircle.fill.circle")
                                      : "circle")
                                    .font(.system(size: 17, weight: .medium))
                                    .foregroundStyle(
                                        isSelected
                                            ? (isMine ? theme.accentInk : theme.accent)
                                            : (isMine ? theme.accentInk.opacity(0.55) : theme.mutedInk)
                                    )

                                Text(opt.text)
                                    .font(.system(size: 14, weight: isSelected ? .semibold : .regular))
                                    .foregroundStyle(isMine ? theme.accentInk : theme.ink)
                                    .multilineTextAlignment(.leading)

                                Spacer(minLength: 6)

                                if !voters.isEmpty {
                                    HStack(spacing: -4) {
                                        ForEach(voters, id: \.self) { voter in
                                            Text(String(voter.prefix(1)))
                                                .font(.system(size: 9, weight: .bold))
                                                .foregroundStyle(isMine ? theme.accent : theme.accentInk)
                                                .frame(width: 17, height: 17)
                                                .background(isMine ? theme.accentInk : theme.accent, in: Circle())
                                                .overlay(Circle().strokeBorder(isMine ? theme.accent : theme.incomingBubble, lineWidth: 1))
                                        }
                                    }
                                }

                                Text("\(voters.count)")
                                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                                    .foregroundStyle(isMine ? theme.accentInk.opacity(0.8) : theme.secondaryInk)
                            }

                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule()
                                        .fill(isMine ? Color.white.opacity(0.20) : theme.canvas.opacity(0.85))
                                        .frame(height: 5)
                                    Capsule()
                                        .fill(isMine ? theme.accentInk : theme.accent)
                                        .frame(width: max(ratio > 0 ? 10 : 0, geo.size.width * ratio), height: 5)
                                        .animation(GraviMotion.ui, value: ratio)
                                }
                            }
                            .frame(height: 5)
                            .padding(.leading, 25)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(width: 236, alignment: .leading)
    }

    @ViewBuilder
    private func ephemeralBubble(_ item: EphemeralChatItem, isMine: Bool) -> some View {
        switch item.kind {
        case .giphy:
            if let str = item.giphyUrl, let url = URL(string: str) {
                TapToPlayGIFView(url: url, maxPixelSize: 280)
                    .frame(width: 168, height: 168)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(theme.separator.opacity(0.45), lineWidth: 0.5)
                    )
            }

        case .localPhoto:
            if let b64 = item.photoBase64,
               let data = Data(base64Encoded: b64),
               let uiImage = UIImage(data: data) {
                let hasCaption = !(item.caption?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
                VStack(alignment: .leading, spacing: 0) {
                    ZStack(alignment: .bottomTrailing) {
                        Image(uiImage: uiImage)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 224, height: 176)
                            .clipped()

                        if item.savedToGallery {
                            HStack(spacing: 4) {
                                Image(systemName: "heart.fill")
                                    .font(.system(size: 10))
                                Text(AppStrings.savedToGalleryTag)
                                    .font(.system(size: 10.5, weight: .semibold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.black.opacity(0.55), in: Capsule())
                            .padding(8)
                        }
                    }

                    if hasCaption, let cap = item.caption {
                        Text(cap)
                            .font(.system(size: 14.5))
                            .foregroundStyle(isMine ? theme.accentInk : theme.incomingInk)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .frame(width: 224, alignment: .leading)
                            .background(isMine ? theme.accent : theme.incomingBubble)
                    }
                }
                .frame(width: 224)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .shadow(color: .black.opacity(0.10), radius: 8, y: 3)
                .contextMenu {
                    if !item.savedToGallery {
                        Button {
                            Task { await store.promoteEphemeralPhotoToGallery(item) }
                        } label: {
                            Label(AppStrings.saveAsMemory, systemImage: "heart.circle.fill")
                        }
                    }
                }
            }
        }
    }

    // MARK: - WhatsApp-Style In-Chat Call Log Bubble (1-Tap Callback)

    private func callLogBubble(msg: ChatMessageRecord, card: ChatRichCard, isMine: Bool, isGroupEnd: Bool) -> some View {
        let isVideo = (card.kickerLeft == "video")
        let statusTag = card.kickerRight ?? "ended"
        let isMissedOrDeclined = (statusTag == "missed" || statusTag == "declined")
        let iconBg: Color = isMissedOrDeclined
            ? SemanticPalette.destructive
            : (isMine ? theme.accentInk.opacity(0.20) : theme.accent.opacity(0.14))
        let iconFg: Color = isMissedOrDeclined
            ? .white
            : (isMine ? theme.accentInk : theme.accent)
        let arrowIcon: String = {
            if isMissedOrDeclined { return isVideo ? "video.slash.fill" : "phone.down.fill" }
            return isVideo ? "video.fill" : (isMine ? "phone.arrow.up.right.fill" : "phone.arrow.down.left.fill")
        }()
        let bubbleShape = ChatBubbleShape(isMine: isMine, hasTail: isGroupEnd)
        let tailLeading: CGFloat = isMine ? 12 : 18
        let tailTrailing: CGFloat = isMine ? 18 : 12

        return Button {
            Haptics.tap()
            handleCardAction(card)
        } label: {
            HStack(spacing: 11) {
                Image(systemName: arrowIcon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(iconFg)
                    .frame(width: 40, height: 40)
                    .background(iconBg, in: Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text(card.title)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(isMine ? theme.accentInk : theme.ink)
                        .lineLimit(1)

                    HStack(spacing: 5) {
                        Text(card.subtitle)
                            .font(.system(size: 12))
                            .foregroundStyle(isMine ? theme.accentInk.opacity(0.82) : theme.secondaryInk)
                            .lineLimit(1)
                        Text("·")
                            .foregroundStyle(isMine ? theme.accentInk.opacity(0.55) : theme.mutedInk)
                        Text(Self.timeString(msg.createdDate))
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(isMine ? theme.accentInk.opacity(0.72) : theme.mutedInk)
                    }
                }

                Spacer(minLength: 4)

                Image(systemName: isVideo ? "video" : "phone")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(isMine ? theme.accentInk : theme.accent)
                    .frame(width: 30, height: 30)
                    .background(
                        (isMine ? Color.white.opacity(0.16) : theme.accent.opacity(0.12)),
                        in: Circle()
                    )
            }
            .padding(.leading, tailLeading)
            .padding(.trailing, tailTrailing)
            .padding(.vertical, 10)
            .frame(minWidth: 224, maxWidth: 268)
            .background {
                bubbleShape.fill(isMine ? theme.accent : theme.incomingBubble)
            }
            .overlay {
                if !isMine {
                    bubbleShape.strokeBorder(theme.separator.opacity(0.55), lineWidth: 0.5)
                }
            }
            .shadow(color: .black.opacity(theme.isLight ? 0.05 : 0.14), radius: 4, y: 1.5)
        }
        .buttonStyle(GelatinousPressStyle(scale: 0.96))
    }

    @ViewBuilder
    private func slashCardDismissButton(for sourceMessage: ChatMessageRecord) -> some View {
        if sourceMessage.thoughtSummary?.hasPrefix("slash:") == true {
            Button {
                Task { await store.chat.dismissSlashCard(sourceMessage) }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(theme.mutedInk)
                    .frame(width: 22, height: 22)
                    .background(theme.surface2, in: Circle())
            }
            .buttonStyle(GelatinousPressStyle(scale: 0.90))
            .accessibilityLabel(AppStrings.t("Tutup kartu", en: "Dismiss card"))
        }
    }

    @ViewBuilder
    private func richCardView(_ card: ChatRichCard, sourceMessage: ChatMessageRecord) -> some View {
        if card.kind == "briefing" {
            morningBriefingCardView(card)
        } else if card.kind == "schedule" || card.kind == "shift" {
            scheduleTimetableCardView(card, sourceMessage: sourceMessage)
        } else if card.kind == "watch_together" {
            watchTogetherInviteCardView(card, sourceMessage: sourceMessage)
        } else if card.kind == "cinema_share" {
            cinemaShareCardView(card, sourceMessage: sourceMessage)
        } else if card.kind == "cinema" && (!(card.cinemaMovies ?? []).isEmpty || card.subtitle.contains("MOVIE|")) {
            cinemaShowtimesCardView(card, sourceMessage: sourceMessage)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(card.kickerLeft)
                        Spacer()
                        if let right = card.kickerRight {
                            Text(right)
                                .monospacedDigit()
                        }
                        slashCardDismissButton(for: sourceMessage)
                    }
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(theme.mutedInk)

                    Text(card.title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(theme.ink)

                    Text(card.subtitle)
                        .font(.system(size: 13))
                        .foregroundStyle(theme.secondaryInk)
                        .lineSpacing(2)
                        .monospacedDigit()
                }
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 12)

                if let label = card.actionLabel {
                    Rectangle().fill(theme.separator.opacity(0.65)).frame(height: 0.5)
                    Button {
                        Haptics.tap()
                        handleCardAction(card)
                    } label: {
                        HStack {
                            Text(label)
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(theme.accent)
                            Spacer()
                            Text(Self.timeString(sourceMessage.createdDate))
                                .font(.system(size: 11).monospacedDigit())
                                .foregroundStyle(theme.mutedInk)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(width: 262, alignment: .leading)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(theme.separator.opacity(0.65), lineWidth: 0.6))
        }
    }

    private func watchTogetherInviteCardView(_ card: ChatRichCard, sourceMessage: ChatMessageRecord) -> some View {
        let parsed = parseWatchTogetherCard(card, sourceMessage: sourceMessage)
        let providerLabel = parsed.provider?.displayName ?? card.kickerRight
        let episodeBadge: String = {
            switch parsed.mediaType {
            case .movie:
                return AppStrings.t("Film", en: "Movie")
            case .tv:
                return "S\(parsed.season) E\(parsed.episode)"
            case .anime:
                return "Ep \(parsed.episode) · \((parsed.animeAudio ?? .sub).label)"
            }
        }()
        let joinTitle = (card.actionLabel?.isEmpty == false)
            ? (card.actionLabel ?? AppStrings.t("Gabung Nonton", en: "Join Watch"))
            : AppStrings.t("Gabung Nonton", en: "Join Watch")

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "play.tv.fill")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(theme.accent)

                Text(card.kickerLeft.isEmpty ? AppStrings.t("Nonton Bareng", en: "Watch Together") : card.kickerLeft)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(theme.secondaryInk)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if let providerLabel, !providerLabel.isEmpty {
                    Text(providerLabel)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(theme.accent)
                        .padding(.horizontal, 7.5)
                        .padding(.vertical, 2.5)
                        .background(theme.accent.opacity(0.12), in: Capsule())
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }

                Text(Self.timeString(sourceMessage.createdDate))
                    .font(.system(size: 10.5).monospacedDigit())
                    .foregroundStyle(theme.mutedInk)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 10)

            Rectangle().fill(theme.separator.opacity(0.65)).frame(height: 0.5)

            HStack(alignment: .top, spacing: 11) {
                watchTogetherPosterView(url: parsed.resolvedPosterURL)

                VStack(alignment: .leading, spacing: 5) {
                    Text(card.title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(theme.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    HStack(spacing: 5) {
                        Text(episodeBadge)
                            .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(theme.ink)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(theme.surface2, in: Capsule())

                        if let cap = parsed.provider?.capability {
                            Text(cap.label)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(cap == .twoWayLiveSync ? SemanticPalette.callActiveGreen : theme.secondaryInk)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2.5)
                                .background(
                                    (cap == .twoWayLiveSync ? SemanticPalette.callActiveGreen.opacity(0.14) : theme.surface2),
                                    in: Capsule()
                                )
                        }
                    }

                    if !card.subtitle.isEmpty {
                        Text(card.subtitle)
                            .font(.system(size: 12))
                            .foregroundStyle(theme.secondaryInk)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 13)
            .padding(.top, 11)
            .padding(.bottom, 12)

            Button {
                Haptics.tap()
                dismissKeyboard()
                activeTray = .none
                joinWatchTogether(parsed: parsed, card: card)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 11.5, weight: .bold))
                    Text(joinTitle)
                        .font(.system(size: 13.5, weight: .semibold))
                }
                .foregroundStyle(theme.accentInk)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(theme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(GelatinousPressStyle(scale: 0.96))
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
        }
        .frame(width: 286, alignment: .leading)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(theme.separator.opacity(0.65), lineWidth: 0.6)
        )
    }

    @ViewBuilder
    private func watchTogetherPosterView(url: URL?) -> some View {
        if let url {
            CachedRemoteImage(url: url, maxPixelSize: 220) { img in
                img.resizable().scaledToFill()
            } placeholder: {
                ZStack {
                    theme.surface2
                    Image(systemName: "film")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(theme.mutedInk)
                }
            }
            .frame(width: 56, height: 84)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(theme.separator.opacity(0.55), lineWidth: 0.5)
            )
        } else {
            ZStack {
                theme.surface2
                Image(systemName: "film.stack")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(theme.mutedInk)
            }
            .frame(width: 56, height: 84)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(theme.separator.opacity(0.55), lineWidth: 0.5)
            )
        }
    }

    private struct WatchTogetherCardPayload {
        let sessionId: String?
        let mediaType: CinemaMediaType
        let externalId: String?
        let tmdbId: Int?
        let imdbId: String?
        let malId: Int?
        let season: Int
        let episode: Int
        let animeAudio: AnimeAudioTrack?
        let provider: EmbedProviderID?
        let posterPath: String?

        var resolvedPosterURL: URL? {
            guard let raw = posterPath?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
                return nil
            }
            if raw.hasPrefix("http://") || raw.hasPrefix("https://") {
                return URL(string: raw)
            }
            return URL(string: "https://image.tmdb.org/t/p/w342\(raw)")
        }
    }

    private func parseWatchTogetherCard(_ card: ChatRichCard, sourceMessage: ChatMessageRecord) -> WatchTogetherCardPayload {
        let queryItems = card.actionURL.flatMap { URLComponents(string: $0)?.queryItems } ?? []
        func param(_ name: String) -> String? {
            queryItems.first(where: { $0.name.lowercased() == name })?.value
        }

        let targetSessionId: String? = {
            if let raw = card.actionTarget, raw.hasPrefix("watch_together|") {
                let tail = String(raw.dropFirst("watch_together|".count)).trimmingCharacters(in: .whitespacesAndNewlines)
                return tail.isEmpty ? nil : tail
            }
            if let tag = sourceMessage.thoughtSummary, tag.hasPrefix("watch_together:") {
                let tail = String(tag.dropFirst("watch_together:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
                return tail.isEmpty ? nil : tail
            }
            return nil
        }()

        let sessionId = param("watch") ?? param("session") ?? targetSessionId
        let externalId = param("id")
        let mediaType: CinemaMediaType = {
            if let raw = param("type")?.lowercased(), let parsed = CinemaMediaType(rawValue: raw) {
                return parsed
            }
            if let ext = externalId, ext.lowercased().hasPrefix("mal:") {
                return .anime
            }
            return .movie
        }()

        var tmdbId = param("tmdb").flatMap(Int.init)
        var imdbId = param("imdb").flatMap { $0.isEmpty ? nil : $0 }
        var malId = param("mal").flatMap(Int.init)
        if let ext = externalId {
            if tmdbId == nil, ext.hasPrefix("tmdb:") { tmdbId = Int(ext.dropFirst(5)) }
            if malId == nil, ext.hasPrefix("mal:") { malId = Int(ext.dropFirst(4)) }
            if imdbId == nil, ext.hasPrefix("imdb:") {
                let val = String(ext.dropFirst(5))
                imdbId = val.isEmpty ? nil : val
            }
        }

        let season = max(1, param("s").flatMap(Int.init) ?? 1)
        let episode = max(1, param("e").flatMap(Int.init) ?? 1)
        let animeAudio = param("audio").flatMap { AnimeAudioTrack(rawValue: $0.lowercased()) }
        let provider: EmbedProviderID? = {
            if let raw = param("provider")?.lowercased(), let parsed = EmbedProviderID(rawValue: raw) {
                return parsed
            }
            if let right = card.kickerRight?.trimmingCharacters(in: .whitespacesAndNewlines), !right.isEmpty {
                return EmbedProviderID.allCases.first {
                    $0.displayName.caseInsensitiveCompare(right) == .orderedSame || $0.rawValue.caseInsensitiveCompare(right) == .orderedSame
                }
            }
            return nil
        }()
        let posterPath = param("poster") ?? card.cinemaMovies?.first?.posterUrl

        return WatchTogetherCardPayload(
            sessionId: sessionId,
            mediaType: mediaType,
            externalId: externalId,
            tmdbId: tmdbId,
            imdbId: imdbId,
            malId: malId,
            season: season,
            episode: episode,
            animeAudio: animeAudio,
            provider: provider,
            posterPath: posterPath
        )
    }

    private func joinWatchTogether(parsed: WatchTogetherCardPayload, card: ChatRichCard) {
        let fallbackItem: CinemaPlaybackItem? = (parsed.tmdbId != nil || parsed.malId != nil || (parsed.imdbId?.isEmpty == false))
            ? CinemaPlaybackItem(
                mediaType: parsed.mediaType,
                tmdbId: parsed.tmdbId,
                imdbId: parsed.imdbId,
                malId: parsed.malId,
                title: card.title,
                posterPath: parsed.posterPath,
                season: parsed.season,
                episode: parsed.episode,
                animeAudio: parsed.animeAudio
            )
            : nil

        if let sessionId = parsed.sessionId, !sessionId.isEmpty {
            CinemaWatchStore.shared.joinWatchTogether(
                sessionId: sessionId,
                fallbackItem: fallbackItem,
                provider: parsed.provider
            )
        } else if let externalId = parsed.externalId, !externalId.isEmpty {
            CinemaWatchStore.shared.openFromDeepLink(
                sessionId: nil,
                mediaType: parsed.mediaType,
                externalId: externalId,
                season: parsed.season,
                episode: parsed.episode,
                provider: parsed.provider
            )
        } else {
            store.showBanner(AppStrings.t("Sesi nonton tidak tersedia", en: "Watch session unavailable"))
        }
    }

    private func cinemaShareCardView(_ card: ChatRichCard, sourceMessage: ChatMessageRecord) -> some View {
        let queryItems = card.actionURL.flatMap { URLComponents(string: $0)?.queryItems } ?? []
        func param(_ name: String) -> String? { queryItems.first(where: { $0.name.lowercased() == name })?.value }
        let mediaType = param("type").flatMap { CinemaMediaType(rawValue: $0.lowercased()) } ?? .movie
        let tmdbId = param("tmdb").flatMap(Int.init)
        let malId = param("mal").flatMap(Int.init)
        let year = param("year").flatMap(Int.init)
        let rating = param("rating").flatMap(Double.init)
        let duration = param("duration")
        let studio = param("studio")
        let overview = param("overview")
        let platforms: [CinemaStreamingPlatform] = (param("platforms") ?? "")
            .split(separator: ",")
            .compactMap { CinemaStreamingPlatform(rawValue: String($0).trimmingCharacters(in: .whitespaces)) }
        let posterRaw = param("poster")
        let backdropRaw = param("backdrop")
        let resolveImg: (String?, String) -> URL? = { raw, size in
            guard let s = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
            return (s.hasPrefix("http://") || s.hasPrefix("https://")) ? URL(string: s) : URL(string: "https://image.tmdb.org/t/p/\(size)\(s)")
        }
        let posterURL = resolveImg(posterRaw, "w342")
        let heroURL = resolveImg(backdropRaw, "w780") ?? posterURL
        let target = CinemaDetailTarget(
            mediaType: mediaType, tmdbId: tmdbId, malId: malId, title: card.title,
            posterURL: posterRaw, backdropURL: backdropRaw, overview: overview,
            year: year, rating: rating, durationText: duration, studioName: studio, platforms: platforms
        )
        let playbackItem = CinemaPlaybackItem(
            mediaType: mediaType, tmdbId: tmdbId, malId: malId, title: card.title,
            posterPath: posterRaw, backdropPath: backdropRaw, overview: overview,
            season: 1, episode: 1, animeAudio: mediaType == .anime ? .sub : nil
        )
        let hasPlayableId = (tmdbId ?? 0) > 0 || (malId ?? 0) > 0
        let subMetaParts: [String] = [
            year.map { "\($0)" },
            duration.flatMap { $0.isEmpty ? nil : $0 }
        ].compactMap { $0 }
        let heroSubtitle = subMetaParts.isEmpty ? card.subtitle : subMetaParts.joined(separator: " · ")

        return VStack(alignment: .leading, spacing: 0) {
            // 16:9 Full-Bleed Cinema Backdrop + Floating Mini Poster Inset
            ZStack(alignment: .bottomLeading) {
                CachedRemoteImage(url: heroURL, maxPixelSize: 560) { $0.resizable().scaledToFill() } placeholder: {
                    theme.surface2.overlay(Image(systemName: mediaType == .tv ? "tv" : "film").font(.system(size: 22)).foregroundStyle(theme.mutedInk))
                }
                .frame(width: 292, height: 158)
                .contentShape(Rectangle())
                .clipped()

                LinearGradient(
                    stops: [
                        .init(color: Color.black.opacity(0.32), location: 0.0),
                        .init(color: Color.black.opacity(0.08), location: 0.36),
                        .init(color: Color.black.opacity(0.86), location: 1.0)
                    ],
                    startPoint: .top, endPoint: .bottom
                )

                // Top Frosted Pills (Media Type + Rating)
                VStack {
                    HStack(spacing: 6) {
                        Text(mediaType.label)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8).frame(height: 22)
                            .background(Color.black.opacity(0.54), in: Capsule())
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.20), lineWidth: 0.5))

                        Spacer(minLength: 4)

                        if let rating, rating > 0 {
                            HStack(spacing: 3) {
                                Image(systemName: "star.fill").font(.system(size: 9)).foregroundStyle(SemanticPalette.gold(isLight: false))
                                Text(String(format: "%.1f", rating))
                                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(.white)
                            }
                            .padding(.horizontal, 8).frame(height: 22)
                            .background(Color.black.opacity(0.54), in: Capsule())
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.20), lineWidth: 0.5))
                        }

                        slashCardDismissButton(for: sourceMessage)
                    }
                    .padding(10)
                    Spacer()
                }

                // Bottom-Left Mini 2:3 Poster Inset + Title Overlay
                HStack(alignment: .bottom, spacing: 10) {
                    if let posterURL {
                        CachedRemoteImage(url: posterURL, maxPixelSize: 180) { $0.resizable().scaledToFill() } placeholder: {
                            theme.surface2
                        }
                        .frame(width: 44, height: 64)
                        .contentShape(Rectangle())
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.white.opacity(0.28), lineWidth: 0.7))
                        .shadow(color: Color.black.opacity(0.45), radius: 5, y: 2)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(card.title)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .shadow(color: Color.black.opacity(0.65), radius: 3, y: 1)

                        Text(heroSubtitle)
                            .font(.system(size: 11.5).monospacedDigit())
                            .foregroundStyle(Color.white.opacity(0.84))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
            }
            .frame(width: 292, height: 158)
            .contentShape(Rectangle())
            .clipped()
            .onTapGesture {
                Haptics.tap()
                store.pendingSharedCinemaDetail = target
            }

            // Body: Glowing SVG Platforms + Studio + 2-Line Synopsis + Timestamp
            VStack(alignment: .leading, spacing: 8) {
                if !platforms.isEmpty || (studio?.isEmpty == false) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(platforms.prefix(2)) { platform in
                                CinemaPlatformBadgeChip(platform: platform, compact: true)
                            }
                            if let studio, !studio.isEmpty {
                                Text(studio)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(theme.secondaryInk)
                                    .lineLimit(1)
                                    .padding(.horizontal, 8).frame(height: 24)
                                    .background(theme.surface2, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(theme.separator.opacity(0.5), lineWidth: 0.5))
                            }
                        }
                    }
                }

                if let overview, !overview.isEmpty {
                    Text(overview)
                        .font(.system(size: 12))
                        .foregroundStyle(theme.secondaryInk)
                        .lineSpacing(2.5)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }

                HStack {
                    Text(card.kickerLeft)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(theme.mutedInk)
                    Spacer()
                    Text(Self.timeString(sourceMessage.createdDate))
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(theme.mutedInk)
                }

                // 3 Compact Native Actions (Putar · Bareng · Detail)
                HStack(spacing: 7) {
                    Button {
                        Haptics.tap()
                        dismissKeyboard()
                        activeTray = .none
                        if hasPlayableId {
                            CinemaWatchStore.shared.playSolo(playbackItem)
                        } else {
                            store.pendingSharedCinemaDetail = target
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "play.fill").font(.system(size: 10.5, weight: .medium))
                            Text(AppStrings.t("Putar", en: "Play")).font(.system(size: 12.5, weight: .semibold))
                        }
                        .foregroundStyle(theme.accentInk)
                        .frame(maxWidth: .infinity).frame(height: 34)
                        .background(theme.accent, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.96))

                    Button {
                        Haptics.tap()
                        dismissKeyboard()
                        activeTray = .none
                        if hasPlayableId {
                            let inCall = CinemaWatchStore.shared.isPartnerCallActive
                            CinemaWatchStore.shared.startWatchTogether(playbackItem, fromActiveCall: inCall, sendChatInvite: !inCall)
                        } else {
                            store.pendingSharedCinemaDetail = target
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "person.2").font(.system(size: 11, weight: .medium))
                            Text(AppStrings.t("Bareng", en: "Together")).font(.system(size: 12, weight: .medium))
                        }
                        .foregroundStyle(theme.ink)
                        .frame(maxWidth: .infinity).frame(height: 34)
                        .background(theme.surface2, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.5))
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.96))

                    Button {
                        Haptics.tap()
                        dismissKeyboard()
                        activeTray = .none
                        store.pendingSharedCinemaDetail = target
                    } label: {
                        Image(systemName: "info.circle")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(theme.secondaryInk)
                            .frame(width: 36, height: 34)
                            .background(theme.surface2, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.5))
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.94))
                    .accessibilityLabel(AppStrings.t("Lihat Detail", en: "View Details"))
                }
            }
            .padding(12)
        }
        .frame(width: 292, alignment: .leading)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(theme.separator.opacity(0.65), lineWidth: 0.6))
        .shadow(color: .black.opacity(theme.isLight ? 0.06 : 0.22), radius: 8, y: 2)
    }

    private func resolvedCinemaMovies(from card: ChatRichCard) -> [CinemaCardMovie] {
        if let structured = card.cinemaMovies, !structured.isEmpty {
            return structured
        }
        return card.subtitle
            .components(separatedBy: "\n")
            .compactMap { line in
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                guard trimmed.hasPrefix("MOVIE|") else { return nil }
                let parts = trimmed.components(separatedBy: "|")
                guard parts.count >= 2 else { return nil }
                let title = parts[1].trimmingCharacters(in: .whitespaces)
                guard !title.isEmpty else { return nil }
                let details = parts.count >= 3 ? parts[2].trimmingCharacters(in: .whitespaces) : ""
                let isWatchlist = parts.count >= 4 && parts[3].trimmingCharacters(in: .whitespaces).uppercased() == "WATCHLIST"
                return CinemaCardMovie(
                    title: title,
                    posterUrl: nil,
                    tixUrl: nil,
                    ageRating: nil,
                    genreDuration: nil,
                    price: nil,
                    details: details,
                    inWatchlist: isWatchlist,
                    showtimes: []
                )
            }
    }

    private func quickAddCinemaMovieToWatchlist(_ movie: CinemaCardMovie) {
        let key = CinemaTitleMatcher.normalize(movie.title)
        guard !addingCinemaTitles.contains(key) else { return }
        addingCinemaTitles.insert(key)
        Haptics.tap()
        Task {
            defer { addingCinemaTitles.remove(key) }
            if let tmdbItem = await CinemaTmdbLookupCache.shared.resolveMovie(
                title: movie.title,
                fallbackPoster: movie.posterUrl,
                addedBy: store.activeProfile.rawValue
            ) {
                await store.addMovie(tmdbItem)
            } else {
                let slug = key.replacingOccurrences(of: " ", with: "-")
                let fallback = MovieItem(
                    id: "cinema-\(slug)",
                    tmdbId: nil,
                    title: movie.title,
                    year: Calendar.current.component(.year, from: Date()),
                    posterUrl: movie.posterUrl ?? "",
                    backdropUrl: nil,
                    genres: nil,
                    durationMinutes: nil,
                    overview: nil,
                    tmdbRating: nil,
                    status: "watchlist",
                    addedBy: store.activeProfile.rawValue,
                    watchedDate: nil,
                    ratingSavero: nil,
                    ratingSoffie: nil,
                    notes: nil
                )
                await store.addMovie(fallback)
            }
        }
    }

    private func cinemaShowtimesCardView(_ card: ChatRichCard, sourceMessage: ChatMessageRecord) -> some View {
        let messageId = sourceMessage.id
        let movies = resolvedCinemaMovies(from: card)
        let isExpanded = expandedCinemaCardIds.contains(messageId)
        let collapsedLimit = 7
        let visibleMovies = (isExpanded || movies.count <= collapsedLimit) ? movies : Array(movies.prefix(collapsedLimit))
        let hiddenCount = max(0, movies.count - visibleMovies.count)

        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(card.kickerLeft)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(theme.mutedInk)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if let right = card.kickerRight, !right.isEmpty {
                        Text(right)
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(theme.secondaryInk)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    slashCardDismissButton(for: sourceMessage)
                }
                Text(card.title)
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundStyle(theme.ink)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            Rectangle().fill(theme.separator.opacity(0.65)).frame(height: 0.5)

            VStack(spacing: 0) {
                ForEach(Array(visibleMovies.enumerated()), id: \.element.id) { idx, movie in
                    cinemaMovieRow(movie: movie)

                    if idx < visibleMovies.count - 1 {
                        Rectangle()
                            .fill(theme.separator.opacity(0.45))
                            .frame(height: 0.5)
                            .padding(.leading, 62)
                    }
                }
            }
            .padding(.vertical, 2)

            if hiddenCount > 0 || (isExpanded && movies.count > collapsedLimit) {
                Rectangle().fill(theme.separator.opacity(0.50)).frame(height: 0.5)
                Button {
                    Haptics.selection()
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                        if isExpanded {
                            expandedCinemaCardIds.remove(messageId)
                        } else {
                            expandedCinemaCardIds.insert(messageId)
                        }
                    }
                } label: {
                    Text(isExpanded
                         ? AppStrings.t("Tampilkan lebih ringkas", en: "Show fewer")
                         : AppStrings.t("Lihat \(hiddenCount) film lainnya", en: "Show \(hiddenCount) more"))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(theme.secondaryInk)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            Rectangle().fill(theme.separator.opacity(0.65)).frame(height: 0.5)

            Button {
                Haptics.tap()
                dismissKeyboard()
                activeTray = .none
                let targetUrl = CinemaCardMovie.normalizeSemarangTixURL(raw: card.actionURL) ?? TixIdLauncher.webHomeURL
                activeSheet = .tixBrowser(targetUrl, movies.count == 1 ? movies[0].title : "TIX ID")
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "ticket.fill")
                        .font(.system(size: 12, weight: .semibold))
                    Text(card.actionLabel ?? AppStrings.t("Buka TIX ID", en: "Open TIX ID"))
                        .font(.system(size: 13.5, weight: .semibold))
                }
                .foregroundStyle(theme.accent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .frame(width: 300)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(theme.separator.opacity(0.65), lineWidth: 0.6)
        )
    }

    private func cinemaMovieRow(movie: CinemaCardMovie) -> some View {
        let isSaved = CinemaTitleMatcher.findMatch(title: movie.title, in: store.movies) != nil
        let normKey = CinemaTitleMatcher.normalize(movie.title)
        let isAdding = addingCinemaTitles.contains(normKey)
        let goldColor = SemanticPalette.gold(isLight: theme.isLight)
        let agePriceMeta: String? = {
            if let age = movie.ageRating, !age.isEmpty, let price = movie.price, !price.isEmpty {
                return "\(age) · \(price)"
            }
            return nil
        }()

        return HStack(alignment: .center, spacing: 10) {
            Button {
                Haptics.tap()
                dismissKeyboard()
                activeTray = .none
                activeSheet = .cinemaMovie(movie)
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    CinemaMiniPosterView(
                        title: movie.title,
                        primaryPosterURL: movie.posterUrl
                    )

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text(movie.title)
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(theme.ink)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)

                            if isSaved {
                                Text("Watchlist")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(goldColor)
                                    .padding(.horizontal, 5.5)
                                    .padding(.vertical, 1.5)
                                    .background(goldColor.opacity(0.14), in: Capsule())
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                        }

                        if let meta = agePriceMeta {
                            Text(meta)
                                .font(.system(size: 11, weight: .medium).monospacedDigit())
                                .foregroundStyle(theme.mutedInk)
                                .lineLimit(1)
                        }

                        if !movie.details.isEmpty {
                            Text(movie.details)
                                .font(.system(size: 11.5).monospacedDigit())
                                .foregroundStyle(theme.secondaryInk)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                if isSaved {
                    Haptics.tap()
                    dismissKeyboard()
                    activeTray = .none
                    activeSheet = .cinemaMovie(movie)
                } else {
                    quickAddCinemaMovieToWatchlist(movie)
                }
            } label: {
                Group {
                    if isAdding {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(theme.accent)
                    } else {
                        Image(systemName: isSaved ? "checkmark" : "plus")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(isSaved ? SemanticPalette.success : theme.accent)
                    }
                }
                .frame(width: 28, height: 28)
                .background(
                    (isSaved ? SemanticPalette.success.opacity(0.12) : theme.accent.opacity(0.12)),
                    in: Circle()
                )
            }
            .buttonStyle(GelatinousPressStyle(scale: 0.90))
            .disabled(isAdding)
            .accessibilityLabel(isSaved ? "Sudah di Watchlist" : "Tambah ke Watchlist")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9.5)
    }

    private func morningBriefingCardView(_ card: ChatRichCard) -> some View {
        let rows: [(key: String, value: String)] = card.subtitle
            .components(separatedBy: "\n")
            .compactMap { line in
                let parts = line.split(separator: "|", maxSplits: 1)
                guard parts.count == 2 else { return nil }
                return (String(parts[0]).trimmingCharacters(in: .whitespaces), String(parts[1]).trimmingCharacters(in: .whitespaces))
            }

        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: "sun.horizon.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(SemanticPalette.warning)
                    Text(card.kickerLeft)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.secondaryInk)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if let right = card.kickerRight, !right.isEmpty {
                        Text(right)
                            .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(theme.accent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(theme.accent.opacity(0.12), in: Capsule())
                    }
                }

                Text(card.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(theme.ink)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            Rectangle().fill(theme.separator.opacity(0.65)).frame(height: 0.5)

            VStack(alignment: .leading, spacing: 9) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(alignment: .top, spacing: 9) {
                        Image(systemName: briefingIcon(for: row.key))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(briefingTint(for: row.key))
                            .frame(width: 18, alignment: .center)
                            .padding(.top, 1)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(briefingLabel(for: row.key))
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(theme.mutedInk)
                            Text(row.value)
                                .font(.system(size: 12.5))
                                .foregroundStyle(theme.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            if let label = card.actionLabel, !label.isEmpty {
                Rectangle().fill(theme.separator.opacity(0.65)).frame(height: 0.5)
                Button {
                    Haptics.tap()
                    handleCardAction(card)
                } label: {
                    Text(label)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(theme.accent)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(width: 274)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(theme.separator.opacity(0.65), lineWidth: 0.6))
    }

    private func briefingIcon(for key: String) -> String {
        switch key.uppercased() {
        case "CUACA": return "cloud.sun.fill"
        case "SHIFT": return "stethoscope"
        case "AGENDA": return "calendar.badge.clock"
        default: return "sparkles"
        }
    }

    private func briefingTint(for key: String) -> Color {
        switch key.uppercased() {
        case "CUACA": return SemanticPalette.info
        case "SHIFT": return theme.accent
        case "AGENDA": return SemanticPalette.warning
        default: return SemanticPalette.success
        }
    }

    private func briefingLabel(for key: String) -> String {
        switch key.uppercased() {
        case "CUACA": return AppStrings.t("Cuaca Hari Ini", en: "Today's Weather")
        case "SHIFT": return AppStrings.t("Shift Soffie", en: "Soffie's Shift")
        case "AGENDA": return AppStrings.t("Agenda & Pengingat", en: "Agenda & Reminders")
        default: return AppStrings.t("Catatan Mimo", en: "Mimo's Note")
        }
    }

    private func scheduleTimetableCardView(_ card: ChatRichCard, sourceMessage: ChatMessageRecord) -> some View {
        let allLines = card.subtitle
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let noteLine = allLines.first(where: { $0.hasPrefix("NOTE|") }).map { String($0.dropFirst(5)).trimmingCharacters(in: .whitespaces) }
        let rows = allLines.filter { !$0.hasPrefix("NOTE|") }

        return VStack(alignment: .leading, spacing: 0) {
            // Header Band (1-Line Non-Wrapping Reminder Badge + Clean Title)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "calendar.badge.clock")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(theme.accent)
                    Text(card.kickerLeft)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.secondaryInk)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if let right = card.kickerRight, !right.isEmpty {
                        Text(right)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(right.contains("🔔") ? SemanticPalette.success : theme.secondaryInk)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background((right.contains("🔔") ? SemanticPalette.success : theme.secondaryInk).opacity(0.14), in: Capsule())
                    }
                    slashCardDismissButton(for: sourceMessage)
                }
                Text(card.title)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(theme.ink)
                    .lineLimit(2)

                if let noteLine, !noteLine.isEmpty {
                    Text(noteLine)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(theme.secondaryInk)
                        .lineLimit(2)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 13)
            .padding(.bottom, 10)

            Rectangle().fill(theme.separator.opacity(0.65)).frame(height: 0.5)

            // Neat Aligned Timetable Rows
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { idx, rawLine in
                    let parts = rawLine.components(separatedBy: "|")
                    let leftDate = parts.count >= 2 ? parts[0].trimmingCharacters(in: .whitespaces) : ""
                    let rightDetail = parts.count >= 2 ? parts.dropFirst().joined(separator: " ").trimmingCharacters(in: .whitespaces) : rawLine
                    let badgeColor = Self.scheduleBadgeColor(for: rightDetail, fallback: theme.accent)

                    HStack(spacing: 9) {
                        if !leftDate.isEmpty {
                            Text(leftDate)
                                .font(.system(size: 11.5, weight: .bold).monospacedDigit())
                                .foregroundStyle(badgeColor)
                                .frame(minWidth: 50, alignment: .leading)
                        }

                        Circle()
                            .fill(badgeColor)
                            .frame(width: 6, height: 6)

                        Text(rightDetail)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(theme.ink)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7.5)

                    if idx < rows.count - 1 {
                        Rectangle()
                            .fill(theme.separator.opacity(0.45))
                            .frame(height: 0.5)
                            .padding(.leading, 14)
                    }
                }
            }
            .padding(.vertical, 3)

            Rectangle().fill(theme.separator.opacity(0.65)).frame(height: 0.5)

            // Dual Action Footer: 1-Tap Manual Edit + Open Agenda
            HStack(spacing: 0) {
                Button {
                    Haptics.tap()
                    dismissKeyboard()
                    activeSheet = .editSchedule(sourceMessage)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "pencil")
                            .font(.system(size: 12, weight: .semibold))
                        Text(AppStrings.t("Edit Jadwal", en: "Edit"))
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(theme.ink)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Rectangle()
                    .fill(theme.separator.opacity(0.65))
                    .frame(width: 0.5, height: 22)

                Button {
                    Haptics.tap()
                    handleCardAction(card)
                } label: {
                    HStack(spacing: 4) {
                        Text(AppStrings.t("Agenda", en: "Agenda"))
                            .font(.system(size: 13, weight: .semibold))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10.5, weight: .bold))
                    }
                    .foregroundStyle(theme.accent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(width: 286)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(theme.separator.opacity(0.65), lineWidth: 0.6)
        )
        .shadow(color: .black.opacity(theme.isLight ? 0.06 : 0.22), radius: 10, y: 3)
    }

    private static func scheduleBadgeColor(for detail: String, fallback: Color) -> Color {
        let lower = detail.lowercased()
        if lower.contains("pagi") { return SemanticPalette.shiftPagi }
        if lower.contains("siang") { return SemanticPalette.shiftSiang }
        if lower.contains("malam") { return SemanticPalette.shiftMalam }
        if lower.contains("lepas") { return SemanticPalette.shiftLepasJaga }
        if lower.contains("libur") || lower.contains("off") { return SemanticPalette.shiftLibur }
        return fallback
    }

    // MARK: - Message Info Sheet

    func messageInfoSheet(_ msg: ChatMessageRecord) -> some View {
        NavigationStack {
            VStack(spacing: 16) {
                Text(msg.previewSnippet)
                    .font(.system(size: 15))
                    .foregroundStyle(theme.accentInk)
                    .padding(.leading, 14)
                    .padding(.trailing, 20)
                    .padding(.vertical, 10)
                    .background(theme.accent, in: ChatBubbleShape(isMine: true, hasTail: true))
                    .frame(maxWidth: .infinity, alignment: .trailing)

                VStack(spacing: 0) {
                    HStack {
                        HStack(spacing: -5) {
                            Image(systemName: "checkmark")
                            Image(systemName: "checkmark")
                        }
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color(red: 0.25, green: 0.78, blue: 1.0))
                        Text(AppStrings.readStatus)
                            .font(.system(size: 14.5, weight: .medium))
                            .foregroundStyle(theme.ink)
                        Spacer()
                        Text(msg.readDate.map(Self.fullDateTime) ?? "—")
                            .font(.system(size: 13.5).monospacedDigit())
                            .foregroundStyle(theme.secondaryInk)
                    }
                    .padding(15)

                    Rectangle().fill(theme.separator).frame(height: 0.5).padding(.leading, 15)

                    HStack {
                        HStack(spacing: -5) {
                            Image(systemName: "checkmark")
                            Image(systemName: "checkmark")
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.mutedInk)
                        Text(AppStrings.sentStatus)
                            .font(.system(size: 14.5, weight: .medium))
                            .foregroundStyle(theme.ink)
                        Spacer()
                        Text(Self.fullDateTime(msg.deliveredDate ?? msg.createdDate))
                            .font(.system(size: 13.5).monospacedDigit())
                            .foregroundStyle(theme.secondaryInk)
                    }
                    .padding(15)
                }
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                Spacer()
            }
            .padding(18)
            .background(theme.canvas.ignoresSafeArea())
            .navigationTitle(AppStrings.t("Info Pesan", en: "Message info"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(AppStrings.done) { activeSheet = nil }
                        .foregroundStyle(theme.accent)
                }
            }
        }
        .presentationDetents([.fraction(0.38)])
    }

    // MARK: - Live Streaming Bubble + Authentic Gravi Typing Indicator (Instant TTFT Feedback!)

    var mimoTypingRow: some View {
        let streaming = store.mimoStreamingText
        let statusLabel = store.mimoStreamingStatus

        return HStack(alignment: .bottom, spacing: 6) {
            if !streaming.isEmpty {
                MimoBlobView(mode: .mini, size: 28, animated: false)

                let bubbleShape = ChatBubbleShape(isMine: false, hasTail: true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(streaming)
                        .font(.system(size: 15.5))
                        .foregroundStyle(theme.incomingInk)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 5) {
                        Circle()
                            .fill(theme.accent)
                            .frame(width: 5.5, height: 5.5)
                        Text(AppStrings.t("Menulis...", en: "Writing..."))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(theme.mutedInk)
                    }
                }
                .padding(.leading, 19)
                .padding(.trailing, 14)
                .padding(.top, 9)
                .padding(.bottom, 8)
                .background { bubbleShape.fill(theme.incomingBubble) }
                .overlay { bubbleShape.strokeBorder(theme.separator.opacity(0.55), lineWidth: 0.5) }
                .frame(maxWidth: 280, alignment: .leading)
            } else {
                MimoBlobView(mode: .typing, size: 54)

                VStack(alignment: .leading, spacing: 5) {
                    if let statusLabel, !statusLabel.isEmpty {
                        HStack(spacing: 6) {
                            ProgressView()
                                .scaleEffect(0.72)
                                .tint(theme.accent)
                            Text(statusLabel)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(theme.ink)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 9)
                        .background(theme.incomingBubble, in: Capsule())
                        .overlay(Capsule().strokeBorder(theme.separator.opacity(0.55), lineWidth: 0.5))
                    } else {
                        TimelineView(.animation(minimumInterval: ThermalGuard.shared.animationInterval(normalFps: 36.0, constrainedFps: 18.0), paused: ThermalGuard.shared.isCritical)) { ctx in
                            let t = ctx.date.timeIntervalSinceReferenceDate
                            HStack(spacing: 5.5) {
                                ForEach(0..<3, id: \.self) { idx in
                                    let phase = t * 4.6 - Double(idx) * 0.82
                                    let u = 0.5 + 0.5 * sin(phase)
                                    let smooth = u * u * (3.0 - 2.0 * u)
                                    Circle()
                                        .fill(theme.secondaryInk.opacity(0.34 + smooth * 0.66))
                                        .frame(width: 7.5, height: 7.5)
                                        .scaleEffect(0.78 + smooth * 0.34)
                                        .offset(y: CGFloat(1.0 - smooth * 3.4))
                                }
                            }
                            .padding(.horizontal, 15)
                            .padding(.vertical, 11)
                            .background(theme.incomingBubble, in: Capsule())
                            .overlay(Capsule().strokeBorder(theme.separator.opacity(0.55), lineWidth: 0.5))
                        }
                    }
                }
                .padding(.bottom, 6)
            }

            Spacer(minLength: 36)
        }
        .padding(.top, 8)
    }
}
