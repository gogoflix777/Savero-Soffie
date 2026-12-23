import Foundation
import Observation

/// Owns navigation state (4-tab shell, sub-tabs, active full-screen chat thread, deep links).
@MainActor
@Observable
final class AppRouterState {
    var selectedTab: MainTab = .pesan
    var activeChatThread: ChatThreadKind? = nil
    var hiburanSubTab: HiburanSubTab = .musik
    var agendaSubTab: AgendaSubTab = .jadwal
    var kitaSubTab: KitaSubTab = .us
    var mapModeIndex: Int = 0 // 0 = Find My Live, 1 = Kenangan
    var isTabBarMinimized = false
    var deepLinkInstantProfile: CoupleProfile? = nil
    var pendingDeepLinkURL: URL? = nil
    var pendingMapWishlistPlace: WishlistPlace? = nil
    var pendingSharedCinemaDetail: CinemaDetailTarget? = nil

    var visibleTabs: [MainTab] {
        MainTab.allCases
    }

    func openMusicTab() {
        activeChatThread = nil
        selectedTab = .hiburan
        hiburanSubTab = .musik
    }

    func openCinemaTab() {
        activeChatThread = nil
        selectedTab = .hiburan
        hiburanSubTab = .sinema
    }

    func openMapForWishlistPlace(_ place: WishlistPlace) {
        activeChatThread = nil
        pendingMapWishlistPlace = place
        selectedTab = .peta
    }

    func handleIncomingURL(
        _ url: URL,
        isAuthenticated: Bool,
        isLocked: Bool,
        activeProfile: CoupleProfile,
        onAuthCallback: (URL) async -> Void,
        onCallDeepLink: @escaping (UUID?, ChatThreadKind, Bool) async -> Void
    ) async {
        if url.scheme?.lowercased() == "saverosoffie",
           let host = url.host?.lowercased(),
           ["chat", "map", "peta", "instant", "call", "agenda", "us", "kita", "music", "musik", "cinema", "watch"].contains(host) {
            if isLocked || !isAuthenticated {
                pendingDeepLinkURL = url
                return
            }
            applyDeepLink(url, activeProfile: activeProfile, onCallDeepLink: onCallDeepLink)
            return
        }

        await onAuthCallback(url)
    }

    func flushPendingDeepLinkIfReady(
        isAuthenticated: Bool,
        isLocked: Bool,
        activeProfile: CoupleProfile,
        onCallDeepLink: @escaping (UUID?, ChatThreadKind, Bool) async -> Void
    ) {
        guard isAuthenticated, !isLocked, let url = pendingDeepLinkURL else { return }
        pendingDeepLinkURL = nil
        applyDeepLink(url, activeProfile: activeProfile, onCallDeepLink: onCallDeepLink)
    }

    func applyDeepLink(
        _ url: URL,
        activeProfile: CoupleProfile,
        onCallDeepLink: @escaping (UUID?, ChatThreadKind, Bool) async -> Void
    ) {
        let host = (url.host ?? "").lowercased()
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let queryMap = Dictionary(
            (comps?.queryItems ?? []).compactMap { item in
                item.value.map { (item.name.lowercased(), $0.lowercased()) }
            },
            uniquingKeysWith: { first, _ in first }
        )

        switch host {
        case "chat":
            selectedTab = .pesan
            activeChatThread = (queryMap["thread"] == "mimo") ? .mimo : .partner
        case "map", "peta":
            activeChatThread = nil
            mapModeIndex = 0
            selectedTab = .peta
        case "instant":
            activeChatThread = nil
            selectedTab = .pesan
            deepLinkInstantProfile = activeProfile.partner
        case "call":
            selectedTab = .pesan
            let requestedVideo = queryMap["video"] == "1"
            let requestedPeer: ChatThreadKind = (queryMap["peer"] == "mimo") ? .mimo : .partner
            let rawSessionId = comps?.queryItems?.first(where: { $0.name.lowercased() == "session" })?.value
            let sessionUUID = rawSessionId.flatMap { UUID(uuidString: $0) }
            Task {
                await onCallDeepLink(sessionUUID, requestedPeer, requestedVideo)
            }
        case "agenda":
            activeChatThread = nil
            selectedTab = .agenda
        case "us", "kita":
            activeChatThread = nil
            selectedTab = .kita
        case "music", "musik":
            activeChatThread = nil
            if queryMap["jam"] == "join" {
                let engine = MusicPlayerEngine.shared
                if engine.partnerListening?.track != nil {
                    engine.joinPartnerListening()
                } else {
                    openMusicTab()
                    engine.startListenTogether()
                }
            } else {
                openMusicTab()
            }
        case "cinema", "watch":
            activeChatThread = nil
            let rawItems = comps?.queryItems ?? []
            let rawValue: (String) -> String? = { key in
                rawItems.first(where: { $0.name.lowercased() == key })?.value
            }
            let sessionId = rawValue("watch") ?? rawValue("session")
            let mediaType = queryMap["type"].flatMap(CinemaMediaType.init(rawValue:))
            let externalId = rawValue("id")
            let season = queryMap["s"].flatMap(Int.init)
            let episode = queryMap["e"].flatMap(Int.init)
            let provider = queryMap["provider"].flatMap(EmbedProviderID.init(rawValue:))
            if queryMap["detail"] == "1", let mediaType {
                let tmdbId = rawValue("tmdb").flatMap(Int.init) ?? (externalId?.hasPrefix("tmdb:") == true ? Int(externalId!.dropFirst(5)) : nil)
                let malId = rawValue("mal").flatMap(Int.init) ?? (externalId?.hasPrefix("mal:") == true ? Int(externalId!.dropFirst(4)) : nil)
                let title = rawValue("title") ?? AppStrings.t("Detail Film", en: "Title Detail")
                let poster = rawValue("poster")
                pendingSharedCinemaDetail = CinemaDetailTarget(
                    mediaType: mediaType, tmdbId: tmdbId, malId: malId, title: title, posterURL: poster
                )
            } else if (sessionId?.isEmpty == false) || (externalId?.isEmpty == false) {
                CinemaWatchStore.shared.openFromDeepLink(
                    sessionId: sessionId,
                    mediaType: mediaType,
                    externalId: externalId,
                    season: season,
                    episode: episode,
                    provider: provider
                )
            } else {
                openCinemaTab()
            }
        default:
            break
        }
    }
}
