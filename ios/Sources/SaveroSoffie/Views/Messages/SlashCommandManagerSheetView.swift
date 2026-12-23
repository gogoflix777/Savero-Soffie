import SwiftUI

// MARK: - Clean Native iOS Slash Command Manager (/unslop)

struct SlashCommandManagerSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store

    @State private var editingCommand: ChatSlashCommandRecord?
    @State private var showEditor = false

    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette

        NavigationStack {
            List {
                Section {
                    Button {
                        Haptics.tap()
                        editingCommand = nil
                        showEditor = true
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "plus")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(theme.accent)
                                .frame(width: 24)
                            Text(AppStrings.t("Tambah command", en: "New command"))
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(theme.accent)
                        }
                    }

                    if store.chat.customSlashCommands.isEmpty {
                        Text(AppStrings.t("Belum ada command custom", en: "No custom commands yet"))
                            .font(.system(size: 13.5))
                            .foregroundStyle(theme.mutedInk)
                    } else {
                        ForEach(store.chat.customSlashCommands) { cmd in
                            Button {
                                Haptics.tap()
                                editingCommand = cmd
                                showEditor = true
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: cmd.iconName)
                                        .font(.system(size: 15, weight: .regular))
                                        .foregroundStyle(theme.secondaryInk)
                                        .frame(width: 24)

                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text("/\(cmd.command)")
                                                .font(.system(size: 14, weight: .semibold, design: .monospaced))
                                                .foregroundStyle(theme.accent)
                                            Text(cmd.title)
                                                .font(.system(size: 14, weight: .medium))
                                                .foregroundStyle(theme.ink)
                                                .lineLimit(1)
                                        }
                                        let preview = cmd.messageTemplate.isEmpty ? cmd.description : cmd.messageTemplate
                                        if !preview.isEmpty {
                                            Text(preview)
                                                .font(.system(size: 12.5))
                                                .foregroundStyle(theme.secondaryInk)
                                                .lineLimit(1)
                                        }
                                    }

                                    Spacer()
                                    if cmd.sendPush {
                                        Image(systemName: "bell")
                                            .font(.system(size: 12))
                                            .foregroundStyle(theme.mutedInk)
                                    }
                                }
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    Task { await store.chat.deleteCustomSlashCommand(cmd) }
                                } label: {
                                    Label(AppStrings.t("Hapus", en: "Delete"), systemImage: "trash")
                                }
                            }
                        }
                    }
                } header: {
                    Text(AppStrings.t("Command custom", en: "Custom commands"))
                        .textCase(nil)
                }

                Section {
                    ForEach(ChatStore.builtInSlashCommands) { item in
                        HStack(spacing: 12) {
                            Image(systemName: item.iconName)
                                .font(.system(size: 15, weight: .regular))
                                .foregroundStyle(theme.secondaryInk)
                                .frame(width: 24)

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text("/\(item.command)")
                                        .font(.system(size: 14, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(theme.ink)
                                    Text(item.title)
                                        .font(.system(size: 14, weight: .regular))
                                        .foregroundStyle(theme.secondaryInk)
                                        .lineLimit(1)
                                }
                                Text(item.subtitle)
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(theme.mutedInk)
                                    .lineLimit(1)
                            }
                        }
                    }
                } header: {
                    Text(AppStrings.t("Command bawaan", en: "Built-in commands"))
                        .textCase(nil)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(AppStrings.t("Command", en: "Commands"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(AppStrings.done) { dismiss() }
                        .fontWeight(.medium)
                }
            }
            .task {
                await store.chat.loadSlashCommandsIfNeeded(force: true)
            }
            .sheet(isPresented: $showEditor) {
                SlashCommandEditorSheet(existing: editingCommand)
                    .environment(store)
                    .applyAppTheme()
            }
        }
    }
}

private struct SlashCommandEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store

    let existing: ChatSlashCommandRecord?

    @State private var commandText = ""
    @State private var titleText = ""
    @State private var descText = ""
    @State private var actionKind = "template"
    @State private var messageTemplate = ""
    @State private var targetRoute = "kita"
    @State private var sendPush = true
    @State private var selectedIcon = "bolt"
    @State private var isSaving = false

    private var theme: ThemeEngine { ThemeEngine.shared }

    private let iconChoices = [
        "bolt", "heart", "flame", "drop",
        "fork.knife", "moon", "bell", "location"
    ]

    private var cleanCommand: String {
        commandText.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "_" }
    }

    private var canSave: Bool {
        cleanCommand.count >= 2 && !titleText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 4) {
                        Text("/")
                            .font(.system(size: 15, weight: .semibold, design: .monospaced))
                            .foregroundStyle(theme.accent)
                        TextField(AppStrings.t("Nama command", en: "Command name"), text: $commandText)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(size: 15, design: .monospaced))
                            .disabled(existing != nil)
                    }

                    TextField(AppStrings.t("Judul", en: "Title"), text: $titleText)
                    TextField(AppStrings.t("Keterangan singkat", en: "Short hint"), text: $descText)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(iconChoices, id: \.self) { icon in
                                let active = (selectedIcon == icon)
                                Button {
                                    Haptics.selection()
                                    selectedIcon = icon
                                } label: {
                                    Image(systemName: icon)
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundStyle(active ? theme.accentInk : theme.secondaryInk)
                                        .frame(width: 36, height: 36)
                                        .background(active ? theme.accent : theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                } header: {
                    Text(AppStrings.t("Identitas", en: "Identity")).textCase(nil)
                }

                Section {
                    Picker(AppStrings.t("Aksi", en: "Action"), selection: $actionKind) {
                        Text(AppStrings.t("Kirim pesan", en: "Send message")).tag("template")
                        Text(AppStrings.t("Kartu + buka tab", en: "Card + open tab")).tag("open_route")
                        Text(AppStrings.t("Pengingat streak", en: "Streak reminder")).tag("remind_streak")
                        Text(AppStrings.t("Pengingat isi hati", en: "Fill heart reminder")).tag("remind_heart")
                    }

                    if actionKind == "template" || actionKind == "open_route" {
                        TextField(
                            AppStrings.t("Isi pesan", en: "Message text"),
                            text: $messageTemplate,
                            axis: .vertical
                        )
                        .lineLimit(2...4)
                    }

                    if actionKind == "open_route" {
                        Picker(AppStrings.t("Tab tujuan", en: "Target tab"), selection: $targetRoute) {
                            Text("Kita").tag("kita")
                            Text("Peta").tag("peta")
                            Text("Agenda").tag("agenda")
                            Text("Wishlist").tag("wishlist")
                        }
                    }

                    Toggle(AppStrings.t("Notifikasi ke pasangan", en: "Notify partner"), isOn: $sendPush)
                } header: {
                    Text(AppStrings.t("Perilaku", en: "Behavior")).textCase(nil)
                }
            }
            .navigationTitle(existing == nil ? AppStrings.t("Command Baru", en: "New Command") : "/\(existing?.command ?? "")")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(AppStrings.cancel) { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(AppStrings.t("Simpan", en: "Save")) {
                        Task {
                            isSaving = true
                            let ok = await store.chat.saveCustomSlashCommand(
                                command: cleanCommand,
                                title: titleText,
                                description: descText,
                                iconName: selectedIcon,
                                actionKind: actionKind,
                                messageTemplate: messageTemplate,
                                targetRoute: actionKind == "open_route" ? targetRoute : nil,
                                sendPush: sendPush
                            )
                            isSaving = false
                            if ok { dismiss() }
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(!canSave || isSaving)
                }
            }
            .onAppear {
                if let ex = existing {
                    commandText = ex.command
                    titleText = ex.title
                    descText = ex.description
                    actionKind = ex.actionKind
                    messageTemplate = ex.messageTemplate
                    targetRoute = ex.targetRoute ?? "kita"
                    sendPush = ex.sendPush
                    selectedIcon = ex.iconName
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
