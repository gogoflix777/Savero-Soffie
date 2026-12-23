import SwiftUI

// MARK: - Shared Couple Movie Status, Rating & Notes Editor (Used by MoviesView & CinemaMovieDetailSheet)

struct MovieStatusRatingNotesEditor: View {
    @Binding var status: String
    @Binding var ratingSavero: Int
    @Binding var ratingSoffie: Int
    @Binding var notes: String

    let onSchedule: () -> Void
    let onSave: () -> Void
    let onDelete: () -> Void

    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        VStack(alignment: .leading, spacing: 14) {
            Picker(AppStrings.t("Status", en: "Status"), selection: $status) {
                Text(AppStrings.t("Watchlist", en: "Watchlist")).tag("watchlist")
                Text(AppStrings.t("Berdua", en: "Together")).tag("together")
                Text("Savero").tag("savero")
                Text("Soffie").tag("soffie")
            }
            .pickerStyle(.segmented)

            VStack(spacing: 12) {
                MovieHeartRatingRow(label: "Savero", value: $ratingSavero)
                Divider()
                MovieHeartRatingRow(label: "Soffie", value: $ratingSoffie)
            }
            .padding(14)
            .appleContentCard(cornerRadius: 14)

            TextField(AppStrings.t("Catatan", en: "Notes"), text: $notes, axis: .vertical)
                .font(.system(size: 14))
                .foregroundStyle(theme.ink)
                .lineLimit(3...5)
                .padding(12)
                .appleContentCard(cornerRadius: 12)

            HStack(spacing: 10) {
                Button(AppStrings.t("Jadwalkan", en: "Schedule")) {
                    Haptics.tap()
                    onSchedule()
                }
                .font(.system(size: 14, weight: .medium))
                .frame(maxWidth: .infinity)
                .liquidSecondaryButton()

                Button(AppStrings.t("Simpan", en: "Save")) {
                    Haptics.success()
                    onSave()
                }
                .font(.system(size: 14, weight: .semibold))
                .frame(maxWidth: .infinity)
                .liquidPrimaryButton()
            }

            Button(role: .destructive) {
                Haptics.warning()
                onDelete()
            } label: {
                Text(AppStrings.t("Hapus dari katalog", en: "Remove from catalog"))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(SemanticPalette.destructive)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 2)
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - Couple Heart Rating Row (1–5)

struct MovieHeartRatingRow: View {
    let label: String
    @Binding var value: Int

    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        HStack {
            Text(label)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(theme.ink)
            Spacer()
            HStack(spacing: 6) {
                ForEach(1...5, id: \.self) { star in
                    Button {
                        Haptics.selection()
                        value = (value == star) ? 0 : star
                    } label: {
                        Image(systemName: star <= value ? "heart.fill" : "heart")
                            .font(.system(size: 18))
                            .foregroundStyle(star <= value ? theme.accent : theme.mutedInk)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(label) \(star)/5")
                }
            }
        }
    }
}

// MARK: - Unified Stream Solo & Watch Together Action Row

struct CinemaPlaybackActionButtons: View {
    let playLabel: String
    let togetherLabel: String
    var footnote: String? = nil
    let onPlaySolo: () -> Void
    let onWatchTogether: () -> Void

    private var theme: ThemeEngine { ThemeEngine.shared }

    init(
        playLabel: String = AppStrings.t("Tonton Sekarang", en: "Watch Now"),
        togetherLabel: String = AppStrings.t("Nonton Bareng", en: "Watch Together"),
        footnote: String? = nil,
        onPlaySolo: @escaping () -> Void,
        onWatchTogether: @escaping () -> Void
    ) {
        self.playLabel = playLabel
        self.togetherLabel = togetherLabel
        self.footnote = footnote
        self.onPlaySolo = onPlaySolo
        self.onWatchTogether = onWatchTogether
    }

    var body: some View {
        let _ = theme.palette
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button {
                    Haptics.tap()
                    onPlaySolo()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 13, weight: .semibold))
                        Text(playLabel)
                            .font(.system(size: 14, weight: .semibold))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                }
                .liquidPrimaryButton()

                Button {
                    Haptics.tap()
                    onWatchTogether()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "person.2.fill")
                            .font(.system(size: 13, weight: .semibold))
                        Text(togetherLabel)
                            .font(.system(size: 13.5, weight: .semibold))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                }
                .liquidSecondaryButton()
            }

            if let footnote, !footnote.isEmpty {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.mutedInk)
                        .padding(.top, 1.5)
                    Text(footnote)
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.mutedInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
