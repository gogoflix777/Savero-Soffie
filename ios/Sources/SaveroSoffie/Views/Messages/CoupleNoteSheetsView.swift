import SwiftUI

// MARK: - Instagram-Style Couple Note Composer (+ Free iTunes Music Search & 30s Audio Preview!)

struct NoteComposerSheetView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let onOpenInstantComposer: () -> Void

    @State private var noteText = ""
    @State private var selectedTrack: ItunesMusicTrack?
    @State private var clipStartSeconds: Double = 0
    @State private var showMusicPicker = false
    @FocusState private var isFocused: Bool

    private var theme: ThemeEngine { ThemeEngine.shared }
    private var musicPlayer: NoteMusicPlayer { NoteMusicPlayer.shared }
    private var fullEngine: MusicPlayerEngine { MusicPlayerEngine.shared }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Spacer(minLength: 20)

                // Floating Thought Bubble directly above your Animated Chibi (Exact Instagram Notes!)
                VStack(spacing: 12) {
                    VStack(spacing: 8) {
                        if let track = selectedTrack {
                            HStack(spacing: 8) {
                                if let artStr = track.artworkUrl, let artUrl = URL(string: artStr) {
                                    CachedRemoteImage(url: artUrl, maxPixelSize: 160) { img in
                                        img.resizable().scaledToFill()
                                    } placeholder: {
                                        theme.surface2
                                    }
                                    .frame(width: 30, height: 30)
                                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                }

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(track.title)
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(theme.ink)
                                        .lineLimit(1)
                                    Text(track.artist)
                                        .font(.system(size: 11))
                                        .foregroundStyle(theme.secondaryInk)
                                        .lineLimit(1)
                                }

                                Spacer(minLength: 4)

                                Button {
                                    Haptics.tap()
                                    if let vid = track.youtubeVideoId, !vid.isEmpty {
                                        let mTrack = MusicTrack.fromItunes(track, videoId: vid, duration: track.durationSeconds ?? 180)
                                        if fullEngine.currentTrack?.id == mTrack.id && fullEngine.isPlaying {
                                            fullEngine.pausePlayback(broadcast: false)
                                        } else {
                                            fullEngine.playNoteClip(mTrack, startSeconds: clipStartSeconds, clipDuration: 30)
                                        }
                                    } else {
                                        musicPlayer.toggle(previewURLString: track.previewUrl)
                                    }
                                } label: {
                                    let playingYT = track.youtubeVideoId != nil && fullEngine.currentTrack?.youtubeVideoId == track.youtubeVideoId && fullEngine.isPlaying
                                    let playingLegacy = musicPlayer.isPlaying && musicPlayer.playingPreviewURL == track.previewUrl
                                    let playing = playingYT || playingLegacy
                                    Image(systemName: playing ? "pause.circle.fill" : "play.circle.fill")
                                        .font(.system(size: 20))
                                        .foregroundStyle(theme.accent)
                                }

                                Button {
                                    Haptics.tap()
                                    musicPlayer.stop()
                                    if fullEngine.isPlaying && fullEngine.currentTrack?.youtubeVideoId == track.youtubeVideoId {
                                        fullEngine.pausePlayback(broadcast: false)
                                    }
                                    withAnimation(GraviMotion.ui) {
                                        selectedTrack = nil
                                        clipStartSeconds = 0
                                    }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 16))
                                        .foregroundStyle(theme.mutedInk)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(theme.canvas.opacity(0.8), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                            // Custom 30-second Chorus Clip Picker when using a full YouTube Music track!
                            if let vid = track.youtubeVideoId, !vid.isEmpty {
                                let totalDur = max(60, track.durationSeconds ?? 210)
                                let maxStart = max(0, totalDur - 30)
                                if maxStart > 5 {
                                    VStack(spacing: 3) {
                                        HStack {
                                            Text(AppStrings.t("Potongan Reff (30 dtk)", en: "Chorus Clip (30s)"))
                                                .font(.system(size: 10.5, weight: .semibold))
                                                .foregroundStyle(theme.secondaryInk)
                                            Spacer()
                                            Text("\(formatClipSec(clipStartSeconds)) – \(formatClipSec(min(totalDur, clipStartSeconds + 30)))")
                                                .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                                                .foregroundStyle(theme.accent)
                                        }
                                        Slider(value: $clipStartSeconds, in: 0...maxStart, step: 1) { editing in
                                            if !editing {
                                                let mTrack = MusicTrack.fromItunes(track, videoId: vid, duration: totalDur)
                                                fullEngine.playNoteClip(mTrack, startSeconds: clipStartSeconds, clipDuration: 30)
                                            }
                                        }
                                        .tint(theme.accent)
                                    }
                                    .padding(.horizontal, 6)
                                }
                            }
                        }

                        TextField(
                            AppStrings.t("Bagikan pikiranmu...", en: "Share a thought..."),
                            text: $noteText,
                            axis: .vertical
                        )
                        .font(.system(size: 15.5, weight: .medium))
                        .foregroundStyle(theme.ink)
                        .multilineTextAlignment(.center)
                        .lineLimit(1...3)
                        .focused($isFocused)
                        .onChange(of: noteText) { _, val in
                            if val.count > 60 { noteText = String(val.prefix(60)) }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .frame(minWidth: 180, maxWidth: 260)
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(theme.separator, lineWidth: 0.6))
                    .shadow(color: .black.opacity(0.10), radius: 12, y: 4)

                    // Thought tail dots
                    VStack(spacing: 3) {
                        Circle()
                            .fill(theme.surface)
                            .frame(width: 11, height: 11)
                            .offset(x: -18)
                        Circle()
                            .fill(theme.surface)
                            .frame(width: 6, height: 6)
                            .offset(x: -10)
                    }
                    .padding(.top, -8)

                    // Your Animated Chibi Avatar
                    Circle()
                        .fill(theme.surface)
                        .frame(width: 104, height: 104)
                        .overlay {
                            AnimatedChibiView(
                                profile: store.activeProfile,
                                mood: store.latestMood(for: store.activeProfile),
                                size: 94,
                                interactive: false
                            )
                        }

                    // Action Pills below Avatar (Music + Instant Camera!)
                    HStack(spacing: 14) {
                        Button {
                            Haptics.tap()
                            isFocused = false
                            showMusicPicker = true
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "music.note")
                                    .font(.system(size: 14, weight: .semibold))
                                Text(selectedTrack == nil ? AppStrings.t("Musik", en: "Music") : AppStrings.t("Ganti Lagu", en: "Change"))
                                    .font(.system(size: 13, weight: .semibold))
                            }
                            .foregroundStyle(selectedTrack != nil ? theme.accentInk : theme.ink)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(selectedTrack != nil ? theme.accent : theme.surface, in: Capsule())
                        }
                        .buttonStyle(GelatinousPressStyle(scale: 0.94))

                        Button {
                            Haptics.tap()
                            musicPlayer.stop()
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) {
                                onOpenInstantComposer()
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "camera.fill")
                                    .font(.system(size: 13.5, weight: .semibold))
                                Text("Instant")
                                    .font(.system(size: 13, weight: .semibold))
                            }
                            .foregroundStyle(theme.ink)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(theme.surface, in: Capsule())
                        }
                        .buttonStyle(GelatinousPressStyle(scale: 0.94))
                    }
                    .padding(.top, 4)

                    if store.coupleNotes[store.activeProfile]?.hasContent == true {
                        Button(role: .destructive) {
                            musicPlayer.stop()
                            Task {
                                await store.clearCoupleNote()
                                dismiss()
                            }
                        } label: {
                            Text(AppStrings.t("Hapus catatan", en: "Delete note"))
                                .font(.system(size: 13, weight: .medium))
                        }
                        .padding(.top, 4)
                    }
                }

                Spacer()

                // Bottom Share Row (Exact Instagram Notes Footer)
                HStack {
                    Text(AppStrings.t("Aktif 24 jam bersama \(store.partnerDisplayName)", en: "Visible for 24h with \(store.partnerDisplayName)"))
                        .font(.system(size: 12.5))
                        .foregroundStyle(theme.secondaryInk)
                    Spacer()
                    Button {
                        Haptics.medium()
                        musicPlayer.stop()
                        let txt = noteText
                        var trk = selectedTrack
                        if trk?.youtubeVideoId != nil {
                            trk?.clipStartSeconds = clipStartSeconds
                        }
                        Task {
                            await store.saveCoupleNote(text: txt, music: trk)
                            dismiss()
                        }
                    } label: {
                        Text(AppStrings.t("Bagikan", en: "Share"))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(theme.accentInk)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 10)
                            .background(theme.accent, in: Capsule())
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.94))
                    .disabled(noteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && selectedTrack == nil)
                    .opacity((noteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && selectedTrack == nil) ? 0.45 : 1)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
            }
            .background(theme.canvas.ignoresSafeArea())
            .navigationTitle(AppStrings.t("Catatan Baru", en: "New Note"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        musicPlayer.stop()
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(theme.ink)
                    }
                }
            }
            .sheet(isPresented: $showMusicPicker) {
                NoteMusicPickerSheet { track in
                    withAnimation(GraviMotion.ui) {
                        selectedTrack = track
                        clipStartSeconds = track.clipStartSeconds ?? 0
                    }
                }
                .applyAppTheme()
            }
            .onAppear {
                if let existing = store.coupleNotes[store.activeProfile], existing.hasContent {
                    noteText = existing.noteText
                    if let title = existing.musicTitle, let artist = existing.musicArtist {
                        selectedTrack = ItunesMusicTrack(
                            id: title.hashValue,
                            title: title,
                            artist: artist,
                            artworkUrl: existing.musicArtworkUrl,
                            previewUrl: existing.musicPreviewUrl,
                            youtubeVideoId: existing.musicVideoId,
                            durationSeconds: nil,
                            clipStartSeconds: existing.musicStartSeconds
                        )
                        clipStartSeconds = existing.musicStartSeconds ?? 0
                    }
                }
            }
            .onDisappear {
                musicPlayer.stop()
            }
        }
    }

    private func formatClipSec(_ s: Double) -> String {
        let total = max(0, Int(round(s)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

// MARK: - Partner Note Viewer (Instagram Notes × Locket Thought Bubble + Live Music + Direct Reply to Chat!)

struct PartnerNoteViewerSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let author: CoupleProfile
    let note: CoupleNoteRecord
    let onSentReply: () -> Void

    @State private var replyDraft = ""
    @State private var isSending = false
    @FocusState private var isReplyFocused: Bool

    private var theme: ThemeEngine { ThemeEngine.shared }
    private var musicPlayer: NoteMusicPlayer { NoteMusicPlayer.shared }
    private var fullEngine: MusicPlayerEngine { MusicPlayerEngine.shared }

    private var authorName: String {
        store.displayName(for: author)
    }

    var body: some View {
        let _ = theme.palette
        NavigationStack {
            VStack(spacing: 0) {
                Spacer(minLength: 12)

                // Instagram Notes Thought Bubble anchored cleanly over Partner's Chibi
                VStack(spacing: 12) {
                    VStack(spacing: 10) {
                        if let title = note.musicTitle, !title.isEmpty {
                            let noteTrack = note.toMusicTrack()
                            let playingFull = noteTrack != nil && fullEngine.currentTrack?.id == noteTrack?.id && fullEngine.isPlaying
                            let playingLegacy = musicPlayer.isPlaying && musicPlayer.playingPreviewURL == note.musicPreviewUrl
                            let playing = playingFull || playingLegacy

                            VStack(spacing: 8) {
                                Button {
                                    Haptics.tap()
                                    if let tr = noteTrack, tr.youtubeVideoId != nil {
                                        if playingFull {
                                            fullEngine.pausePlayback(broadcast: false)
                                        } else {
                                            fullEngine.playNoteClip(tr, startSeconds: note.musicStartSeconds ?? 0, clipDuration: 30)
                                        }
                                    } else if let preview = note.musicPreviewUrl, !preview.isEmpty {
                                        musicPlayer.toggle(previewURLString: preview)
                                    } else if let tr = noteTrack {
                                        fullEngine.playTrackWithRadio(tr)
                                    }
                                } label: {
                                    HStack(spacing: 10) {
                                        if let artStr = note.musicArtworkUrl, let url = URL(string: artStr) {
                                            CachedRemoteImage(url: url, maxPixelSize: 160) { img in
                                                img.resizable().scaledToFill()
                                            } placeholder: {
                                                theme.surface2
                                            }
                                            .frame(width: 40, height: 40)
                                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        } else {
                                            Image(systemName: "music.note")
                                                .font(.system(size: 16, weight: .medium))
                                                .foregroundStyle(theme.accent)
                                                .frame(width: 40, height: 40)
                                                .background(theme.surface2, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        }

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(title)
                                                .font(.system(size: 13.5, weight: .semibold))
                                                .foregroundStyle(theme.ink)
                                                .lineLimit(1)
                                            Text(note.musicArtist ?? "")
                                                .font(.system(size: 12, weight: .regular))
                                                .foregroundStyle(theme.secondaryInk)
                                                .lineLimit(1)
                                        }

                                        Spacer(minLength: 4)

                                        Image(systemName: playing ? "pause.fill" : "play.fill")
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(theme.accentInk)
                                            .frame(width: 32, height: 32)
                                            .background(theme.accent, in: Circle())
                                    }
                                    .padding(8)
                                    .background(theme.canvas.opacity(0.65), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                }
                                .buttonStyle(GelatinousPressStyle(scale: 0.97))

                                // Play Full Song or Start Listen Together right from Partner's Note!
                                if let tr = noteTrack {
                                    HStack(spacing: 8) {
                                        Button {
                                            Haptics.medium()
                                            musicPlayer.stop()
                                            fullEngine.playTrackWithRadio(tr, startSeconds: 0, autoOpenPlayer: true)
                                            dismiss()
                                        } label: {
                                            Label(AppStrings.t("Putar Penuh", en: "Play Full"), systemImage: "play.circle")
                                                .font(.system(size: 11.5, weight: .semibold))
                                                .foregroundStyle(theme.ink)
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 6)
                                                .background(theme.canvas.opacity(0.75), in: Capsule())
                                        }
                                        .buttonStyle(GelatinousPressStyle(scale: 0.94))

                                        Button {
                                            Haptics.medium()
                                            musicPlayer.stop()
                                            fullEngine.startListenTogether()
                                            fullEngine.playTrackWithRadio(tr, startSeconds: 0, autoOpenPlayer: true)
                                            dismiss()
                                        } label: {
                                            Label(AppStrings.t("Dengar Bareng", en: "Listen Together"), systemImage: "person.2.wave.2")
                                                .font(.system(size: 11.5, weight: .semibold))
                                                .foregroundStyle(ThemeEngine.shared.accent)
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 6)
                                                .background(ThemeEngine.shared.accent.opacity(0.14), in: Capsule())
                                        }
                                        .buttonStyle(GelatinousPressStyle(scale: 0.94))
                                    }
                                }
                            }
                        }

                        if !note.noteText.isEmpty {
                            Text(note.noteText)
                                .font(.system(size: 16.5, weight: .medium))
                                .foregroundStyle(theme.ink)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(16)
                    .frame(minWidth: 200, maxWidth: 288)
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(theme.ink.opacity(0.08), lineWidth: 0.75)
                    )
                    .shadow(color: .black.opacity(theme.isLight ? 0.08 : 0.24), radius: 14, y: 6)

                    // Classic Instagram Notes Descending Thought Dots
                    VStack(spacing: 4) {
                        Circle()
                            .fill(theme.surface)
                            .frame(width: 12, height: 12)
                            .overlay(Circle().strokeBorder(theme.ink.opacity(0.08), lineWidth: 0.5))
                            .offset(x: -16)
                        Circle()
                            .fill(theme.surface)
                            .frame(width: 7, height: 7)
                            .overlay(Circle().strokeBorder(theme.ink.opacity(0.08), lineWidth: 0.5))
                            .offset(x: -8)
                    }
                    .padding(.top, -8)

                    // Partner Chibi Avatar Ring
                    Circle()
                        .fill(theme.surface)
                        .frame(width: 100, height: 100)
                        .overlay {
                            AnimatedChibiView(
                                profile: author,
                                mood: store.latestMood(for: author),
                                size: 90,
                                showParticles: false,
                                interactive: false
                            )
                        }
                        .overlay(Circle().strokeBorder(theme.ink.opacity(0.08), lineWidth: 0.75))

                    Text(authorName)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(theme.ink)
                }
                .onTapGesture {
                    isReplyFocused = false
                }

                Spacer(minLength: 16)
            }
            .frame(maxWidth: .infinity)
            .background(theme.canvas.ignoresSafeArea())
            // Sticky Instagram Notes Floating Reply Pill (ZERO Hardcoded Options!)
            .safeAreaInset(edge: .bottom) {
                let canSend = !replyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isSending
                HStack(spacing: 8) {
                    TextField(
                        AppStrings.t("Balas catatan \(authorName)...", en: "Reply to \(authorName)'s note..."),
                        text: $replyDraft
                    )
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(theme.ink)
                    .focused($isReplyFocused)
                    .padding(.horizontal, 16)
                    .frame(height: 44)
                    .background(theme.surface, in: Capsule())
                    .overlay(Capsule().strokeBorder(theme.ink.opacity(0.08), lineWidth: 0.75))
                    .submitLabel(.send)
                    .onSubmit { sendReply() }

                    Button { sendReply() } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(theme.accentInk)
                            .frame(width: 44, height: 44)
                            .background(theme.accent, in: Circle())
                            .opacity(canSend ? 1.0 : 0.38)
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.96))
                    .disabled(!canSend)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(.ultraThinMaterial)
                .keyboardProtectedZone("note-reply")
            }
            .navigationTitle(AppStrings.t("Catatan", en: "Note"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isReplyFocused = false
                        musicPlayer.stop()
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(theme.ink)
                    }
                }
            }
            .onDisappear { musicPlayer.stop() }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .applyAppTheme()
    }

    private func sendReply() {
        let clean = replyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !isSending else { return }
        isSending = true
        replyDraft = ""
        isReplyFocused = false
        musicPlayer.stop()
        Task {
            await store.replyToCoupleNote(author: author, note: note, replyText: clean)
            isSending = false
            dismiss()
            onSentReply()
        }
    }
}

// MARK: - Free Apple iTunes Music Picker Sheet (Search + 30s Live Preview)

private struct NoteMusicPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onSelect: (ItunesMusicTrack) -> Void

    @State private var query = ""
    @State private var tracks: [ItunesMusicTrack] = []
    @State private var isLoading = false

    private var theme: ThemeEngine { ThemeEngine.shared }
    private var player: NoteMusicPlayer { NoteMusicPlayer.shared }
    private var fullEngine: MusicPlayerEngine { MusicPlayerEngine.shared }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(theme.mutedInk)
                    TextField(AppStrings.t("Cari lagu atau artis", en: "Search songs or artists"), text: $query)
                        .foregroundStyle(theme.ink)
                        .submitLabel(.search)
                        .onSubmit { Task { await runSearch() } }
                    if !query.isEmpty {
                        Button {
                            query = ""
                            Task { await runSearch() }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(theme.mutedInk)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding(.horizontal, 16)

                if isLoading {
                    Spacer()
                    ProgressView().tint(theme.accent)
                    Spacer()
                } else {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(tracks) { track in
                                let isPlaying = player.isPlaying && player.playingPreviewURL == track.previewUrl
                                HStack(spacing: 12) {
                                    Button {
                                        Haptics.tap()
                                        player.stop()
                                        onSelect(track)
                                        dismiss()
                                    } label: {
                                        HStack(spacing: 12) {
                                            if let artStr = track.artworkUrl, let url = URL(string: artStr) {
                                                CachedRemoteImage(url: url, maxPixelSize: 160) { img in
                                                    img.resizable().scaledToFill()
                                                } placeholder: {
                                                    theme.surface2
                                                }
                                                .frame(width: 46, height: 46)
                                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                            }

                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(track.title)
                                                    .font(.system(size: 14.5, weight: .semibold))
                                                    .foregroundStyle(theme.ink)
                                                    .lineLimit(1)
                                                Text(track.artist)
                                                    .font(.system(size: 12.5))
                                                    .foregroundStyle(theme.secondaryInk)
                                                    .lineLimit(1)
                                            }
                                            Spacer()
                                        }
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)

                                    if track.youtubeVideoId != nil || track.previewUrl != nil {
                                        let playingYT = track.youtubeVideoId != nil && fullEngine.currentTrack?.youtubeVideoId == track.youtubeVideoId && fullEngine.isPlaying
                                        let playingThis = playingYT || isPlaying
                                        Button {
                                            Haptics.tap()
                                            if let vid = track.youtubeVideoId, !vid.isEmpty {
                                                player.stop()
                                                let mTrack = MusicTrack.fromItunes(track, videoId: vid, duration: track.durationSeconds ?? 180)
                                                if playingYT {
                                                    fullEngine.pausePlayback(broadcast: false)
                                                } else {
                                                    fullEngine.playNoteClip(mTrack, startSeconds: 30, clipDuration: 30)
                                                }
                                            } else {
                                                player.toggle(previewURLString: track.previewUrl)
                                            }
                                        } label: {
                                            Image(systemName: playingThis ? "pause.circle.fill" : "play.circle")
                                                .font(.system(size: 24))
                                                .foregroundStyle(theme.accent)
                                        }
                                        .buttonStyle(GelatinousPressStyle(scale: 0.88))
                                    }
                                }
                                .padding(10)
                                .background(theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 24)
                    }
                }
            }
            .padding(.top, 8)
            .background(theme.canvas.ignoresSafeArea())
            .navigationTitle(AppStrings.t("Pilih Musik", en: "Choose Music"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(AppStrings.done) {
                        player.stop()
                        dismiss()
                    }
                    .foregroundStyle(theme.accent)
                }
            }
            .task { await runSearch() }
            .onDisappear { player.stop() }
        }
        .presentationDetents([.medium, .large])
    }

    private func runSearch() async {
        isLoading = true
        defer { isLoading = false }
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let searchTerm = term.isEmpty ? "Tulus Nadin Amizah Hindia" : term
        if let ytTracks = try? await YouTubeMusicEngine.shared.searchSongs(query: searchTerm), !ytTracks.isEmpty {
            tracks = ytTracks.enumerated().map { idx, t in
                ItunesMusicTrack(
                    id: t.id.hashValue ^ idx,
                    title: t.title,
                    artist: t.artist,
                    artworkUrl: t.artworkUrl,
                    previewUrl: t.previewUrl,
                    youtubeVideoId: t.youtubeVideoId,
                    durationSeconds: t.durationSeconds > 0 ? t.durationSeconds : 180,
                    clipStartSeconds: t.durationSeconds > 60 ? 30 : 0
                )
            }
            return
        }
        if let found = try? await MusicSearchService.search(query: query) {
            tracks = found
        }
    }
}
