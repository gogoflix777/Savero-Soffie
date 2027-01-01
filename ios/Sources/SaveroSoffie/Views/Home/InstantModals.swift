import PhotosUI
import SwiftUI
import UIKit

// MARK: - 1. Melihat Instan Sheet (Tap Chibi -> Squircle Photo + Curved Caption + Zoom + Cloud Reply)

struct InstantViewerSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let profile: CoupleProfile
    let onOpenComposer: () -> Void
    let onOpenAlbum: () -> Void

    @State private var currentIndex = 0
    @State private var replyDraft = ""
    @State private var isSendingReply = false
    @State private var lightboxItems: [DailyCheckin]?
    @State private var heartBurstToken = 0
    @FocusState private var isReplyFocused: Bool

    private var entries: [DailyCheckin] {
        store.checkins(for: profile)
    }

    private var activeEntry: DailyCheckin? {
        guard !entries.isEmpty else { return nil }
        return entries[min(currentIndex, entries.count - 1)]
    }

    private var activeReplies: [InstantReply] {
        guard let entry = activeEntry else { return [] }
        return Array(store.replies(for: entry).prefix(6).reversed())
    }

    private var isMine: Bool {
        profile == store.activeProfile || store.isAdminActive
    }

    private var displayName: String {
        profile == store.activeProfile ? profile.rawValue : store.partnerDisplayName
    }

    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    // 0. Story Progress Bars (Visible when >1 Instant exists; newest -> older stack)
                    if entries.count > 1 {
                        let visibleBars = min(entries.count, 10)
                        let windowStart = max(0, min(currentIndex - visibleBars / 2, entries.count - visibleBars))
                        HStack(spacing: 4) {
                            ForEach(windowStart..<(windowStart + visibleBars), id: \.self) { idx in
                                Capsule()
                                    .fill(idx == currentIndex ? theme.accent : theme.ink.opacity(idx < currentIndex ? 0.35 : 0.14))
                                    .frame(height: 2.5)
                            }
                        }
                        .animation(.easeOut(duration: 0.18), value: currentIndex)
                    }

                    // 1. Clean Header (Chibi + Name + Time + Counter + Fullscreen Zoom)
                    HStack(spacing: 12) {
                        AnimatedChibiView(
                            profile: profile,
                            mood: activeEntry?.mood ?? store.latestMood(for: profile),
                            size: 42,
                            interactive: false
                        )

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(displayName)
                                    .font(.system(size: 15.5, weight: .semibold))
                                    .foregroundStyle(theme.ink)
                                if profile == store.activeProfile {
                                    Text(AppStrings.t("Kamu", en: "You"))
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(theme.secondaryInk)
                                }
                            }
                            if let entry = activeEntry {
                                let dateText = entry.logDate == store.todayJakarta ? AppStrings.t("Hari ini", en: "Today") : JakartaDate.formatDisplay(entry.logDate)
                                Text(entry.timeLabel.isEmpty ? dateText : "\(dateText) · \(entry.timeLabel)")
                                    .font(.system(size: 12.5).monospacedDigit())
                                    .foregroundStyle(theme.secondaryInk)
                            } else {
                                Text(AppStrings.t("Belum ada Instant", en: "No Instant yet"))
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(theme.secondaryInk)
                            }
                        }

                        Spacer()

                        if entries.count > 1 {
                            Text("\(currentIndex + 1) / \(entries.count)")
                                .font(.system(size: 12, weight: .medium).monospacedDigit())
                                .foregroundStyle(theme.secondaryInk)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(theme.surface, in: Capsule())
                        }

                        if let entry = activeEntry {
                            Button {
                                Haptics.tap()
                                isReplyFocused = false
                                lightboxItems = [entry]
                            } label: {
                                Image(systemName: "arrow.up.left.and.arrow.down.right")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(theme.secondaryInk)
                                    .frame(width: 32, height: 32)
                                    .background(theme.surface, in: Circle())
                            }
                            .buttonStyle(GelatinousPressStyle(scale: 0.92))
                            .accessibilityLabel(AppStrings.t("Perbesar foto", en: "Zoom photo"))
                        }
                    }

                    // 2. Clean 1:1 Squircle Photo Stack (Swipe OR Tap Left/Right to Navigate — Zero Clutter Over Photo!)
                    if !entries.isEmpty {
                        GeometryReader { geo in
                            let cardSide = min(geo.size.width, 354)
                            let squircleRadius = cardSide * 0.22
                            TabView(selection: $currentIndex) {
                                ForEach(Array(entries.enumerated()), id: \.element.id) { idx, entry in
                                    ZStack {
                                        if let url = entry.photoURL {
                                            CachedRemoteImage(
                                                url: url,
                                                thumbURL: entry.thumbURL,
                                                maxPixelSize: 1080,
                                                thumbHash: entry.thumbHash
                                            ) { image in
                                                image
                                                    .resizable()
                                                    .scaledToFill()
                                            } placeholder: {
                                                ZStack {
                                                    theme.surface
                                                    ProgressView().tint(theme.secondaryInk)
                                                }
                                            }
                                        } else {
                                            ZStack {
                                                theme.surface
                                                BundledImage(entry.mood.bundledAssetName(for: profile))
                                                    .scaledToFit()
                                                    .frame(height: 170)
                                            }
                                        }

                                        if let caption = entry.diaryText, !caption.isEmpty {
                                            VStack {
                                                Spacer()
                                                LinearGradient(
                                                    colors: [.clear, .black.opacity(0.45)],
                                                    startPoint: .top,
                                                    endPoint: .bottom
                                                )
                                                .frame(height: cardSide * 0.28)
                                                .allowsHitTesting(false)
                                            }
                                            CurvedSquircleCaption(text: caption)
                                        }

                                        if heartBurstToken > 0 {
                                            InstantHeartBurstOverlay(trigger: heartBurstToken)
                                                .allowsHitTesting(false)
                                        }

                                        // Invisible Story Tap Zones: Left 32% = newer, Right 68% = older (works seamlessly alongside swipe!)
                                        HStack(spacing: 0) {
                                            Color.clear
                                                .contentShape(Rectangle())
                                                .frame(width: cardSide * 0.32)
                                                .onTapGesture {
                                                    if isReplyFocused {
                                                        isReplyFocused = false
                                                    } else if currentIndex > 0 {
                                                        Haptics.selection()
                                                        withAnimation(.easeOut(duration: 0.20)) {
                                                            currentIndex -= 1
                                                        }
                                                    }
                                                }

                                            Color.clear
                                                .contentShape(Rectangle())
                                                .frame(width: cardSide * 0.68)
                                                .onTapGesture {
                                                    if isReplyFocused {
                                                        isReplyFocused = false
                                                    } else if currentIndex < entries.count - 1 {
                                                        Haptics.selection()
                                                        withAnimation(.easeOut(duration: 0.20)) {
                                                            currentIndex += 1
                                                        }
                                                    } else {
                                                        Haptics.tap()
                                                        lightboxItems = [entry]
                                                    }
                                                }
                                        }
                                    }
                                    .frame(width: cardSide, height: cardSide)
                                    .clipShape(RoundedRectangle(cornerRadius: squircleRadius, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: squircleRadius, style: .continuous)
                                            .strokeBorder(theme.ink.opacity(theme.isLight ? 0.08 : 0.12), lineWidth: 0.8)
                                    )
                                    .shadow(color: .black.opacity(theme.isLight ? 0.08 : 0.30), radius: 14, y: 6)
                                    .tag(idx)
                                }
                            }
                            .tabViewStyle(.page(indexDisplayMode: .never))
                            .frame(width: geo.size.width, height: cardSide + 8)
                        }
                        .frame(height: 360)

                        // 2a. Mood & Heart Meter Placed CLEANLY OUTSIDE the Photo Box (/unslop)
                        if let entry = activeEntry {
                            HStack(spacing: 10) {
                                InstantMoodAuraPill(
                                    profile: profile,
                                    mood: entry.mood,
                                    bob: false
                                )

                                Spacer(minLength: 4)

                                InstantLiquidHeartMeterPill(
                                    rating: entry.rating,
                                    canSendLoveReaction: profile != store.activeProfile
                                ) {
                                    sendHeartReaction(for: entry)
                                }
                            }
                            .padding(.top, 2)
                        }
                    } else {
                        VStack(spacing: 12) {
                            AnimatedChibiView(
                                profile: profile,
                                mood: store.latestMood(for: profile),
                                size: 92,
                                interactive: false
                            )
                            Text(AppStrings.t("Belum ada Instant hari ini", en: "No Instant today"))
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(theme.ink)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 44)
                        .background(theme.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    }

                    // 2b. Nightly Mimo AI Photo Story (Context-Grounded from Location, Chat & Shift)
                    if let story = activeEntry?.aiStory, !story.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(AppStrings.t("Catatan Mimo", en: "Mimo's Note"))
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(theme.secondaryInk)
                            Text(story)
                                .font(.system(size: 13.5, weight: .regular))
                                .foregroundStyle(theme.ink)
                                .lineSpacing(3)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(theme.ink.opacity(0.08), lineWidth: 0.75)
                        )
                    }

                    // 3. Scoped & Auto-Expiring Replies for ONLY the Selected Instant Photo!
                    if !activeReplies.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(AppStrings.t("Balasan", en: "Replies"))
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(theme.secondaryInk)

                            ForEach(activeReplies) { reply in
                                let fromMe = reply.authorProfile == store.activeProfile
                                HStack {
                                    if fromMe { Spacer(minLength: 32) }
                                    VStack(alignment: fromMe ? .trailing : .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(reply.text)
                                                .font(.system(size: 14, weight: .regular))
                                                .foregroundStyle(fromMe ? theme.accentInk : theme.ink)
                                            if fromMe || store.isAdminActive {
                                                Button {
                                                    Task { await store.deleteInstantReply(reply) }
                                                } label: {
                                                    Image(systemName: "xmark")
                                                        .font(.system(size: 9, weight: .semibold))
                                                        .foregroundStyle(fromMe ? theme.accentInk.opacity(0.75) : theme.secondaryInk)
                                                }
                                                .buttonStyle(.plain)
                                            }
                                        }
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(
                                            fromMe ? theme.accent : theme.surface,
                                            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                                .strokeBorder(fromMe ? .clear : theme.ink.opacity(0.08), lineWidth: 0.75)
                                        )
                                    }
                                    if !fromMe { Spacer(minLength: 32) }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background { AmbientLiquidBackdrop() }
            // 4. Sticky Locket × Instagram Bottom Bar (Zero Hardcoded Presets! Hugs Keyboard Smoothly!)
            .safeAreaInset(edge: .bottom) {
                bottomActionBar
            }
            .navigationTitle("Instant")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isReplyFocused = false
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(theme.ink)
                    }
                }
            }
            .fullScreenCover(isPresented: Binding(
                get: { lightboxItems != nil },
                set: { if !$0 { lightboxItems = nil } }
            )) {
                if let items = lightboxItems, !items.isEmpty {
                    InstantLightboxView(items: items)
                }
            }
            .task {
                await store.realtime.refreshInstantsFast()
            }
            .onChange(of: entries.count) { _, newCount in
                if currentIndex >= newCount && newCount > 0 {
                    currentIndex = newCount - 1
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .applyAppTheme()
    }

    @ViewBuilder
    private var bottomActionBar: some View {
        if profile == store.activeProfile {
            HStack(spacing: 8) {
                Button {
                    dismiss()
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(220))
                        onOpenComposer()
                    }
                } label: {
                    Label(AppStrings.t("Tambah Instant", en: "Add Instant"), systemImage: "camera.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(theme.accentInk)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(theme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.97))

                Button {
                    dismiss()
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(220))
                        onOpenAlbum()
                    }
                } label: {
                    Label("Album", systemImage: "photo.on.rectangle")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(theme.ink)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(theme.ink.opacity(0.08), lineWidth: 0.75)
                        )
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.97))

                if let entry = activeEntry, isMine {
                    Button(role: .destructive) {
                        Haptics.tap()
                        Task {
                            await store.deleteDailyCheckin(entry)
                            if entries.isEmpty { dismiss() }
                        }
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(SemanticPalette.destructive)
                            .frame(width: 44, height: 44)
                            .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(theme.ink.opacity(0.08), lineWidth: 0.75)
                            )
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.97))
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial)
        } else {
            // Locket × Instagram Floating Glass Reply Pill (ZERO Hardcoded Text Options!)
            let trimmed = replyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
            HStack(spacing: 8) {
                TextField(
                    AppStrings.t("Balas Instant \(displayName)...", en: "Reply to \(displayName)..."),
                    text: $replyDraft
                )
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(theme.ink)
                .focused($isReplyFocused)
                .padding(.horizontal, 16)
                .frame(height: 44)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(theme.ink.opacity(0.10), lineWidth: 0.75))
                .submitLabel(.send)
                .onSubmit { sendTypedReply() }

                if trimmed.isEmpty {
                    Button {
                        if let entry = activeEntry {
                            sendHeartReaction(for: entry)
                        }
                    } label: {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(ThemeEngine.shared.accent)
                            .frame(width: 44, height: 44)
                            .background(.ultraThinMaterial, in: Circle())
                            .overlay(Circle().strokeBorder(theme.ink.opacity(0.10), lineWidth: 0.75))
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.95))
                    .disabled(activeEntry == nil)
                } else {
                    Button { sendTypedReply() } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(theme.accentInk)
                            .frame(width: 44, height: 44)
                            .background(theme.accent, in: Circle())
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.95))
                    .disabled(isSendingReply)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial.opacity(0.85))
            .keyboardProtectedZone("instant-reply")
        }
    }

    private func sendTypedReply() {
        let text = replyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSendingReply, let entry = activeEntry else { return }
        replyDraft = ""
        isSendingReply = true
        isReplyFocused = false
        Task {
            await store.sendInstantReply(
                to: profile,
                checkinId: entry.id,
                text: text,
                instantCaption: entry.diaryText
            )
            isSendingReply = false
        }
    }

    private func sendHeartReaction(for entry: DailyCheckin) {
        guard profile != store.activeProfile else { return }
        Haptics.medium()
        heartBurstToken += 1
        Task {
            await store.sendInstantReply(
                to: profile,
                checkinId: entry.id,
                text: "♡",
                instantCaption: entry.diaryText
            )
        }
    }
}

// MARK: - Calm /unslop Mood & Heart Meter Pills (Placed Outside Photo Box)

private struct InstantMoodAuraPill: View {
    let profile: CoupleProfile
    let mood: MoodExpression
    let bob: Bool

    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        HStack(spacing: 8) {
            BundledImage(mood.bundledHeadAssetName(for: profile))
                .scaledToFit()
                .frame(width: 24, height: 24)

            Text(mood.label)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(theme.ink)
        }
        .padding(.leading, 8)
        .padding(.trailing, 12)
        .padding(.vertical, 7)
        .background(theme.surface, in: Capsule())
        .overlay(Capsule().strokeBorder(theme.separator.opacity(0.75), lineWidth: 0.6))
    }
}

private struct InstantLiquidHeartMeterPill: View {
    let rating: Int
    let canSendLoveReaction: Bool
    let onTap: () -> Void

    @State private var bounceScale: CGFloat = 1.0
    private var theme: ThemeEngine { ThemeEngine.shared }
    private var clampedRating: Int { max(1, min(5, rating)) }

    var body: some View {
        let _ = theme.palette
        Button {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.56)) {
                bounceScale = 1.08
            }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(140))
                withAnimation(.spring(response: 0.28, dampingFraction: 0.76)) {
                    bounceScale = 1.0
                }
            }
            onTap()
        } label: {
            HStack(spacing: 6) {
                HStack(spacing: 3) {
                    ForEach(1...5, id: \.self) { star in
                        let filled = star <= clampedRating
                        Image(systemName: filled ? "heart.fill" : "heart")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(filled ? theme.accent : theme.mutedInk.opacity(0.45))
                    }
                }

                Text("\(clampedRating)/5")
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(theme.secondaryInk)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(theme.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(theme.separator.opacity(0.75), lineWidth: 0.6))
            .scaleEffect(bounceScale)
        }
        .buttonStyle(.plain)
        .allowsHitTesting(canSendLoveReaction)
    }
}

private struct InstantHeartBurstOverlay: View {
    let trigger: Int
    @State private var animate = false

    private let offsets: [(x: CGFloat, y: CGFloat, size: CGFloat, rot: Double)] = [
        (-54, -90, 26, -16),
        (-18, -120, 32, 8),
        (24, -108, 24, 18),
        (58, -76, 22, -10),
        (0, -68, 36, 0)
    ]

    var body: some View {
        ZStack {
            ForEach(Array(offsets.enumerated()), id: \.offset) { idx, spec in
                Image(systemName: "heart.fill")
                    .font(.system(size: spec.size, weight: .bold))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color(red: 1.0, green: 0.56, blue: 0.70), ThemeEngine.shared.accent],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .shadow(color: ThemeEngine.shared.accent.opacity(0.55), radius: 8)
                    .offset(x: animate ? spec.x : 0, y: animate ? spec.y : 20)
                    .rotationEffect(.degrees(animate ? spec.rot : 0))
                    .scaleEffect(animate ? 1.08 : 0.25)
                    .opacity(animate ? 0.0 : 0.98)
                    .animation(
                        .easeOut(duration: 0.85).delay(Double(idx) * 0.04),
                        value: animate
                    )
            }
        }
        .id(trigger)
        .onAppear {
            animate = false
            Task { @MainActor in
                await Task.yield()
                animate = true
            }
        }
    }
}

// MARK: - 2. Photo Lightbox Modal (Swipeable Day Pair + 1.0x <-> 1.55x Smooth Zoom)

struct InstantLightboxView: View {
    let items: [DailyCheckin]
    var initialIndex: Int = 0

    @Environment(\.dismiss) private var dismiss
    @State private var selectedIndex: Int = 0
    @State private var zoomed = false

    private var currentItem: DailyCheckin? {
        guard !items.isEmpty else { return nil }
        return items[min(selectedIndex, items.count - 1)]
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.94)
                .ignoresSafeArea()
                .onTapGesture { dismiss() }

            if let item = currentItem {
                VStack(spacing: 18) {
                    HStack {
                        HStack(spacing: 10) {
                            BundledImage(item.mood.bundledHeadAssetName(for: item.profile))
                                .scaledToFit()
                                .frame(width: 36, height: 36)
                                .padding(2)
                                .background(item.mood.auraColor.opacity(0.24), in: Circle())
                            VStack(alignment: .leading, spacing: 1) {
                                HStack(spacing: 6) {
                                    Text(item.profile.rawValue)
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(.white)
                                    if items.count > 1 {
                                        Text("\(selectedIndex + 1)/\(items.count)")
                                            .font(.caption2.weight(.bold).monospacedDigit())
                                            .foregroundStyle(.white.opacity(0.85))
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2)
                                            .background(.white.opacity(0.16), in: Capsule())
                                    }
                                }
                                Text(item.timeLabel.isEmpty ? JakartaDate.formatDisplay(item.logDate) : "\(JakartaDate.formatDisplay(item.logDate)) · \(item.timeLabel)")
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.72))
                            }
                        }

                        Spacer()

                        Button {
                            Haptics.tap()
                            withAnimation(.spring(response: 0.36, dampingFraction: 0.72)) {
                                zoomed.toggle()
                            }
                        } label: {
                            Image(systemName: zoomed ? "minus.magnifyingglass" : "plus.magnifyingglass")
                                .foregroundStyle(.white)
                                .frame(width: 38, height: 38)
                                .background(.white.opacity(0.16), in: Circle())
                        }

                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.white)
                                .frame(width: 38, height: 38)
                                .background(.white.opacity(0.16), in: Circle())
                        }
                    }
                    .padding(.horizontal, 20)

                    TabView(selection: $selectedIndex) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { idx, entry in
                            ZStack {
                                if let url = entry.photoURL {
                                    CachedRemoteImage(
                                        url: url,
                                        thumbURL: entry.thumbURL,
                                        maxPixelSize: nil,
                                        thumbHash: entry.thumbHash
                                    ) { image in
                                        image
                                            .resizable()
                                            .scaledToFill()
                                            .scaleEffect(zoomed ? 1.55 : 1.0)
                                    } placeholder: {
                                        ProgressView().tint(.white)
                                    }
                                } else {
                                    BundledImage(entry.mood.bundledAssetName(for: entry.profile))
                                        .scaledToFit()
                                        .frame(height: 200)
                                        .scaleEffect(zoomed ? 1.45 : 1.0)
                                }

                                if !zoomed, let caption = entry.diaryText, !caption.isEmpty {
                                    CurvedSquircleCaption(text: caption)
                                }
                            }
                            .frame(width: 344, height: 344)
                            .clipShape(RoundedRectangle(cornerRadius: 344 * 0.22, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 344 * 0.22, style: .continuous)
                                    .strokeBorder(.white.opacity(0.16), lineWidth: 1.2)
                            )
                            .onTapGesture {
                                Haptics.tap()
                                withAnimation(.spring(response: 0.36, dampingFraction: 0.72)) {
                                    zoomed.toggle()
                                }
                            }
                            .tag(idx)
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: items.count > 1 ? .automatic : .never))
                    .frame(height: 368)
                    .onChange(of: selectedIndex) { _, _ in
                        zoomed = false
                    }

                    HStack {
                        InstantMoodAuraPill(profile: item.profile, mood: item.mood, bob: false)
                        Spacer()
                        InstantLiquidHeartMeterPill(rating: item.rating, canSendLoveReaction: false) {}
                    }
                    .padding(.horizontal, 24)

                    if let story = item.aiStory, !story.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(AppStrings.t("Catatan Mimo", en: "Mimo's Note"))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.white.opacity(0.6))
                            Text(story)
                                .font(.system(size: 13.5))
                                .foregroundStyle(.white.opacity(0.9))
                                .lineSpacing(3)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(.white.opacity(0.14), lineWidth: 0.75)
                        )
                        .padding(.horizontal, 24)
                    }
                }
            }
        }
        .onAppear {
            selectedIndex = max(0, min(items.count - 1, initialIndex))
        }
    }
}

// MARK: - 3. Album Instan Sheet (Upgraded Locket Dual-Stack Calendar + Polaroid Grid + Rewind Slideshow)

struct InstantAlbumSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    enum ProfileFilter: String, CaseIterable, Identifiable {
        case all = "Semua"
        case soffie = "Soffie"
        case savero = "Savero"
        var id: String { rawValue }
    }

    enum AlbumLayoutMode: String, CaseIterable, Identifiable {
        case calendar
        case grid
        var id: String { rawValue }
    }

    @State private var filter: ProfileFilter = .all
    @State private var layoutMode: AlbumLayoutMode = .calendar
    @State private var lightboxItems: [DailyCheckin]?
    @State private var rewindItems: [DailyCheckin]?

    private var theme: ThemeEngine { ThemeEngine.shared }

    private var filteredEntries: [DailyCheckin] {
        store.dailyCheckins.filter { entry in
            switch filter {
            case .all: return true
            case .soffie: return entry.profile == .soffie
            case .savero: return entry.profile == .savero
            }
        }
    }

    private var groupedMonths: [(monthKey: String, items: [DailyCheckin])] {
        let grouped = Dictionary(grouping: filteredEntries) { String($0.logDate.prefix(7)) }
        return grouped
            .map { (monthKey: $0.key, items: $0.value) }
            .sorted { $0.monthKey > $1.monthKey }
    }

    var body: some View {
        let _ = theme.palette
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // Editorial Couple Album Summary Header + Layout Mode Toggle
                    HStack(spacing: 12) {
                        ZStack {
                            BundledImage("soffie-head-bahagia")
                                .scaledToFit()
                                .frame(width: 34, height: 34)
                                .padding(3)
                                .background(theme.canvas, in: Circle())
                                .overlay(Circle().strokeBorder(ThemeEngine.shared.accent.opacity(0.55), lineWidth: 1.2))
                                .offset(x: -10)
                            BundledImage("savero-head-bahagia")
                                .scaledToFit()
                                .frame(width: 34, height: 34)
                                .padding(3)
                                .background(theme.canvas, in: Circle())
                                .overlay(Circle().strokeBorder(theme.accent.opacity(0.55), lineWidth: 1.2))
                                .offset(x: 10)
                        }
                        .frame(width: 60)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(AppStrings.t("Album Instant Berdua", en: "Couple Instant Album"))
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(theme.ink)
                            HStack(spacing: 6) {
                                Text("\(filteredEntries.count) \(AppStrings.t("momen", en: "moments"))")
                                Text("·")
                                Image(systemName: "flame.fill")
                                    .font(.system(size: 10))
                                    .foregroundStyle(SemanticPalette.warning)
                                Text("\(store.streakDays) \(AppStrings.days.lowercased())")
                            }
                            .font(.system(size: 12, weight: .medium).monospacedDigit())
                            .foregroundStyle(theme.secondaryInk)
                        }
                        Spacer()

                        // Calendar <-> Grid Toggle Button
                        Button {
                            Haptics.selection()
                            withAnimation(GraviMotion.ui) {
                                layoutMode = (layoutMode == .calendar) ? .grid : .calendar
                            }
                        } label: {
                            Image(systemName: layoutMode == .calendar ? "square.grid.2x2.fill" : "calendar")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(theme.accent)
                                .frame(width: 36, height: 36)
                                .background(theme.canvas, in: Circle())
                                .overlay(Circle().strokeBorder(theme.separator, lineWidth: 0.7))
                        }
                        .buttonStyle(GelatinousPressStyle(scale: 0.90))
                    }
                    .padding(14)
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.6)
                    )

                    // Smooth Liquid Glass Profile Filter Bar
                    LiquidGlassSegmentedControl(
                        items: ProfileFilter.allCases,
                        selection: $filter,
                        title: { $0.rawValue }
                    )

                    if groupedMonths.isEmpty {
                        ContentUnavailableView(
                            "Belum Ada Album Instant",
                            systemImage: "photo.stack",
                            description: Text("Bagikan foto Instant harianmu untuk mulai mengisi kalender kenangan berdua.")
                        )
                        .padding(.top, 30)
                    } else if layoutMode == .calendar {
                        ForEach(groupedMonths, id: \.monthKey) { group in
                            LocketMonthCard(
                                monthKey: group.monthKey,
                                items: group.items,
                                onSelectDay: { dayItems in
                                    Haptics.tap()
                                    lightboxItems = dayItems
                                },
                                onRewind: {
                                    Haptics.medium()
                                    rewindItems = group.items.reversed()
                                }
                            )
                        }
                    } else {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                            ForEach(filteredEntries) { entry in
                                Button {
                                    Haptics.tap()
                                    lightboxItems = [entry]
                                } label: {
                                    albumPolaroidGridCard(entry)
                                }
                                .buttonStyle(GelatinousPressStyle(scale: 0.95))
                            }
                        }
                    }
                }
                .padding(18)
            }
            .background { AmbientLiquidBackdrop() }
            .navigationTitle(AppStrings.t("Album Instan", en: "Instant Album"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(AppStrings.done) { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(theme.accent)
                }
            }
            .fullScreenCover(isPresented: Binding(
                get: { lightboxItems != nil },
                set: { if !$0 { lightboxItems = nil } }
            )) {
                if let items = lightboxItems, !items.isEmpty {
                    InstantLightboxView(items: items)
                }
            }
            .fullScreenCover(isPresented: Binding(
                get: { rewindItems != nil },
                set: { if !$0 { rewindItems = nil } }
            )) {
                if let rewindItems {
                    LocketRewindOverlay(items: rewindItems) {
                        self.rewindItems = nil
                    }
                }
            }
        }
        .applyAppTheme()
    }

    private func albumPolaroidGridCard(_ entry: DailyCheckin) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottomLeading) {
                if let url = entry.photoURL {
                    CachedRemoteImage(
                        url: url,
                        thumbURL: entry.thumbURL,
                        maxPixelSize: 480,
                        thumbHash: entry.thumbHash
                    ) { img in
                        img.resizable().scaledToFill()
                    } placeholder: {
                        theme.surface2
                    }
                } else {
                    ZStack {
                        theme.surface2
                        BundledImage(entry.mood.bundledAssetName(for: entry.profile))
                            .scaledToFit()
                            .padding(16)
                    }
                }

                LinearGradient(
                    colors: [.clear, .black.opacity(0.45)],
                    startPoint: .center,
                    endPoint: .bottom
                )

                HStack(spacing: 4) {
                    BundledImage(entry.mood.bundledHeadAssetName(for: entry.profile))
                        .scaledToFit()
                        .frame(width: 16, height: 16)
                    Text(entry.mood.label)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white)
                    Spacer()
                    HStack(spacing: 1.5) {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 8.5))
                            .foregroundStyle(ThemeEngine.shared.accent)
                        Text("\(entry.rating)")
                            .font(.system(size: 10, weight: .bold).monospacedDigit())
                            .foregroundStyle(.white)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 7)
            }
            .aspectRatio(1, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(entry.profile.rawValue)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(theme.ink)
                    Spacer()
                    Text(JakartaDate.formatDisplay(entry.logDate))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(theme.mutedInk)
                }
                if let cap = entry.diaryText, !cap.isEmpty {
                    Text(cap)
                        .font(.system(size: 11))
                        .foregroundStyle(theme.secondaryInk)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 2)
        }
        .padding(7)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(theme.separator.opacity(0.65), lineWidth: 0.6)
        )
    }
}

private struct LocketMonthCard: View {
    let monthKey: String // YYYY-MM
    let items: [DailyCheckin]
    let onSelectDay: ([DailyCheckin]) -> Void
    let onRewind: () -> Void

    private var theme: ThemeEngine { ThemeEngine.shared }
    private var weekdays: [String] {
        AppStrings.isIndonesian
            ? ["Sen", "Sel", "Rab", "Kam", "Jum", "Sab", "Min"]
            : ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
    }

    private static let monthYearFormatterEN: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US")
        df.dateFormat = "MMMM yyyy"
        return df
    }()

    private var monthMeta: (daysInMonth: Int, leadingBlanks: Int, title: String) {
        let firstYMD = "\(monthKey)-01"
        guard let date = JakartaDate.parse(firstYMD) else {
            return (30, 0, monthKey)
        }
        let cal = Calendar(identifier: .gregorian)
        let days = cal.range(of: .day, in: .month, for: date)?.count ?? 30
        let weekdaySun1 = cal.component(.weekday, from: date) // 1=Sun..7=Sat
        let monFirstOffset = (weekdaySun1 + 5) % 7
        let title = AppStrings.isIndonesian
            ? JakartaDate.formatMonthYear(firstYMD)
            : Self.monthYearFormatterEN.string(from: date).capitalized
        return (days, monFirstOffset, title)
    }

    private var byDay: [Int: [DailyCheckin]] {
        var map: [Int: [DailyCheckin]] = [:]
        for item in items {
            if let day = Int(item.logDate.suffix(2)) {
                map[day, default: []].append(item)
            }
        }
        return map
    }

    var body: some View {
        let _ = theme.palette
        let meta = monthMeta
        let dayMap = byDay
        let bothDaysCount = dayMap.values.filter { Set($0.map(\.profile)).count >= 2 }.count

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(meta.title)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(theme.ink)
                    Text(bothDaysCount > 0
                         ? AppStrings.t("\(items.count) foto · \(bothDaysCount) hari berdua", en: "\(items.count) photos · \(bothDaysCount) shared days")
                         : AppStrings.t("\(items.count) momen tersimpan", en: "\(items.count) saved moments"))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(theme.secondaryInk)
                }
                Spacer()
                Button(action: onRewind) {
                    Label("Rewind", systemImage: "play.fill")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(theme.accentInk)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(theme.accent, in: Capsule())
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.94))
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: 7), spacing: 8) {
                ForEach(weekdays, id: \.self) { wd in
                    Text(wd)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(theme.mutedInk)
                }

                ForEach(0..<meta.leadingBlanks, id: \.self) { _ in
                    Color.clear.aspectRatio(1, contentMode: .fit)
                }

                ForEach(1...meta.daysInMonth, id: \.self) { day in
                    if let dayItems = dayMap[day], let first = dayItems.first {
                        let both = Set(dayItems.map(\.profile)).count >= 2
                        let second = dayItems.first(where: { $0.profile != first.profile })
                        Button {
                            onSelectDay(dayItems)
                        } label: {
                            ZStack {
                                // Dual-Photo Tilted Polaroid Stack when BOTH Savero & Soffie uploaded on this day!
                                if both, let backItem = second {
                                    dayPhotoSquare(backItem)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .strokeBorder(.white.opacity(0.75), lineWidth: 1)
                                        )
                                        .scaleEffect(0.88)
                                        .rotationEffect(.degrees(-8))
                                        .offset(x: -2.5, y: -2)
                                }

                                ZStack {
                                    dayPhotoSquare(first)

                                    VStack {
                                        HStack {
                                            if !both {
                                                Circle()
                                                    .fill(first.profile == .soffie ? ThemeEngine.shared.accent : SemanticPalette.warningBright)
                                                    .frame(width: 6.5, height: 6.5)
                                                    .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 0.8))
                                                    .padding(3.5)
                                            }
                                            Spacer()
                                            if both {
                                                Image(systemName: "heart.fill")
                                                    .font(.system(size: 6.5, weight: .bold))
                                                    .foregroundStyle(.white)
                                                    .padding(3)
                                                    .background(
                                                        LinearGradient(colors: [ThemeEngine.shared.accent, ThemeEngine.shared.accent], startPoint: .top, endPoint: .bottom),
                                                        in: Circle()
                                                    )
                                                    .padding(2)
                                            }
                                        }
                                        Spacer()
                                        HStack {
                                            Spacer()
                                            Text("\(day)")
                                                .font(.system(size: 8.5, weight: .bold).monospacedDigit())
                                                .foregroundStyle(.white)
                                                .padding(.horizontal, 4)
                                                .padding(.vertical, 1)
                                                .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                                                .padding(2.5)
                                        }
                                    }
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                                        .strokeBorder(
                                            both
                                                ? LinearGradient(colors: [SemanticPalette.warningBright, ThemeEngine.shared.accent], startPoint: .topLeading, endPoint: .bottomTrailing)
                                                : LinearGradient(colors: [.white.opacity(0.80), .white.opacity(0.35)], startPoint: .top, endPoint: .bottom),
                                            lineWidth: both ? 1.8 : 0.9
                                        )
                                )
                                .rotationEffect(.degrees(both ? 2.5 : 0))
                                .shadow(color: .black.opacity(both ? 0.22 : 0.12), radius: 3, y: 1.5)
                            }
                            .aspectRatio(1, contentMode: .fit)
                        }
                        .buttonStyle(GelatinousPressStyle(scale: 0.90))
                    } else {
                        Text("\(day)")
                            .font(.system(size: 10, weight: .medium).monospacedDigit())
                            .foregroundStyle(theme.mutedInk.opacity(0.55))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .aspectRatio(1, contentMode: .fit)
                    }
                }
            }
        }
        .padding(16)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.6)
        )
    }

    @ViewBuilder
    private func dayPhotoSquare(_ item: DailyCheckin) -> some View {
        if let url = item.photoURL {
            CachedRemoteImage(
                url: url,
                thumbURL: item.thumbURL,
                maxPixelSize: 160,
                thumbHash: item.thumbHash
            ) { img in
                img.resizable().scaledToFill()
            } placeholder: {
                theme.surface2
            }
        } else {
            ZStack {
                item.mood.auraColor.opacity(0.22)
                BundledImage(item.mood.bundledHeadAssetName(for: item.profile))
                    .scaledToFit()
                    .padding(5)
            }
        }
    }
}

private struct LocketRewindOverlay: View {
    let items: [DailyCheckin]
    let onFinish: () -> Void
    @State private var index = 0
    @State private var timer: Timer?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if !items.isEmpty {
                let current = items[min(index, items.count - 1)]
                VStack(spacing: 18) {
                    // Segmented Progress Bar
                    HStack(spacing: 4) {
                        ForEach(0..<items.count, id: \.self) { i in
                            Capsule()
                                .fill(i <= index ? ThemeEngine.shared.accent : Color.white.opacity(0.24))
                                .frame(height: 3.5)
                        }
                    }
                    .padding(.horizontal, 20)

                    HStack {
                        Label("Rewind", systemImage: "clock.arrow.circlepath")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                        Spacer()
                        Button(AppStrings.done) {
                            timer?.invalidate()
                            onFinish()
                        }
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.white.opacity(0.18), in: Capsule())
                    }
                    .padding(.horizontal, 20)

                    Spacer()

                    ZStack {
                        if let url = current.photoURL {
                            CachedRemoteImage(
                                url: url,
                                thumbURL: current.thumbURL,
                                maxPixelSize: 960,
                                thumbHash: current.thumbHash
                            ) { img in
                                img.resizable().scaledToFill()
                            } placeholder: {
                                ProgressView().tint(.white)
                            }
                        } else {
                            BundledImage(current.mood.bundledAssetName(for: current.profile))
                                .scaledToFit()
                                .frame(height: 190)
                        }
                        if let caption = current.diaryText, !caption.isEmpty {
                            CurvedSquircleCaption(text: caption)
                        }
                    }
                    .frame(width: 310, height: 310)
                    .clipShape(RoundedRectangle(cornerRadius: 58, style: .continuous))
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    .id(current.id)

                    Text("\(current.profile.rawValue) · \(JakartaDate.formatDisplay(current.logDate))")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(.white.opacity(0.15), in: Capsule())

                    Spacer()
                }
                .padding(.top, 16)
            }
        }
        .onAppear {
            timer = Timer.scheduledTimer(withTimeInterval: 1.4, repeats: true) { _ in
                Task { @MainActor in
                    if index + 1 < items.count {
                        withAnimation(.easeInOut(duration: 0.35)) {
                            index += 1
                        }
                    } else {
                        timer?.invalidate()
                        timer = nil
                        onFinish()
                    }
                }
            }
        }
        .onDisappear {
            timer?.invalidate()
        }
    }
}

// MARK: - 4. 6-Tier Streak Flame Info Sheet (Exact Web Parity + Restore Streak)

struct StreakInfoSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    @State private var selectedLevel: Int = 1
    @State private var isRestoring = false

    private var selectedTier: StreakTier {
        StreakTier.allTiers.first(where: { $0.level == selectedLevel }) ?? StreakTier.allTiers[0]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    // Hero Flame Counter
                    VStack(spacing: 8) {
                        ZStack {
                            Circle()
                                .fill(store.currentStreakTier.outerEnd.opacity(store.isTodayQualified ? 0.22 : 0.08))
                                .frame(width: 108, height: 108)
                                .blur(radius: 18)
                            AnimatedStreakFlameView(
                                tier: store.currentStreakTier,
                                isLit: store.isTodayQualified,
                                size: 58
                            )
                        }

                        Text(AppStrings.t("\(store.streakDays) Hari", en: store.streakDays == 1 ? "1 Day" : "\(store.streakDays) Days"))
                            .font(.system(size: 36, weight: .black, design: .rounded).monospacedDigit())
                            .contentTransition(.numericText())

                        Text(
                            store.isTodayQualified
                                ? AppStrings.t("Streak hari ini menyala — \(store.currentStreakTier.name)", en: "Today's streak is lit — \(store.currentStreakTier.name)")
                                : AppStrings.t("Lengkapi foto Instant & Hati 100% berdua hari ini", en: "Complete today's Instant photo & 100% Heart together")
                        )
                        .font(.caption)
                        .foregroundStyle(ThemeEngine.shared.secondaryInk)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 14)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .appQuietCard(cornerRadius: 22)

                    // Restore Yesterday Streak Card (if available)
                    if store.isStreakRestoreAvailable {
                        HStack(spacing: 12) {
                            Image(systemName: "flame.circle.fill")
                                .font(.title2)
                                .foregroundStyle(SemanticPalette.warning)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(AppStrings.t("Streak Kemarin Terlewat", en: "Yesterday's Streak Missed"))
                                    .font(.subheadline.weight(.bold))
                                Text(AppStrings.t("Pulihkan 1× setiap 7 hari agar nyala tidak putus.", en: "Restore once every 7 days to keep your flame alive."))
                                    .font(.caption2)
                                    .foregroundStyle(ThemeEngine.shared.secondaryInk)
                            }
                            Spacer()
                            Button {
                                isRestoring = true
                                Task {
                                    await store.restoreYesterdayStreak()
                                    isRestoring = false
                                }
                            } label: {
                                if isRestoring {
                                    ProgressView().tint(.white)
                                } else {
                                    Text(AppStrings.t("Pulihkan", en: "Restore"))
                                        .font(.caption.weight(.bold))
                                }
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(SemanticPalette.warning, in: Capsule())
                            .disabled(isRestoring)
                        }
                        .padding(14)
                        .background(SemanticPalette.warning.opacity(0.14), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }

                    // 6-Node Interactive Milestone Timeline
                    VStack(alignment: .leading, spacing: 12) {
                        Text(AppStrings.t("Tingkat Api Streak", en: "Streak Flame Tiers"))
                            .font(.subheadline.weight(.bold))

                        HStack(spacing: 6) {
                            ForEach(StreakTier.allTiers) { tier in
                                let unlocked = store.streakDays >= tier.minDays
                                let isSel = selectedLevel == tier.level
                                Button {
                                    Haptics.tap()
                                    withAnimation(.spring(response: 0.3, dampingFraction: 0.72)) {
                                        selectedLevel = tier.level
                                    }
                                } label: {
                                    VStack(spacing: 5) {
                                        if unlocked {
                                            AnimatedStreakFlameView(tier: tier, isLit: true, size: 17)
                                        } else {
                                            Image(systemName: "lock.fill")
                                                .font(.callout)
                                                .foregroundStyle(Color.secondary.opacity(0.5))
                                        }
                                        Text("\(tier.minDays)d")
                                            .font(.caption2.weight(.bold).monospacedDigit())
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.8)
                                            .foregroundStyle(isSel ? ThemeEngine.shared.accent : ThemeEngine.shared.secondaryInk)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(
                                        isSel ? ThemeEngine.shared.accent.opacity(0.12) : ThemeEngine.shared.surface2,
                                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .strokeBorder(isSel ? ThemeEngine.shared.accent : .clear, lineWidth: 1.5)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        // Selected Tier Detail
                        let unlocked = store.streakDays >= selectedTier.minDays
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                Text(unlocked
                                     ? selectedTier.name
                                     : AppStrings.t("Tingkat \(selectedTier.level): Rahasia Terkunci", en: "Tier \(selectedTier.level): Locked"))
                                    .font(.subheadline.weight(.bold))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                                Spacer(minLength: 4)
                                Text(unlocked
                                     ? AppStrings.t("Terbuka", en: "Unlocked")
                                     : AppStrings.t("Syarat \(selectedTier.minDays) hari", en: "\(selectedTier.minDays) days"))
                                    .font(.caption2.weight(.bold).monospacedDigit())
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .foregroundStyle(unlocked ? .green : ThemeEngine.shared.secondaryInk)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background((unlocked ? Color.green : Color.secondary).opacity(0.14), in: Capsule())
                            }
                            Text(unlocked
                                 ? selectedTier.lore
                                 : AppStrings.t("Terus jaga nyala api harian berdua untuk membuka bentuk api tingkat ini.", en: "Keep your daily flame alive together to unlock this streak tier."))
                                .font(.caption)
                                .foregroundStyle(ThemeEngine.shared.secondaryInk)
                        }
                        .padding(14)
                        .background(ThemeEngine.shared.surface2, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .padding(16)
                    .appQuietCard(cornerRadius: 22)
                }
                .padding(18)
            }
            .background { AmbientLiquidBackdrop() }
            .navigationTitle(AppStrings.t("Streak Cinta", en: "Love Streak"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(AppStrings.done) { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .onAppear {
                selectedLevel = store.currentStreakTier.level
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

// MARK: - 5. Instant Camera & Curved Caption Composer Sheet

struct InstantComposerSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    @State private var selectedMood: MoodExpression = .bahagia
    @State private var rating = 5
    @State private var caption = ""
    @State private var pickerItem: PhotosPickerItem?
    @State private var selectedJPEG: Data?
    @State private var previewImage: UIImage?
    @State private var showCamera = false
    @State private var isSaving = false
    @State private var errorMessage: String?

    private let moodMeterLabels = ["Butuh Peluk", "Kurang Oke", "Tenang & Nyaman", "Senang Banget", "Penuh Cinta"]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    // 1:1 Squircle Live Preview with Curved Caption
                    ZStack {
                        if let previewImage {
                            Image(uiImage: previewImage)
                                .resizable()
                                .scaledToFill()
                        } else {
                            LinearGradient(
                                colors: [ThemeEngine.shared.accent.opacity(0.55), ThemeEngine.shared.accent.opacity(0.22)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            VStack(spacing: 8) {
                                BundledImage(selectedMood.bundledAssetName(for: store.activeProfile))
                                    .scaledToFit()
                                    .frame(height: 120)
                                Text("Ambil kamera atau pilih foto galeri")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(ThemeEngine.shared.secondaryInk)
                            }
                        }

                        if !caption.isEmpty {
                            CurvedSquircleCaption(text: caption)
                        }
                    }
                    .frame(width: 268, height: 268)
                    .clipShape(RoundedRectangle(cornerRadius: 268 * 0.22, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 268 * 0.22, style: .continuous)
                            .strokeBorder(.white.opacity(scheme == .dark ? 0.16 : 0.8), lineWidth: 1.5)
                    )
                    .shadow(color: .black.opacity(0.14), radius: 16, y: 8)

                    // Camera + Gallery Action Row
                    HStack(spacing: 10) {
                        if UIImagePickerController.isSourceTypeAvailable(.camera) {
                            Button {
                                Haptics.tap()
                                showCamera = true
                            } label: {
                                Label("Kamera", systemImage: "camera.fill")
                                    .font(.subheadline.weight(.bold))
                                    .frame(maxWidth: .infinity)
                            }
                            .liquidPrimaryButton()
                        }

                        let hasPhoto = previewImage != nil
                        PhotosPicker(selection: $pickerItem, matching: .images) {
                            Label(hasPhoto ? "Ganti Galeri" : "Pilih Galeri", systemImage: "photo.on.rectangle.angled")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .liquidSecondaryButton()
                    }

                    // Live Curved Caption Input (max 42 chars)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Caption Melengkung (Opsional)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(ThemeEngine.shared.secondaryInk)
                        TextField("Tulis caption singkat (maks 42 huruf)...", text: $caption)
                            .onChange(of: caption) { _, val in
                                if val.count > 42 { caption = String(val.prefix(42)) }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .background(ThemeEngine.shared.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(ThemeEngine.shared.separator, lineWidth: 1)
                            )
                    }

                    // 5 Puffy Heart Mood Meter
                    VStack(spacing: 8) {
                        HStack {
                            Text("Skor Hari Ini")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(ThemeEngine.shared.secondaryInk)
                            Spacer()
                            Text(moodMeterLabels[max(0, min(4, rating - 1))])
                                .font(.caption.weight(.bold))
                                .foregroundStyle(ThemeEngine.shared.accent)
                        }
                        HStack(spacing: 12) {
                            ForEach(1...5, id: \.self) { star in
                                Button {
                                    Haptics.tap()
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.6)) {
                                        rating = star
                                    }
                                } label: {
                                    Image(systemName: star <= rating ? "heart.fill" : "heart")
                                        .font(.title2)
                                        .foregroundStyle(star <= rating ? ThemeEngine.shared.accent : ThemeEngine.shared.secondaryInk.opacity(0.4))
                                        .scaleEffect(star == rating ? 1.15 : 1.0)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(14)
                    .appleContentCard(cornerRadius: 20)

                    // 6 Chibi Expression Selector
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(MoodExpression.allCases) { mood in
                                let isSel = selectedMood == mood
                                Button {
                                    Haptics.tap()
                                    selectedMood = mood
                                } label: {
                                    VStack(spacing: 4) {
                                        BundledImage(mood.bundledAssetName(for: store.activeProfile))
                                            .scaledToFit()
                                            .frame(height: 44)
                                        Text(mood.label)
                                            .font(.caption2.weight(.bold))
                                    }
                                    .frame(width: 72)
                                    .padding(.vertical, 8)
                                    .background(
                                        isSel ? ThemeEngine.shared.accent.opacity(0.16) : ThemeEngine.shared.surface,
                                        in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                                            .strokeBorder(isSel ? ThemeEngine.shared.accent : ThemeEngine.shared.separator, lineWidth: isSel ? 1.5 : 0.8)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }

                    Button {
                        Task { await save() }
                    } label: {
                        HStack {
                            if isSaving { ProgressView().tint(.white) }
                            Text(isSaving ? "Mengunggah Instant..." : "Simpan Instant ke Cloud")
                                .font(.headline)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .liquidPrimaryButton()
                    .disabled(isSaving)
                }
                .padding(20)
            }
            .background { AmbientLiquidBackdrop() }
            .navigationTitle("Instant Hari Ini")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Batal") { dismiss() }
                }
            }
            .onAppear {
                if let existing = store.todayCheckin(for: store.activeProfile) {
                    selectedMood = existing.mood
                    rating = existing.rating
                    caption = existing.diaryText ?? ""
                }
            }
            .onChange(of: pickerItem) { _, item in
                Task {
                    if let data = try? await item?.loadTransferable(type: Data.self),
                       let uiImg = UIImage(data: data) {
                        processImage(uiImg)
                    }
                }
            }
            .fullScreenCover(isPresented: $showCamera) {
                NativeCameraPicker { img in
                    if let img { processImage(img) }
                    showCamera = false
                }
                .ignoresSafeArea()
                .applyAppTheme()
            }
        }
    }

    private func processImage(_ raw: UIImage) {
        let cropped = cropSquare(raw, maxSide: 1200)
        previewImage = cropped
        selectedJPEG = MediaCompressionEngine.encodeOptimizedJPEG(cropped, quality: 0.78)
            ?? cropped.jpegData(compressionQuality: 0.78)
    }

    private func cropSquare(_ image: UIImage, maxSide: CGFloat) -> UIImage {
        let pxW = image.size.width * image.scale
        let pxH = image.size.height * image.scale
        let side = min(pxW, pxH)
        let origin = CGPoint(x: (pxW - side) * 0.5, y: (pxH - side) * 0.5)
        let targetSide = max(1, floor(min(side, maxSide)))
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        fmt.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: targetSide, height: targetSide), format: fmt)
        return renderer.image { _ in
            let scale = targetSide / max(1, side)
            let drawRect = CGRect(
                x: -origin.x * scale,
                y: -origin.y * scale,
                width: pxW * scale,
                height: pxH * scale
            )
            image.draw(in: drawRect)
        }
    }

    private func save() async {
        isSaving = true
        errorMessage = nil
        do {
            try await store.submitDailyCheckin(
                expression: selectedMood,
                rating: rating,
                diaryText: caption,
                jpegPhotoData: selectedJPEG
            )
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
        isSaving = false
    }
}

// MARK: - Native UIImagePickerController Camera Wrapper

private struct NativeCameraPicker: UIViewControllerRepresentable {
    let onPicked: (UIImage?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPicked: onPicked) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraDevice = .front
        picker.allowsEditing = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let onPicked: (UIImage?) -> Void
        init(onPicked: @escaping (UIImage?) -> Void) { self.onPicked = onPicked }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onPicked(info[.originalImage] as? UIImage)
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onPicked(nil)
        }
    }
}
