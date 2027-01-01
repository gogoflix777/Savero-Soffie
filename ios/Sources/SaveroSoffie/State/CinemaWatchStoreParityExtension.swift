import Foundation
import SwiftUI

// MARK: - CinemaWatchStore Desktop-Parity Extensions
// Skip Intro/Recap/Credits, Double Subtitles, Multi-Language AI Sync + Translate,
// Picture & Sound DSP, Hogwarts Show Theme, Critic Reviews, Anime Filler & Watch Party Upgrades

extension CinemaWatchStore {

    // MARK: - Playback Watchdogs & Active Episode Still

    func startStartupSlowWatchdog() {
        startupWatchdogTask?.cancel()
        startupSlowWarning = false
        startupWatchdogTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(6500))
            guard let self, !Task.isCancelled, self.isPlayerPresented, !self.isVideoElementReady else { return }
            self.startupSlowWarning = true
        }
    }

    func handleBufferingStateChange(_ buffering: Bool) {
        bufferingWatchdogTask?.cancel()
        bufferingWatchdogTask = nil
        bufferingSlowWarning = false

        if buffering && isVideoElementReady {
            bufferingWatchdogTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(5))
                guard let self, !Task.isCancelled, self.isPlayerPresented, self.isBuffering else { return }
                self.bufferingSlowWarning = true
            }
        }

        if isWatchTogetherActive && isVideoElementReady && lastSentBufferingState != buffering {
            lastSentBufferingState = buffering
            broadcastSync(
                action: buffering ? WatchTogetherPacket.Action.buffering : WatchTogetherPacket.Action.ready,
                isBufferingOverride: buffering
            )
        }
    }

    func triggerManualPlayKickstart() {
        needsUserTapToStart = false
        localIsPlaying = true
        webController.sendTriggerPlay()
    }

    var nextFailoverProvider: EmbedProviderID? {
        guard let item = activeItem else { return nil }
        let ordered = EmbedProviderID.orderedProviders(for: item.mediaType, isWatchTogether: isWatchTogetherActive)
        let idx = ordered.firstIndex(of: activeProvider) ?? 0
        for step in 1..<ordered.count {
            let candidate = ordered[(idx + step) % ordered.count]
            if EmbedProviderRegistry.buildURL(provider: candidate, item: item, accentColor: ThemeEngine.shared.accent, secondaryColor: ThemeEngine.shared.surface) != nil {
                return candidate
            }
        }
        return nil
    }

    func loadActiveEpisodeStill(for item: CinemaPlaybackItem) {
        episodeStillTask?.cancel()
        if item.mediaType == .movie {
            activeEpisodeStillURL = Self.resolveHDImageURL(item.backdropPath ?? item.posterPath, tmdbSize: "w1280")
            return
        }
        activeEpisodeStillURL = Self.resolveHDImageURL(item.backdropPath ?? item.posterPath, tmdbSize: "w1280")
        guard let tmdbId = item.tmdbId, tmdbId > 0 else { return }
        let season = item.season
        let episode = item.episode
        let expectedId = item.id
        episodeStillTask = Task { [weak self] in
            guard let detail = await TmdbService.shared.fetchTvSeason(tvId: tmdbId, seasonNumber: season),
                  let self, !Task.isCancelled,
                  self.activeItem?.id == expectedId,
                  self.activeItem?.season == season,
                  self.activeItem?.episode == episode else { return }
            if let ep = detail.episodes.first(where: { $0.episodeNumber == episode }),
               let stillPath = ep.stillPath, !stillPath.isEmpty,
               let hdUrl = URL(string: "https://image.tmdb.org/t/p/w1280\(stillPath)") {
                self.activeEpisodeStillURL = hdUrl
            }
        }
    }

    private static func resolveHDImageURL(_ rawPath: String?, tmdbSize: String) -> URL? {
        guard let raw = rawPath?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        if raw.hasPrefix("http://") || raw.hasPrefix("https://") {
            guard let url = URL(string: raw) else { return nil }
            if url.host?.lowercased() == "image.tmdb.org", url.path.hasPrefix("/t/p/") {
                let rest = url.path.dropFirst("/t/p/".count)
                if let slashIdx = rest.firstIndex(of: "/") {
                    let filePart = String(rest[slashIdx...])
                    return URL(string: "https://image.tmdb.org/t/p/\(tmdbSize)\(filePart)") ?? url
                }
            }
            return url
        }
        return URL(string: "https://image.tmdb.org/t/p/\(tmdbSize)\(raw)")
    }

    // MARK: - 4-Layer Skip Segments & Auto-Next Post-Play Countdown

    func loadSkipSegmentsInBackground(for item: CinemaPlaybackItem) {
        skipSegmentsTask?.cancel()
        skipSegments = .empty
        activeSkipPrompt = nil
        didAutoSkipIntroForCurrent = false
        let expectedId = item.id
        let expectedSeason = item.season
        let expectedEpisode = item.episode
        skipSegmentsTask = Task { [weak self] in
            let segs = await CinemaMediaSegmentsService.shared.fetchSegments(for: item)
            guard let self, !Task.isCancelled,
                  self.activeItem?.id == expectedId,
                  self.activeItem?.season == expectedSeason,
                  self.activeItem?.episode == expectedEpisode else { return }
            self.skipSegments = segs
            self.evaluateSkipAndCredits(at: self.localPositionSec)
        }
    }

    func evaluateSkipAndCredits(at currentSec: Double) {
        let prompt = skipSegments.activeSkipPrompt(
            currentSec: currentSec,
            durationSec: localDurationSec,
            subOffsetSec: subtitleOffsetSec
        )
        if activeSkipPrompt != prompt {
            activeSkipPrompt = prompt
        }
        if autoSkipIntro, let p = prompt, p.kind == .intro, !didAutoSkipIntroForCurrent {
            didAutoSkipIntroForCurrent = true
            skipActiveSegment()
            return
        }

        guard let item = activeItem, item.mediaType != .movie, localDurationSec > 120 else { return }
        if let cred = skipSegments.effectiveCreditsStartSec(
            durationSec: localDurationSec,
            subOffsetSec: subtitleOffsetSec,
            subCues: externalSubtitleCues
        ) {
            if currentSec >= cred.startSec && !showNextEpisodePrompt && !dismissedNextEpForCurrent {
                if autoNextCountdownTask == nil && !sleepTimerEndOfEpisode {
                    showNextEpisodePrompt = true
                    if autoNextEpisode {
                        startAutoNextCountdown()
                    }
                }
            }
        }
    }

    func skipActiveSegment() {
        guard let prompt = activeSkipPrompt else { return }
        let target = prompt.targetSec
        let label = prompt.label
        activeSkipPrompt = nil
        Haptics.tap()
        seekTo(seconds: target)
        showToast("\(label) → \(Self.formatTimestamp(target))")
    }

    func setAutoSkipIntro(_ enabled: Bool) {
        autoSkipIntro = enabled
        UserDefaults.standard.set(enabled, forKey: "savero_cinema_autoskip_intro_v1")
    }

    func setAutoNextEpisode(_ enabled: Bool) {
        autoNextEpisode = enabled
        UserDefaults.standard.set(enabled, forKey: "savero_cinema_autonext_v1")
        if !enabled { cancelAutoNextCountdown() }
    }

    func startAutoNextCountdown() {
        guard autoNextCountdownTask == nil, activeItem?.mediaType != .movie else { return }
        autoNextCountdownSec = 5
        autoNextCountdownTask = Task { [weak self] in
            while let self, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                guard let cur = self.autoNextCountdownSec else { return }
                if !self.localIsPlaying { continue }
                if cur <= 1 {
                    self.autoNextCountdownSec = nil
                    self.autoNextCountdownTask = nil
                    self.playNextEpisode()
                    return
                }
                self.autoNextCountdownSec = cur - 1
            }
        }
    }

    func cancelAutoNextCountdown() {
        autoNextCountdownTask?.cancel()
        autoNextCountdownTask = nil
        autoNextCountdownSec = nil
    }

    // MARK: - Double Subtitles, Zero-Confusion Sync, AI Audio Sync & Translate to ID

    func selectSecondaryExternalSubtitle(_ track: CinemaExternalSubtitleTrack?) {
        secondarySubtitleLoadTask?.cancel()
        secondarySubtitleLoadTask = nil
        guard let track else {
            secondaryExternalSubtitleId = nil
            secondarySubtitleCues = []
            activeSecondarySubtitleCue = ""
            syncExternalSubtitleClock()
            showToast(AppStrings.t("Subtitle kedua dimatikan", en: "Secondary subtitle off"))
            return
        }
        secondaryExternalSubtitleId = track.id
        secondarySubtitleCues = []
        activeSecondarySubtitleCue = ""
        let expectedId = track.id
        secondarySubtitleLoadTask = Task { [weak self] in
            let cues = await CinemaExternalSubtitleService.shared.loadCues(for: track)
            guard let self, !Task.isCancelled, self.secondaryExternalSubtitleId == expectedId else { return }
            self.secondarySubtitleCues = cues
            self.refreshExternalSubtitleCue(at: self.estimatedPlaybackSeconds())
            self.syncExternalSubtitleClock()
            self.showToast(AppStrings.t("Subtitle kedua: \(track.displayLanguageName)", en: "Secondary sub: \(track.displayLanguageName)"))
        }
    }

    func setSecondarySubtitlePosition(_ pos: SecondarySubtitlePosition) {
        secondarySubtitlePosition = pos
        UserDefaults.standard.set(pos.rawValue, forKey: "savero_cinema_sub2_pos_v1")
    }

    func nearbySubtitleDialogueCues(limit: Int = 7) -> [CinemaSubtitleCue] {
        let nowCueTime = estimatedPlaybackSeconds() + subtitleOffsetSec
        return CinemaSubtitleSyncHelper.nearbyDialogueCues(
            in: externalSubtitleCues,
            around: nowCueTime,
            windowSec: 40.0,
            limit: limit
        )
    }

    /// Zero-confusion "Tap the line you just heard": aligns `cue.start` to current playback second immediately!
    func syncSubtitleToHeardCue(_ cue: CinemaSubtitleCue) {
        let nowSec = estimatedPlaybackSeconds()
        let nextOffset = cue.start - nowSec
        setSubtitleOffset(nextOffset)
        aiSyncLocked = true
        aiSyncStatus = AppStrings.t("Tersinkron manual", en: "Manually synced")
        Haptics.success()
        showToast(AppStrings.t("Sinkron ke dialog (\(CinemaSubtitleSyncHelper.formatOffsetSigned(subtitleOffsetSec)))", en: "Synced to line (\(CinemaSubtitleSyncHelper.formatOffsetSigned(subtitleOffsetSec)))"))
    }

    var canRunAISubtitleSync: Bool {
        capturedHlsStream != nil && !externalSubtitleCues.isEmpty && !isAISyncBusy
    }

    func triggerAISubtitleSync() {
        guard !isAISyncBusy else { return }
        guard let stream = capturedHlsStream else {
            showToast(AppStrings.t("Stream server ini belum mendukung AI Sync — ketuk dialog di bawah", en: "This server doesn't support AI Sync — tap the dialogue line below"))
            return
        }
        guard !externalSubtitleCues.isEmpty else {
            showToast(AppStrings.t("Pilih subtitle eksternal terlebih dahulu", en: "Pick an external subtitle track first"))
            return
        }
        aiSyncTask?.cancel()
        isAISyncBusy = true
        aiSyncPct = 6
        aiSyncStatus = AppStrings.t("Menyiapkan AI Audio Sync...", en: "Preparing AI Audio Sync...")
        aiSyncLocked = false

        let cuesSnapshot = externalSubtitleCues
        let anchorSec = max(15.0, estimatedPlaybackSeconds())

        aiSyncTask = Task { [weak self] in
            guard let self else { return }
            do {
                let res = try await CinemaHlsAudioSyncService.shared.syncSubtitlesWithAudio(
                    stream: stream,
                    cues: cuesSnapshot,
                    anchorSec: anchorSec,
                    onProgress: { pct, msg in
                        await MainActor.run { [weak self] in
                            self?.aiSyncPct = pct
                            self?.aiSyncStatus = msg
                        }
                    }
                )
                guard !Task.isCancelled else { return }
                self.isAISyncBusy = false
                self.aiSyncDetectedLang = res.language
                if res.status == "locked", let off = res.offsetSec, off.isFinite {
                    self.setSubtitleOffset(off)
                    self.aiSyncLocked = true
                    let langTag = res.language.map { " · \($0.uppercased())" } ?? ""
                    self.aiSyncStatus = AppStrings.t("Tersinkron AI\(langTag)", en: "AI Synced\(langTag)")
                    Haptics.success()
                    self.showToast(AppStrings.t("AI Sync selesai (\(CinemaSubtitleSyncHelper.formatOffsetSigned(off)))", en: "AI Sync locked (\(CinemaSubtitleSyncHelper.formatOffsetSigned(off)))"))
                } else {
                    self.aiSyncLocked = false
                    let reason = res.reason ?? res.error ?? AppStrings.t("Dialog belum terdeteksi di bagian ini, coba saat ada percakapan", en: "No speech matched here — try during dialogue")
                    self.aiSyncStatus = reason
                    self.showToast(reason)
                }
            } catch {
                guard !Task.isCancelled else { return }
                self.isAISyncBusy = false
                self.aiSyncLocked = false
                self.aiSyncStatus = error.localizedDescription
                self.showToast(error.localizedDescription)
            }
        }
    }

    func translateActiveSubtitlesToIndonesian() {
        guard !isTranslatingSubtitles, !externalSubtitleCues.isEmpty else { return }
        isTranslatingSubtitles = true
        let original = externalSubtitleCues
        let expectedSubId = activeExternalSubtitleId
        showToast(AppStrings.t("Menerjemahkan subtitle ke Bahasa Indonesia...", en: "Translating subtitles to Indonesian..."))
        Task { [weak self] in
            let translated = await CinemaHlsAudioSyncService.shared.translateCuesToIndonesian(original)
            guard let self, self.activeExternalSubtitleId == expectedSubId else { return }
            self.isTranslatingSubtitles = false
            if let translated, !translated.isEmpty {
                self.externalSubtitleCues = translated
                self.isSubtitleTranslatedToID = true
                self.refreshExternalSubtitleCue(at: self.estimatedPlaybackSeconds())
                Haptics.success()
                self.showToast(AppStrings.t("Subtitle berhasil diterjemahkan ke Indonesia", en: "Subtitles translated to Indonesian"))
            } else {
                self.showToast(AppStrings.t("Gagal menerjemahkan subtitle", en: "Subtitle translation failed"))
            }
        }
    }

    // MARK: - Picture, Aspect Ratio & Audio DSP

    func updatePictureAudioConfig(_ next: PlayerPictureAudioConfig) {
        pictureAudioConfig = next
        next.save()
        isAspectFill = (next.zoomPreset == .fill)
        applyPictureAudioToWebView()
    }

    func resetPictureAudioConfig() {
        updatePictureAudioConfig(.default)
        showToast(AppStrings.t("Gambar & audio dikembalikan ke standar", en: "Picture & audio reset to default"))
    }

    func applyPictureAudioToWebView() {
        let c = pictureAudioConfig
        webController.sendAspectFill(c.zoomPreset == .fill)
        let scale: Double
        switch c.zoomPreset {
        case .off, .fill: scale = 1.0
        case .zoom110: scale = 1.10
        case .stretch: scale = 1.18
        }
        let needsFilter = abs(c.brightness - 1.0) > 0.01 || abs(c.contrast - 1.0) > 0.01 || abs(c.saturation - 1.0) > 0.01
        let filter = needsFilter
            ? String(format: "brightness(%.2f) contrast(%.2f) saturate(%.2f)", c.brightness, c.contrast, c.saturation)
            : "none"
        webController.sendPictureAudio(
            scale: scale,
            filter: filter,
            soundPreset: c.soundPreset.bridgeKey,
            volumeBoostPct: c.volumeBoostPct
        )
    }

    // MARK: - Exclusive Show Theme (Harry Potter Hogwarts House)

    func setHogwartsHouse(_ house: HogwartsHouse) {
        hogwartsHouse = house
        house.save()
        Haptics.selection()
        showToast("\(house.label) · \(house.dormLocation)")
    }

    var effectivePlayerAccentColor: Color {
        if activeShowTheme == .harryPotter, let rgb = RGBColor(hex: hogwartsHouse.accentHex) {
            return rgb.color
        }
        return ThemeEngine.shared.accent
    }

    // MARK: - Critic Reviews & Anime Filler Loaders

    static func criticKey(mediaType: CinemaMediaType, tmdbId: Int) -> String {
        "\(mediaType == .movie ? "movie" : "tv"):\(tmdbId)"
    }

    func criticReviews(mediaType: CinemaMediaType, tmdbId: Int?) -> CinemaCriticReviews? {
        guard let tid = tmdbId, tid > 0 else { return nil }
        return criticReviewsByKey[Self.criticKey(mediaType: mediaType, tmdbId: tid)]
    }

    func ensureCriticReviewsLoaded(
        mediaType: CinemaMediaType,
        tmdbId: Int,
        imdbId: String?,
        title: String,
        releaseYear: Int?
    ) {
        guard tmdbId > 0 else { return }
        let key = Self.criticKey(mediaType: mediaType, tmdbId: tmdbId)
        guard criticReviewsByKey[key] == nil, !loadingCriticKeys.contains(key) else { return }
        loadingCriticKeys.insert(key)
        Task { [weak self] in
            let res = await CinemaCriticReviewsService.shared.fetchReviews(
                mediaType: mediaType,
                tmdbId: tmdbId,
                imdbId: imdbId,
                title: title,
                releaseYear: releaseYear
            )
            guard let self else { return }
            self.loadingCriticKeys.remove(key)
            self.criticReviewsByKey[key] = res
        }
    }

    func ensureAnimeFillerLoaded(tmdbId: Int, title: String, totalSeasons: Int) {
        guard tmdbId > 0 else { return }
        guard animeFillerByTmdb[tmdbId] == nil, !loadingAnimeFillerTmdbs.contains(tmdbId) else { return }
        loadingAnimeFillerTmdbs.insert(tmdbId)
        Task { [weak self] in
            let res = await CinemaAnimeFillerService.shared.fetchFillerData(
                tmdbId: tmdbId,
                title: title,
                totalSeasons: max(1, totalSeasons)
            )
            guard let self else { return }
            self.loadingAnimeFillerTmdbs.remove(tmdbId)
            if let res {
                self.animeFillerByTmdb[tmdbId] = res
            }
        }
    }

    func setHideAnimeFiller(_ hide: Bool) {
        hideAnimeFiller = hide
        UserDefaults.standard.set(hide, forKey: "savero_cinema_hide_filler_v1")
    }

    func setAutoSkipAnimeFiller(_ skip: Bool) {
        autoSkipAnimeFiller = skip
        UserDefaults.standard.set(skip, forKey: "savero_cinema_autoskip_filler_v1")
    }

    // MARK: - Watch Party Upgrades (Auto-Wait Buffering, Invite Banner, Ping RTT)

    func setWatchPartyAutoWaitBuffering(_ enabled: Bool) {
        watchPartyAutoWaitBuffering = enabled
        UserDefaults.standard.set(enabled, forKey: "savero_cinema_wp_autowait_v1")
    }

    func resumeSoloFromPartnerBuffering() {
        partnerBufferingName = nil
        didAutoWaitPauseForPartner = false
        if !localIsPlaying {
            localIsPlaying = true
            webController.sendPlay()
        }
    }

    func sendWatchPartyPing() {
        guard isWatchTogetherActive else { return }
        broadcastSync(action: WatchTogetherPacket.Action.ping)
    }

    func presentWatchPartyInviteBanner(_ packet: WatchTogetherPacket) {
        watchPartyInviteBanner = packet
        inviteBannerTask?.cancel()
        inviteBannerTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(18))
            guard let self, !Task.isCancelled else { return }
            if self.watchPartyInviteBanner?.sessionId == packet.sessionId {
                self.watchPartyInviteBanner = nil
            }
        }
    }

    func acceptWatchPartyInviteBanner() {
        guard let pkt = watchPartyInviteBanner else { return }
        watchPartyInviteBanner = nil
        inviteBannerTask?.cancel()
        let item = CinemaPlaybackItem.fromPacket(pkt)
        let prov = EmbedProviderID(rawValue: pkt.providerId)
        joinWatchTogether(sessionId: pkt.sessionId, fallbackItem: item, provider: prov)
    }

    func dismissWatchPartyInviteBanner() {
        watchPartyInviteBanner = nil
        inviteBannerTask?.cancel()
    }
}
