import SwiftUI

// MARK: - Telegram / WhatsApp-Style Recent Calls History Sheet (Semua | Tak Terjawab + 1-Tap Callback)

struct CallHistorySheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store

    @State private var filterIndex: Int = 0 // 0 = Semua, 1 = Tak Terjawab
    @State private var isLoading: Bool = true

    private var theme: ThemeEngine { ThemeEngine.shared }

    private var filteredSessions: [CallSessionRecord] {
        let all = store.chat.callHistory
        if filterIndex == 1 {
            return all.filter { $0.status == "missed" || $0.status == "declined" }
        }
        return all
    }

    var body: some View {
        let _ = theme.palette

        NavigationStack {
            VStack(spacing: 0) {
                Picker("", selection: $filterIndex) {
                    Text(AppStrings.t("Semua", en: "All")).tag(0)
                    Text(AppStrings.t("Tak Terjawab", en: "Missed")).tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 12)

                if isLoading && store.chat.callHistory.isEmpty {
                    Spacer()
                    ProgressView().tint(theme.accent)
                    Spacer()
                } else if filteredSessions.isEmpty {
                    Spacer()
                    VStack(spacing: 10) {
                        Image(systemName: filterIndex == 1 ? "phone.badge.checkmark" : "phone.arrow.up.right")
                            .font(.system(size: 32))
                            .foregroundStyle(theme.mutedInk)
                        Text(
                            filterIndex == 1
                                ? AppStrings.t("Tidak ada panggilan tak terjawab", en: "No missed calls")
                                : AppStrings.t("Belum ada riwayat panggilan", en: "No call history yet")
                        )
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(theme.ink)
                        Text(AppStrings.t("Semua panggilan suara & video kalian tersimpan otomatis di sini.", en: "All your voice & video calls appear here automatically."))
                            .font(.system(size: 12.5))
                            .foregroundStyle(theme.secondaryInk)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 36)
                    }
                    Spacer()
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(filteredSessions.enumerated()), id: \.element.id) { idx, rec in
                                callRow(rec)
                                if idx < filteredSessions.count - 1 {
                                    Rectangle()
                                        .fill(theme.separator.opacity(0.6))
                                        .frame(height: 0.5)
                                        .padding(.leading, 66)
                                }
                            }
                        }
                        .background(theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(theme.separator.opacity(0.55), lineWidth: 0.6)
                        )
                        .padding(.horizontal, 16)
                        .padding(.bottom, 24)
                    }
                    .refreshable {
                        await store.chat.loadCallHistory()
                    }
                }
            }
            .background(theme.canvas.ignoresSafeArea())
            .navigationTitle(AppStrings.t("Riwayat Panggilan", en: "Recent Calls"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(AppStrings.done) { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .task {
                isLoading = true
                await store.chat.loadCallHistory()
                isLoading = false
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func callRow(_ rec: CallSessionRecord) -> some View {
        let isOutgoing = (rec.callerProfile == store.activeProfile.rawValue)
        let isMissed = (rec.status == "missed" || rec.status == "declined")
        let statusColor: Color = isMissed ? SemanticPalette.destructive : theme.secondaryInk
        let dirIcon: String = {
            if isMissed { return rec.isVideo ? "video.slash.fill" : "phone.down.fill" }
            return isOutgoing ? "phone.arrow.up.right.fill" : "phone.arrow.down.left.fill"
        }()

        return HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(isMissed ? SemanticPalette.destructive.opacity(0.14) : theme.accent.opacity(0.12))
                    .frame(width: 42, height: 42)
                Image(systemName: rec.isVideo ? "video.fill" : "phone.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(isMissed ? SemanticPalette.destructive : theme.accent)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(store.partnerDisplayName)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(isMissed ? SemanticPalette.destructive : theme.ink)
                        .lineLimit(1)
                    if rec.mimoJoined {
                        Text("+ Mimo")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(theme.accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(theme.accent.opacity(0.12), in: Capsule())
                    }
                }

                HStack(spacing: 5) {
                    Image(systemName: dirIcon)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(statusColor)
                    Text(statusSubtitle(rec, isOutgoing: isOutgoing))
                        .font(.system(size: 12.5))
                        .foregroundStyle(statusColor)
                        .lineLimit(1)
                }

                Text(Self.dateLabel(rec.startedAt))
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(theme.mutedInk)
            }

            Spacer(minLength: 4)

            HStack(spacing: 6) {
                Button {
                    Haptics.tap()
                    dismiss()
                    Task { await store.startOutgoingCall(peer: .partner, isVideo: false) }
                } label: {
                    Image(systemName: "phone")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(theme.accent)
                        .frame(width: 34, height: 34)
                        .background(theme.accent.opacity(0.12), in: Circle())
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.90))

                Button {
                    Haptics.tap()
                    dismiss()
                    Task { await store.startOutgoingCall(peer: .partner, isVideo: true) }
                } label: {
                    Image(systemName: "video")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(theme.accent)
                        .frame(width: 34, height: 34)
                        .background(theme.accent.opacity(0.12), in: Circle())
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.90))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private func statusSubtitle(_ rec: CallSessionRecord, isOutgoing: Bool) -> String {
        let kind = rec.isVideo ? AppStrings.t("Video", en: "Video") : AppStrings.t("Suara", en: "Voice")
        switch rec.status {
        case "missed":
            return isOutgoing
                ? AppStrings.t("\(kind) tidak diangkat", en: "Unanswered \(kind.lowercased())")
                : AppStrings.t("\(kind) tak terjawab", en: "Missed \(kind.lowercased())")
        case "declined":
            return AppStrings.t("\(kind) ditolak", en: "Declined \(kind.lowercased())")
        default:
            let dir = isOutgoing ? AppStrings.t("Keluar", en: "Outgoing") : AppStrings.t("Masuk", en: "Incoming")
            if let dur = Self.durationLabel(answeredAt: rec.answeredAt, endedAt: rec.endedAt) {
                return "\(kind) \(dir) · \(dur)"
            }
            return "\(kind) \(dir)"
        }
    }

    private static func durationLabel(answeredAt: String?, endedAt: String?) -> String? {
        guard let aStr = answeredAt, let eStr = endedAt,
              let start = ISO8601Cache.date(from: aStr),
              let end = ISO8601Cache.date(from: eStr) else { return nil }
        let total = max(0, Int(end.timeIntervalSince(start)))
        guard total > 0 else { return nil }
        let m = total / 60
        let s = total % 60
        return m > 0 ? AppStrings.t("\(m) mnt \(s) dtk", en: "\(m)m \(s)s") : AppStrings.t("\(s) dtk", en: "\(s)s")
    }

    private static let cachedDateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.timeZone = TimeZone(identifier: "Asia/Jakarta")
        df.dateFormat = "d MMM · HH:mm"
        return df
    }()

    private static func dateLabel(_ iso: String) -> String {
        guard let d = ISO8601Cache.date(from: iso) else { return "" }
        cachedDateFormatter.locale = Locale(identifier: AppStrings.localeTag)
        return cachedDateFormatter.string(from: d)
    }
}
