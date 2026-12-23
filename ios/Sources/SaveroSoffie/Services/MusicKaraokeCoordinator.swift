@preconcurrency import AVFoundation
import Foundation

// MARK: - Studio-Grade On-Device AI Karaoke Coordinator (UVR-MDX-NET-Inst_HQ_3 CoreML ANE + Dual Lossless ALAC Stems)

extension MusicPlayerEngine {
    func toggleKaraokeMode() {
        if isKaraokeMode {
            karaokeTask?.cancel()
            karaokeTask = nil
            isKaraokeMode = false
            isPreparingKaraoke = false
            karaokeProgress = 0
            karaokeStatusText = nil
            karaokeUsedAI = false
            if isUsingDeckEngine,
               let vid = currentTrack?.youtubeVideoId,
               !vid.isEmpty {
                let sourceCAF = cachedAudioFileURL(videoId: vid)
                if FileManager.default.fileExists(atPath: sourceCAF.path) {
                    deckEngine.detachKaraokeToOriginal(originalURL: sourceCAF)
                    return
                }
            }
            deckEngine.updateKaraokeMix(enabled: false, vocalLevel: 1.0)
            return
        }

        guard let track = currentTrack, let vid = track.youtubeVideoId, !vid.isEmpty else { return }
        karaokeTask?.cancel()
        isKaraokeMode = true
        let sourceCAF = cachedAudioFileURL(videoId: vid)
        let vocalALAC = cachedKaraokeVocalURL(videoId: vid)
        let instALAC = cachedKaraokeInstrumentalURL(videoId: vid)
        let fallbackCAF = cachedKaraokeFallbackURL(videoId: vid)
        let gen = playbackGeneration
        let targetVocal = karaokeVocalVolume

        // Instant 0ms activation if AI UVR5 lossless stems are already cached on disk!
        if FileManager.default.fileExists(atPath: vocalALAC.path),
           FileManager.default.fileExists(atPath: instALAC.path) {
            karaokeUsedAI = true
            karaokeProgress = 1.0
            karaokeStatusText = "AI UVR5 · Vokal Terisolasi"
            if isUsingDeckEngine {
                deckEngine.attachDualKaraokeStems(vocalURL: vocalALAC, instrumentalURL: instALAC, vocalLevel: targetVocal)
            } else {
                let resumeAt = currentTimeSeconds
                let shouldPlay = isPlaying
                Task { [weak self] in
                    guard let self, self.playbackGeneration == gen, self.isKaraokeMode else { return }
                    await self.promoteToDualStemKaraoke(
                        vocalURL: vocalALAC,
                        instURL: instALAC,
                        isDualStem: true,
                        resumeAt: resumeAt,
                        shouldPlay: shouldPlay,
                        targetVocal: targetVocal,
                        gen: gen
                    )
                }
            }
            return
        }

        isPreparingKaraoke = true
        karaokeProgress = 0.02
        karaokeStatusText = "Menyiapkan audio..."

        karaokeTask = Task { [weak self] in
            guard let self else { return }
            // 1. Ensure native 44.1 kHz `.caf` source exists first
            if !FileManager.default.fileExists(atPath: sourceCAF.path) {
                if let stream = try? await YouTubeMusicEngine.shared.resolveAudioStream(for: track, quality: self.audioQuality),
                   !stream.isPreviewFallback {
                    _ = await self.downloadAndTranscodeTo44kCAF(track: track, stream: stream)
                }
            }
            guard !Task.isCancelled, FileManager.default.fileExists(atPath: sourceCAF.path) else {
                await MainActor.run {
                    if self.playbackGeneration == gen {
                        self.isPreparingKaraoke = false
                        self.isKaraokeMode = false
                        self.karaokeStatusText = nil
                    }
                }
                return
            }

            // 2. Run TRUE on-device Ultimate Vocal Remover 5 (`UVR-MDX-NET-Inst_HQ_3`) CoreML Neural Engine!
            do {
                let stems = try await UVRMdxKaraokeEngine.shared.separateTrack(
                    sourceCAF: sourceCAF,
                    vocalURL: vocalALAC,
                    instrumentalURL: instALAC,
                    onProgress: { [weak self] prog in
                        Task { @MainActor [weak self] in
                            guard let self, self.playbackGeneration == gen, self.isKaraokeMode else { return }
                            self.karaokeProgress = prog.fraction
                            self.karaokeStatusText = prog.label
                        }
                    }
                )
                guard !Task.isCancelled else { return }

                await MainActor.run { [weak self] in
                    guard let self, self.playbackGeneration == gen, self.isKaraokeMode else { return }
                    self.isPreparingKaraoke = false
                    self.karaokeProgress = 1.0
                    self.karaokeUsedAI = stems.usedAIModel
                    self.karaokeStatusText = "AI UVR5 · Vokal Terisolasi"
                    if self.isUsingDeckEngine {
                        self.deckEngine.attachDualKaraokeStems(
                            vocalURL: stems.vocalURL,
                            instrumentalURL: stems.instrumentalURL,
                            vocalLevel: self.karaokeVocalVolume
                        )
                    } else {
                        let resumeAt = self.currentTimeSeconds
                        let shouldPlay = self.isPlaying
                        let vLevel = self.karaokeVocalVolume
                        Task { [weak self] in
                            await self?.promoteToDualStemKaraoke(
                                vocalURL: stems.vocalURL,
                                instURL: stems.instrumentalURL,
                                isDualStem: true,
                                resumeAt: resumeAt,
                                shouldPlay: shouldPlay,
                                targetVocal: vLevel,
                                gen: gen
                            )
                        }
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                // 3. Offline graceful fallback (only if user has no internet before first-time 33 MB AI download)
                await MainActor.run {
                    guard self.playbackGeneration == gen, self.isKaraokeMode else { return }
                    self.karaokeStatusText = "Mode offline · memisahkan vokal..."
                }
                let ok = await Task.detached(priority: .userInitiated) {
                    TrackBeatAnalyzer.generateKaraokeInstrumentalCAF(sourceCAF: sourceCAF, destinationCAF: fallbackCAF)
                }.value

                await MainActor.run { [weak self] in
                    guard let self, self.playbackGeneration == gen, self.isKaraokeMode else { return }
                    self.isPreparingKaraoke = false
                    guard ok else {
                        self.isKaraokeMode = false
                        self.karaokeStatusText = nil
                        return
                    }
                    self.karaokeUsedAI = false
                    self.karaokeProgress = 1.0
                    self.karaokeStatusText = "Mode Offline (Butuh internet 1x untuk AI UVR5)"
                    if self.isUsingDeckEngine {
                        self.deckEngine.attachKaraokeStem(karaokeURL: fallbackCAF, vocalLevel: self.karaokeVocalVolume)
                    } else {
                        let resumeAt = self.currentTimeSeconds
                        let shouldPlay = self.isPlaying
                        let vLevel = self.karaokeVocalVolume
                        Task { [weak self] in
                            await self?.promoteToDualStemKaraoke(
                                vocalURL: sourceCAF,
                                instURL: fallbackCAF,
                                isDualStem: false,
                                resumeAt: resumeAt,
                                shouldPlay: shouldPlay,
                                targetVocal: vLevel,
                                gen: gen
                            )
                        }
                    }
                }
            }
        }
    }

    func promoteToDualStemKaraoke(
        vocalURL: URL,
        instURL: URL,
        isDualStem: Bool,
        resumeAt: Double,
        shouldPlay: Bool,
        targetVocal: Float,
        gen: UInt64
    ) async {
        guard playbackGeneration == gen, isKaraokeMode else { return }
        if let dur = await deckEngine.loadAndPlay(
            fileURL: vocalURL,
            karaokeURL: instURL,
            isDualStemKaraoke: isDualStem,
            startSeconds: resumeAt,
            autoPlay: shouldPlay
        ) {
            guard playbackGeneration == gen else { return }
            player.pause()
            player.replaceCurrentItem(with: nil)
            activeResourceLoader?.cancelAll()
            activeResourceLoader = nil
            isUsingDeckEngine = true
            isPlayingFromOfflineCache = true
            durationSeconds = max(dur, durationSeconds)
            telemetry.isEngineDSPActive = true
            deckEngine.updateKaraokeMix(enabled: true, vocalLevel: targetVocal)
            refreshAudioTelemetry()
            updateNowPlayingInfo()
        }
    }

    func setKaraokeVocalVolume(_ value: Float) {
        let clamped = max(0.0, min(1.0, value))
        karaokeVocalVolume = clamped
        if isKaraokeMode {
            deckEngine.updateKaraokeMix(enabled: true, vocalLevel: clamped)
        }
    }
}
