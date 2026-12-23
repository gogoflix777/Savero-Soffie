@preconcurrency import AVFoundation
import SwiftUI

// MARK: - Full Music Player Sheet (v1.6.0: Fluid Aura + 1400px HD Poster + Apple Music Sing Karaoke Slider + Spotify Smart Shuffle + Instant AutoMix Trigger!)

struct FullMusicPlayerSheetView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private var music: MusicPlayerEngine { MusicPlayerEngine.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }

    @State private var showLyricsSheet = false
    @State private var showSongChatSheet = false
    @State private var showAskMimoSheet = false
    @State private var showQueueSheet = false
    @State private var showVinylStudio = false
    @State private var showAudioStudio = false
    @State private var showNewPlaylistAlert = false
    @State private var newPlaylistNameDraft = ""
    @State private var selectedArtistTarget: ArtistNavigationTarget?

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
        VStack(spacing: 0) {
            topHeaderBar
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 8)

            if let track = music.currentTrack {
                switch music.selectedSkin {
                case .vinyl:
                    cleanVinylLayout(track: track)
                        .transition(.opacity)
                case .poster:
                    cleanStandardLayout(track: track)
                        .transition(.opacity)
                case .mv:
                    cleanMVLayout(track: track)
                        .transition(.opacity)
                }
            } else {
                Spacer()
                VStack(spacing: 12) {
                    Image(systemName: "music.note")
                        .font(.system(size: 34, weight: .light))
                        .foregroundStyle(.white.opacity(0.55))
                    Text(AppStrings.t("Belum ada lagu diputar", en: "Nothing playing yet"))
                        .font(.system(size: 15.5, weight: .medium))
                        .foregroundStyle(.white)
                    Button {
                        dismiss()
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(160))
                            store.openMusicTab()
                        }
                    } label: {
                        Text(AppStrings.t("Buka Musik", en: "Open Music"))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 10)
                            .background(.white, in: Capsule())
                    }
                }
                Spacer()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { backdropLayer }
        .clipped()
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showLyricsSheet) {
            if let track = music.currentTrack {
                LyricsMeaningSheetView(track: track, accentColor: vinylPalette.accent)
                    .environment(store)
            }
        }
        .sheet(isPresented: $showSongChatSheet) {
            if let track = music.currentTrack {
                LiveSongChatSheetView(track: track, accentColor: vinylPalette.accent)
                    .environment(store)
                    .applyAppTheme()
            }
        }
        .sheet(isPresented: $showAskMimoSheet) {
            if let track = music.currentTrack {
                AskMimoMusicSheetView(
                    track: track,
                    selectedLyric: nil,
                    insights: nil,
                    lyricsLines: music.lyrics?.lines.map(\.text) ?? [],
                    accentColor: vinylPalette.accent
                )
                .environment(store)
                .applyAppTheme()
            }
        }
        .sheet(isPresented: $showQueueSheet) {
            MusicQueueSheetView()
                .environment(store)
                .applyAppTheme()
        }
        .sheet(isPresented: $showVinylStudio) {
            VinylStudioSheetView()
                .applyAppTheme()
        }
        .sheet(isPresented: $showAudioStudio) {
            AudioStudioSheetView()
                .applyAppTheme()
        }
        .sheet(item: $selectedArtistTarget) { target in
            ArtistProfileSheetView(target: target)
                .environment(store)
                .applyAppTheme()
        }
        .alert("Playlist Baru", isPresented: $showNewPlaylistAlert) {
            TextField("Nama playlist...", text: $newPlaylistNameDraft)
            Button("Batal", role: .cancel) { newPlaylistNameDraft = "" }
            Button("Buat & Simpan") {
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

    // MARK: - 1. Clean Vinyl Layout

    private func cleanVinylLayout(track: MusicTrack) -> some View {
        let isSaved = store.isTrackSavedInCoupleLibrary(track)
        let pal = vinylPalette

        return VStack(spacing: 0) {
            ZStack(alignment: .bottomTrailing) {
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

                VStack(spacing: 11) {
                    moreOptionsMenu(track: track)

                    Button {
                        Haptics.medium()
                        Task { await store.toggleTrackSavedInCoupleLibrary(track) }
                    } label: {
                        Image(systemName: isSaved ? "heart.fill" : "heart")
                            .font(.system(size: 16.5, weight: .medium))
                            .foregroundStyle(isSaved ? pal.accent : .white.opacity(0.88))
                            .frame(width: 42, height: 42)
                            .background(.black.opacity(0.36), in: Circle())
                            .overlay(Circle().strokeBorder(.white.opacity(0.12), lineWidth: 0.7))
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.90))

                    Button {
                        Haptics.tap()
                        music.previousTrack()
                    } label: {
                        Image(systemName: "backward.fill")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 42, height: 42)
                            .background(.black.opacity(0.36), in: Circle())
                            .overlay(Circle().strokeBorder(.white.opacity(0.12), lineWidth: 0.7))
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.90))

                    Button {
                        Haptics.medium()
                        music.togglePlayPause()
                    } label: {
                        ZStack {
                            Circle()
                                .fill(pal.accent)
                                .frame(width: 48, height: 48)
                                .shadow(color: Color.black.opacity(0.28), radius: 8, y: 3)
                            if music.isLoadingStream {
                                ProgressView().tint(.black)
                            } else {
                                Image(systemName: music.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundStyle(.black)
                                    .offset(x: music.isPlaying ? 0 : 1.5)
                                    .contentTransition(.symbolEffect(.replace.downUp.byLayer))
                            }
                        }
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.90))

                    Button {
                        Haptics.tap()
                        music.nextTrack(userInitiated: true)
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 42, height: 42)
                            .background(.black.opacity(0.36), in: Circle())
                            .overlay(Circle().strokeBorder(.white.opacity(0.12), lineWidth: 0.7))
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.90))
                }
                .padding(.trailing, 18)
                .padding(.bottom, 12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 8) {
                    Text(track.title)
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Button {
                        Haptics.selection()
                        music.cycleShuffleMode()
                        store.showBanner("Shuffle: \(music.shuffleMode.label)")
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "shuffle")
                                .font(.system(size: 11.5, weight: .medium))
                            if music.shuffleMode == .smartAI {
                                Text("AI")
                                    .font(.system(size: 10.5, weight: .semibold))
                            }
                        }
                        .foregroundStyle(music.shuffleMode == .off ? .white.opacity(0.45) : pal.accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.white.opacity(music.shuffleMode == .off ? 0.06 : 0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    Haptics.tap()
                    selectedArtistTarget = ArtistNavigationTarget(
                        id: "resolve:\(track.artist)",
                        browseId: nil,
                        fallbackName: track.artist
                    )
                } label: {
                    HStack(spacing: 4) {
                        Text(track.artist)
                            .font(.system(size: 15, weight: .regular))
                            .foregroundStyle(.white.opacity(0.76))
                            .lineLimit(1)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.40))
                    }
                }
                .buttonStyle(.plain)

                if let lyr = music.lyrics,
                   let idx = lyr.activeLineIndex(atSeconds: music.currentTimeSeconds),
                   lyr.lines.indices.contains(idx) {
                    Button {
                        Haptics.tap()
                        showLyricsSheet = true
                    } label: {
                        Text(lyr.lines[idx].text)
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(pal.accent.opacity(0.95))
                            .lineLimit(1)
                            .padding(.top, 2)
                    }
                    .buttonStyle(.plain)
                }

                if music.telemetry.isAutoMixing, let mixLabel = music.telemetry.autoMixStatusLabel {
                    HStack(spacing: 6) {
                        Image(systemName: "infinity")
                            .font(.system(size: 11.5, weight: .medium))
                        Text(mixLabel)
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(pal.accent)
                    .padding(.top, 2)
                } else if let err = music.playbackError {
                    Text(err)
                        .font(.system(size: 11.5))
                        .foregroundStyle(SemanticPalette.destructive.opacity(0.90))
                        .lineLimit(1)
                }

                if music.isKaraokeMode {
                    inlineKaraokeSlider(accent: pal.accent)
                        .padding(.top, 4)
                }

                scrubberSection(accent: pal.accent)
                    .padding(.top, 6)

                cleanBottomBar(track: track, accent: pal.accent)
                    .padding(.top, 10)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
    }

    // MARK: - 2. Clean Elevated Poster Layout (/unslop 4pt Grid)

    private func cleanStandardLayout(track: MusicTrack) -> some View {
        let isSaved = store.isTrackSavedInCoupleLibrary(track)
        let pal = vinylPalette

        return VStack(spacing: 0) {
            artworkStage(track: track)

            Spacer(minLength: 8)

            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(track.title)
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)

                        Button {
                            Haptics.tap()
                            selectedArtistTarget = ArtistNavigationTarget(
                                id: "resolve:\(track.artist)",
                                browseId: nil,
                                fallbackName: track.artist
                            )
                        } label: {
                            HStack(spacing: 4) {
                                Text(track.artist)
                                    .font(.system(size: 14.5))
                                    .foregroundStyle(.white.opacity(0.74))
                                    .lineLimit(1)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.40))
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Button {
                        Haptics.medium()
                        Task { await store.toggleTrackSavedInCoupleLibrary(track) }
                    } label: {
                        Image(systemName: isSaved ? "checkmark.circle.fill" : "plus.circle")
                            .font(.system(size: 22, weight: .regular))
                            .foregroundStyle(isSaved ? pal.accent : .white.opacity(0.86))
                    }
                    .buttonStyle(.plain)

                    moreOptionsMenu(track: track)
                }

                if music.telemetry.isAutoMixing, let mixLabel = music.telemetry.autoMixStatusLabel {
                    HStack(spacing: 6) {
                        Image(systemName: "infinity")
                            .font(.system(size: 11.5, weight: .medium))
                        Text(mixLabel)
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(pal.accent)
                }

                if music.isKaraokeMode {
                    inlineKaraokeSlider(accent: pal.accent)
                }

                scrubberSection(accent: .white)

                transportRow

                cleanBottomBar(track: track, accent: pal.accent)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
    }

    // MARK: - 3. Vertical MV + Depth-Blurred Live Synced Lyrics Layout (/unslop)

    private func cleanMVLayout(track: MusicTrack) -> some View {
        let isSaved = store.isTrackSavedInCoupleLibrary(track)
        let pal = vinylPalette

        return VStack(spacing: 0) {
            MusicMVStageAndLyricsView(
                track: track,
                accentColor: pal.accent,
                onOpenFullLyrics: { showLyricsSheet = true }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .font(.system(size: 16.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Button {
                            Haptics.tap()
                            selectedArtistTarget = ArtistNavigationTarget(
                                id: "resolve:\(track.artist)",
                                browseId: nil,
                                fallbackName: track.artist
                            )
                        } label: {
                            Text(track.artist)
                                .font(.system(size: 13, weight: .regular))
                                .foregroundStyle(.white.opacity(0.68))
                                .lineLimit(1)
                        }
                        .buttonStyle(.plain)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Button {
                        Haptics.medium()
                        Task { await store.toggleTrackSavedInCoupleLibrary(track) }
                    } label: {
                        Image(systemName: isSaved ? "heart.fill" : "heart")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(isSaved ? pal.accent : .white.opacity(0.84))
                            .frame(width: 36, height: 36)
                            .background(Color.white.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.plain)

                    moreOptionsMenu(track: track)
                }

                if music.isKaraokeMode {
                    inlineKaraokeSlider(accent: pal.accent)
                }

                scrubberSection(accent: pal.accent)

                compactMVTransportRow(accent: pal.accent)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 16)
        }
    }

    private func compactMVTransportRow(accent: Color) -> some View {
        HStack(spacing: 0) {
            Button {
                Haptics.selection()
                music.cycleShuffleMode()
                store.showBanner("Shuffle: \(music.shuffleMode.label)")
            } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(music.shuffleMode == .off ? .white.opacity(0.50) : accent)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)

            Spacer()

            Button {
                Haptics.tap()
                music.previousTrack()
            } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(GelatinousPressStyle(scale: 0.90))

            Spacer()

            Button {
                Haptics.medium()
                music.togglePlayPause()
            } label: {
                ZStack {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 52, height: 52)
                    if music.isLoadingStream {
                        ProgressView().tint(.black)
                    } else {
                        Image(systemName: music.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(.black)
                            .offset(x: music.isPlaying ? 0 : 1.5)
                            .contentTransition(.symbolEffect(.replace.downUp.byLayer))
                    }
                }
            }
            .buttonStyle(GelatinousPressStyle(scale: 0.90))

            Spacer()

            Button {
                Haptics.tap()
                music.nextTrack(userInitiated: true)
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(GelatinousPressStyle(scale: 0.90))

            Spacer()

            Button {
                Haptics.tap()
                showQueueSheet = true
            } label: {
                Image(systemName: "list.bullet")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white.opacity(0.76))
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
        }
    }

    private func inlineKaraokeSlider(accent: Color) -> some View {
        VStack(spacing: 6) {
            if music.isPreparingKaraoke {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(accent)
                    Text(music.karaokeStatusText ?? "Menyiapkan AI Karaoke...")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.90))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text("\(Int(round(music.karaokeProgress * 100)))%")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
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
                            .font(.system(size: 12.5, weight: .semibold))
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
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    .buttonStyle(.plain)

                    Text("\(Int(round(music.karaokeVocalVolume * 100)))%")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.82))
                        .frame(width: 34, alignment: .trailing)
                }

                if music.karaokeUsedAI {
                    HStack(spacing: 5) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 9.5, weight: .bold))
                        Text("AI UVR5 · Isolasi Vokal Studio")
                            .font(.system(size: 10, weight: .semibold))
                        Spacer()
                        Text(music.karaokeVocalVolume <= 0.02 ? "Instrumental Murni" : "Vokal \(Int(round(music.karaokeVocalVolume * 100)))%")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.white.opacity(0.68))
                    }
                    .foregroundStyle(accent.opacity(0.95))
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.ultraThinMaterial.opacity(0.82), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 0.6))
    }

    // MARK: - Quiet Contextual Menu

    private func moreOptionsMenu(track: MusicTrack) -> some View {
        Menu {
            Button {
                selectedArtistTarget = ArtistNavigationTarget(id: "resolve:\(track.artist)", browseId: nil, fallbackName: track.artist)
            } label: {
                Label("Tentang Artis · \(track.artist)", systemImage: "person.circle")
            }
            Button {
                showAskMimoSheet = true
            } label: {
                Label("Tanya Mimo soal Lagu Ini", systemImage: "bubble.left.and.text.bubble.right")
            }
            if music.queue.count > 1 {
                Button {
                    Haptics.medium()
                    music.triggerAutoMixNow()
                } label: {
                    Label("Mix ke Lagu Berikutnya", systemImage: "infinity")
                }
            }
            Divider()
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
                    Label("Buat Playlist Baru...", systemImage: "folder.badge.plus")
                }
            } label: {
                Label("Simpan ke Playlist", systemImage: "text.badge.plus")
            }
            Divider()
            Button {
                showAudioStudio = true
            } label: {
                Label("Audio Studio · Dolby, AutoMix & EQ", systemImage: "slider.vertical.3")
            }
            Button {
                showVinylStudio = true
            } label: {
                Label("Vinyl Studio (\(music.vinylFinish.label))", systemImage: "record.circle")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white.opacity(0.88))
                .frame(width: 40, height: 40)
                .background(.black.opacity(0.36), in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.12), lineWidth: 0.7))
        }
    }

    // MARK: - Clean Icon-Only Bottom Bar (Lirik | Karaoke | Catatan Lagu | Mimo Glyph | Queue)

    private func cleanBottomBar(track: MusicTrack, accent: Color) -> some View {
        let vid = track.youtubeVideoId ?? track.id
        let hasNotes = !(store.musicSongNotesByVideo[vid] ?? []).isEmpty

        return HStack(spacing: 0) {
            // 1. Lyrics (Icon-only)
            Button {
                Haptics.tap()
                showLyricsSheet = true
            } label: {
                Image(systemName: "quote.bubble")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.white.opacity(0.90))
                    .frame(width: 44, height: 44)
                    .background(.white.opacity(0.10), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Lirik")

            Spacer()

            // 2. AI UVR5 Karaoke Microphone (Icon-only)
            Button {
                Haptics.medium()
                music.toggleKaraokeMode()
            } label: {
                Group {
                    if music.isPreparingKaraoke {
                        ProgressView().controlSize(.mini).tint(music.isKaraokeMode ? .black : .white)
                    } else {
                        Image(systemName: "music.mic")
                            .font(.system(size: 16, weight: .semibold))
                    }
                }
                .foregroundStyle(music.isKaraokeMode ? .black : .white.opacity(0.88))
                .frame(width: 44, height: 44)
                .background(music.isKaraokeMode ? accent : Color.white.opacity(0.10), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Karaoke")

            Spacer()

            // 3. Per-Song Notes / Memori Lagu (Icon-only + accent dot when notes exist)
            Button {
                Haptics.tap()
                showSongChatSheet = true
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "note.text")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(hasNotes ? accent : .white.opacity(0.88))
                        .frame(width: 44, height: 44)
                        .background(.white.opacity(0.10), in: Circle())
                    if hasNotes {
                        Circle()
                            .fill(accent)
                            .frame(width: 7, height: 7)
                            .offset(x: -4, y: 4)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Catatan Lagu")

            Spacer()

            // 4. Ask Mimo (Custom Vector MimoGlyphIcon!)
            Button {
                Haptics.tap()
                showAskMimoSheet = true
            } label: {
                MimoGlyphIcon(size: 20, bodyColor: .white.opacity(0.92), eyeColor: Color(red: 0.08, green: 0.08, blue: 0.10))
                    .frame(width: 44, height: 44)
                    .background(.white.opacity(0.10), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Tanya Mimo")

            Spacer()

            // 5. Queue & Instant AutoMix
            Button {
                Haptics.tap()
                showQueueSheet = true
            } label: {
                Image(systemName: "list.bullet")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.white.opacity(0.88))
                    .frame(width: 44, height: 44)
                    .background(.white.opacity(0.10), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Antrean")
        }
    }

    // MARK: - Pre-Blurred 120fps Ambient Backdrop (Zero Live GPU Blur, Zero Root GeometryReader)

    private var backdropLayer: some View {
        let pal = vinylPalette
        return ZStack {
            (music.selectedSkin == .vinyl ? pal.bgDeep : Color(white: 0.06))
            if let preBlurred = music.cachedSoftBackdropImage {
                Image(uiImage: preBlurred)
                    .resizable()
                    .scaledToFill()
                    .opacity(music.selectedSkin == .vinyl ? 0.32 : (music.selectedSkin == .mv ? 0.28 : 0.46))
                    .animation(.easeOut(duration: 0.40), value: music.currentTrack?.id)
            }
            LinearGradient(
                colors: [
                    Color.black.opacity(0.28),
                    Color.black.opacity(0.56),
                    Color.black.opacity(0.92)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
    }

    // MARK: - Minimal Top Header Bar

    private var topHeaderBar: some View {
        VStack(spacing: 10) {
            Capsule()
                .fill(.white.opacity(0.26))
                .frame(width: 36, height: 4)

            HStack(spacing: 8) {
                Button {
                    Haptics.tap()
                    dismiss()
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.88))
                        .frame(width: 32, height: 32)
                        .background(.white.opacity(0.10), in: Circle())
                }
                .buttonStyle(.plain)

                Spacer(minLength: 4)

                HStack(spacing: 2) {
                    ForEach(MusicPlayerSkin.allCases) { skin in
                        let sel = music.selectedSkin == skin
                        Button {
                            Haptics.selection()
                            withAnimation(.easeOut(duration: 0.18)) {
                                music.setSkin(skin)
                            }
                        } label: {
                            Text(skin.label)
                                .font(.system(size: 11, weight: sel ? .semibold : .regular))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .foregroundStyle(sel ? .black : .white.opacity(0.74))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(sel ? Color.white : Color.clear, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(.white.opacity(0.10), in: Capsule())

                Spacer(minLength: 4)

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
                    HStack(spacing: 5) {
                        Circle()
                            .fill(music.isJamActive ? SemanticPalette.callActiveGreen : Color.white.opacity(0.45))
                            .frame(width: 6, height: 6)
                        Text(music.isJamActive ? "Live" : "Bareng")
                            .font(.system(size: 11.5, weight: .medium))
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(music.isJamActive ? Color.white.opacity(0.20) : Color.white.opacity(0.10), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Poster Skin (Vinyl · Poster · MV)

    @ViewBuilder
    private func artworkStage(track: MusicTrack) -> some View {
        switch music.selectedSkin {
        case .vinyl, .mv:
            EmptyView()
        case .poster:
            posterMotionSkinView(track: track)
                .frame(maxWidth: .infinity)
                .frame(height: 360)
                .padding(.horizontal, 20)
                .padding(.top, 8)
        }
    }

    private func posterMotionSkinView(track: MusicTrack) -> some View {
        ZStack(alignment: .bottomLeading) {
            Color(white: 0.12)
                .overlay {
                    if let motionURL = music.motionArtwork?.bestURL {
                        MotionArtworkLoopPlayer(url: motionURL)
                    } else {
                        coverImage(track: track, maxPixel: 1200)
                    }
                }
                .clipped()
                .overlay(
                    LinearGradient(
                        colors: [.clear, .black.opacity(0.14), .black.opacity(0.72)],
                        startPoint: .center,
                        endPoint: .bottom
                    )
                )

            if let lyr = music.lyrics,
               let activeIdx = lyr.activeLineIndex(atSeconds: music.currentTimeSeconds),
               lyr.lines.indices.contains(activeIdx) {
                Button {
                    Haptics.tap()
                    showLyricsSheet = true
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(lyr.lines[activeIdx].text)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                        if music.showTranslatedLyrics, let tr = lyr.lines[activeIdx].translatedText {
                            Text(tr)
                                .font(.system(size: 12.5))
                                .foregroundStyle(.white.opacity(0.76))
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                }
                .buttonStyle(.plain)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 0.7))
        .shadow(color: .black.opacity(0.36), radius: 18, y: 10)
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
                            .font(.system(size: 38))
                            .foregroundStyle(.white.opacity(0.32))
                    }
                }
            } else {
                ZStack {
                    Color(white: 0.14)
                    Image(systemName: "music.note")
                        .font(.system(size: 38))
                        .foregroundStyle(.white.opacity(0.32))
                }
            }
        }
    }

    // MARK: - Clean Scrubber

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
                    .font(.system(size: 11.5, weight: .regular).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.62))
                Spacer()
                Text(formatTime(music.durationSeconds))
                    .font(.system(size: 11.5, weight: .regular).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.62))
            }
        }
    }

    // MARK: - Transport Row (with 3-State Spotify Smart Shuffle Toggle!)

    private var transportRow: some View {
        HStack(spacing: 0) {
            Button {
                Haptics.selection()
                music.cycleShuffleMode()
                store.showBanner("Shuffle: \(music.shuffleMode.label)")
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "shuffle")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(music.shuffleMode == .off ? .white.opacity(0.55) : vinylPalette.accent)
                        .frame(width: 44, height: 44)
                    if music.shuffleMode == .smartAI {
                        Image(systemName: "sparkles")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(vinylPalette.accent)
                            .offset(x: -5, y: 7)
                    }
                }
            }
            .buttonStyle(.plain)

            Spacer()

            Button {
                Haptics.tap()
                music.previousTrack()
            } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: 25, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
            }
            .buttonStyle(GelatinousPressStyle(scale: 0.90))

            Spacer()

            Button {
                Haptics.medium()
                music.togglePlayPause()
            } label: {
                ZStack {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 60, height: 60)
                        .shadow(color: .black.opacity(0.24), radius: 10, y: 4)
                    if music.isLoadingStream {
                        ProgressView().tint(.black)
                    } else {
                        Image(systemName: music.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(.black)
                            .offset(x: music.isPlaying ? 0 : 2)
                            .contentTransition(.symbolEffect(.replace.downUp.byLayer))
                    }
                }
            }
            .buttonStyle(GelatinousPressStyle(scale: 0.90))

            Spacer()

            Button {
                Haptics.tap()
                music.nextTrack(userInitiated: true)
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 25, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
            }
            .buttonStyle(GelatinousPressStyle(scale: 0.90))

            Spacer()

            Button {
                Haptics.selection()
                music.repeatMode = music.repeatMode.next
            } label: {
                Image(systemName: music.repeatMode.systemImage)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(music.repeatMode != .off ? vinylPalette.accent : .white.opacity(0.55))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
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

// MARK: - Up Next Queue Sheet (with Instant AutoMix Trigger + Spotify Smart Shuffle AI Tag!)

private struct MusicQueueSheetView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private var music: MusicPlayerEngine { MusicPlayerEngine.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 8) {
                    // Shuffle mode + Instant AutoMix trigger strip
                    HStack(spacing: 10) {
                        Button {
                            Haptics.selection()
                            music.cycleShuffleMode()
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: music.shuffleMode == .smartAI ? "sparkles" : "shuffle")
                                    .font(.system(size: 12, weight: .semibold))
                                Text(music.shuffleMode.label)
                                    .font(.system(size: 12.5, weight: .semibold))
                            }
                            .foregroundStyle(music.shuffleMode == .off ? theme.secondaryInk : theme.accent)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(theme.surface, in: Capsule())
                        }
                        .buttonStyle(.plain)

                        Spacer()

                        if music.queue.count > 1 && music.isPlaying {
                            Button {
                                Haptics.medium()
                                music.triggerAutoMixNow()
                                dismiss()
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "infinity")
                                        .font(.system(size: 12, weight: .bold))
                                    Text("Mix Sekarang")
                                        .font(.system(size: 12.5, weight: .semibold))
                                }
                                .foregroundStyle(theme.accentInk)
                                .padding(.horizontal, 13)
                                .padding(.vertical, 8)
                                .background(theme.accent, in: Capsule())
                            }
                            .buttonStyle(GelatinousPressStyle(scale: 0.94))
                        }
                    }
                    .padding(.bottom, 4)

                    ForEach(Array(music.queue.enumerated()), id: \.offset) { idx, track in
                        let isCurrent = (idx == music.currentIndex)
                        let isAIPick = music.aiPickedTrackIds.contains(track.id)
                        HStack(spacing: 11) {
                            Button {
                                Haptics.tap()
                                music.playIndex(idx)
                            } label: {
                                HStack(spacing: 11) {
                                    Group {
                                        if let u = track.resolvedArtworkURL {
                                            CachedRemoteImage(url: u, maxPixelSize: 160) { img in
                                                img.resizable().scaledToFill()
                                            } placeholder: { theme.surface2 }
                                        } else { theme.surface2 }
                                    }
                                    .frame(width: 44, height: 44)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 5) {
                                            Text(track.title)
                                                .font(.system(size: 14, weight: isCurrent ? .semibold : .medium))
                                                .foregroundStyle(isCurrent ? theme.accent : theme.ink)
                                                .lineLimit(1)
                                            if isAIPick {
                                                Text("AI")
                                                    .font(.system(size: 9.5, weight: .bold))
                                                    .foregroundStyle(theme.accent)
                                                    .padding(.horizontal, 5)
                                                    .padding(.vertical, 1.5)
                                                    .background(theme.accent.opacity(0.14), in: Capsule())
                                            }
                                        }
                                        Text(track.artist)
                                            .font(.system(size: 12))
                                            .foregroundStyle(theme.secondaryInk)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if isCurrent {
                                Image(systemName: "waveform")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(theme.accent)
                            } else {
                                Button {
                                    Haptics.tap()
                                    music.removeFromQueue(at: idx)
                                } label: {
                                    Image(systemName: "minus.circle")
                                        .font(.system(size: 16))
                                        .foregroundStyle(theme.mutedInk)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 6)
                        .padding(.horizontal, 10)
                        .background(isCurrent ? theme.surface : Color.clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
                .padding(16)
            }
            .background(theme.canvas.ignoresSafeArea())
            .navigationTitle(AppStrings.t("Antrean Lagu", en: "Up Next"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(AppStrings.done) { dismiss() }
                        .foregroundStyle(theme.accent)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .applyAppTheme()
    }
}
