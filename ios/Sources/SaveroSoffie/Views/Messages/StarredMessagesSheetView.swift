import SwiftUI

// MARK: - Starred Messages Screen (Exact WhatsApp Starred View!)

struct StarredMessagesSheetView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let thread: ChatThreadKind
    let onJumpToMessage: (String) -> Void

    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let items = store.starredMessages(for: thread)
        NavigationStack {
            ScrollView {
                if items.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "star.circle.fill")
                            .font(.system(size: 48))
                            .foregroundStyle(theme.accent)
                        Text(AppStrings.t("Belum ada pesan berbintang", en: "No starred messages"))
                            .font(.headline)
                            .foregroundStyle(theme.ink)
                        Text(AppStrings.t("Pesan yang kamu bintangi akan muncul di sini", en: "Starred messages will appear here"))
                            .font(.subheadline)
                            .foregroundStyle(theme.secondaryInk)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 34)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 90)
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(items) { msg in
                            Button {
                                Haptics.tap()
                                dismiss()
                                onJumpToMessage(msg.id)
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text(msg.senderRole == store.activeProfile.partner.rawValue ? store.partnerDisplayName : msg.senderRole)
                                            .font(.system(size: 12.5, weight: .bold))
                                            .foregroundStyle(theme.accent)
                                        Spacer()
                                        Text(Self.dateTimeString(msg.createdDate))
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(theme.mutedInk)
                                        Image(systemName: "star.fill")
                                            .font(.system(size: 11))
                                            .foregroundStyle(SemanticPalette.warning)
                                    }
                                    Text(msg.previewSnippet)
                                        .font(.system(size: 14.5))
                                        .foregroundStyle(theme.ink)
                                        .multilineTextAlignment(.leading)
                                }
                                .padding(14)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(16)
                }
            }
            .background(theme.canvas.ignoresSafeArea())
            .navigationTitle(AppStrings.t("Pesan Berbintang", en: "Starred Messages"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(AppStrings.done) { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(theme.accent)
                }
            }
        }
    }

    private static let cachedDateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.timeZone = TimeZone(identifier: "Asia/Jakarta")
        df.dateFormat = "d MMM · HH:mm"
        return df
    }()

    private static func dateTimeString(_ date: Date) -> String {
        cachedDateFormatter.string(from: date)
    }
}
