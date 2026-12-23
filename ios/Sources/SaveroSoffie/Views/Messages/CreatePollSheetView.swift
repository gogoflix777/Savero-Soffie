import SwiftUI

// MARK: - WhatsApp-Style Create Poll Sheet (Question, Dynamic Options, Allow Multiple Answers)

struct CreatePollSheetView: View {
    @Environment(\.dismiss) private var dismiss
    let onCreate: (ChatPollPayload) -> Void

    @State private var question = ""
    @State private var options: [String] = ["", ""]
    @State private var allowMultiple = true

    private var theme: ThemeEngine { ThemeEngine.shared }

    private var cleanOptions: [String] {
        options
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private var canSend: Bool {
        !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && cleanOptions.count >= 2
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(AppStrings.t("Pertanyaan", en: "Question")) {
                    TextField(
                        AppStrings.t("Tanyakan sesuatu", en: "Ask a question"),
                        text: $question,
                        axis: .vertical
                    )
                    .font(.system(size: 16))
                    .lineLimit(1...4)
                }

                Section(AppStrings.t("Opsi", en: "Options")) {
                    ForEach(options.indices, id: \.self) { idx in
                        HStack(spacing: 10) {
                            TextField(
                                AppStrings.t("Tambah opsi", en: "Add"),
                                text: Binding(
                                    get: { idx < options.count ? options[idx] : "" },
                                    set: { newVal in
                                        guard idx < options.count else { return }
                                        options[idx] = newVal
                                        autoAppendEmptyRowIfNeeded()
                                    }
                                )
                            )
                            .font(.system(size: 15.5))

                            if options.count > 2 && !options[idx].isEmpty {
                                Button {
                                    Haptics.tap()
                                    withAnimation(GraviMotion.ui) {
                                        _ = options.remove(at: idx)
                                    }
                                } label: {
                                    Image(systemName: "minus.circle.fill")
                                        .font(.system(size: 17))
                                        .foregroundStyle(theme.mutedInk)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if options.count < 8 {
                        Button {
                            Haptics.tap()
                            withAnimation(GraviMotion.ui) {
                                options.append("")
                            }
                        } label: {
                            Label(AppStrings.t("Tambah pilihan", en: "Add option"), systemImage: "plus")
                                .font(.system(size: 14.5, weight: .medium))
                                .foregroundStyle(theme.accent)
                        }
                    }
                }

                Section {
                    Toggle(
                        AppStrings.t("Izinkan beberapa jawaban", en: "Allow multiple answers"),
                        isOn: $allowMultiple
                    )
                    .tint(theme.accent)
                }
            }
            .navigationTitle(AppStrings.t("Buat Polling", en: "Create Poll"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AppStrings.cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(AppStrings.t("Kirim", en: "Send")) {
                        let pollOptions = cleanOptions.enumerated().map { idx, text in
                            ChatPollOption(id: "opt_\(idx + 1)_\(UUID().uuidString.prefix(4).lowercased())", text: text)
                        }
                        let payload = ChatPollPayload(
                            question: question.trimmingCharacters(in: .whitespacesAndNewlines),
                            options: pollOptions,
                            allowMultiple: allowMultiple,
                            votes: [:]
                        )
                        onCreate(payload)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(!canSend)
                }
            }
        }
    }

    private func autoAppendEmptyRowIfNeeded() {
        guard options.count < 8 else { return }
        if options.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            options.append("")
        }
    }
}
