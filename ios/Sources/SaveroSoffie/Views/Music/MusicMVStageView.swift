@preconcurrency import AVFoundation
import SwiftUI

// MARK: - Vertical MV Mode (Clean 16:9 Music Video Box + Frameless Soft-Blurred Synced Lyrics Below — /unslop)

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
    @State private var embedStartSeconds: Double = 0
    @State private var embedSeekSeconds: Double? = nil
    @State private var embedSeekToken: Int = 0
    @State private var lastObservedAudioSec: Double = 0
    @State private var showTapPlayFeedback = false
    @State private var tapFeedbackTask: Task<Void, Never>? = nil
    @State private var userIsScrollingLyrics = false
    @State private var lyricsScrollResetTask: Task<Void, Never>? = nil
    @State private var readySyncTask: Task<Void, Never>? = nil

    private var activeLyricIndex: Int? {
        music.lyrics?.activeLineIndex(atSeconds: music.currentTimeSeconds)
    }

    var body: some View {
        VStack(spacing: 10) {
            // 1. Clean 16:9 Music Video Box (Zero Clutter, Hairline Border, 14pt Radius)
            mvVideoBox
                .padding(.horizontal, 16)
                .padding(.top, 4)

            // 2. Frameless Soft-Blurred Synced Lyrics Directly Over Ambient Backdrop (Zero Box/Border!)
            framelessBlurredLyricsLayer
                .padding(.horizontal, 18)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .task(id: track.id) {
            await loadMusicVideo(for: track)
        }
        .onChange(of: music.isPlaying) { _, playing in
            syncMVPlaybackState(playing: playing)
        }
        .onChange(of: music.currentTimeSeconds) { _, sec in
            let jumped = abs(sec - lastObservedAudioSec) > 1.35
            lastObservedAudioSec = sec
            syncMVPositionIfDrifted(targetSec: sec, forceImmediate: jumped)
        }
        .onDisappear {
            teardownMVPlayer()
            tapFeedbackTask?.cancel()
            lyricsScrollResetTask?.cancel()
            readySyncTask?.cancel()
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
                    startSeconds: embedStartSeconds,
                    isPlaying: music.isPlaying,
                    seekSeconds: embedSeekSeconds,
                    seekToken: embedSeekToken,
                    onPlaybackStateChange: { ready in
                        if ready {
                            // Snap embedded YouTube MV to exact live audio timestamp once stream begins
                            embedSeekSeconds = max(0, music.currentTimeSeconds)
                            embedSeekToken += 1
                        }
                    }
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
                    Text(AppStrings.t("MV resmi belum tersedia", en: "Official MV unavailable"))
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

    // MARK: - 2. Frameless Soft Depth-Blurred Synced Lyrics (Zero Card Border!)

    private var framelessBlurredLyricsLayer: some View {
        ZStack(alignment: .topTrailing) {
            if let lyr = music.lyrics, !lyr.lines.isEmpty {
                let currentIdx = activeLyricIndex
                let allowDepthBlur = !thermal.isCritical && lyr.isSynced

                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        LazyVStack(alignment: .leading, spacing: 15) {
                            ForEach(Array(lyr.lines.enumerated()), id: \.element.id) { idx, line in
                                let dist = currentIdx.map { abs(idx - $0) } ?? 99
                                let isActive = (currentIdx == idx)
                                let blurRadius: CGFloat = {
                                    guard allowDepthBlur else { return 0 }
                                    if isActive { return 0 }
                                    if dist == 1 { return 1.5 }
                                    return 3.0
                                }()
                                let lineOpacity: Double = {
                                    if !lyr.isSynced { return 0.86 }
                                    if isActive { return 1.0 }
                                    if dist == 1 { return 0.44 }
                                    return 0.22
                                }()

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(line.text)
                                        .font(.system(size: isActive ? 19 : 15.5, weight: isActive ? .semibold : .medium))
                                        .lineSpacing(3)
                                        .foregroundStyle(isActive ? Color.white : Color.white.opacity(lineOpacity))
                                        .multilineTextAlignment(.leading)

                                    if music.showTranslatedLyrics, let tr = line.translatedText, !tr.isEmpty {
                                        Text(tr)
                                            .font(.system(size: isActive ? 13 : 11.5, weight: .regular))
                                            .foregroundStyle(Color.white.opacity(isActive ? 0.72 : 0.32))
                                            .lineSpacing(1.5)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .blur(radius: blurRadius)
                                .animation(.easeOut(duration: 0.28), value: currentIdx)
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
                        .padding(.horizontal, 4)
                        .padding(.top, 38)
                        .padding(.bottom, 42)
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
                                .init(color: .black, location: 0.16),
                                .init(color: .black, location: 0.78),
                                .init(color: .clear, location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .onChange(of: currentIdx) { _, nextIdx in
                        guard let nextIdx, !userIsScrollingLyrics, lyr.lines.indices.contains(nextIdx) else { return }
                        withAnimation(.easeOut(duration: 0.38)) {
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

            // Quiet Floating Action Icons (Frameless — Zero Box Container)
            HStack(spacing: 6) {
                if music.lyrics != nil {
                    Button {
                        Haptics.selection()
                        music.toggleLyricsTranslation()
                    } label: {
                        Image(systemName: "translate")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(music.showTranslatedLyrics ? .black : .white.opacity(0.78))
                            .frame(width: 28, height: 28)
                            .background(music.showTranslatedLyrics ? Color.white : Color.white.opacity(0.10), in: Circle())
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
                        .foregroundStyle(.white.opacity(0.78))
                        .frame(width: 28, height: 28)
                        .background(Color.white.opacity(0.10), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(AppStrings.t("Buka lirik penuh", en: "Expand lyrics"))
            }
            .padding(.top, 4)
        }
    }

    // MARK: - MV Resolution & Exact Audio-Clock Sync (AVPlayer Ready-Wait + Embed Timestamp Lock)

    private func loadMusicVideo(for track: MusicTrack) async {
        teardownMVPlayer()
        isLoadingMV = true
        mvLoadFailed = false
        isEmbeddedWebFallback = false
        lastObservedAudioSec = music.currentTimeSeconds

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

            mvPlayer = p
            isLoadingMV = false

            // Wait until AVPlayerItem is actually .readyToPlay before seeking so iOS NEVER drops the initial timestamp!
            readySyncTask?.cancel()
            readySyncTask = Task { @MainActor in
                var waitedMs = 0
                while !Task.isCancelled && item.status == .unknown && waitedMs < 4500 {
                    try? await Task.sleep(for: .milliseconds(75))
                    waitedMs += 75
                }
                guard !Task.isCancelled, mvPlayer === p else { return }
                let exactSec = max(0, music.currentTimeSeconds)
                if exactSec > 0.25 {
                    let cm = CMTime(seconds: exactSec, preferredTimescale: 600)
                    await p.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero)
                }
                guard !Task.isCancelled, mvPlayer === p else { return }
                if music.isPlaying { p.play() } else { p.pause() }
            }
        } else {
            embedStartSeconds = max(0, music.currentTimeSeconds)
            embedSeekSeconds = embedStartSeconds
            embedSeekToken += 1
            isEmbeddedWebFallback = true
            isLoadingMV = false
        }
    }

    private func syncMVPlaybackState(playing: Bool) {
        if let p = mvPlayer {
            if playing {
                let target = max(0, music.currentTimeSeconds)
                let cur = CMTimeGetSeconds(p.currentTime())
                if !cur.isFinite || abs(cur - target) > 0.55 {
                    let cm = CMTime(seconds: target, preferredTimescale: 600)
                    p.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero)
                }
                p.play()
            } else {
                p.pause()
            }
        } else if isEmbeddedWebFallback && playing {
            embedSeekSeconds = max(0, music.currentTimeSeconds)
            embedSeekToken += 1
        }
    }

    private func syncMVPositionIfDrifted(targetSec: Double, forceImmediate: Bool) {
        let clamped = max(0, targetSec)
        if isEmbeddedWebFallback {
            if forceImmediate {
                embedSeekSeconds = clamped
                embedSeekToken += 1
            }
            return
        }
        guard let p = mvPlayer, p.currentItem?.status == .readyToPlay else { return }
        let cur = CMTimeGetSeconds(p.currentTime())
        guard cur.isFinite else { return }
        let threshold: Double = forceImmediate ? 0.25 : 0.60
        if abs(cur - clamped) > threshold {
            let cm = CMTime(seconds: clamped, preferredTimescale: 600)
            p.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero)
        }
    }

    private func teardownMVPlayer() {
        readySyncTask?.cancel()
        readySyncTask = nil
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
