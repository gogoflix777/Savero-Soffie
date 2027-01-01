@preconcurrency import AVFoundation
import CoreImage
import Foundation
import MediaPlayer
import Observation
import UIKit

// MARK: - Phase 7 (Tahap 1): Full Background Music Engine
// Supports:
// 1. Background playback with screen locked / app switched / Bluetooth intercom & car controls
// 2. Native iOS Lock Screen & Control Center Now Playing + scrubber (MPNowPlayingInfoCenter & MPRemoteCommandCenter)
// 3. Automatic local AAC offline cache (~150 MB LRU) for 0-buffering playback on weak mobile signal
// 4. Synced Lyrics (BetterLyrics word-by-word + LRCLIB + translation) & Apple Music Motion Artwork
// 5. ReChord-inspired Anchored Clock Sync "Listen Together" + Co-Pilot DJ over Supabase Realtime Broadcast!

@MainActor
@Observable
final class MusicPlayerEngine {
    static let shared = MusicPlayerEngine()

    // MARK: - Observable Playback State

    var queue: [MusicTrack] = []
    var currentIndex: Int = 0
    var isPlaying: Bool = false {
        didSet { syncDeckClockLoop() }
    }
    var isLoadingStream: Bool = false
    let clock = MusicPlaybackClock.shared
    var currentTimeSeconds: Double {
        get { clock.currentTimeSeconds }
        set { clock.currentTimeSeconds = newValue }
    }
    var durationSeconds: Double {
        get { clock.durationSeconds }
        set { clock.durationSeconds = newValue }
    }
    var activeStreamInfo: ResolvedAudioStream?
    var isPlayingFromOfflineCache: Bool = false
    var playbackError: String?

    var repeatMode: MusicRepeatMode = .off
    var shuffleMode: MusicShuffleMode = .smartAI // Spotify-style AI Smart Shuffle ON by default!
    var isShuffled: Bool {
        get { shuffleMode != .off }
        set { shuffleMode = newValue ? .balanced : .off }
    }
    var aiPickedTrackIds: Set<String> = []
    var selectedSkin: MusicPlayerSkin = .vinyl

    // Synced Lyrics, HD Studio Artwork (1400x1400) & Apple Music Motion Artwork
    var lyrics: SyncedLyricsResult?
    var isLoadingLyrics: Bool = false
    var showTranslatedLyrics: Bool = false
    var isTranslatingLyrics: Bool = false
    var motionArtwork: MotionArtworkAsset?
    var currentHDArtworkURL: URL?
    var currentArtworkUIImage: UIImage?
    /// Cached palette & tiny pre-blurred backdrop computed ONCE per artwork change off-Main-Thread
    /// (eliminates 8.3x/sec CGContext sampling & 75px live GPU blur lag!).
    var cachedVinylPalette: VinylPalette = .obsidian
    var cachedSoftBackdropImage: UIImage?

    // Phase 7E (v1.6.1): Studio-Grade On-Device AI Karaoke (Ultimate Vocal Remover 5 · UVR-MDX-NET-Inst_HQ_3 CoreML ANE!)
    var isKaraokeMode: Bool = false
    var isPreparingKaraoke: Bool = false
    var karaokeVocalVolume: Float = 0.0 // 0.0 = 100% pure studio instrumental (vocals completely gone!), 1.0 = full original vocals
    var karaokeProgress: Double = 0.0
    var karaokeStatusText: String? = nil
    var karaokeUsedAI: Bool = false

    // Phase 7B (v1.4.0): Audio Studio, Forced Dolby Spatial, 10-Band EQ, AutoMix BPM & Vinyl Studio
    var audioQuality: AudioQualityPreference = .high
    var forcedDolbySpatial: Bool = true
    var spatialStrength: SpatialDolbyStrength = .balanced
    var autoMixMode: AutoMixMode = .automix
    var autoMixDurationSeconds: Double = 8.5
    var eqPreset: EqualizerPreset = .dolbyCinema
    var eqBandsDb: [Float] = EqualizerPreset.dolbyCinema.gainsDb
    var vinylFinish: VinylFinish = .marbled
    var vinylColorMode: VinylColorMode = .matchArtwork
    var telemetry: AudioOutputTelemetry = AudioOutputTelemetry()
    var isScrubbingVinyl: Bool = false

    // Sleep Timer (Spotify-style bedtime countdown -> graceful pause)
    var sleepTimerEndsAt: Date? = nil

    // Global Sheet Presentation Triggers
    var isFullPlayerPresented: Bool = false
    var isMusicHubPresented: Bool = false

    // Listen Together (Anchored Clock Sync + Co-Pilot DJ)
    var isJamActive: Bool = false
    var jamSessionId: String?
    var jamHostProfile: String?
    var lastJamUpdatedBy: String?
    var partnerListening: ListeningPresencePacket?

    // In-Call Audio Mixing & Auto-Listen Together (Workstream 12.1)
    var isPartnerCallActive: Bool = false {
        didSet {
            guard oldValue != isPartnerCallActive else { return }
            applyEffectiveOutputVolume()
            if !isPartnerCallActive && isPlaying {
                activateBackgroundAudioSession()
            }
        }
    }
    var callMusicMixVolume: Float = 0.42 {
        didSet {
            let clamped = max(0.15, min(1.0, callMusicMixVolume))
            if clamped != callMusicMixVolume {
                callMusicMixVolume = clamped
                return
            }
            UserDefaults.standard.set(clamped, forKey: callMixVolumeKey)
            if isPartnerCallActive {
                applyEffectiveOutputVolume()
            }
        }
    }

    // Recently played history (persisted locally for instant Driving Mode & Hub access)
    var recentlyPlayed: [MusicTrack] = []

    var currentTrack: MusicTrack? {
        guard queue.indices.contains(currentIndex) else { return nil }
        return queue[currentIndex]
    }

    var hasActiveTrack: Bool { currentTrack != nil }

    var progressRatio: Double {
        clock.progressRatio
    }

    // Callbacks wired by AppStore for Realtime Broadcast, Persistent Partner State, History, BaRT Taste Signals & Bark Push
    var activeProfileProvider: (() -> CoupleProfile)?
    var onBroadcastJam: ((ListenTogetherPacket) -> Void)?
    var onBroadcastPresence: ((ListeningPresencePacket) -> Void)?
    var onNotifyPartnerJamStart: ((MusicTrack, String) -> Void)?
    var onPersistListeningState: ((MusicTrack?, Bool, Bool, String?) -> Void)?
    var onRecordPlayHistory: ((MusicTrack) -> Void)?
    var onRecordTasteSignal: ((MusicTrack, String, Double?, Double?) -> Void)?

    // MARK: - Internal Audio & Timer State (shared with Music*Coordinator extensions)

    let player = AVPlayer()
    let deckEngine = DualDeckAudioEngine()
    var isUsingDeckEngine: Bool = false {
        didSet { syncDeckClockLoop() }
    }
    var deckClockTask: Task<Void, Never>?
    var activeBeatAnalysis: TrackBeatAnalysis?
    var nextBeatAnalysis: TrackBeatAnalysis?
    var lastVinylScrubSeekAt: Date = .distantPast
    var timeObserver: Any?
    var endObserver: NSObjectProtocol?
    var failedEndObserver: NSObjectProtocol?
    var itemStatusObservation: NSKeyValueObservation?
    var activeResourceLoader: YouTubePackedHLSLoader?
    var fallbackAttemptedForGen: UInt64 = 0
    var interruptionObserver: NSObjectProtocol?
    var routeObserver: NSObjectProtocol?
    var loadTask: Task<Void, Never>?
    var metadataTask: Task<Void, Never>?
    var radioTask: Task<Void, Never>?
    var karaokeTask: Task<Void, Never>?
    var sleepTimerTask: Task<Void, Never>?
    var cacheDownloadTasks: [String: Task<Void, Never>] = [:]
    var jamHeartbeatTask: Task<Void, Never>?
    var noteClipEndSeconds: Double?
    var playbackGeneration: UInt64 = 0
    var currentArtworkImage: UIImage?
    var isApplyingRemoteSync: Bool = false
    var wasPlayingBeforeInterruption: Bool = false

    let cacheDirectory: URL
    let recentKey = "savero_soffie_music_recent_v1"
    private let skinKey = "savero_soffie_music_skin_v1"
    private let qualityKey = "savero_soffie_music_quality_v1"
    private let dolbyKey = "savero_soffie_music_dolby_v1"
    private let spatialStrengthKey = "savero_soffie_music_spatial_strength_v1"
    private let autoMixKey = "savero_soffie_music_automix_v1"
    private let autoMixDurKey = "savero_soffie_music_automix_dur_v1"
    private let eqPresetKey = "savero_soffie_music_eq_preset_v1"
    private let eqBandsKey = "savero_soffie_music_eq_bands_v1"
    private let vinylFinishKey = "savero_soffie_music_vinyl_finish_v1"
    private let vinylColorKey = "savero_soffie_music_vinyl_color_v1"
    private let callMixVolumeKey = "savero_soffie_call_music_mix_vol_v1"

    private init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        cacheDirectory = caches.appendingPathComponent("SaveroSoffieAudioCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)

        if let savedSkin = UserDefaults.standard.string(forKey: skinKey),
           let parsed = MusicPlayerSkin(rawValue: savedSkin) {
            selectedSkin = parsed
        }
        if let raw = UserDefaults.standard.data(forKey: recentKey),
           let decoded = try? JSONDecoder().decode([MusicTrack].self, from: raw) {
            recentlyPlayed = decoded
        }
        if let q = UserDefaults.standard.string(forKey: qualityKey),
           let parsed = AudioQualityPreference(rawValue: q) {
            audioQuality = parsed
        }
        if UserDefaults.standard.object(forKey: dolbyKey) != nil {
            forcedDolbySpatial = UserDefaults.standard.bool(forKey: dolbyKey)
        }
        if let ss = UserDefaults.standard.string(forKey: spatialStrengthKey),
           let parsed = SpatialDolbyStrength(rawValue: ss) {
            spatialStrength = parsed
        }
        if let am = UserDefaults.standard.string(forKey: autoMixKey),
           let parsed = AutoMixMode(rawValue: am) {
            autoMixMode = parsed
        }
        let savedDur = UserDefaults.standard.double(forKey: autoMixDurKey)
        if savedDur >= 4.0 && savedDur <= 14.0 {
            autoMixDurationSeconds = savedDur
        }
        if let eqP = UserDefaults.standard.string(forKey: eqPresetKey),
           let parsed = EqualizerPreset(rawValue: eqP) {
            eqPreset = parsed
            eqBandsDb = parsed.gainsDb
        }
        if let eqData = UserDefaults.standard.data(forKey: eqBandsKey),
           let decodedBands = try? JSONDecoder().decode([Float].self, from: eqData),
           decodedBands.count == 10 {
            eqBandsDb = decodedBands
        }
        if let vf = UserDefaults.standard.string(forKey: vinylFinishKey),
           let parsed = VinylFinish(rawValue: vf) {
            vinylFinish = parsed
        }
        if let vc = UserDefaults.standard.string(forKey: vinylColorKey),
           let parsed = VinylColorMode(rawValue: vc) {
            vinylColorMode = parsed
        }
        let savedCallMix = UserDefaults.standard.float(forKey: callMixVolumeKey)
        if savedCallMix >= 0.15 && savedCallMix <= 1.0 {
            callMusicMixVolume = savedCallMix
        }

        player.automaticallyWaitsToMinimizeStalling = true
        player.actionAtItemEnd = .none
        player.volume = isPartnerCallActive ? callMusicMixVolume : 1.0
        player.isMuted = false

        setupDeckEngineCallbacks()
        deckEngine.updateSpatial(enabled: forcedDolbySpatial, strength: spatialStrength)
        deckEngine.updateEqualizer(gainsDb: eqBandsDb)
        setupRemoteCommandCenter()
        setupSessionObservers()
        setupTimeObserver()
        refreshAudioTelemetry()

        let dir = cacheDirectory
        Task.detached(priority: .background) {
            Self.purgeLegacyRawAudioCache(directory: dir)
            Self.trimAudioCacheIfNeeded(directory: dir, maxBytes: 420 * 1024 * 1024)
        }
    }

    func setSkin(_ skin: MusicPlayerSkin) {
        selectedSkin = skin
        UserDefaults.standard.set(skin.rawValue, forKey: skinKey)
    }

    func setAudioQuality(_ quality: AudioQualityPreference) {
        guard audioQuality != quality else { return }
        audioQuality = quality
        UserDefaults.standard.set(quality.rawValue, forKey: qualityKey)
        if let vid = currentTrack?.youtubeVideoId {
            Task { await YouTubeMusicEngine.shared.invalidateStreamCache(for: vid) }
        }
    }

    func setForcedDolbySpatial(_ enabled: Bool) {
        forcedDolbySpatial = enabled
        UserDefaults.standard.set(enabled, forKey: dolbyKey)
        deckEngine.updateSpatial(enabled: enabled, strength: spatialStrength)
        activateBackgroundAudioSession()
        telemetry.isSpatialDolbyActive = enabled
        upgradeActiveStreamToDeckIfCached()
    }

    func setSpatialStrength(_ strength: SpatialDolbyStrength) {
        spatialStrength = strength
        UserDefaults.standard.set(strength.rawValue, forKey: spatialStrengthKey)
        deckEngine.updateSpatial(enabled: forcedDolbySpatial, strength: strength)
        upgradeActiveStreamToDeckIfCached()
    }

    func setAutoMixMode(_ mode: AutoMixMode) {
        autoMixMode = mode
        UserDefaults.standard.set(mode.rawValue, forKey: autoMixKey)
        if mode == .off {
            deckEngine.cancelAutoMix()
        }
    }

    func setAutoMixDuration(_ seconds: Double) {
        let clamped = max(5.0, min(14.0, seconds))
        autoMixDurationSeconds = clamped
        UserDefaults.standard.set(clamped, forKey: autoMixDurKey)
    }

    var sleepTimerRemainingLabel: String? {
        guard let endsAt = sleepTimerEndsAt else { return nil }
        let rem = max(0, Int(ceil(endsAt.timeIntervalSinceNow / 60.0)))
        guard rem > 0 else { return nil }
        return "\(rem)m"
    }

    func setSleepTimer(minutes: Int?) {
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        guard let minutes, minutes > 0 else {
            sleepTimerEndsAt = nil
            return
        }
        let targetDate = Date().addingTimeInterval(Double(minutes) * 60.0)
        sleepTimerEndsAt = targetDate
        sleepTimerTask = Task { @MainActor [weak self] in
            let duration = max(1.0, targetDate.timeIntervalSinceNow)
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled, let self else { return }
            self.sleepTimerEndsAt = nil
            self.sleepTimerTask = nil
            if self.isPlaying {
                self.pausePlayback(broadcast: true)
            }
        }
    }

    func cancelSleepTimer() {
        setSleepTimer(minutes: nil)
    }

    func selectEqualizerPreset(_ preset: EqualizerPreset) {
        eqPreset = preset
        if preset != .custom {
            eqBandsDb = preset.gainsDb
        }
        UserDefaults.standard.set(preset.rawValue, forKey: eqPresetKey)
        if let enc = try? JSONEncoder().encode(eqBandsDb) {
            UserDefaults.standard.set(enc, forKey: eqBandsKey)
        }
        deckEngine.updateEqualizer(gainsDb: eqBandsDb)
        upgradeActiveStreamToDeckIfCached()
    }

    func updateEqualizerBand(index: Int, gainDb: Float) {
        guard eqBandsDb.indices.contains(index) else { return }
        eqBandsDb[index] = max(-9.0, min(9.0, gainDb))
        eqPreset = .custom
        UserDefaults.standard.set(eqPreset.rawValue, forKey: eqPresetKey)
        if let enc = try? JSONEncoder().encode(eqBandsDb) {
            UserDefaults.standard.set(enc, forKey: eqBandsKey)
        }
        deckEngine.updateEqualizer(gainsDb: eqBandsDb)
        upgradeActiveStreamToDeckIfCached()
    }

    func setVinylFinish(_ finish: VinylFinish) {
        vinylFinish = finish
        UserDefaults.standard.set(finish.rawValue, forKey: vinylFinishKey)
    }

    func setVinylColorMode(_ mode: VinylColorMode) {
        vinylColorMode = mode
        UserDefaults.standard.set(mode.rawValue, forKey: vinylColorKey)
        recomputeCachedArtworkVisuals(image: currentArtworkUIImage, gen: playbackGeneration)
    }

    // MARK: - In-Call Audio Mixing & Ducking Control

    func setPartnerCallActive(_ active: Bool) {
        isPartnerCallActive = active
        applyEffectiveOutputVolume()
    }

    func setCallMusicMixVolume(_ level: Float) {
        let clamped = max(0.15, min(1.0, level))
        callMusicMixVolume = clamped
        UserDefaults.standard.set(clamped, forKey: callMixVolumeKey)
        applyEffectiveOutputVolume()
    }

    func applyEffectiveOutputVolume() {
        let targetVolume: Float = isPartnerCallActive ? max(0.15, min(1.0, callMusicMixVolume)) : 1.0
        player.volume = targetVolume
        deckEngine.setOutputMixVolume(targetVolume)
    }

    // MARK: - Spotify-Style Shuffle Mode Cycling (Off -> Balanced Dispersion -> Smart Shuffle AI!)

    func cycleShuffleMode() {
        shuffleMode = shuffleMode.next
        guard !queue.isEmpty else { return }
        if shuffleMode != .off, let current = currentTrack {
            let currentQueue = queue
            let useAI = (shuffleMode == .smartAI)
            let analysis = activeBeatAnalysis
            Task { [weak self] in
                guard let self else { return }
                let reordered = await SpotifySmartShuffleEngine.shared.balancedShuffle(tracks: currentQueue, keepingFirst: current)
                await MainActor.run {
                    guard self.currentTrack?.id == current.id else { return }
                    self.queue = reordered
                    self.currentIndex = 0
                    if let nextIdx = self.resolvedNextQueueIndex(forAutoAdvance: true),
                       self.queue.indices.contains(nextIdx) {
                        self.prefetchTrackForOffline(self.queue[nextIdx])
                    }
                }
                if useAI {
                    let existing = Set(reordered.map(\.id))
                    let smart = await SpotifySmartShuffleEngine.shared.buildPersonalizedUpNext(
                        seedTrack: current,
                        currentAnalysis: analysis,
                        existingQueueIds: existing,
                        useAISmartBoost: true
                    )
                    let aiOnly = smart.tracks.filter { smart.aiPickedIds.contains($0.id) }
                    if !aiOnly.isEmpty {
                        let woven = await SpotifySmartShuffleEngine.shared.weaveSmartPicks(into: reordered, smartPicks: aiOnly)
                        await MainActor.run {
                            guard self.currentTrack?.id == current.id, self.shuffleMode == .smartAI else { return }
                            self.queue = woven
                            self.currentIndex = 0
                            self.aiPickedTrackIds.formUnion(smart.aiPickedIds)
                            if let nextIdx = self.resolvedNextQueueIndex(forAutoAdvance: true),
                               self.queue.indices.contains(nextIdx) {
                                self.prefetchTrackForOffline(self.queue[nextIdx])
                            }
                        }
                    }
                }
            }
        }
    }

    // Karaoke methods moved to `MusicKaraokeCoordinator.swift`

    /// Manually trigger a live Apple-style BPM-matched AutoMix transition right now into the next queued track!
    func triggerAutoMixNow() {
        guard isPlaying,
              !deckEngine.isAutoMixing,
              let nextIdx = resolvedNextQueueIndex(forAutoAdvance: true),
              queue.indices.contains(nextIdx),
              let nextVid = queue[nextIdx].youtubeVideoId,
              !nextVid.isEmpty else {
            nextTrack(userInitiated: true)
            return
        }
        let nextFile = cachedAudioFileURL(videoId: nextVid)
        guard isUsingDeckEngine, FileManager.default.fileExists(atPath: nextFile.path) else {
            // Warm up next track & fall back gracefully if not yet cached
            prefetchTrackForOffline(queue[nextIdx])
            nextTrack(userInitiated: true)
            return
        }
        let mode: AutoMixMode = (autoMixMode == .off) ? .automix : autoMixMode
        let started = deckEngine.beginAutoMix(
            into: nextFile,
            mode: mode,
            durationSeconds: min(8.5, max(5.0, autoMixDurationSeconds)),
            outAnalysis: activeBeatAnalysis,
            inAnalysis: nextBeatAnalysis
        )
        if !started {
            nextTrack(userInitiated: true)
        }
    }

    func refreshAudioTelemetry() {
        let s = AVAudioSession.sharedInstance()
        let out = s.currentRoute.outputs.first
        telemetry.sampleRateHz = s.sampleRate > 0 ? s.sampleRate : 44_100
        telemetry.outputChannels = max(1, s.outputNumberOfChannels)
        telemetry.routeName = out?.portName ?? "iPhone"
        telemetry.isEngineDSPActive = isUsingDeckEngine
        telemetry.isSpatialDolbyActive = forcedDolbySpatial
    }

    /// Seamless hot-handoff from AVPlayer HLS into Dual-Deck AVAudioEngine once the local 48 kHz `.m4a` cache is ready,
    /// so AutoMix BPM, Forced Dolby Spatial, and 10-Band EQ work automatically on every song!
    private func upgradeActiveStreamToDeckIfCached() {
        guard !isUsingDeckEngine,
              !isScrubbingVinyl,
              !isLoadingStream,
              let track = currentTrack,
              let vid = track.youtubeVideoId,
              !vid.isEmpty else {
            return
        }
        let localFile = cachedAudioFileURL(videoId: vid)
        guard FileManager.default.fileExists(atPath: localFile.path) else { return }

        let resumeAt = currentTimeSeconds
        let shouldPlay = isPlaying
        let gen = playbackGeneration
        Task { [weak self] in
            guard let self, self.playbackGeneration == gen, !self.isUsingDeckEngine else { return }
            if let dur = await self.deckEngine.loadAndPlay(fileURL: localFile, startSeconds: resumeAt, autoPlay: shouldPlay) {
                guard self.playbackGeneration == gen else { return }
                self.player.pause()
                self.player.replaceCurrentItem(with: nil)
                self.activeResourceLoader?.cancelAll()
                self.activeResourceLoader = nil
                self.isUsingDeckEngine = true
                self.isPlayingFromOfflineCache = true
                self.durationSeconds = max(dur, self.durationSeconds)
                self.telemetry.isEngineDSPActive = true
                self.applyEffectiveOutputVolume()
                self.refreshAudioTelemetry()
                self.updateNowPlayingInfo()
            }
        }
    }

    private func setupDeckEngineCallbacks() {
        deckEngine.onTrackFinishedNaturally = { [weak self] in
            guard let self else { return }
            if let finished = self.currentTrack {
                let bpm = self.activeBeatAnalysis?.bpm
                let energy = self.activeBeatAnalysis?.energyScore
                self.onRecordTasteSignal?(finished, "complete", bpm, energy)
                Task { await SpotifySmartShuffleEngine.shared.recordInMemorySignal(track: finished, eventType: "complete", bpm: bpm) }
            }
            if self.noteClipEndSeconds != nil {
                self.noteClipEndSeconds = nil
                self.pausePlayback(broadcast: false)
            } else {
                self.nextTrack(userInitiated: false)
            }
        }

        deckEngine.onAutoMixStatusChanged = { [weak self] active, label in
            guard let self else { return }
            self.telemetry.isAutoMixing = active
            self.telemetry.autoMixStatusLabel = label
        }

        deckEngine.onAutoMixCompleted = { [weak self] incomingAnalysis in
            guard let self else { return }
            if let outgoing = self.currentTrack {
                let bpm = self.activeBeatAnalysis?.bpm
                let energy = self.activeBeatAnalysis?.energyScore
                self.onRecordTasteSignal?(outgoing, "complete", bpm, energy)
                Task { await SpotifySmartShuffleEngine.shared.recordInMemorySignal(track: outgoing, eventType: "complete", bpm: bpm) }
            }
            guard let nextIdx = self.resolvedNextQueueIndex(forAutoAdvance: true),
                  self.queue.indices.contains(nextIdx) else {
                return
            }
            self.playbackGeneration &+= 1
            let gen = self.playbackGeneration
            self.currentIndex = nextIdx
            self.currentTimeSeconds = self.deckEngine.currentTimeSeconds()
            self.durationSeconds = max(self.deckEngine.currentDurationSeconds(), self.queue[nextIdx].durationSeconds)
            self.activeBeatAnalysis = incomingAnalysis
            self.nextBeatAnalysis = nil
            self.telemetry.activeBpm = incomingAnalysis?.bpm
            self.telemetry.nextBpm = nil
            self.isPlaying = true
            self.isLoadingStream = false
            self.isPlayingFromOfflineCache = true
            self.playbackError = nil
            self.lyrics = nil
            self.showTranslatedLyrics = false
            self.motionArtwork = nil
            self.currentHDArtworkURL = nil
            self.karaokeTask?.cancel()
            self.karaokeTask = nil
            self.isKaraokeMode = false
            self.isPreparingKaraoke = false
            self.karaokeProgress = 0
            self.karaokeStatusText = nil
            self.karaokeUsedAI = false
            self.deckEngine.updateKaraokeMix(enabled: false, vocalLevel: 1.0)
            self.applyEffectiveOutputVolume()

            let track = self.queue[nextIdx]
            self.recordRecentlyPlayed(track)
            self.onRecordPlayHistory?(track)
            self.loadMetadataInBackground(for: track, gen: gen)
            self.updateNowPlayingInfo()
            self.broadcastPresence()
            if self.isJamActive && !self.isApplyingRemoteSync {
                self.broadcastCurrentJamState(leadMs: 0)
            }
            // Prefetch & beat-analyze the upcoming track after this one so AutoMix chains endlessly!
            if let upcomingIdx = self.resolvedNextQueueIndex(forAutoAdvance: true),
               self.queue.indices.contains(upcomingIdx) {
                self.prefetchTrackForOffline(self.queue[upcomingIdx])
            }
        }
    }

    func resolvedNextQueueIndex(forAutoAdvance: Bool) -> Int? {
        guard !queue.isEmpty else { return nil }
        if repeatMode == .one && forAutoAdvance { return currentIndex }
        if currentIndex + 1 < queue.count { return currentIndex + 1 }
        if repeatMode == .all { return 0 }
        return nil
    }

    /// Starts the 100ms DeckEngine clock ONLY while actively playing on DeckEngine; cancels completely when paused/idle (0% idle CPU!).
    private func syncDeckClockLoop() {
        if isUsingDeckEngine && isPlaying {
            if deckClockTask == nil {
                startDeckClockLoop()
            }
        } else {
            deckClockTask?.cancel()
            deckClockTask = nil
        }
    }

    private func startDeckClockLoop() {
        deckClockTask?.cancel()
        deckClockTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled else { break }
                let keepRunning = await MainActor.run { [weak self] () -> Bool in
                    guard let self, self.isUsingDeckEngine, self.isPlaying else {
                        self?.deckClockTask = nil
                        return false
                    }
                    guard !self.isScrubbingVinyl else { return true }
                    let t = self.deckEngine.currentTimeSeconds()
                    if t.isFinite && t >= 0 {
                        self.clock.currentTimeSeconds = t
                    }
                    let d = self.deckEngine.currentDurationSeconds()
                    if d.isFinite && d > 1.0 && abs(self.clock.durationSeconds - d) > 0.5 {
                        self.clock.durationSeconds = d
                        self.updateNowPlayingInfo()
                    }
                    if let endLimit = self.noteClipEndSeconds, self.clock.currentTimeSeconds >= endLimit {
                        self.noteClipEndSeconds = nil
                        self.pausePlayback(broadcast: false)
                        return false
                    }
                    self.evaluateAutoMixTrigger()
                    return true
                }
                if !keepRunning { break }
            }
        }
    }

    private func evaluateAutoMixTrigger() {
        guard isPlaying,
              !deckEngine.isAutoMixing,
              autoMixMode != .off,
              noteClipEndSeconds == nil,
              repeatMode != .one,
              !isJamActive,
              !isPartnerCallActive,
              durationSeconds > 20.0 else {
            return
        }
        guard let nextIdx = resolvedNextQueueIndex(forAutoAdvance: true),
              nextIdx != currentIndex,
              queue.indices.contains(nextIdx),
              let nextVid = queue[nextIdx].youtubeVideoId,
              !nextVid.isEmpty else {
            return
        }
        let nextFile = cachedAudioFileURL(videoId: nextVid)
        guard FileManager.default.fileExists(atPath: nextFile.path) else {
            prefetchTrackForOffline(queue[nextIdx])
            return
        }

        let triggerPoint: Double
        if let outAnalysis = activeBeatAnalysis {
            triggerPoint = min(
                durationSeconds - 4.5,
                max(durationSeconds - autoMixDurationSeconds - 2.5, outAnalysis.outroStartSeconds)
            )
        } else {
            triggerPoint = durationSeconds - autoMixDurationSeconds
        }

        guard currentTimeSeconds >= triggerPoint else { return }

        let mixDur = min(autoMixDurationSeconds, max(4.5, durationSeconds - currentTimeSeconds - 0.35))
        _ = deckEngine.beginAutoMix(
            into: nextFile,
            mode: autoMixMode,
            durationSeconds: mixDur,
            outAnalysis: activeBeatAnalysis,
            inAnalysis: nextBeatAnalysis
        )
    }

    // MARK: - Public Playback API

    /// Plays a single track and builds a Spotify-style personalized AI Smart Shuffle Up Next queue!
    func playTrackWithRadio(_ track: MusicTrack, startSeconds: Double = 0, autoOpenPlayer: Bool = false) {
        noteClipEndSeconds = nil
        aiPickedTrackIds = []
        queue = [track]
        currentIndex = 0
        if autoOpenPlayer { isFullPlayerPresented = true }
        onRecordTasteSignal?(track, "manual_play", nil, nil)
        Task { await SpotifySmartShuffleEngine.shared.recordInMemorySignal(track: track, eventType: "manual_play", bpm: nil) }
        startCurrentTrack(seekSeconds: startSeconds, autoPlay: true, broadcastJam: true)

        if let vid = track.youtubeVideoId, !vid.isEmpty {
            let expectedGen = playbackGeneration
            let useAI = (shuffleMode == .smartAI)
            radioTask?.cancel()
            radioTask = Task { [weak self] in
                guard let self else { return }
                let personalized = await SpotifySmartShuffleEngine.shared.buildPersonalizedUpNext(
                    seedTrack: track,
                    currentAnalysis: self.activeBeatAnalysis,
                    existingQueueIds: [track.id],
                    useAISmartBoost: useAI
                )
                await MainActor.run { [weak self] in
                    guard let self, self.playbackGeneration == expectedGen, !personalized.tracks.isEmpty else { return }
                    let existing = Set(self.queue.map(\.id))
                    let fresh = personalized.tracks.filter { !existing.contains($0.id) }.prefix(14)
                    self.queue.append(contentsOf: fresh)
                    self.aiPickedTrackIds.formUnion(personalized.aiPickedIds)
                    if self.isJamActive { self.broadcastCurrentJamState(leadMs: 0) }
                    // CRITICAL FOR AUTOMIX: immediately prefetch the newly populated Next track into 48kHz .caf!
                    if let nextIdx = self.resolvedNextQueueIndex(forAutoAdvance: true),
                       self.queue.indices.contains(nextIdx) {
                        self.prefetchTrackForOffline(self.queue[nextIdx])
                    }
                }
            }
        }
    }

    /// Plays a specific playlist / queue starting at `index` (applying Spotify Balanced / Smart Shuffle if active!).
    func playQueue(_ tracks: [MusicTrack], startingAt index: Int = 0, autoOpenPlayer: Bool = false) {
        guard !tracks.isEmpty else { return }
        noteClipEndSeconds = nil
        aiPickedTrackIds = []
        let clampedIdx = max(0, min(index, tracks.count - 1))
        let pickedTrack = tracks[clampedIdx]

        if shuffleMode != .off && tracks.count > 2 {
            queue = [pickedTrack] + tracks.filter { $0.id != pickedTrack.id }
            currentIndex = 0
            if autoOpenPlayer { isFullPlayerPresented = true }
            startCurrentTrack(seekSeconds: 0, autoPlay: true, broadcastJam: true)

            let expectedGen = playbackGeneration
            let useAI = (shuffleMode == .smartAI)
            radioTask?.cancel()
            radioTask = Task { [weak self] in
                guard let self else { return }
                let balanced = await SpotifySmartShuffleEngine.shared.balancedShuffle(tracks: tracks, keepingFirst: pickedTrack)
                var finalQueue = balanced
                var aiIds = Set<String>()
                if useAI {
                    let smart = await SpotifySmartShuffleEngine.shared.buildPersonalizedUpNext(
                        seedTrack: pickedTrack,
                        currentAnalysis: self.activeBeatAnalysis,
                        existingQueueIds: Set(balanced.map(\.id)),
                        useAISmartBoost: true
                    )
                    let aiOnly = smart.tracks.filter { smart.aiPickedIds.contains($0.id) }
                    if !aiOnly.isEmpty {
                        finalQueue = await SpotifySmartShuffleEngine.shared.weaveSmartPicks(into: balanced, smartPicks: aiOnly)
                        aiIds = smart.aiPickedIds
                    }
                }
                await MainActor.run { [weak self] in
                    guard let self, self.playbackGeneration == expectedGen else { return }
                    self.queue = finalQueue
                    self.currentIndex = 0
                    self.aiPickedTrackIds = aiIds
                    if let nextIdx = self.resolvedNextQueueIndex(forAutoAdvance: true),
                       self.queue.indices.contains(nextIdx) {
                        self.prefetchTrackForOffline(self.queue[nextIdx])
                    }
                }
            }
        } else {
            queue = tracks
            currentIndex = clampedIdx
            if autoOpenPlayer { isFullPlayerPresented = true }
            startCurrentTrack(seekSeconds: 0, autoPlay: true, broadcastJam: true)
        }
    }

    /// Plays a custom 30-second chorus clip (used by Notes!) — user can tap "Putar Penuh" anytime to release the stop boundary.
    func playNoteClip(_ track: MusicTrack, startSeconds: Double, clipDuration: Double = 30.0) {
        let clampedStart = max(0, startSeconds)
        noteClipEndSeconds = clampedStart + max(5.0, clipDuration)
        queue = [track]
        currentIndex = 0
        startCurrentTrack(seekSeconds: clampedStart, autoPlay: true, broadcastJam: false)
    }

    /// Releases any 30s Note clip boundary so the current track continues to the end + loads Radio!
    func expandCurrentClipToFullSong() {
        noteClipEndSeconds = nil
        if let track = currentTrack, let vid = track.youtubeVideoId, queue.count <= 1 {
            let expectedGen = playbackGeneration
            radioTask?.cancel()
            radioTask = Task { [weak self] in
                let recs = await YouTubeMusicEngine.shared.fetchUpNextRadio(videoId: vid)
                await MainActor.run { [weak self] in
                    guard let self, self.playbackGeneration == expectedGen else { return }
                    let existing = Set(self.queue.map(\.id))
                    self.queue.append(contentsOf: recs.filter { !existing.contains($0.id) }.prefix(12))
                }
            }
        }
        if !isPlaying {
            resumePlayback()
        }
    }

    func playIndex(_ index: Int) {
        guard queue.indices.contains(index) else { return }
        noteClipEndSeconds = nil
        currentIndex = index
        startCurrentTrack(seekSeconds: 0, autoPlay: true, broadcastJam: true)
    }

    func appendToQueue(_ track: MusicTrack) {
        if queue.isEmpty {
            playTrackWithRadio(track)
            return
        }
        if !queue.contains(where: { $0.id == track.id }) {
            queue.append(track)
        }
        if isJamActive { broadcastCurrentJamState(leadMs: 0) }
    }

    func playNextInQueue(_ track: MusicTrack) {
        if queue.isEmpty {
            playTrackWithRadio(track)
            return
        }
        queue.removeAll { $0.id == track.id && queue.indices.contains(currentIndex) && queue[currentIndex].id != track.id }
        let insertIdx = min(queue.count, currentIndex + 1)
        queue.insert(track, at: insertIdx)
        if isJamActive { broadcastCurrentJamState(leadMs: 0) }
    }

    func removeFromQueue(at index: Int) {
        guard queue.indices.contains(index), index != currentIndex else { return }
        queue.remove(at: index)
        if index < currentIndex {
            currentIndex = max(0, currentIndex - 1)
        }
        if isJamActive { broadcastCurrentJamState(leadMs: 0) }
    }

    func togglePlayPause() {
        if isPlaying {
            pausePlayback()
        } else {
            resumePlayback()
        }
    }

    func pausePlayback(broadcast: Bool = true) {
        if isUsingDeckEngine {
            deckEngine.pause()
        } else {
            player.pause()
        }
        isPlaying = false
        updateNowPlayingInfo()
        broadcastPresence()
        if broadcast && isJamActive && !isApplyingRemoteSync {
            broadcastCurrentJamState(leadMs: 0)
        }
    }

    func resumePlayback(broadcast: Bool = true) {
        guard currentTrack != nil else { return }
        activateBackgroundAudioSession()
        if isUsingDeckEngine {
            deckEngine.play()
        } else {
            if player.currentItem == nil {
                startCurrentTrack(seekSeconds: currentTimeSeconds, autoPlay: true, broadcastJam: broadcast)
                return
            }
            player.play()
        }
        applyEffectiveOutputVolume()
        isPlaying = true
        updateNowPlayingInfo()
        broadcastPresence()
        if broadcast && !isApplyingRemoteSync {
            if isPartnerCallActive && !isJamActive {
                startListenTogether(autoJoinPartnerInCall: true)
            } else if isJamActive {
                broadcastCurrentJamState(leadMs: 350, action: isPartnerCallActive ? "auto_join_call" : "sync")
            }
        }
    }

    func nextTrack(userInitiated: Bool = true) {
        guard !queue.isEmpty else { return }
        // BaRT Implicit Skip Signal: skipping within first 28s registers a negative taste weight!
        if userInitiated, let skipped = currentTrack, currentTimeSeconds > 1.5 && currentTimeSeconds < 28.0 {
            let bpm = activeBeatAnalysis?.bpm
            let energy = activeBeatAnalysis?.energyScore
            onRecordTasteSignal?(skipped, "skip_early", bpm, energy)
            Task { await SpotifySmartShuffleEngine.shared.recordInMemorySignal(track: skipped, eventType: "skip_early", bpm: bpm) }
        }
        noteClipEndSeconds = nil
        if repeatMode == .one && !userInitiated {
            seek(to: 0)
            resumePlayback()
            return
        }

        // Because Spotify Balanced / Smart Shuffle pre-sequences `queue` cleanly with Martin Fiedler dispersion,
        // advancing linearly through `queue` guarantees ZERO random repeats and ZERO same-artist back-to-back!
        if currentIndex + 1 < queue.count {
            currentIndex += 1
            startCurrentTrack(seekSeconds: 0, autoPlay: true, broadcastJam: true)
        } else if repeatMode == .all {
            currentIndex = 0
            startCurrentTrack(seekSeconds: 0, autoPlay: true, broadcastJam: true)
        } else if let curTrack = currentTrack, let vid = curTrack.youtubeVideoId, !vid.isEmpty {
            let expectedGen = playbackGeneration
            let useAI = (shuffleMode == .smartAI)
            let existing = Set(queue.map(\.id))
            let analysis = activeBeatAnalysis
            Task { [weak self] in
                let personalized = await SpotifySmartShuffleEngine.shared.buildPersonalizedUpNext(
                    seedTrack: curTrack,
                    currentAnalysis: analysis,
                    existingQueueIds: existing,
                    useAISmartBoost: useAI
                )
                await MainActor.run { [weak self] in
                    guard let self, self.playbackGeneration == expectedGen else { return }
                    let fresh = personalized.tracks.filter { !existing.contains($0.id) }
                    if !fresh.isEmpty {
                        self.queue.append(contentsOf: fresh.prefix(12))
                        self.aiPickedTrackIds.formUnion(personalized.aiPickedIds)
                        self.currentIndex += 1
                        self.startCurrentTrack(seekSeconds: 0, autoPlay: true, broadcastJam: true)
                    } else {
                        self.pausePlayback()
                    }
                }
            }
        } else {
            pausePlayback()
        }
    }

    func previousTrack() {
        guard !queue.isEmpty else { return }
        noteClipEndSeconds = nil
        if currentTimeSeconds > 3.5 {
            seek(to: 0)
            return
        }
        if currentIndex > 0 {
            currentIndex -= 1
        } else if repeatMode == .all {
            currentIndex = queue.count - 1
        } else {
            seek(to: 0)
            return
        }
        startCurrentTrack(seekSeconds: 0, autoPlay: true, broadcastJam: true)
    }

    /// Zero-allocation live playhead reader for 30fps active word-synced lyrics (does NOT mutate @Observable state!).
    func livePlaybackSeconds() -> Double {
        if isScrubbingVinyl { return currentTimeSeconds }
        if isUsingDeckEngine {
            let t = deckEngine.currentTimeSeconds()
            return (t.isFinite && t >= 0) ? t : currentTimeSeconds
        }
        let t = CMTimeGetSeconds(player.currentTime())
        return (t.isFinite && t >= 0) ? t : currentTimeSeconds
    }

    func seek(to seconds: Double, broadcast: Bool = true) {
        let clamped = max(0, durationSeconds > 0 ? min(seconds, durationSeconds) : seconds)
        currentTimeSeconds = clamped
        if isUsingDeckEngine {
            deckEngine.seek(to: clamped, keepPlaying: isPlaying)
            applyEffectiveOutputVolume()
        } else {
            let cm = CMTime(seconds: clamped, preferredTimescale: 600)
            player.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero)
        }
        updateNowPlayingInfo()
        if broadcast && isJamActive && !isApplyingRemoteSync {
            broadcastCurrentJamState(leadMs: isPlaying ? 350 : 0)
        }
    }

    /// Real-time DJ turntable Vinyl / Tonearm scrub (throttled live audio chase + synced broadcast on release!)
    func scrubFromVinyl(to seconds: Double, isFinal: Bool) {
        let clamped = max(0, durationSeconds > 0 ? min(seconds, durationSeconds) : seconds)
        isScrubbingVinyl = !isFinal
        currentTimeSeconds = clamped

        if isFinal {
            seek(to: clamped, broadcast: true)
            return
        }

        let now = Date()
        if now.timeIntervalSince(lastVinylScrubSeekAt) >= 0.095 {
            lastVinylScrubSeekAt = now
            if isUsingDeckEngine {
                deckEngine.seek(to: clamped, keepPlaying: isPlaying)
                applyEffectiveOutputVolume()
            } else {
                let cm = CMTime(seconds: clamped, preferredTimescale: 600)
                player.seek(to: cm, toleranceBefore: CMTime(seconds: 0.15, preferredTimescale: 600), toleranceAfter: CMTime(seconds: 0.15, preferredTimescale: 600))
            }
        }
    }

    func stopAndClear() {
        loadTask?.cancel()
        metadataTask?.cancel()
        radioTask?.cancel()
        itemStatusObservation?.invalidate()
        itemStatusObservation = nil
        if let fObs = failedEndObserver {
            NotificationCenter.default.removeObserver(fObs)
            failedEndObserver = nil
        }
        activeResourceLoader?.cancelAll()
        activeResourceLoader = nil
        if isJamActive { leaveListenTogether() }
        deckEngine.stopAll()
        isUsingDeckEngine = false
        player.pause()
        player.replaceCurrentItem(with: nil)
        queue = []
        currentIndex = 0
        isPlaying = false
        isLoadingStream = false
        currentTimeSeconds = 0
        durationSeconds = 0
        activeStreamInfo = nil
        activeBeatAnalysis = nil
        nextBeatAnalysis = nil
        telemetry.activeBpm = nil
        telemetry.nextBpm = nil
        telemetry.isEngineDSPActive = false
        telemetry.isAutoMixing = false
        telemetry.autoMixStatusLabel = nil
        lyrics = nil
        motionArtwork = nil
        playbackError = nil
        noteClipEndSeconds = nil
        currentArtworkImage = nil
        currentArtworkUIImage = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        broadcastPresence()
    }

    // Listen Together Jam methods moved to `MusicJamCoordinator.swift`

    // MARK: - Synced Lyrics Translation Toggle

    func toggleLyricsTranslation() {
        if showTranslatedLyrics {
            showTranslatedLyrics = false
            return
        }
        guard let currentLyrics = lyrics else { return }
        if currentLyrics.lines.contains(where: { $0.translatedText != nil }) {
            showTranslatedLyrics = true
            return
        }
        guard !isTranslatingLyrics else { return }
        isTranslatingLyrics = true
        let targetTrackId = currentTrack?.id
        Task { [weak self] in
            let translated = await SyncedLyricsCanvasEngine.shared.translateLyrics(currentLyrics, targetLang: "id")
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.isTranslatingLyrics = false
                if self.currentTrack?.id == targetTrackId {
                    self.lyrics = translated
                    self.showTranslatedLyrics = true
                }
            }
        }
    }

    // Offline audio cache methods moved to `MusicOfflineCacheManager.swift`

    // MARK: - Core Track Loading & Background Audio Pipeline

    func startCurrentTrack(seekSeconds: Double, autoPlay: Bool, broadcastJam: Bool) {
        guard let track = currentTrack else { return }

        playbackGeneration &+= 1
        let gen = playbackGeneration

        loadTask?.cancel()
        metadataTask?.cancel()
        itemStatusObservation?.invalidate()
        itemStatusObservation = nil
        if let fObs = failedEndObserver {
            NotificationCenter.default.removeObserver(fObs)
            failedEndObserver = nil
        }
        activeResourceLoader?.cancelAll()
        activeResourceLoader = nil
        deckEngine.stopAll()
        isUsingDeckEngine = false
        telemetry.isEngineDSPActive = false
        telemetry.isAutoMixing = false
        telemetry.autoMixStatusLabel = nil
        activeBeatAnalysis = nil
        nextBeatAnalysis = nil
        telemetry.activeBpm = nil
        telemetry.nextBpm = nil
        playbackError = nil
        isLoadingStream = true
        isPlayingFromOfflineCache = false
        currentTimeSeconds = seekSeconds
        durationSeconds = max(0, track.durationSeconds)
        lyrics = nil
        showTranslatedLyrics = false
        motionArtwork = nil
        currentHDArtworkURL = nil
        currentArtworkImage = nil
        currentArtworkUIImage = nil
        cachedSoftBackdropImage = nil
        cachedVinylPalette = VinylPalette.resolve(mode: vinylColorMode, artwork: nil)
        karaokeTask?.cancel()
        karaokeTask = nil
        isKaraokeMode = false
        isPreparingKaraoke = false
        karaokeProgress = 0
        karaokeStatusText = nil
        karaokeUsedAI = false
        deckEngine.updateKaraokeMix(enabled: false, vocalLevel: 1.0)

        activateBackgroundAudioSession()
        if broadcastJam && !isApplyingRemoteSync && isPartnerCallActive {
            if jamSessionId == nil {
                jamSessionId = UUID().uuidString.lowercased()
            }
            isJamActive = true
        }
        recordRecentlyPlayed(track)
        onRecordPlayHistory?(track)
        updateNowPlayingInfo()

        loadMetadataInBackground(for: track, gen: gen)

        let selectedQuality = audioQuality

        // Priority 1: Local cached `.aac` -> Dual-Deck AVAudioEngine (Forced Dolby Spatial + 10-Band EQ + BPM AutoMix + <5ms DJ Scrub!)
        // Priority 2: Uncached track -> Instant ~200ms native Apple HLS (IOS_PRODUCER) + background `.aac` cache & BPM analysis!
        loadTask = Task { [weak self] in
            guard let self else { return }

            if let vid = track.youtubeVideoId, !vid.isEmpty {
                let localFile = self.cachedAudioFileURL(videoId: vid)
                if FileManager.default.fileExists(atPath: localFile.path) {
                    // Guard against any previously truncated partial `.caf` cache (< 45s for a full song): purge & re-stream cleanly!
                    let cachedDur: Double = {
                        guard let af = try? AVAudioFile(forReading: localFile), af.processingFormat.sampleRate > 0 else { return 0 }
                        return Double(af.length) / af.processingFormat.sampleRate
                    }()
                    let isTruncated = cachedDur < 12.0 || (track.durationSeconds > 60.0 && cachedDur < min(45.0, track.durationSeconds * 0.65))
                    if isTruncated {
                        try? FileManager.default.removeItem(at: localFile)
                    } else {
                        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: localFile.path)
                        await self.mountLocalAACOnDeckEngine(
                            localFile: localFile,
                            track: track,
                            streamInfo: ResolvedAudioStream(
                                url: localFile,
                                headers: [:],
                                mimeType: "audio/aac",
                                bitrateKbps: selectedQuality == .low ? 50 : 131,
                                sampleRateHz: 44_100,
                                clientName: "Offline",
                                isHLS: false,
                                isPreviewFallback: false
                            ),
                            gen: gen,
                            seekSeconds: seekSeconds,
                            autoPlay: autoPlay,
                            broadcastJam: broadcastJam
                        )
                        return
                    }
                }
            }

            do {
                let stream = try await YouTubeMusicEngine.shared.resolveAudioStream(for: track, quality: selectedQuality)
                guard !Task.isCancelled else { return }

                // Tier 1 (Primary): Wrap YouTube fMP4 DASH (`itag 140/139`) in virtual RFC 8216 Packed-Audio AAC HLS if non-HLS
                if !stream.isHLS && !stream.isPreviewFallback && stream.hasDashIndexRanges {
                    if let hlsLoader = await YouTubePackedHLSLoader.prepare(stream: stream, generation: gen) {
                        guard !Task.isCancelled else {
                            hlsLoader.cancelAll()
                            return
                        }
                        await MainActor.run {
                            guard self.playbackGeneration == gen else {
                                hlsLoader.cancelAll()
                                return
                            }
                            self.activeStreamInfo = stream
                            self.activeResourceLoader = hlsLoader
                            if hlsLoader.totalDurationSeconds > 1.0 {
                                self.durationSeconds = hlsLoader.totalDurationSeconds
                            }
                            let asset = hlsLoader.makeAsset(generation: gen)
                            let item = AVPlayerItem(asset: asset)
                            item.preferredForwardBufferDuration = 12
                            self.mountPlayerItem(item, gen: gen, seekSeconds: seekSeconds, autoPlay: autoPlay, broadcastJam: broadcastJam)

                            self.prefetchTrackForOffline(track)
                            if let nextIdx = self.resolvedNextQueueIndex(forAutoAdvance: true),
                               self.queue.indices.contains(nextIdx) {
                                self.prefetchTrackForOffline(self.queue[nextIdx])
                            }
                        }
                        return
                    }

                    // If sidx header wasn't available, demux directly to standalone local .aac and play on Dual-Deck DSP!
                    if let localAAC = await self.downloadAndDemuxToLocalAAC(track: track, stream: stream) {
                        guard !Task.isCancelled else { return }
                        await self.mountLocalAACOnDeckEngine(
                            localFile: localAAC,
                            track: track,
                            streamInfo: stream,
                            gen: gen,
                            seekSeconds: seekSeconds,
                            autoPlay: autoPlay,
                            broadcastJam: broadcastJam
                        )
                        return
                    }
                }

                // Direct native Apple HLS (IOS_PRODUCER audio-only itag 234/233 .m3u8) / iTunes 30s Preview / progressive MP4
                await MainActor.run {
                    guard self.playbackGeneration == gen else { return }
                    self.isUsingDeckEngine = false
                    self.telemetry.isEngineDSPActive = false
                    self.activeStreamInfo = stream
                    let item: AVPlayerItem
                    if stream.headers.isEmpty {
                        item = AVPlayerItem(url: stream.url)
                    } else {
                        let asset = AVURLAsset(
                            url: stream.url,
                            options: ["AVURLAssetHTTPHeaderFieldsKey": stream.headers]
                        )
                        item = AVPlayerItem(asset: asset)
                    }
                    item.preferredForwardBufferDuration = 12
                    self.mountPlayerItem(item, gen: gen, seekSeconds: seekSeconds, autoPlay: autoPlay, broadcastJam: broadcastJam)

                    // Silently cache full-length standalone .aac offline + analyze BPM in background!
                    if !stream.isPreviewFallback && stream.downloadUrl != nil {
                        self.prefetchTrackForOffline(track)
                    }
                    if let nextIdx = self.resolvedNextQueueIndex(forAutoAdvance: true),
                       self.queue.indices.contains(nextIdx) {
                        self.prefetchTrackForOffline(self.queue[nextIdx])
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard self.playbackGeneration == gen else { return }
                    self.isLoadingStream = false
                    self.isPlaying = false
                    self.playbackError = error.localizedDescription
                    self.updateNowPlayingInfo()
                }
            }
        }
    }

    private func loadMetadataInBackground(for track: MusicTrack, gen: UInt64) {
        metadataTask?.cancel()
        metadataTask = Task { [weak self] in
            async let hdArtURLTask = SyncedLyricsCanvasEngine.shared.fetchHDArtworkURL(for: track)
            async let baseArtTask: UIImage? = {
                guard let u = track.resolvedArtworkURL else { return nil }
                return await RemoteImageCache.shared.loadImage(for: u, maxPixelSize: 1200)
            }()
            async let lyricsTask = SyncedLyricsCanvasEngine.shared.fetchLyrics(for: track)
            async let canvasTask = SyncedLyricsCanvasEngine.shared.fetchMotionArtwork(for: track)

            if let art = await baseArtTask {
                await MainActor.run { [weak self] in
                    guard let self, self.playbackGeneration == gen else { return }
                    self.currentArtworkImage = art
                    self.currentArtworkUIImage = art
                    self.recomputeCachedArtworkVisuals(image: art, gen: gen)
                    self.updateNowPlayingInfo()
                }
            }

            // Upgrade smoothly to razor-sharp Apple Music / iTunes 1400x1400 square HD cover!
            if let hdURL = await hdArtURLTask {
                await MainActor.run { [weak self] in
                    guard let self, self.playbackGeneration == gen else { return }
                    self.currentHDArtworkURL = hdURL
                }
                if let hdImg = await RemoteImageCache.shared.loadImage(for: hdURL, maxPixelSize: 1200) {
                    await MainActor.run { [weak self] in
                        guard let self, self.playbackGeneration == gen else { return }
                        self.currentArtworkImage = hdImg
                        self.currentArtworkUIImage = hdImg
                        self.recomputeCachedArtworkVisuals(image: hdImg, gen: gen)
                        self.updateNowPlayingInfo()
                    }
                }
            }

            await MainActor.run { [weak self] in
                guard let self, self.playbackGeneration == gen else { return }
                self.isLoadingLyrics = true
            }
            let (fetchedLyrics, fetchedCanvas) = await (lyricsTask, canvasTask)
            await MainActor.run { [weak self] in
                guard let self, self.playbackGeneration == gen else { return }
                self.isLoadingLyrics = false
                self.lyrics = fetchedLyrics
                self.motionArtwork = fetchedCanvas
            }
        }
    }

    private func mountLocalAACOnDeckEngine(
        localFile: URL,
        track: MusicTrack,
        streamInfo: ResolvedAudioStream,
        gen: UInt64,
        seekSeconds: Double,
        autoPlay: Bool,
        broadcastJam: Bool
    ) async {
        guard self.playbackGeneration == gen else { return }
        self.player.pause()
        self.player.replaceCurrentItem(with: nil)
        self.activateBackgroundAudioSession()

        if let dur = await self.deckEngine.loadAndPlay(fileURL: localFile, startSeconds: seekSeconds, autoPlay: autoPlay) {
            guard self.playbackGeneration == gen else { return }
            self.isUsingDeckEngine = true
            self.isPlayingFromOfflineCache = true
            self.activeStreamInfo = streamInfo
            self.durationSeconds = max(dur, track.durationSeconds)
            self.currentTimeSeconds = seekSeconds
            self.isLoadingStream = false
            self.isPlaying = autoPlay
            self.playbackError = nil
            self.telemetry.isEngineDSPActive = true
            self.applyEffectiveOutputVolume()
            self.refreshAudioTelemetry()
            self.updateNowPlayingInfo()
            self.broadcastPresence()
            if broadcastJam && !self.isApplyingRemoteSync {
                if self.isPartnerCallActive {
                    self.startListenTogether(autoJoinPartnerInCall: true)
                } else if self.isJamActive {
                    self.broadcastCurrentJamState(leadMs: autoPlay ? 350 : 0)
                }
            }
            if let vid = track.youtubeVideoId, !vid.isEmpty {
                self.scheduleBeatAnalysisIfRelevant(videoId: vid, fileURL: localFile)
            }
            if let nextIdx = self.resolvedNextQueueIndex(forAutoAdvance: true),
               self.queue.indices.contains(nextIdx) {
                self.prefetchTrackForOffline(self.queue[nextIdx])
            }
        } else {
            // Safe fallback to native AVPlayer if AVAudioFile ever rejects an unexpected encoding
            guard self.playbackGeneration == gen else { return }
            self.isUsingDeckEngine = false
            self.isPlayingFromOfflineCache = true
            self.activeStreamInfo = streamInfo
            self.mountPlayerItem(AVPlayerItem(url: localFile), gen: gen, seekSeconds: seekSeconds, autoPlay: autoPlay, broadcastJam: broadcastJam)
        }
    }

    // Download & transcode helpers moved to `MusicOfflineCacheManager.swift`

    private func handlePlaybackItemFailure(
        error: Error?,
        gen: UInt64,
        seekSeconds: Double,
        autoPlay: Bool,
        broadcastJam: Bool
    ) {
        guard playbackGeneration == gen else { return }
        let errText = error?.localizedDescription ?? AppStrings.t("Gagal memutar audio", en: "Audio playback failed")

        // Automatic 4-tier full-song self-healing failover (NEVER gives up to 30s preview on a single HLS hiccup!)
        if fallbackAttemptedForGen != gen, let track = currentTrack {
            fallbackAttemptedForGen = gen
            isLoadingStream = true
            playbackError = nil

            let existingStream = activeStreamInfo
            let selectedQuality = audioQuality
            let resumeAt = max(seekSeconds, currentTimeSeconds)
            // Pause unrelated background prefetches so recovery gets 100% bandwidth
            cancelUnrelatedPrefetches(keeping: track.youtubeVideoId.map { [$0] } ?? [])
            loadTask?.cancel()
            loadTask = Task { [weak self] in
                guard let self else { return }

                // Invalidate cached stream so we never loop on an expired/broken edge URL
                if let vid = track.youtubeVideoId, !vid.isEmpty {
                    await YouTubeMusicEngine.shared.invalidateStreamCache(for: vid)
                }

                // Failover 1 (Instant Full-Song Streaming!): Fetch fresh direct DASH itag 140 & serve via YouTubePackedHLSLoader (160KB segments, bypasses Google HLS edge 403/timeouts!)
                if let vid = track.youtubeVideoId, !vid.isEmpty,
                   let directDash = await YouTubeMusicEngine.shared.resolveDirectDashStream(for: vid, quality: selectedQuality) {
                    if directDash.hasDashIndexRanges,
                       let hlsLoader = await YouTubePackedHLSLoader.prepare(stream: directDash, generation: gen) {
                        guard !Task.isCancelled else {
                            hlsLoader.cancelAll()
                            return
                        }
                        await MainActor.run {
                            guard self.playbackGeneration == gen else {
                                hlsLoader.cancelAll()
                                return
                            }
                            self.activeStreamInfo = directDash
                            self.activeResourceLoader?.cancelAll()
                            self.activeResourceLoader = hlsLoader
                            if hlsLoader.totalDurationSeconds > 1.0 {
                                self.durationSeconds = hlsLoader.totalDurationSeconds
                            }
                            let asset = hlsLoader.makeAsset(generation: gen)
                            let item = AVPlayerItem(asset: asset)
                            item.preferredForwardBufferDuration = 12
                            self.mountPlayerItem(item, gen: gen, seekSeconds: resumeAt, autoPlay: autoPlay, broadcastJam: broadcastJam)
                        }
                        return
                    }

                    // Failover 2 (Full-Song Local 44.1 kHz CAF on DualDeckAudioEngine!)
                    if let localCAF = await self.downloadAndDemuxToLocalAAC(track: track, stream: directDash) {
                        guard !Task.isCancelled else { return }
                        await self.mountLocalAACOnDeckEngine(
                            localFile: localCAF,
                            track: track,
                            streamInfo: directDash,
                            gen: gen,
                            seekSeconds: resumeAt,
                            autoPlay: autoPlay,
                            broadcastJam: broadcastJam
                        )
                        return
                    }
                }

                // Failover 3: Try downloading full track from existing stream if it still had a valid downloadUrl
                if let st = existingStream, !st.isPreviewFallback, (st.downloadUrl != nil || !st.isHLS),
                   let localCAF = await self.downloadAndDemuxToLocalAAC(track: track, stream: st) {
                    guard !Task.isCancelled else { return }
                    await self.mountLocalAACOnDeckEngine(
                        localFile: localCAF,
                        track: track,
                        streamInfo: st,
                        gen: gen,
                        seekSeconds: resumeAt,
                        autoPlay: autoPlay,
                        broadcastJam: broadcastJam
                    )
                    return
                }

                // Failover 4 (Last Resort ONLY if ALL YouTube full-song tiers genuinely failed): Apple iTunes 30s preview
                if let preview = await YouTubeMusicEngine.shared.resolveItunesPreviewFallback(for: track) {
                    await MainActor.run {
                        guard self.playbackGeneration == gen else { return }
                        self.activeResourceLoader?.cancelAll()
                        self.activeResourceLoader = nil
                        self.activeStreamInfo = preview
                        self.mountPlayerItem(
                            AVPlayerItem(url: preview.url),
                            gen: gen,
                            seekSeconds: 0,
                            autoPlay: autoPlay,
                            broadcastJam: broadcastJam
                        )
                    }
                    return
                }

                await MainActor.run {
                    guard self.playbackGeneration == gen else { return }
                    self.isLoadingStream = false
                    self.isPlaying = false
                    self.playbackError = errText
                    self.updateNowPlayingInfo()
                }
            }
            return
        }

        isLoadingStream = false
        isPlaying = false
        playbackError = errText
        updateNowPlayingInfo()
    }

    private func mountPlayerItem(
        _ item: AVPlayerItem,
        gen: UInt64,
        seekSeconds: Double,
        autoPlay: Bool,
        broadcastJam: Bool
    ) {
        if let obs = endObserver {
            NotificationCenter.default.removeObserver(obs)
            endObserver = nil
        }
        if let fObs = failedEndObserver {
            NotificationCenter.default.removeObserver(fObs)
            failedEndObserver = nil
        }
        itemStatusObservation?.invalidate()
        itemStatusObservation = nil

        activateBackgroundAudioSession()
        applyEffectiveOutputVolume()
        player.isMuted = false
        player.replaceCurrentItem(with: item)

        itemStatusObservation = item.observe(\.status, options: [.new]) { [weak self] observedItem, _ in
            let status = observedItem.status
            let err = observedItem.error
            let dur = CMTimeGetSeconds(observedItem.duration)
            Task { @MainActor [weak self] in
                guard let self, self.playbackGeneration == gen else { return }
                switch status {
                case .readyToPlay:
                    self.isLoadingStream = false
                    self.playbackError = nil
                    if dur.isFinite && dur > 1.0 {
                        self.durationSeconds = dur
                    }
                    if autoPlay && self.isPlaying && self.player.rate == 0 {
                        self.activateBackgroundAudioSession()
                        self.player.play()
                    }
                    self.updateNowPlayingInfo()
                case .failed:
                    self.handlePlaybackItemFailure(
                        error: err,
                        gen: gen,
                        seekSeconds: seekSeconds,
                        autoPlay: autoPlay,
                        broadcastJam: broadcastJam
                    )
                case .unknown:
                    break
                @unknown default:
                    break
                }
            }
        }

        failedEndObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] notif in
            let err = notif.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
            Task { @MainActor [weak self] in
                guard let self, self.playbackGeneration == gen else { return }
                self.handlePlaybackItemFailure(
                    error: err,
                    gen: gen,
                    seekSeconds: self.currentTimeSeconds,
                    autoPlay: self.isPlaying,
                    broadcastJam: false
                )
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.playbackGeneration == gen else { return }
                if self.noteClipEndSeconds != nil {
                    self.noteClipEndSeconds = nil
                    self.pausePlayback(broadcast: false)
                } else {
                    self.nextTrack(userInitiated: false)
                }
            }
        }

        if seekSeconds > 0.25 {
            let cm = CMTime(seconds: seekSeconds, preferredTimescale: 600)
            player.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero)
        }

        isLoadingStream = false
        if autoPlay {
            player.play()
            isPlaying = true
        } else {
            player.pause()
            isPlaying = false
        }
        updateNowPlayingInfo()
        broadcastPresence()
        if broadcastJam && !isApplyingRemoteSync {
            if isPartnerCallActive {
                startListenTogether(autoJoinPartnerInCall: true)
            } else if isJamActive {
                broadcastCurrentJamState(leadMs: autoPlay ? 350 : 0)
            }
        }
    }

    // Audio session, Now Playing, remote commands & artwork visuals moved to `MusicNowPlayingBridge.swift`
}
