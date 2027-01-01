import Foundation
import SwiftUI
import UIKit

// MARK: - Provider Backend Options

enum EmbedWaveServer: String, Codable, CaseIterable, Identifiable, Sendable {
    case nxsha, cinesrc, videasy
    var id: String { rawValue }
    var label: String {
        switch self {
        case .nxsha: return "Multi HD (nxsha)"
        case .cinesrc: return "CineSrc"
        case .videasy: return "4K (videasy)"
        }
    }
}

struct EmbedURLOptions: Sendable, Equatable {
    var autoPlay: Bool
    var startAtSeconds: Double?
    var accentHex: String
    var secondaryHex: String
    var iconHex: String
    var subtitleLang: String
    var embedWaveServer: EmbedWaveServer
    var vidSrcShMirrorIndex: Int

    init(
        autoPlay: Bool = true,
        startAtSeconds: Double? = nil,
        accentHex: String = "D64860",
        secondaryHex: String = "1A1918",
        iconHex: String? = nil,
        subtitleLang: String = "id",
        embedWaveServer: EmbedWaveServer = .nxsha,
        vidSrcShMirrorIndex: Int = 0
    ) {
        self.autoPlay = autoPlay
        self.startAtSeconds = startAtSeconds
        self.accentHex = EmbedProviderRegistry.sanitizeHex(accentHex, fallback: "D64860")
        self.secondaryHex = EmbedProviderRegistry.sanitizeHex(secondaryHex, fallback: "1A1918")
        self.iconHex = EmbedProviderRegistry.sanitizeHex(iconHex ?? accentHex, fallback: "D64860")
        self.subtitleLang = subtitleLang
        self.embedWaveServer = embedWaveServer
        self.vidSrcShMirrorIndex = max(0, vidSrcShMirrorIndex)
    }
}

// MARK: - Central Registry of 8 Active Verified Embed Providers

enum EmbedProviderRegistry {
    /// Primary host + 8 official VidSrc.sh mirrors per embed_providers_docs.md.
    static let vidSrcShHosts: [String] = [
        "vidsrc.sh", "vidsrcme.ru", "vidsrcme.su", "vidsrc-me.ru", "vidsrc-me.su",
        "vidsrc-embed.ru", "vidsrc-embed.su", "vsrc.su", "vidsrc2.ru"
    ]

    /// Strict main-frame whitelist for Layer 2 Popup Shield (`WKNavigationDelegate`).
    static let allowedMainFrameHosts: Set<String> = {
        var hosts: Set<String> = [
            "player.vidfast.vc", "vidfast.vc", "vidfast.pro",
            "vidsrc.mov", "www.vidsrc.mov", "keepfast.st", "www.keepfast.st",
            "vidlink.pro", "www.vidlink.pro",
            "vidcore.to", "www.vidcore.to", "vidcore.io", "www.vidcore.io", "vidcore.net", "www.vidcore.net",
            "embedwave.cc", "www.embedwave.cc", "nxsha.app", "web.nxsha.app",
            "vidsrc.me", "www.vidsrc.me", "vidsrc.buzz", "www.vidsrc.buzz",
            "multiembed.mov", "www.multiembed.mov",
            "streamingnow.mov", "www.streamingnow.mov",
            "www.2embed.cc", "2embed.cc",
            "cloudnestra.com", "stellarconductornexus.com"
        ]
        for mirror in vidSrcShHosts {
            hosts.insert(mirror)
            hosts.insert("www.\(mirror)")
        }
        return hosts
    }()

    private static let allowedRootDomains: [String] = [
        "vidfast.vc", "vidfast.pro",
        "vidsrc.mov", "keepfast.st", "vidlink.pro",
        "vidcore.to", "vidcore.io", "vidcore.net",
        "embedwave.cc", "nxsha.app", "vidsrc.me", "vidsrc.buzz",
        "multiembed.mov", "streamingnow.mov",
        "2embed.cc", "cloudnestra.com", "stellarconductornexus.com"
    ] + vidSrcShHosts

    static func isAllowedMainFrameHost(_ host: String?) -> Bool {
        guard let raw = host?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !raw.isEmpty else {
            return false
        }
        if allowedMainFrameHosts.contains(raw) { return true }
        return allowedRootDomains.contains { raw == $0 || raw.hasSuffix(".\($0)") }
    }

    static func vidSrcShHost(for mirrorIndex: Int) -> String {
        vidSrcShHosts[abs(mirrorIndex) % vidSrcShHosts.count]
    }

    // MARK: - Color Hex Helpers (6-char uppercase without '#')

    static func hexString(from color: Color) -> String {
        let uiColor = UIColor(color)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        if uiColor.getRed(&r, green: &g, blue: &b, alpha: &a) {
            return formatHex(r, g, b)
        }
        if let cg = uiColor.cgColor.converted(to: CGColorSpaceCreateDeviceRGB(), intent: .defaultIntent, options: nil),
           let comps = cg.components, comps.count >= 3 {
            return formatHex(comps[0], comps[1], comps[2])
        }
        return "D64860"
    }

    static func hexString(from rgb: RGBColor) -> String {
        String(format: "%02X%02X%02X", rgb.r, rgb.g, rgb.b)
    }

    static func sanitizeHex(_ raw: String, fallback: String) -> String {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "").uppercased()
        return (cleaned.count == 6 && UInt32(cleaned, radix: 16) != nil) ? cleaned : fallback
    }

    private static func formatHex(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> String {
        let clamp: (CGFloat) -> Int = { max(0, min(255, Int(($0 * 255.0).rounded()))) }
        return String(format: "%02X%02X%02X", clamp(r), clamp(g), clamp(b))
    }

    // MARK: - Embed URL Builder (All 8 Providers)

    static func buildURL(
        provider: EmbedProviderID,
        item: CinemaPlaybackItem,
        options: EmbedURLOptions = EmbedURLOptions()
    ) -> URL? {
        let effectiveStart = options.startAtSeconds ?? (item.startAtSeconds > 0 ? item.startAtSeconds : nil)
        let startSec = effectiveStart.flatMap { $0 >= 1 ? Int($0.rounded()) : nil }
        let s = max(1, item.season), e = max(1, item.episode)
        let isEpisodic = item.mediaType == .tv || item.mediaType == .anime

        switch provider {
        case .vidfast:
            guard let id = mediaId(item) else { return nil }
            var q = [
                URLQueryItem(name: "autoPlay", value: options.autoPlay ? "true" : "false"),
                URLQueryItem(name: "sub", value: options.subtitleLang),
                URLQueryItem(name: "theme", value: options.accentHex),
                URLQueryItem(name: "accent", value: options.accentHex)
            ]
            if let startSec { q.append(URLQueryItem(name: "startAt", value: String(startSec))) }
            if isEpisodic {
                q.append(URLQueryItem(name: "nextButton", value: "true"))
                q.append(URLQueryItem(name: "autoNext", value: "true"))
            }
            return makeURL(host: "player.vidfast.vc", path: isEpisodic ? "/tv/\(id)/\(s)/\(e)" : "/movie/\(id)", query: q)

        case .vidsrcMov:
            guard let id = mediaId(item) else { return nil }
            let path = isEpisodic ? "/embed/tv/\(id)/\(s)/\(e)" : "/embed/movie/\(id)"
            return makeURL(host: "vidsrc.mov", path: path, query: nil)

        case .vidlink:
            var q: [URLQueryItem] = []
            let path: String
            if item.mediaType == .anime, let malId = item.malId, malId > 0 {
                path = "/anime/\(malId)/\(e)/\((item.animeAudio ?? .sub).rawValue)"
                q.append(URLQueryItem(name: "fallback", value: "true"))
                q.append(URLQueryItem(name: "nextbutton", value: "true"))
            } else {
                guard let tmdb = positiveTmdb(item) else { return nil }
                path = isEpisodic ? "/tv/\(tmdb)/\(s)/\(e)" : "/movie/\(tmdb)"
                if isEpisodic { q.append(URLQueryItem(name: "nextbutton", value: "true")) }
            }
            q.append(contentsOf: [
                URLQueryItem(name: "primaryColor", value: options.accentHex),
                URLQueryItem(name: "secondaryColor", value: options.secondaryHex),
                URLQueryItem(name: "iconColor", value: options.iconHex),
                URLQueryItem(name: "autoplay", value: options.autoPlay ? "true" : "false")
            ])
            if let startSec { q.append(URLQueryItem(name: "startAt", value: String(startSec))) }
            return makeURL(host: "vidlink.pro", path: path, query: q)

        case .vidcore:
            guard let id = mediaId(item) else { return nil }
            var q = [
                URLQueryItem(name: "theme", value: options.accentHex),
                URLQueryItem(name: "autoPlay", value: options.autoPlay ? "true" : "false"),
                URLQueryItem(name: "sub", value: options.subtitleLang)
            ]
            if let startSec { q.append(URLQueryItem(name: "startAt", value: String(startSec))) }
            if isEpisodic { q.append(URLQueryItem(name: "nextButton", value: "true")) }
            return makeURL(host: "vidcore.to", path: isEpisodic ? "/tv/\(id)/\(s)/\(e)" : "/movie/\(id)", query: q)

        case .embedwave:
            guard let tmdb = positiveTmdb(item) else { return nil }
            var q = [URLQueryItem(name: "server", value: options.embedWaveServer.rawValue)]
            if options.autoPlay { q.append(URLQueryItem(name: "autoplay", value: "1")) }
            return makeURL(host: "embedwave.cc", path: isEpisodic ? "/embed/tv/\(tmdb)/\(s)/\(e)" : "/embed/movie/\(tmdb)", query: q)

        case .vidsrcSh:
            guard let id = mediaId(item) else { return nil }
            var q = [
                URLQueryItem(name: "autoplay", value: options.autoPlay ? "1" : "0"),
                URLQueryItem(name: "ds_lang", value: "id,en")
            ]
            if isEpisodic { q.append(URLQueryItem(name: "autonext", value: "1")) }
            if let startSec { q.append(URLQueryItem(name: "startAt", value: String(startSec))) }
            let host = vidSrcShHost(for: options.vidSrcShMirrorIndex)
            return makeURL(host: host, path: isEpisodic ? "/embed/tv/\(id)/\(s)/\(e)" : "/embed/movie/\(id)", query: q)

        case .multiembed:
            var q: [URLQueryItem] = []
            if let tmdb = positiveTmdb(item) {
                q.append(URLQueryItem(name: "video_id", value: tmdb))
                q.append(URLQueryItem(name: "tmdb", value: "1"))
            } else if let imdb = cleanImdb(item) {
                q.append(URLQueryItem(name: "video_id", value: imdb))
            } else {
                return nil
            }
            if isEpisodic {
                q.append(URLQueryItem(name: "s", value: String(s)))
                q.append(URLQueryItem(name: "e", value: String(e)))
            }
            return makeURL(host: "multiembed.mov", path: "/", query: q)

        case .twoEmbed:
            guard let id = mediaId(item) else { return nil }
            // Exact format per embed_providers_docs.md: `/embedtv/{id}&s={s}&e={e}` without `?`.
            return isEpisodic
                ? URL(string: "https://www.2embed.cc/embedtv/\(id)&s=\(s)&e=\(e)")
                : URL(string: "https://www.2embed.cc/embed/\(id)")
        }
    }

    static func buildURL(
        provider: EmbedProviderID,
        item: CinemaPlaybackItem,
        accentColor: Color,
        secondaryColor: Color,
        autoPlay: Bool = true,
        startAtSeconds: Double? = nil,
        embedWaveServer: EmbedWaveServer = .nxsha,
        vidSrcShMirrorIndex: Int = 0
    ) -> URL? {
        let accent = hexString(from: accentColor)
        return buildURL(
            provider: provider,
            item: item,
            options: EmbedURLOptions(
                autoPlay: autoPlay, startAtSeconds: startAtSeconds,
                accentHex: accent, secondaryHex: hexString(from: secondaryColor), iconHex: accent,
                embedWaveServer: embedWaveServer, vidSrcShMirrorIndex: vidSrcShMirrorIndex
            )
        )
    }

    private static func positiveTmdb(_ item: CinemaPlaybackItem) -> String? {
        guard let tmdb = item.tmdbId, tmdb > 0 else { return nil }
        return String(tmdb)
    }

    private static func cleanImdb(_ item: CinemaPlaybackItem) -> String? {
        guard let raw = item.imdbId?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        return raw
    }

    private static func mediaId(_ item: CinemaPlaybackItem) -> String? {
        positiveTmdb(item) ?? cleanImdb(item)
    }

    private static func makeURL(host: String, path: String, query: [URLQueryItem]?) -> URL? {
        var comps = URLComponents()
        comps.scheme = "https"
        comps.host = host
        comps.path = path
        comps.queryItems = query
        return comps.url
    }
}

// MARK: - VidFast Availability Pre-Check Service (5-Min Cache, 5s Timeout, Non-Blocking)

actor VidFastAvailabilityService {
    static let shared = VidFastAvailabilityService()

    private var cache: [String: (available: Bool, expiry: Date)] = [:]
    private let cacheTTL: TimeInterval = 300
    private let timeoutSeconds: TimeInterval = 5

    func checkMovie(tmdbId: Int) async -> Bool? {
        guard tmdbId > 0 else { return nil }
        return await performCheck(cacheKey: "movie:\(tmdbId)", urlString: "https://api.vidfast.vc/v1/availability/movie/\(tmdbId)")
    }

    func checkTv(tmdbId: Int, season: Int, episode: Int) async -> Bool? {
        guard tmdbId > 0 else { return nil }
        let s = max(1, season), e = max(1, episode)
        return await performCheck(cacheKey: "tv:\(tmdbId):\(s):\(e)", urlString: "https://api.vidfast.vc/v1/availability/tv/\(tmdbId)/\(s)/\(e)")
    }

    func checkAvailability(for item: CinemaPlaybackItem) async -> Bool? {
        guard let tmdbId = item.tmdbId, tmdbId > 0 else { return nil }
        return item.mediaType == .movie
            ? await checkMovie(tmdbId: tmdbId)
            : await checkTv(tmdbId: tmdbId, season: item.season, episode: item.episode)
    }

    private func performCheck(cacheKey: String, urlString: String) async -> Bool? {
        let now = Date()
        if let hit = cache[cacheKey], hit.expiry > now { return hit.available }
        guard let url = URL(string: urlString) else { return nil }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeoutSeconds)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { return nil }
            if http.statusCode == 404 {
                cache[cacheKey] = (false, now.addingTimeInterval(cacheTTL))
                return false
            }
            guard (200...299).contains(http.statusCode) else { return nil }
            let parsed = parseAvailability(from: data) ?? true
            cache[cacheKey] = (parsed, now.addingTimeInterval(cacheTTL))
            return parsed
        } catch {
            return nil
        }
    }

    private func parseAvailability(from data: Data) -> Bool? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        for key in ["available", "isAvailable", "exists"] {
            if let flag = json[key] as? Bool { return flag }
        }
        if let nested = json["data"] as? [String: Any] {
            if let flag = (nested["available"] as? Bool) ?? (nested["isAvailable"] as? Bool) { return flag }
        }
        if let status = (json["status"] as? String)?.lowercased() {
            if status == "available" || status == "ok" { return true }
            if status == "unavailable" || status == "not_found" { return false }
        }
        return nil
    }
}
