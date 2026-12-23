import Foundation
import Supabase

// MARK: - Phase 3A Free Instant Push Bridge (Bark App Store APNs + Optional AES Encryption + saverosoffie:// Deep Links)

struct PushEndpointRecord: Codable, Sendable {
    let profile: String
    var barkDeviceKey: String
    var barkServerUrl: String
    var barkAesKey: String?
    var enabled: Bool
    var briefingEnabled: Bool?
    var updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case profile
        case barkDeviceKey = "bark_device_key"
        case barkServerUrl = "bark_server_url"
        case barkAesKey = "bark_aes_key"
        case enabled
        case briefingEnabled = "briefing_enabled"
        case updatedAt = "updated_at"
    }
}

private struct PushBriefingToggleUpdate: Encodable, Sendable {
    let briefing_enabled: Bool
    let updated_at: String
}

private struct PushEndpointUpsert: Encodable, Sendable {
    let profile: String
    let bark_device_key: String
    let bark_server_url: String
    let bark_aes_key: String?
    let enabled: Bool
    let updated_at: String
}

private struct PushNotifyPayload: Encodable, Sendable {
    let action: String
    let senderProfile: String
    let targetProfile: String?
    let title: String?
    let subtitle: String?
    let body: String?
    let deepLink: String?
    let group: String?
    let level: String?
    let isCall: Bool?
    let placeLabel: String?
}

struct PushNotifyResponse: Decodable, Sendable {
    let ok: Bool?
    let skipped: Bool?
    let reason: String?
    let encrypted: Bool?
    let error: String?
}

actor PushNotifyService {
    static let shared = PushNotifyService()

    /// Accepts a raw Bark key ("AbCdEf12345"), a full URL ("https://api.day.app/AbCdEf12345/Test"),
    /// or even a copied Bark Usage Example command ("curl -X GET 'https://api.day.app/AbCdEf12345/title/body'").
    static func parseBarkInput(_ rawInput: String, fallbackServer: String = "https://api.day.app") -> (server: String, key: String) {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return (fallbackServer, "") }
        if let regex = try? NSRegularExpression(pattern: #"https?://[^\s'""]+"#),
           let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
           let range = Range(match.range, in: trimmed),
           let url = URL(string: String(trimmed[range])),
           let scheme = url.scheme,
           let host = url.host {
            var server = "\(scheme)://\(host)"
            if let port = url.port { server += ":\(port)" }
            let pathParts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
            let key = pathParts.first ?? ""
            return (server, key)
        }
        return (fallbackServer, trimmed.replacingOccurrences(of: "/", with: ""))
    }

    func loadEndpoint(for profile: CoupleProfile) async -> PushEndpointRecord? {
        guard let client = SupabaseService.shared.client else { return nil }
        return try? await client
            .from("push_endpoints")
            .select("profile,bark_device_key,bark_server_url,bark_aes_key,enabled,briefing_enabled,updated_at")
            .eq("profile", value: profile.rawValue)
            .maybeSingle()
            .execute()
            .value
    }

    func setBriefingEnabled(profile: CoupleProfile, enabled: Bool) async {
        guard let client = SupabaseService.shared.client else { return }
        let payload = PushBriefingToggleUpdate(briefing_enabled: enabled, updated_at: ISO8601Cache.nowString())
        _ = try? await client
            .from("push_endpoints")
            .update(payload)
            .eq("profile", value: profile.rawValue)
            .execute()
    }

    func saveEndpoint(
        profile: CoupleProfile,
        rawKeyOrUrl: String,
        aesKey: String?,
        enabled: Bool
    ) async throws -> PushEndpointRecord {
        guard let client = SupabaseService.shared.client else {
            throw ServiceError.notConfigured
        }
        let parsed = Self.parseBarkInput(rawKeyOrUrl)
        let cleanAes = aesKey?.trimmingCharacters(in: .whitespacesAndNewlines)
        let row = PushEndpointUpsert(
            profile: profile.rawValue,
            bark_device_key: parsed.key,
            bark_server_url: parsed.server,
            bark_aes_key: (cleanAes?.isEmpty == false) ? cleanAes : nil,
            enabled: enabled,
            updated_at: ISO8601Cache.nowString()
        )
        return try await client
            .from("push_endpoints")
            .upsert(row, onConflict: "profile")
            .select("profile,bark_device_key,bark_server_url,bark_aes_key,enabled,briefing_enabled,updated_at")
            .single()
            .execute()
            .value
    }

    func notifyPartner(
        sender: CoupleProfile,
        title: String,
        subtitle: String? = nil,
        body: String,
        deepLink: String = "saverosoffie://chat?thread=partner",
        group: String = "SaveroSoffie-Chat",
        level: String = "active",
        isCall: Bool = false
    ) async {
        _ = try? await invoke(PushNotifyPayload(
            action: "notify_partner",
            senderProfile: sender.rawValue,
            targetProfile: sender.partner.rawValue,
            title: title,
            subtitle: subtitle,
            body: body,
            deepLink: deepLink,
            group: group,
            level: level,
            isCall: isCall,
            placeLabel: nil
        ))
    }

    func notifySafeArrival(sender: CoupleProfile, placeLabel: String) async {
        _ = try? await invoke(PushNotifyPayload(
            action: "arrival_safe",
            senderProfile: sender.rawValue,
            targetProfile: sender.partner.rawValue,
            title: "\(sender.rawValue) sampai",
            subtitle: placeLabel,
            body: "Tiba di \(placeLabel)",
            deepLink: "saverosoffie://map",
            group: "SaveroSoffie-Map",
            level: "timeSensitive",
            isCall: false,
            placeLabel: placeLabel
        ))
    }

    func notifyLocationWatchTriggered(sender: CoupleProfile, isDeparture: Bool, placeLabel: String) async {
        let title = isDeparture
            ? "\(sender.rawValue) berangkat"
            : "\(sender.rawValue) sudah sampai"
        let body = isDeparture
            ? "\(sender.rawValue) baru saja meninggalkan \(placeLabel)"
            : "\(sender.rawValue) baru saja tiba di \(placeLabel)"
        await notifyPartner(
            sender: sender,
            title: title,
            body: body,
            deepLink: "saverosoffie://map",
            group: "SaveroSoffie-Map",
            level: "timeSensitive"
        )
    }

    func notifyLowBattery(sender: CoupleProfile, batteryPct: Int, areaLabel: String) async {
        await notifyPartner(
            sender: sender,
            title: "\(sender.rawValue) · Baterai \(batteryPct)%",
            body: "Baterai hampir habis — lokasi terakhir di \(areaLabel)",
            deepLink: "saverosoffie://map",
            group: "SaveroSoffie-Map",
            level: "active"
        )
    }

    func sendTestSelf(profile: CoupleProfile) async throws -> PushNotifyResponse {
        return try await invoke(PushNotifyPayload(
            action: "test_self",
            senderProfile: profile.rawValue,
            targetProfile: profile.rawValue,
            title: "Savero & Soffie",
            subtitle: "Notifikasi aktif",
            body: "Terhubung untuk \(profile.rawValue)",
            deepLink: "saverosoffie://chat?thread=partner",
            group: "SaveroSoffie-Test",
            level: "timeSensitive",
            isCall: false,
            placeLabel: nil
        ))
    }

    private func invoke(_ payload: PushNotifyPayload) async throws -> PushNotifyResponse {
        try await EdgeFunctionClient.shared.post(
            slug: "push-notify",
            body: payload,
            timeout: 12,
            errorDomain: "PushNotifyService"
        )
    }
}
