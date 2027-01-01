import SwiftUI

private enum RomanticSubTab: String, CaseIterable, Identifiable {
    case surat
    case kilasBalik
    case wrapped

    var id: String { rawValue }
    var label: String {
        switch self {
        case .surat: return AppStrings.t("Surat", en: "Letters")
        case .kilasBalik: return AppStrings.t("Kilas Balik", en: "Timeline")
        case .wrapped: return "Wrapped"
        }
    }
}

private struct SemarangMilestone: Identifiable {
    let id: String
    let dateLabel: String
    let title: String
    let subtitle: String
}

private enum RomanticActiveSheet: Identifiable {
    case readLetter(LoveLetterItem)
    case writeLetter

    var id: String {
        switch self {
        case .readLetter(let l): return "letter-\(l.id)"
        case .writeLetter: return "write"
        }
    }
}

struct RomanticView: View {
    @Environment(AppStore.self) private var store

    @State private var subTab: RomanticSubTab = .surat
    @State private var activeSheet: RomanticActiveSheet?

    private let milestones: [SemarangMilestone] = [
        SemarangMilestone(id: "m1", dateLabel: "24 Mar 2026", title: "Malam pertama di Mie Gacoan", subtitle: "UNNES dan UNDIP pertama kali bertemu"),
        SemarangMilestone(id: "m2", dateLabel: "Apr 2026", title: "Kopi Pleburan & Matcha Tembalang", subtitle: "Ritual sore baru di Semarang"),
        SemarangMilestone(id: "m3", dateLabel: "Mei 2026", title: "Bukit Gombel", subtitle: "Menatap lampu kota malam"),
        SemarangMilestone(id: "m4", dateLabel: "26 Agu 2026", title: "Resmi bersama", subtitle: "Tanggal awal Savero & Soffie"),
        SemarangMilestone(id: "m5", dateLabel: "Hari ini", title: "Bab berikutnya", subtitle: "Terus bertumbuh bersama")
    ]

    private var theme: ThemeEngine { ThemeEngine.shared }

    private var daysSinceFirstMeet: Int {
        max(1, JakartaDate.daysBetween(store.settings.firstMeetDate, and: store.todayJakarta) ?? 1)
    }

    private var movieTasteCompatibility: Int {
        let bothRated = store.movies.filter { ($0.ratingSavero ?? 0) > 0 && ($0.ratingSoffie ?? 0) > 0 }
        guard !bothRated.isEmpty else { return 94 }
        let totalScore = bothRated.reduce(0.0) { acc, m in
            let diff = abs(Double(m.ratingSavero ?? 5) - Double(m.ratingSoffie ?? 5))
            return acc + max(0.0, 1.0 - diff / 4.0)
        }
        return Int(round((totalScore / Double(bothRated.count)) * 100.0))
    }

    var body: some View {
        let _ = theme.palette
        ScrollView {
            VStack(spacing: 16) {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(AppStrings.t("Warkat Cinta", en: "Love Letters"))
                            .font(.system(size: 24, weight: .semibold))
                            .tracking(-0.3)
                            .foregroundStyle(theme.ink)
                        Text("\(daysSinceFirstMeet) \(AppStrings.t("hari sejak pertemuan pertama", en: "days since first meeting"))")
                            .font(.system(size: 12.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(theme.secondaryInk)
                    }
                    Spacer()
                    if subTab == .surat {
                        Button {
                            Haptics.tap()
                            activeSheet = .writeLetter
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(theme.accentInk)
                                .frame(width: 34, height: 34)
                                .background(theme.accent, in: Circle())
                        }
                        .buttonStyle(GelatinousPressStyle(scale: 0.94))
                    }
                }

                LiquidGlassSegmentedControl(
                    items: RomanticSubTab.allCases,
                    selection: $subTab,
                    title: \.label
                )

                switch subTab {
                case .surat:
                    lettersSection
                case .kilasBalik:
                    milestonesSection
                case .wrapped:
                    wrappedSection
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 44)
        }
        .background(theme.canvas.ignoresSafeArea())
        .scrollIndicators(.hidden)
        .scrollEdgeSoftEffect(.bottom)
        .refreshable { await store.refreshRomanticDomain() }
        .sheet(item: $activeSheet) { sheet in
            Group {
                switch sheet {
                case .readLetter(let letter):
                    LoveLetterReaderSheet(letter: letter)
                case .writeLetter:
                    WriteLoveLetterSheet().environment(store)
                }
            }
            .applyAppTheme()
        }
    }

    // MARK: - 1. Surat

    private var lettersSection: some View {
        Group {
            if store.loveLetters.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(AppStrings.t("Belum ada surat tersimpan", en: "No love letters yet"))
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(theme.ink)
                    Text(AppStrings.t("Ketuk tombol + di atas untuk menulis surat kapsul waktu.", en: "Tap + above to write a time-capsule letter."))
                        .font(.system(size: 13))
                        .foregroundStyle(theme.secondaryInk)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(store.loveLetters.enumerated()), id: \.element.id) { idx, letter in
                        let unlocked = store.todayJakarta >= letter.unlockDate
                        Button {
                            if unlocked {
                                Haptics.tap()
                                if let i = store.loveLetters.firstIndex(where: { $0.id == letter.id }) {
                                    store.loveLetters[i].isOpened = true
                                    store.saveLoveLetters()
                                }
                                activeSheet = .readLetter(letter)
                            } else {
                                Haptics.warning()
                                store.showBanner(AppStrings.t(
                                    "Tersegel hingga \(JakartaDate.formatDisplay(letter.unlockDate))",
                                    en: "Sealed until \(JakartaDate.formatDisplay(letter.unlockDate))"
                                ))
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: unlocked ? "envelope.open" : "lock")
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(unlocked ? theme.accent : theme.mutedInk)
                                    .frame(width: 28)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(letter.title)
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundStyle(theme.ink)
                                        .lineLimit(1)
                                    Text("\(letter.sender) → \(letter.recipient) · \(JakartaDate.formatDisplay(letter.unlockDate))")
                                        .font(.system(size: 12))
                                        .foregroundStyle(theme.secondaryInk)
                                }

                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(theme.mutedInk)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if idx < store.loveLetters.count - 1 {
                            Divider().padding(.leading, 56)
                        }
                    }
                }
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.6))
            }
        }
    }

    // MARK: - 2. Kilas Balik (Combined Core Milestones + Recent Memory Pins)

    private var milestonesSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(milestones.enumerated()), id: \.element.id) { idx, item in
                    HStack(alignment: .top, spacing: 14) {
                        VStack(spacing: 0) {
                            Circle()
                                .fill(idx == milestones.count - 1 ? theme.accent : theme.mutedInk)
                                .frame(width: 8, height: 8)
                                .padding(.top, 6)
                            if idx < milestones.count - 1 {
                                Rectangle()
                                    .fill(theme.separator)
                                    .frame(width: 1, height: 48)
                            }
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.dateLabel)
                                .font(.system(size: 12).monospacedDigit())
                                .foregroundStyle(theme.mutedInk)
                            Text(item.title)
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(theme.ink)
                            Text(item.subtitle)
                                .font(.system(size: 13))
                                .foregroundStyle(theme.secondaryInk)
                        }
                        .padding(.bottom, idx < milestones.count - 1 ? 14 : 0)
                    }
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.6))

            let pinHighlights = store.visiblePins.sorted { $0.date > $1.date }.prefix(5)
            if !pinHighlights.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text(AppStrings.t("Jejak Kenangan Terbaru", en: "Recent Memory Moments"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.secondaryInk)
                        .padding(.leading, 4)

                    VStack(spacing: 0) {
                        ForEach(Array(pinHighlights.enumerated()), id: \.element.id) { idx, pin in
                            HStack(spacing: 12) {
                                Image(systemName: pin.category.systemImage)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(pin.category.tintColor)
                                    .frame(width: 30, height: 30)
                                    .background(pin.category.tintColor.opacity(0.14), in: Circle())

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(pin.title)
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(theme.ink)
                                        .lineLimit(1)
                                    Text("\(JakartaDate.formatDisplay(pin.date)) · \(pin.category.label)")
                                        .font(.system(size: 12))
                                        .foregroundStyle(theme.secondaryInk)
                                        .lineLimit(1)
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)

                            if idx < pinHighlights.count - 1 {
                                Divider().padding(.leading, 56)
                            }
                        }
                    }
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.6))
                }
            }
        }
    }

    // MARK: - 3. Wrapped

    private var wrappedSection: some View {
        VStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Kecocokan selera film")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.accentInk.opacity(0.88))
                    Spacer()
                    Image(systemName: "heart.fill")
                        .foregroundStyle(theme.accentInk.opacity(0.88))
                }
                Text("\(movieTasteCompatibility)%")
                    .font(.system(size: 44, weight: .bold).monospacedDigit())
                    .foregroundStyle(theme.accentInk)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                LinearGradient(
                    colors: [theme.accent, theme.secondaryAccent],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: 20, style: .continuous)
            )

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                wrappedCell("Hari mengenal", "\(daysSinceFirstMeet)")
                wrappedCell("Streak aktif", "\(store.streakDays)")
                wrappedCell("Pin kenangan", "\(store.visiblePins.count)")
                wrappedCell("Momen Instant", "\(store.dailyCheckins.count)")
                wrappedCell("Film berdua", "\(store.movies.filter { $0.status == "together" }.count)")
                wrappedCell("Medali terbuka", "\(store.achievementBadges.filter(\.isUnlocked).count)")
            }
        }
    }

    private func wrappedCell(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(theme.secondaryInk)
            Text(value)
                .font(.system(size: 24, weight: .semibold).monospacedDigit())
                .foregroundStyle(theme.ink)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.6))
    }
}

private struct LoveLetterReaderSheet: View {
    @Environment(\.dismiss) private var dismiss
    let letter: LoveLetterItem
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("\(letter.sender) · \(JakartaDate.formatDisplay(letter.unlockDate))")
                        .font(.system(size: 13))
                        .foregroundStyle(theme.secondaryInk)

                    Text(letter.title)
                        .font(.system(size: 24, weight: .semibold, design: .serif))
                        .foregroundStyle(theme.ink)

                    Divider()

                    Text(letter.content)
                        .font(.system(size: 16, design: .serif))
                        .lineSpacing(7)
                        .foregroundStyle(theme.ink)
                }
                .padding(22)
            }
            .background(theme.canvas.ignoresSafeArea())
            .navigationTitle("Surat")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Tutup") { dismiss() } }
            }
        }
    }
}

private struct WriteLoveLetterSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var unlockDate = Date()
    @State private var content = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Surat") {
                    TextField("Judul", text: $title)
                    DatePicker("Tanggal terbuka", selection: $unlockDate, displayedComponents: .date)
                    TextField("Isi surat", text: $content, axis: .vertical).lineLimit(5...12)
                }
            }
            .navigationTitle("Tulis surat")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Batal") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Simpan") {
                        let item = LoveLetterItem(
                            id: "ltr-\(UUID().uuidString.lowercased().prefix(8))",
                            sender: store.activeProfile.rawValue,
                            recipient: store.activeProfile.partner.rawValue,
                            title: title.trimmingCharacters(in: .whitespaces),
                            unlockDate: JakartaDate.todayString(from: unlockDate),
                            content: content.trimmingCharacters(in: .whitespaces),
                            isOpened: false
                        )
                        store.loveLetters.insert(item, at: 0)
                        store.saveLoveLetters()
                        Haptics.success()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || content.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
