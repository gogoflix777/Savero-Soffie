@preconcurrency import AVFoundation
import SwiftUI

// MARK: - Spotify-Exact Vertical Scrollable Now Playing (Zero Crushed Lyrics · Zero Duplicate Controls · Vinyl / Poster / MV)

struct FullMusicPlayerSheetView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private var music: MusicPlayerEngine { MusicPlayerEngine.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }

    private enum PlayerSheet: Identifiable {
        case lyrics(MusicTrack)
        case songChat(MusicTrack)
        case askMimo(MusicTrack)
        case queue
        case vinylStudio
        case audioStudio
        case artist(ArtistNavigationTarget)

        var id: String {
            switch self {
            case .lyrics(let t): return "lyrics-\(t.id)"
            case .songChat(let t): return "chat-\(t.id)"
            case .askMimo(let t): return "mimo-\(t.id)"
            case .queue: return "queue"
            case .vinylStudio: return "vinyl"
            case .audioStudio: return "audio"
            case .artist(let a): return "artist-\(a.id)"
            }
        }
    }

    @Namespace private var topBarGlassNS

    @State private var activeSheet: PlayerSheet?
    @State private var showNewPlaylistAlert = false
    @State private var newPlaylistNameDraft = ""

    @State private var isScrubbing = false
    @State private var scrubDraftSeconds: Double = 0

    private var vinylPalette: VinylPalette {
        music.cachedVinylPalette
    }

    private func bestArtworkURL(for track: MusicTrack) -> URL? {
        music.currentHDArtworkURL ?? track.resolvedArtworkURL
    }

    var body: some View {
        let _ = theme.palette
        GeometryReader { geo in
            let viewportHeight = max(560, geo.size.height)
            let viewportWidth = geo.size.width

            VStack(spacing: 0) {
                topHeaderBar
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 6)

                if let track = music.currentTrack {
                    let isMV = (music.selectedSkin == .mv)
                    // Spotify-Exact Peek: On Poster & Vinyl, keep Viewport 1 compact enough (~138pt below header) so the top of the colored "Lyrics" card peeks out cleanly at the bottom edge!
                    let deckHeight = isMV
                        ? max(500, viewportHeight - 86)
                        : max(452, viewportHeight - 154)
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: isMV ? 16 : 10) {
                            // Page 1: Full-Viewport Spotify Now Playing Deck (With Lyrics Peek on Poster & Vinyl!)
                            firstPageViewport(
                                track: track,
                                width: viewportWidth,
                                minHeight: deckHeight
                            )

                            // Below the Fold: Spotify-Style Scrollable Cards (Lyrics · Song Notes · Ask Mimo)
                            belowTheFoldCards(track: track)
                                .padding(.horizontal, 18)
                                .padding(.bottom, 34)
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                } else {
                    emptyPlayingState
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background { backdropLayer }
        .clipped()
        .preferredColorScheme(.dark)
        .sheet(item: $activeSheet) { sheet in
            playerSheetContent(sheet)
        }
        .alert(AppStrings.t("Playlist Baru", en: "New Playlist"), isPresented: $showNewPlaylistAlert) {
            TextField(AppStrings.t("Nama playlist...", en: "Playlist name..."), text: $newPlaylistNameDraft)
            Button(AppStrings.cancel, role: .cancel) { newPlaylistNameDraft = "" }
            Button(AppStrings.t("Buat & Simpan", en: "Create & Save")) {
                let name = newPlaylistNameDraft
                newPlaylistNameDraft = ""
                if let track = music.currentTrack {
                    Task {
                        if let created = await store.createCustomPlaylist(name: name) {
                            await store.saveTrackToCouplePlaylist(track, playlistName: created, isFavorite: true)
                        }
                    }
                }
            }
        }
    }

    private var emptyPlayingState: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "music.note")
                .font(.largeTitle.weight(.light))
                .foregroundStyle(.white.opacity(0.55))
            Text(AppStrings.t("Belum ada lagu diputar", en: "Nothing playing yet"))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white)
            Button {
                dismiss()
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(160))
                    store.openMusicTab()
                }
            } label: {
                Text(AppStrings.t("Buka Musik", en: "Open Music"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .background(.white, in: Capsule())
            }
            Spacer()
        }
    }

    @ViewBuilder
    private func playerSheetContent(_ sheet: PlayerSheet) -> some View {
        switch sheet {
        case .lyrics(let track):
            LyricsMeaningSheetView(track: track, accentColor: vinylPalette.accent)
                .environment(store)
        case .songChat(let track):
            LiveSongChatSheetView(track: track, accentColor: vinylPalette.accent)
                .environment(store)
                .applyAppTheme()
        case .askMimo(let track):
            AskMimoMusicSheetView(
                track: track,
                selectedLyric: nil,
                insights: nil,
                lyricsLines: music.lyrics?.lines.map(\.text) ?? [],
                accentColor: vinylPalette.accent
            )
            .environment(store)
            .applyAppTheme()
        case .queue:
            MusicQueueSheetView()
                .environment(store)
                .applyAppTheme()
        case .vinylStudio:
            VinylStudioSheetView()
                .applyAppTheme()
        case .audioStudio:
            AudioStudioSheetView()
                .applyAppTheme()
        case .artist(let target):
            ArtistProfileSheetView(target: target)
                .environment(store)
                .applyAppTheme()
        }
    }

    // MARK: - Viewport 1: Exact Above-the-Fold Spotify Now Playing

    private func firstPageViewport(track: MusicTrack, width: CGFloat, minHeight: CGFloat) -> some View {
        let pal = vinylPalette

        return VStack(spacing: 0) {
            switch music.selectedSkin {
            case .poster:
                Spacer(minLength: 6)
                posterMotionSkinView(track: track)
                    .aspectRatio(1, contentMode: .fit)
                    .frame(maxWidth: min(width - 52, 316), maxHeight: min(width - 52, 316))
                    .padding(.horizontal, 26)
                Spacer(minLength: 10)

            case .vinyl:
                ReChordVinylStageView(
                    track: track,
                    palette: pal,
                    finish: music.vinylFinish,
                    isPlaying: music.isPlaying,
                    progress: music.progressRatio,
                    durationSeconds: music.durationSeconds,
                    currentTimeSeconds: music.currentTimeSeconds,
                    onScrubLive: { sec, isFinal in
                        music.scrubFromVinyl(to: sec, isFinal: isFinal)
                    }
                )
                .frame(maxWidth: .infinity)
                .frame(height: min(318, max(252, minHeight - 252)))
                .padding(.bottom, 4)

            case .mv:
                MusicMVStageAndLyricsView(
                    track: track,
                    accentColor: pal.accent,
                    onOpenFullLyrics: { activeSheet = .lyrics(track) }
                )
                .frame(maxWidth: .infinity)
                .frame(height: min(420, max(315, minHeight - 250)))
                .padding(.bottom, 6)
            }

            spotifyControlDeck(track: track, pal: pal)
        }
        .frame(minHeight: minHeight)
    }

    // MARK: - Spotify Unified Control Deck (Zero Duplicate Controls)

    private func spotifyControlDeck(track: MusicTrack, pal: VinylPalette) -> some View {
        let isSaved = store.isTrackSavedInCoupleLibrary(track)

        return VStack(alignment: .leading, spacing: 12) {
            // 1. Bold Title + Artist left · Spotify "+" / Checkmark Save Circle right
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(track.title)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    Button {
                        Haptics.tap()
                        activeSheet = .artist(ArtistNavigationTarget(
                            id: "resolve:\(track.artist)",
                            browseId: nil,
                            fallbackName: track.artist
                        ))
                    } label: {
                        Text(track.artist)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white.opacity(0.72))
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button {
                    Haptics.medium()
                    Task { await store.toggleTrackSavedInCoupleLibrary(track) }
                } label: {
                    Image(systemName: isSaved ? "checkmark.circle.fill" : "plus.circle")
                        .font(.title2.weight(.medium))
                        .foregroundStyle(isSaved ? pal.accent : .white.opacity(0.86))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.90))
                .accessibilityLabel(isSaved ? AppStrings.t("Hapus dari koleksi", en: "Remove from library") : AppStrings.t("Simpan lagu", en: "Save song"))
            }

            // 2. AutoMix / Playback Error / Karaoke Vocal Slider (only when active)
            if music.telemetry.isAutoMixing, let mixLabel = music.telemetry.autoMixStatusLabel {
                HStack(spacing: 6) {
                    Image(systemName: "infinity")
                        .font(.caption.weight(.medium))
                    Text(mixLabel)
                        .font(.caption.weight(.medium))
                }
                .foregroundStyle(pal.accent)
            } else if let err = music.playbackError {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(SemanticPalette.destructive.opacity(0.92))
                    .lineLimit(1)
            }

            if music.isKaraokeMode {
                inlineKaraokeSlider(accent: pal.accent)
            }

            // 3. Spotify Scrubber
            scrubberSection(accent: .white)

            // 4. Classic Spotify Transport Row
            transportRow

            // 5. Calm 1-Row Spotify Bottom Dock: Left = Listen Together (Connect/Jam) · Right = Karaoke + Queue
            spotifyBottomDock(accent: pal.accent)
                .padding(.top, 2)
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 12)
    }

    private func spotifyBottomDock(accent: Color) -> some View {
        HStack(spacing: 8) {
            // Left: Spotify Connect / Jam slot -> Listen Together
            Button {
                Haptics.medium()
                if music.isJamActive {
                    music.leaveListenTogether()
                    store.showBanner(AppStrings.t("Keluar dari Dengar Bareng", en: "Left Listen Together"))
                } else {
                    music.startListenTogether()
                    store.showBanner(AppStrings.t("Dengar Bareng aktif", en: "Listen Together live"))
                }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "person.2.wave.2")
                        .font(.subheadline.weight(.semibold))
                    Text(music.isJamActive
                         ? AppStrings.t("Dengar Bareng · Live", en: "Listening Together")
                         : AppStrings.t("Dengar Bareng", en: "Listen Together"))
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(music.isJamActive ? SemanticPalette.callActiveGreen : .white.opacity(0.76))
                .padding(.horizontal, music.isJamActive ? 12 : 4)
                .frame(minHeight: 36)
                .background(
                    music.isJamActive ? SemanticPalette.callActiveGreen.opacity(0.18) : Color.clear,
                    in: Capsule()
                )
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(music.isJamActive ? AppStrings.t("Keluar Dengar Bareng", en: "Leave Listen Together") : AppStrings.t("Mulai Dengar Bareng", en: "Start Listen Together"))

            Spacer(minLength: 8)

            // Right: Karaoke Microphone
            Button {
                Haptics.medium()
                music.toggleKaraokeMode()
            } label: {
                Group {
                    if music.isPreparingKaraoke {
                        ProgressView().controlSize(.mini).tint(music.isKaraokeMode ? accent : .white)
                    } else {
                        Image(systemName: "music.mic")
                            .font(.body.weight(.semibold))
                    }
                }
                .foregroundStyle(music.isKaraokeMode ? accent : .white.opacity(0.82))
                .frame(width: 44, height: 44)
                .background(music.isKaraokeMode ? accent.opacity(0.20) : Color.clear, in: Circle())
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Karaoke")

            // Right: Queue & Sleep Timer
            Button {
                Haptics.tap()
                activeSheet = .queue
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "list.bullet")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(music.sleepTimerEndsAt != nil ? accent : .white.opacity(0.82))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                    if music.sleepTimerEndsAt != nil {
                        Circle()
                            .fill(accent)
                            .frame(width: 6, height: 6)
                            .offset(x: -8, y: 10)
                            .accessibilityHidden(true)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(AppStrings.t("Antrean lagu", en: "Queue"))
        }
    }

    // MARK: - Below the Fold: Spotify-Exact Lyrics Card, Couple Song Notes Card & Ask Mimo Card

    private func belowTheFoldCards(track: MusicTrack) -> some View {
        let pal = vinylPalette
        let vid = track.youtubeVideoId ?? track.id
        let notes = store.musicSongNotesByVideo[vid] ?? []

        return VStack(spacing: 14) {
            // 1. Spotify-Colored Lyrics Card (shown for Poster & Vinyl — MV already has inline synced lyrics)
            if music.selectedSkin != .mv {
                spotifyLyricsBelowFoldCard(track: track, pal: pal)
            }

            // 2. Couple Song Notes Card (Spotify "About the Song" card grammar)
            Button {
                Haptics.tap()
                activeSheet = .songChat(track)
            } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(AppStrings.t("Catatan Lagu Berdua", en: "Couple Song Notes"))
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                        Spacer()
                        if !notes.isEmpty {
                            Text("\(notes.count)")
                                .font(.caption2.weight(.bold).monospacedDigit())
                                .foregroundStyle(.black)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(pal.accent, in: Capsule())
                        }
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.55))
                    }

                    if let latest = notes.first {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(latest.authorProfile)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(pal.accent)
                            Text(latest.body)
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.90))
                                .lineLimit(3)
                                .multilineTextAlignment(.leading)
                        }
                    } else {
                        Text(AppStrings.t(
                            "Tulis kenangan atau pesan singkat berdua untuk lagu ini.",
                            en: "Leave a shared memory or note on this song for each other."
                        ))
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.68))
                        .multilineTextAlignment(.leading)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.10), lineWidth: 0.6))
            }
            .buttonStyle(GelatinousPressStyle(scale: 0.98))

            // 3. Ask Mimo Card (Zero duplicate in top/bottom bars or overflow menu!)
            Button {
                Haptics.tap()
                activeSheet = .askMimo(track)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "bubble.left.and.text.bubble.right")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(pal.accent)
                        .frame(width: 38, height: 38)
                        .background(pal.accent.opacity(0.18), in: Circle())
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(AppStrings.t("Tanya Mimo soal Lagu Ini", en: "Ask Mimo About This Song"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                        Text(AppStrings.t("Makna lirik, cerita di balik lagu & vibe", en: "Lyric meaning, story behind the song & vibe"))
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.66))
                            .lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.50))
                }
                .padding(14)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.10), lineWidth: 0.6))
            }
            .buttonStyle(GelatinousPressStyle(scale: 0.98))
        }
    }

    private func spotifyLyricsBelowFoldCard(track: MusicTrack, pal: VinylPalette) -> some View {
        let lyr = music.lyrics
        let activeIdx = lyr?.activeLineIndex(atSeconds: music.currentTimeSeconds)

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(AppStrings.t("Lirik", en: "Lyrics"))
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)

                Spacer()

                if lyr != nil {
                    Button {
                        Haptics.selection()
                        music.toggleLyricsTranslation()
                    } label: {
                        Image(systemName: "translate")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(music.showTranslatedLyrics ? .black : .white)
                            .frame(width: 30, height: 30)
                            .background(music.showTranslatedLyrics ? Color.white : Color.black.opacity(0.28), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(AppStrings.t("Terjemahkan lirik", en: "Translate lyrics"))
                }

                Button {
                    Haptics.tap()
                    activeSheet = .lyrics(track)
                } label: {
                    HStack(spacing: 4) {
                        Text(AppStrings.t("Perluas", en: "Expand"))
                            .font(.caption.weight(.semibold))
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(Color.black.opacity(0.28), in: Capsule())
                }
                .buttonStyle(.plain)
            }

            if let lyr, !lyr.lines.isEmpty {
                let start = max(0, (activeIdx ?? 0) - 1)
                let end = min(lyr.lines.count, start + 4)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(start..<end, id: \.self) { idx in
                        let line = lyr.lines[idx]
                        let isActive = (activeIdx == idx)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(line.text)
                                .font(.title3.weight(.bold))
                                .foregroundStyle(isActive ? Color.white : Color.white.opacity(0.56))
                                .multilineTextAlignment(.leading)
                            if music.showTranslatedLyrics, let tr = line.translatedText, !tr.isEmpty {
                                Text(tr)
                                    .font(.caption)
                                    .foregroundStyle(Color.white.opacity(isActive ? 0.80 : 0.44))
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture {
                    Haptics.tap()
                    activeSheet = .lyrics(track)
                }
            } else if music.isLoadingLyrics {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small).tint(.white)
                    Text(AppStrings.t("Memuat lirik...", en: "Loading lyrics..."))
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.75))
                }
                .padding(.vertical, 10)
            } else {
                Text(AppStrings.t("Lirik belum tersedia untuk lagu ini.", en: "Lyrics aren't available for this track yet."))
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.72))
                    .padding(.vertical, 6)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(
                colors: [pal.waxBase.opacity(0.88), pal.waxDark.opacity(0.92)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 0.6))
    }

    private func inlineKaraokeSlider(accent: Color) -> some View {
        VStack(spacing: 6) {
            if music.isPreparingKaraoke {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(accent)
                    Text(music.karaokeStatusText ?? AppStrings.t("Menyiapkan AI Karaoke...", en: "Preparing AI Karaoke..."))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.90))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text("\(Int(round(music.karaokeProgress * 100)))%")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(accent)
                }
                ProgressView(value: min(1.0, max(0.02, music.karaokeProgress)))
                    .tint(accent)
            } else {
                HStack(spacing: 10) {
                    Button {
                        Haptics.tap()
                        music.setKaraokeVocalVolume(0.0)
                    } label: {
                        Image(systemName: "mic.slash.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(music.karaokeVocalVolume <= 0.02 ? accent : .white.opacity(0.75))
                    }
                    .buttonStyle(.plain)

                    Slider(
                        value: Binding(
                            get: { Double(music.karaokeVocalVolume) },
                            set: { music.setKaraokeVocalVolume(Float($0)) }
                        ),
                        in: 0...1
                    )
                    .tint(accent)

                    Button {
                        Haptics.tap()
                        music.setKaraokeVocalVolume(music.karaokeVocalVolume > 0.5 ? 0.15 : 1.0)
                    } label: {
                        Image(systemName: "music.mic")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    .buttonStyle(.plain)

                    Text("\(Int(round(music.karaokeVocalVolume * 100)))%")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.82))
                        .frame(width: 34, alignment: .trailing)
                }

                if music.karaokeUsedAI {
                    HStack(spacing: 5) {
                        Image(systemName: "sparkles")
                            .font(.caption2.weight(.bold))
                        Text(AppStrings.t("AI UVR5 · Isolasi Vokal Studio", en: "AI UVR5 · Studio Vocal Isolation"))
                            .font(.caption2.weight(.semibold))
                        Spacer()
                        Text(music.karaokeVocalVolume <= 0.02
                             ? AppStrings.t("Instrumental Murni", en: "Pure Instrumental")
                             : AppStrings.t("Vokal \(Int(round(music.karaokeVocalVolume * 100)))%", en: "Vocals \(Int(round(music.karaokeVocalVolume * 100)))%"))
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.white.opacity(0.68))
                    }
                    .foregroundStyle(accent.opacity(0.95))
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.ultraThinMaterial.opacity(0.82), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 0.6))
    }

    // MARK: - Top-Right Overflow Menu (Zero Duplicate Tools!)

    private func topOverflowMenu(track: MusicTrack) -> some View {
        Menu {
            Button {
                activeSheet = .artist(ArtistNavigationTarget(id: "resolve:\(track.artist)", browseId: nil, fallbackName: track.artist))
            } label: {
                Label(AppStrings.t("Lihat Artis · \(track.artist)", en: "View Artist · \(track.artist)"), systemImage: "person.circle")
            }
            Menu {
                ForEach(store.couplePlaylistNames, id: \.self) { plName in
                    Button {
                        Task { await store.saveTrackToCouplePlaylist(track, playlistName: plName, isFavorite: true) }
                    } label: {
                        Label(
                            plName,
                            systemImage: store.isTrackSavedInCoupleLibrary(track, playlistName: plName) ? "checkmark.circle.fill" : "plus.circle"
                        )
                    }
                }
                Divider()
                Button {
                    showNewPlaylistAlert = true
                } label: {
                    Label(AppStrings.t("Buat Playlist Baru...", en: "New Playlist..."), systemImage: "folder.badge.plus")
                }
            } label: {
                Label(AppStrings.t("Simpan ke Playlist", en: "Add to Playlist"), systemImage: "text.badge.plus")
            }
            if music.queue.count > 1 {
                Button {
                    Haptics.medium()
                    music.triggerAutoMixNow()
                } label: {
                    Label(AppStrings.t("Mix ke Lagu Berikutnya", en: "AutoMix to Next Song"), systemImage: "infinity")
                }
            }
            Divider()
            Button {
                activeSheet = .audioStudio
            } label: {
                Label("Audio Studio · Dolby, AutoMix & EQ", systemImage: "slider.vertical.3")
            }
            Button {
                activeSheet = .vinylStudio
            } label: {
                Label("Vinyl Studio (\(music.vinylFinish.label))", systemImage: "record.circle")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.body.weight(.semibold))
                .foregroundStyle(.white.opacity(0.90))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(AppStrings.t("Opsi lagu lainnya", en: "More track options"))
    }

    // MARK: - Adaptive Ambient Backdrop

    private var backdropLayer: some View {
        AdaptiveMusicBackdropView(
            palette: vinylPalette,
            softArtwork: music.cachedSoftBackdropImage,
            skin: music.selectedSkin,
            trackId: music.currentTrack?.id
        )
    }

    // MARK: - Exact Spotify 3-Part Top Header Bar: [Chevron Down] · [Vinyl | Poster | MV] · [...]

    private var topHeaderBar: some View {
        VStack(spacing: 8) {
            Capsule()
                .fill(.white.opacity(0.24))
                .frame(width: 36, height: 4)
                .accessibilityHidden(true)

            AdaptiveMusicGlassGroup(spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        Haptics.tap()
                        dismiss()
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.92))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(AppStrings.t("Tutup pemutar", en: "Dismiss player"))

                    Spacer(minLength: 4)

                    HStack(spacing: 2) {
                        ForEach(MusicPlayerSkin.allCases) { skin in
                            let sel = music.selectedSkin == skin
                            Button {
                                Haptics.selection()
                                withAnimation(MusicDesignTokens.springMotion) {
                                    music.setSkin(skin)
                                }
                            } label: {
                                Text(skin.label)
                                    .font(.caption2.weight(sel ? .semibold : .regular))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .foregroundStyle(sel ? .black : .white.opacity(0.82))
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 6)
                                    .background(sel ? Color.white : Color.clear, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(3)
                    .adaptiveMusicGlass(shape: .capsule, interactive: true)
                    .adaptiveGlassMorphID("player-skin-switcher", in: topBarGlassNS)

                    Spacer(minLength: 4)

                    if let track = music.currentTrack {
                        topOverflowMenu(track: track)
                    } else {
                        Color.clear.frame(width: 44, height: 44)
                    }
                }
            }
        }
    }

    private func posterMotionSkinView(track: MusicTrack) -> some View {
        Color(white: 0.12)
            .overlay {
                if let motionURL = music.motionArtwork?.bestURL {
                    MotionArtworkLoopPlayer(url: motionURL)
                } else {
                    coverImage(track: track, maxPixel: 1200)
                }
            }
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.10), lineWidth: 0.6))
            .shadow(color: .black.opacity(0.42), radius: 22, y: 12)
    }

    private func coverImage(track: MusicTrack, maxPixel: CGFloat) -> some View {
        Group {
            if let url = bestArtworkURL(for: track) {
                CachedRemoteImage(url: url, maxPixelSize: maxPixel) { img in
                    img.resizable().scaledToFill()
                } placeholder: {
                    ZStack {
                        Color(white: 0.14)
                        Image(systemName: "music.note")
                            .font(.largeTitle)
                            .foregroundStyle(.white.opacity(0.32))
                    }
                }
            } else {
                ZStack {
                    Color(white: 0.14)
                    Image(systemName: "music.note")
                        .font(.largeTitle)
                        .foregroundStyle(.white.opacity(0.32))
                }
            }
        }
    }

    // MARK: - Clean Spotify Scrubber

    private func scrubberSection(accent: Color) -> some View {
        let maxDur = max(1.0, music.durationSeconds)
        let displayedTime = isScrubbing ? scrubDraftSeconds : music.currentTimeSeconds
        return VStack(spacing: 4) {
            Slider(
                value: Binding(
                    get: { min(maxDur, displayedTime) },
                    set: { scrubDraftSeconds = $0 }
                ),
                in: 0...maxDur,
                onEditingChanged: { editing in
                    isScrubbing = editing
                    if !editing {
                        music.seek(to: scrubDraftSeconds)
                    } else {
                        scrubDraftSeconds = music.currentTimeSeconds
                    }
                }
            )
            .tint(accent)

            HStack {
                Text(formatTime(displayedTime))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.64))
                Spacer()
                Text(formatTime(music.durationSeconds))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.64))
            }
        }
    }

    // MARK: - Exact Spotify Transport Row (64pt White Play/Pause Circle)

    private var transportRow: some View {
        HStack(spacing: 0) {
            Button {
                Haptics.selection()
                music.cycleShuffleMode()
                store.showBanner("Shuffle: \(music.shuffleMode.label)")
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "shuffle")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(music.shuffleMode == .off ? .white.opacity(0.58) : vinylPalette.accent)
                        .frame(width: 44, height: 44)
                    if music.shuffleMode == .smartAI {
                        Image(systemName: "sparkles")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(vinylPalette.accent)
                            .offset(x: -5, y: 7)
                            .accessibilityHidden(true)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Shuffle: \(music.shuffleMode.label)")

            Spacer()

            Button {
                Haptics.tap()
                music.previousTrack()
            } label: {
                Image(systemName: "backward.end.fill")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
            }
            .buttonStyle(GelatinousPressStyle(scale: 0.90))
            .accessibilityLabel(AppStrings.t("Lagu sebelumnya", en: "Previous track"))

            Spacer()

            Button {
                Haptics.medium()
                music.togglePlayPause()
            } label: {
                ZStack {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 64, height: 64)
                        .shadow(color: .black.opacity(0.26), radius: 12, y: 4)
                    if music.isLoadingStream {
                        ProgressView().tint(.black)
                    } else {
                        Image(systemName: music.isPlaying ? "pause.fill" : "play.fill")
                            .font(.title2.weight(.bold))
                            .foregroundStyle(.black)
                            .offset(x: music.isPlaying ? 0 : 2)
                            .contentTransition(.symbolEffect(.replace.downUp.byLayer))
                    }
                }
            }
            .buttonStyle(GelatinousPressStyle(scale: 0.90))
            .accessibilityLabel(music.isPlaying ? AppStrings.t("Jeda", en: "Pause") : AppStrings.t("Putar", en: "Play"))

            Spacer()

            Button {
                Haptics.tap()
                music.nextTrack(userInitiated: true)
            } label: {
                Image(systemName: "forward.end.fill")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
            }
            .buttonStyle(GelatinousPressStyle(scale: 0.90))
            .accessibilityLabel(AppStrings.t("Lagu berikutnya", en: "Next track"))

            Spacer()

            Button {
                Haptics.selection()
                music.repeatMode = music.repeatMode.next
            } label: {
                Image(systemName: music.repeatMode.systemImage)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(music.repeatMode != .off ? vinylPalette.accent : .white.opacity(0.58))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(AppStrings.t("Ulangi lagu", en: "Repeat mode"))
        }
    }

    private func formatTime(_ sec: Double) -> String {
        let s = max(0, Int(round(sec)))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

// MARK: - Muted Looping Apple Music Motion Artwork HLS Player

private struct MotionArtworkLoopPlayer: View {
    let url: URL
    @State private var queuePlayer: AVQueuePlayer?
    @State private var looper: AVPlayerLooper?

    var body: some View {
        ZStack {
            Color(white: 0.10)
            if let queuePlayer {
                VideoNoteFillPlayer(player: queuePlayer)
            }
        }
        .onAppear { start(url: url) }
        .onChange(of: url) { _, newURL in start(url: newURL) }
        .onDisappear { stop() }
    }

    private func start(url: URL) {
        stop()
        let item = AVPlayerItem(url: url)
        let qp = AVQueuePlayer(playerItem: item)
        qp.isMuted = true
        qp.automaticallyWaitsToMinimizeStalling = false
        let lp = AVPlayerLooper(player: qp, templateItem: item)
        qp.play()
        queuePlayer = qp
        looper = lp
    }

    private func stop() {
        queuePlayer?.pause()
        looper?.disableLooping()
        looper = nil
        queuePlayer = nil
    }
}

// MARK: - Up Next Queue Sheet (Spotify ref_06 Bottom Dock: Shuffle · Repeat · Sleep Timer + Instant AutoMix + Stable IDs)

private struct MusicQueueSheetView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private var music: MusicPlayerEngine { MusicPlayerEngine.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }

    private struct QueueRowItem: Identifiable {
        let id: String
        let index: Int
        let track: MusicTrack
    }

    private var queueItems: [QueueRowItem] {
        var counts: [String: Int] = [:]
        return music.queue.enumerated().map { idx, track in
            let seen = counts[track.id, default: 0]
            counts[track.id] = seen + 1
            return QueueRowItem(id: "\(track.id)#\(seen)", index: idx, track: track)
        }
    }

    var body: some View {
        let _ = theme.palette
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    if let current = music.currentTrack {
                        Text(AppStrings.t("Memutar · \(current.artist)", en: "Playing · \(current.artist)"))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(theme.secondaryInk)
                            .padding(.horizontal, 4)
                            .padding(.bottom, 4)
                    }

                    ForEach(queueItems) { item in
                        let idx = item.index
                        let track = item.track
                        let isCurrent = (idx == music.currentIndex)
                        let isAIPick = music.aiPickedTrackIds.contains(track.id)

                        HStack(spacing: 11) {
                            Button {
                                Haptics.tap()
                                music.playIndex(idx)
                            } label: {
                                HStack(spacing: 11) {
                                    ZStack {
                                        Group {
                                            if let u = track.resolvedArtworkURL {
                                                CachedRemoteImage(url: u, maxPixelSize: 160) { img in
                                                    img.resizable().scaledToFill()
                                                } placeholder: { theme.surface2 }
                                            } else { theme.surface2 }
                                        }
                                        .frame(width: 46, height: 46)
                                        .clipped()

                                        if isCurrent {
                                            Color.black.opacity(0.45)
                                            MusicMiniEqualizerBars(isPlaying: music.isPlaying, tint: .white, barWidth: 2.2, maxHeight: 12)
                                        }
                                    }
                                    .frame(width: 46, height: 46)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 5) {
                                            Text(track.title)
                                                .font(isCurrent ? MusicDesignTokens.rowTitleActiveFont : MusicDesignTokens.rowTitleFont)
                                                .foregroundStyle(isCurrent ? theme.accent : theme.ink)
                                                .lineLimit(1)
                                            if isAIPick {
                                                Text("AI")
                                                    .font(.caption2.weight(.bold))
                                                    .foregroundStyle(theme.accent)
                                                    .padding(.horizontal, 5)
                                                    .padding(.vertical, 1.5)
                                                    .background(theme.accent.opacity(0.14), in: Capsule())
                                            }
                                        }
                                        Text(track.artist)
                                            .font(MusicDesignTokens.rowSubtitleFont)
                                            .foregroundStyle(theme.secondaryInk)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                }
                                .frame(minHeight: 48)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if isCurrent {
                                Button {
                                    Haptics.medium()
                                    music.togglePlayPause()
                                } label: {
                                    Image(systemName: music.isPlaying ? "pause.fill" : "play.fill")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(theme.accentInk)
                                        .frame(width: 36, height: 36)
                                        .background(theme.accent, in: Circle())
                                        .frame(width: 44, height: 44)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(GelatinousPressStyle(scale: 0.90))
                                .accessibilityLabel(music.isPlaying ? AppStrings.t("Jeda", en: "Pause") : AppStrings.t("Putar", en: "Play"))
                            } else {
                                Button {
                                    Haptics.tap()
                                    music.removeFromQueue(at: idx)
                                } label: {
                                    Image(systemName: "minus.circle")
                                        .font(.body)
                                        .foregroundStyle(theme.mutedInk)
                                        .frame(width: 44, height: 44)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(AppStrings.t("Hapus dari antrean", en: "Remove from queue"))
                            }
                        }
                        .padding(.vertical, 5)
                        .padding(.horizontal, 10)
                        .background(isCurrent ? theme.surface : Color.clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 20)
            }
            .safeAreaInset(edge: .bottom) {
                queueBottomActionDock
            }
            .background(theme.canvas.ignoresSafeArea())
            .navigationTitle(AppStrings.t("Antrean Lagu", en: "Queue"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(AppStrings.done) { dismiss() }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(theme.accent)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .applyAppTheme()
    }

    private var queueBottomActionDock: some View {
        VStack(spacing: 8) {
            if music.queue.count > 1 && music.isPlaying {
                Button {
                    Haptics.medium()
                    music.triggerAutoMixNow()
                    dismiss()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "infinity")
                            .font(.caption.weight(.bold))
                            .accessibilityHidden(true)
                        Text(AppStrings.t("Mix ke Lagu Berikutnya Sekarang", en: "AutoMix to Next Now"))
                            .font(.footnote.weight(.semibold))
                    }
                    .foregroundStyle(theme.accentInk)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 42)
                    .background(theme.accent, in: Capsule())
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.96))
            }

            AdaptiveMusicGlassGroup(spacing: 8) {
                HStack(spacing: 8) {
                    // 1. Shuffle (High-Contrast Active Fill — Fixes Dark-Blue-on-Dark-Gray Legibility!)
                    let shuffleActive = music.shuffleMode != .off
                    Button {
                        Haptics.selection()
                        music.cycleShuffleMode()
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: music.shuffleMode == .smartAI ? "sparkles" : "shuffle")
                                .font(.subheadline.weight(.semibold))
                            Text(shuffleActive ? music.shuffleMode.label : "Shuffle")
                                .font(.caption2.weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                        }
                        .foregroundStyle(shuffleActive ? theme.accentInk : theme.ink)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 52)
                        .padding(.horizontal, 4)
                        .background(shuffleActive ? theme.accent : Color.clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .adaptiveMusicGlass(shape: .roundedRect(14), tint: nil, interactive: true)

                    // 2. Repeat
                    let repeatActive = music.repeatMode != .off
                    Button {
                        Haptics.selection()
                        music.repeatMode = music.repeatMode.next
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: music.repeatMode.systemImage)
                                .font(.subheadline.weight(.semibold))
                            Text(repeatActive
                                 ? (music.repeatMode == .one ? AppStrings.t("1 Lagu", en: "One") : AppStrings.t("Semua", en: "All"))
                                 : AppStrings.t("Ulangi", en: "Repeat"))
                                .font(.caption2.weight(.semibold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(repeatActive ? theme.accentInk : theme.ink)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 52)
                        .padding(.horizontal, 4)
                        .background(repeatActive ? theme.accent : Color.clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .adaptiveMusicGlass(shape: .roundedRect(14), tint: nil, interactive: true)

                    // 3. Sleep Timer (Spotify ref_06)
                    let timerActive = music.sleepTimerEndsAt != nil
                    Menu {
                        ForEach([10, 15, 30, 45, 60], id: \.self) { mins in
                            Button {
                                Haptics.selection()
                                music.setSleepTimer(minutes: mins)
                                store.showBanner(AppStrings.t("Sleep Timer: \(mins) menit", en: "Sleep Timer: \(mins) min"))
                            } label: {
                                Label(AppStrings.t("\(mins) menit", en: "\(mins) min"), systemImage: "timer")
                            }
                        }
                        if timerActive {
                            Divider()
                            Button(role: .destructive) {
                                Haptics.tap()
                                music.cancelSleepTimer()
                                store.showBanner(AppStrings.t("Sleep Timer dimatikan", en: "Sleep Timer off"))
                            } label: {
                                Label(AppStrings.t("Matikan Timer", en: "Turn Off Timer"), systemImage: "xmark.circle")
                            }
                        }
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: timerActive ? "moon.zzz.fill" : "timer")
                                .font(.subheadline.weight(.semibold))
                            Text(music.sleepTimerRemainingLabel ?? "Timer")
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .lineLimit(1)
                        }
                        .foregroundStyle(timerActive ? theme.accentInk : theme.ink)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 52)
                        .padding(.horizontal, 4)
                        .background(timerActive ? theme.accent : Color.clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .adaptiveMusicGlass(shape: .roundedRect(14), tint: nil, interactive: true)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .background(theme.canvas.opacity(0.92))
    }
}
