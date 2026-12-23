@preconcurrency import AVFoundation
import SwiftUI

// MARK: - Vertical MV Mode (Clean 16:9 Music Video Box + Live Depth-Blurred Synced Lyrics Below — /unslop)

struct MusicMVStageAndLyricsView: View {
    let track: MusicTrack
    let accentColor: Color
    let onOpenFullLyrics: () -> Void

    private var music: MusicPlayerEngine { MusicPlayerEngine.shared }
    private var thermal: ThermalGuard { ThermalGuard.shared }

    @State private var resolvedMV: ResolvedMusicVideo? = nil
    @State private var isLoadingMV = true
    @State private var mvLoadFailed = false
    @State private var mvPlayer: AVPlayer? = nil
    @State private var isEmbeddedWebFallback = false
    @State private var showTapPlayFeedback = false
    @State private var tapFeedbackTask: Task<Void, Never>? = nil
    @State private var userIsScrollingLyrics = false
    @State private var lyricsScrollResetTask: Task<Void, Never>? = nil

    private var activeLyricIndex: Int? {
        music.lyrics?.activeLineIndex(atSeconds: music.currentTimeSeconds)
    }

    var body: some View {
        VStack(spacing: 12) {
            // 1. Clean 16:9 Simple Music Video Box (Zero Clutter, Hairline Border, 14pt Radius)
            mvVideoBox
                .padding(.horizontal, 16)
                .padding(.top, 4)

            // 2. Live Depth-Blurred Synced Lyrics Panel Beneath Video
            blurredSyncedLyricsCard
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .task(id: track.id) {
            await loadMusicVideo(for: track)
        }
        .onChange(of: music.isPlaying) { _, playing in
            syncMVPlaybackState(playing: playing)
        }
        .onChange(of: music.currentTimeSeconds) { _, sec in
            syncMVPositionIfDrifted(targetSec: sec)
        }
        .onDisappear {
            teardownMVPlayer()
            tapFeedbackTask?.cancel()
            lyricsScrollResetTask?.cancel()
        }
    }

    // MARK: - 1. Clean 16:9 Music Video Frame

    private var mvVideoBox: some View {
        ZStack {
            Color(white: 0.08)

            if let player = mvPlayer, !isEmbeddedWebFallback {
                VideoNoteFillPlayer(player: player)
            } else if isEmbeddedWebFallback, let vid = resolvedMV?.videoId, !vid.isEmpty {
                CinemaInlineTrailerPlayer(
                    youtubeKey: vid,
                    isMuted: true,
                    onPlaybackStateChange: { _ in }
                )
            } else if let artURL = music.currentHDArtworkURL ?? track.resolvedArtworkURL {
                CachedRemoteImage(url: artURL, maxPixelSize: 640) { img in
                    img.resizable().scaledToFill()
                } placeholder: {
                    Color(white: 0.10)
                }
                .opacity(0.42)
            }

            if isLoadingMV {
                CinemaCircularSpinner(size: 32, lineWidth: 2.6, tint: .white)
            } else if mvLoadFailed && mvPlayer == nil && !isEmbeddedWebFallback {
                VStack(spacing: 6) {
                    Image(systemName: "film")
                        .font(.system(size: 18, weight: .regular))
                        .foregroundStyle(.white.opacity(0.55))
                    Text(AppStrings.t("MV tidak tersedia", en: "Music video unavailable"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.68))
                }
            }

            // Quiet momentary Play/Pause feedback icon when tapping the MV box
            if showTapPlayFeedback {
                Image(systemName: music.isPlaying ? "play.fill" : "pause.fill")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.white)
                    .contentTransition(.symbolEffect(.replace.downUp.byLayer))
                    .frame(width: 48, height: 48)
                    .background(Color.black.opacity(0.52), in: Circle())
                    .transition(.opacity)
            }

            // Quiet bottom-right MV status micro-label (zero neon pill)
            if !isLoadingMV && (mvPlayer != nil || isEmbeddedWebFallback) {
                VStack {
                    Spacer(minLength: 0)
                    HStack {
                        Spacer(minLength: 0)
                        Text("MV")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.white.opacity(0.72))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Color.black.opacity(0.48), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    }
                    .padding(8)
                }
                .allowsHitTesting(false)
            }
        }
        .aspectRatio(16.0 / 9.0, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.6)
        )
        .onTapGesture {
            Haptics.tap()
            music.togglePlayPause()
            triggerTapFeedback()
        }
    }

    // MARK: - 2. Live Depth-Blurred Synced Lyrics Panel

    private var blurredSyncedLyricsCard: some View {
        ZStack(alignment: .topTrailing) {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white.opacity(0.055))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)
                )

            if let lyr = music.lyrics, !lyr.lines.isEmpty {
                let currentIdx = activeLyricIndex
                let allowDepthBlur = !thermal.isCritical && lyr.isSynced

                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        LazyVStack(alignment: .leading, spacing: 14) {
                            ForEach(Array(lyr.lines.enumerated()), id: \.element.id) { idx, line in
                                let dist = currentIdx.map { abs(idx - $0) } ?? 99
                                let isActive = (currentIdx == idx)
                                let blurRadius: CGFloat = {
                                    guard allowDepthBlur else { return 0 }
                                    if isActive { return 0 }
                                    if dist == 1 { return 1.1 }
                                    return 2.3
                                }()
                                let lineOpacity: Double = {
                                    if !lyr.isSynced { return 0.84 }
                                    if isActive { return 1.0 }
                                    if dist == 1 { return 0.46 }
                                    return 0.24
                                }()

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(line.text)
                                        .font(.system(size: isActive ? 17.5 : 15, weight: isActive ? .semibold : .medium))
                                        .lineSpacing(2.5)
                                        .foregroundStyle(isActive ? Color.white : Color.white.opacity(lineOpacity))
                                        .multilineTextAlignment(.leading)

                                    if music.showTranslatedLyrics, let tr = line.translatedText, !tr.isEmpty {
                                        Text(tr)
                                            .font(.system(size: isActive ? 12.5 : 11.5, weight: .regular))
                                            .foregroundStyle(Color.white.opacity(isActive ? 0.72 : 0.34))
                                            .lineSpacing(1.5)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .blur(radius: blurRadius)
                                .animation(.easeOut(duration: 0.24), value: currentIdx)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    guard lyr.isSynced else { return }
                                    Haptics.selection()
                                    userIsScrollingLyrics = false
                                    music.seek(to: line.timeMs / 1000.0)
                                }
                                .id(line.id)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 28)
                        .padding(.bottom, 44)
                    }
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 10)
                            .onChanged { _ in
                                userIsScrollingLyrics = true
                                lyricsScrollResetTask?.cancel()
                                lyricsScrollResetTask = Task {
                                    try? await Task.sleep(for: .seconds(5))
                                    guard !Task.isCancelled else { return }
                                    userIsScrollingLyrics = false
                                }
                            }
                    )
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: .black, location: 0.10),
                                .init(color: .black, location: 0.84),
                                .init(color: .clear, location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .onChange(of: currentIdx) { _, nextIdx in
                        guard let nextIdx, !userIsScrollingLyrics, lyr.lines.indices.contains(nextIdx) else { return }
                        withAnimation(.easeOut(duration: 0.36)) {
                            proxy.scrollTo(lyr.lines[nextIdx].id, anchor: UnitPoint(x: 0.5, y: 0.36))
                        }
                    }
                    .onAppear {
                        if let cur = currentIdx, lyr.lines.indices.contains(cur) {
                            proxy.scrollTo(lyr.lines[cur].id, anchor: UnitPoint(x: 0.5, y: 0.36))
                        }
                    }
                }
            } else if music.isLoadingLyrics {
                VStack(spacing: 8) {
                    CinemaCircularSpinner(size: 22, lineWidth: 2.2, tint: .white.opacity(0.72))
                    Text(AppStrings.t("Memuat lirik", en: "Loading lyrics"))
                        .font(.system(size: 12.5, weight: .regular))
                        .foregroundStyle(.white.opacity(0.55))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "quote.bubble")
                        .font(.system(size: 18, weight: .regular))
                        .foregroundStyle(.white.opacity(0.38))
                    Text(AppStrings.t("Lirik belum tersedia", en: "Lyrics unavailable"))
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(.white.opacity(0.54))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            // Quiet Top-Right Action Icons (Translate + Expand Lyrics)
            HStack(spacing: 6) {
                if music.lyrics != nil {
                    Button {
                        Haptics.selection()
                        music.toggleLyricsTranslation()
                    } label: {
                        Image(systemName: "translate")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(music.showTranslatedLyrics ? .black : .white.opacity(0.76))
                            .frame(width: 28, height: 28)
                            .background(music.showTranslatedLyrics ? Color.white : Color.black.opacity(0.36), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(AppStrings.t("Terjemahkan lirik", en: "Translate lyrics"))
                }

                Button {
                    Haptics.tap()
                    onOpenFullLyrics()
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.76))
                        .frame(width: 28, height: 28)
                        .background(Color.black.opacity(0.36), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(AppStrings.t("Buka lirik penuh", en: "Expand lyrics"))
            }
            .padding(10)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - MV Resolution & Tight Audio-Clock Sync

    private func loadMusicVideo(for track: MusicTrack) async {
        teardownMVPlayer()
        isLoadingMV = true
        mvLoadFailed = false
        isEmbeddedWebFallback = false

        let resolved = await YouTubeMusicEngine.shared.resolveMusicVideo(for: track)
        guard !Task.isCancelled else { return }
        resolvedMV = resolved

        guard let resolved else {
            isLoadingMV = false
            mvLoadFailed = true
            return
        }

        if let streamURL = resolved.streamURL {
            let item: AVPlayerItem
            if resolved.headers.isEmpty {
                item = AVPlayerItem(url: streamURL)
            } else {
                let asset = AVURLAsset(url: streamURL, options: ["AVURLAssetHTTPHeaderFieldsKey": resolved.headers])
                item = AVPlayerItem(asset: asset)
            }
            item.preferredForwardBufferDuration = 8
            let p = AVPlayer(playerItem: item)
            p.isMuted = true
            p.automaticallyWaitsToMinimizeStalling = true
            p.actionAtItemEnd = .none

            let startSec = max(0, music.currentTimeSeconds)
            if startSec > 0.5 {
                let cm = CMTime(seconds: startSec, preferredTimescale: 600)
                await p.seek(to: cm, toleranceBefore: CMTime(seconds: 0.35, preferredTimescale: 600), toleranceAfter: CMTime(seconds: 0.35, preferredTimescale: 600))
            }
            guard !Task.isCancelled else { p.pause(); return }
            if music.isPlaying { p.play() }
            mvPlayer = p
            isLoadingMV = false
        } else {
            isEmbeddedWebFallback = true
            isLoadingMV = false
        }
    }

    private func syncMVPlaybackState(playing: Bool) {
        guard let p = mvPlayer else { return }
        if playing { p.play() } else { p.pause() }
    }

    private func syncMVPositionIfDrifted(targetSec: Double) {
        guard let p = mvPlayer, p.currentItem?.status == .readyToPlay else { return }
        let cur = CMTimeGetSeconds(p.currentTime())
        guard cur.isFinite else { return }
        if abs(cur - targetSec) > 1.8 {
            let cm = CMTime(seconds: max(0, targetSec), preferredTimescale: 600)
            p.seek(to: cm, toleranceBefore: CMTime(seconds: 0.3, preferredTimescale: 600), toleranceAfter: CMTime(seconds: 0.3, preferredTimescale: 600))
        }
    }

    private func teardownMVPlayer() {
        mvPlayer?.pause()
        mvPlayer?.replaceCurrentItem(with: nil)
        mvPlayer = nil
        isEmbeddedWebFallback = false
    }

    private func triggerTapFeedback() {
        tapFeedbackTask?.cancel()
        withAnimation(.easeOut(duration: 0.14)) { showTapPlayFeedback = true }
        tapFeedbackTask = Task {
            try? await Task.sleep(for: .milliseconds(550))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.22)) { showTapPlayFeedback = false }
        }
    }
}
