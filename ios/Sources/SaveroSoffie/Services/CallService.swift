import Foundation
import Supabase

// MARK: - Phase 3B Real-Time Call Signaling & LiveKit Token Service

struct CallSessionRecord: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let roomName: String
    let callerProfile: String
    let calleeProfile: String
    var isVideo: Bool
    var status: String // "ringing" | "active" | "ended" | "missed" | "declined"
    var mimoJoined: Bool
    let startedAt: String
    var answeredAt: String?
    var endedAt: String?
    var updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case id
        case roomName = "room_name"
        case callerProfile = "caller_profile"
        case calleeProfile = "callee_profile"
        case isVideo = "is_video"
        case status
        case mimoJoined = "mimo_joined"
        case startedAt = "started_at"
        case answeredAt = "answered_at"
        case endedAt = "ended_at"
        case updatedAt = "updated_at"
    }
}

struct LiveKitTokenResponse: Decodable, Sendable {
    let ok: Bool?
    let token: String?
    let url: String?
    let roomName: String?
    let identity: String?
    let expiresIn: Int?
    let error: String?
}

private struct LiveKitTokenRequest: Encodable, Sendable {
    let roomName: String
    let profile: String
    let displayName: String
}

private struct CallSessionInsert: Encodable, Sendable {
    let room_name: String
    let caller_profile: String
    let callee_profile: String
    let is_video: Bool
    let status: String
    let mimo_joined: Bool
}

private struct CallSessionUpdate: Encodable, Sendable {
    var status: String?
    var is_video: Bool?
    var mimo_joined: Bool?
    var answered_at: String?
    var ended_at: String?
    let updated_at: String
}

actor CallService {
    static let shared = CallService()

    func fetchLiveKitToken(
        roomName: String,
        profile: CoupleProfile,
        displayName: String
    ) async throws -> LiveKitTokenResponse {
        let decoded: LiveKitTokenResponse = try await EdgeFunctionClient.shared.post(
            slug: "livekit-token",
            body: LiveKitTokenRequest(
                roomName: roomName,
                profile: profile.rawValue,
                displayName: displayName
            ),
            timeout: 15,
            errorDomain: "CallService"
        )
        guard let token = decoded.token, !token.isEmpty,
              let url = decoded.url, !url.isEmpty else {
            let msg = decoded.error ?? "Gagal mengambil token LiveKit."
            throw NSError(domain: "CallService", code: 500, userInfo: [NSLocalizedDescriptionKey: msg])
        }
        return decoded
    }

    func createCallSession(
        caller: CoupleProfile,
        callerDisplayName: String,
        isVideo: Bool
    ) async throws -> CallSessionRecord {
        guard let client = SupabaseService.shared.client else { throw ServiceError.notConfigured }

        // End any stale open sessions before creating a fresh call room
        let nowIso = ISO8601Cache.nowString()
        _ = try? await client
            .from("call_sessions")
            .update(CallSessionUpdate(status: "ended", ended_at: nowIso, updated_at: nowIso))
            .in("status", values: ["ringing", "active"])
            .execute()

        let roomName = "ss-call-\(UUID().uuidString.prefix(8).lowercased())"
        let insert = CallSessionInsert(
            room_name: roomName,
            caller_profile: caller.rawValue,
            callee_profile: caller.partner.rawValue,
            is_video: isVideo,
            status: "ringing",
            mimo_joined: false
        )

        let created: CallSessionRecord = try await client
            .from("call_sessions")
            .insert(insert)
            .select()
            .single()
            .execute()
            .value

        // Trigger urgent Lock Screen ring push via Bark (with saverosoffie://call deep link)
        Task {
            await PushNotifyService.shared.notifyPartner(
                sender: caller,
                title: callerDisplayName,
                subtitle: isVideo
                    ? AppStrings.t("Video Call Masuk", en: "Incoming Video Call")
                    : AppStrings.t("Telepon Suara Masuk", en: "Incoming Voice Call"),
                body: AppStrings.t(
                    "Ketuk untuk langsung mengangkat panggilan \(callerDisplayName).",
                    en: "Tap to answer \(callerDisplayName)'s call."
                ),
                deepLink: "saverosoffie://call?session=\(created.id.uuidString)&peer=partner&video=\(isVideo ? "1" : "0")",
                group: "SaveroSoffie-Call",
                level: "critical",
                isCall: true
            )
        }

        return created
    }

    func fetchSession(id: UUID) async -> CallSessionRecord? {
        guard let client = SupabaseService.shared.client else { return nil }
        return try? await client
            .from("call_sessions")
            .select()
            .eq("id", value: id.uuidString)
            .maybeSingle()
            .execute()
            .value
    }

    func fetchLatestOpenSession() async -> CallSessionRecord? {
        guard let client = SupabaseService.shared.client else { return nil }
        let rows: [CallSessionRecord] = (try? await client
            .from("call_sessions")
            .select()
            .in("status", values: ["ringing", "active"])
            .order("started_at", ascending: false)
            .limit(1)
            .execute()
            .value) ?? []
        guard let latest = rows.first else { return nil }

        // Ignore stale unanswered ringing sessions older than 90 seconds
        if let started = ISO8601Cache.date(from: latest.startedAt) {
            let age = Date().timeIntervalSince(started)
            if latest.status == "ringing" && age > 90 {
                await updateSession(id: latest.id, status: "missed")
                return nil
            }
            if latest.status == "active" && age > 6 * 3600 {
                await updateSession(id: latest.id, status: "ended")
                return nil
            }
        }
        return latest
    }

    func updateSession(
        id: UUID,
        status: String? = nil,
        isVideo: Bool? = nil,
        mimoJoined: Bool? = nil
    ) async {
        guard let client = SupabaseService.shared.client else { return }
        let nowIso = ISO8601Cache.nowString()
        let answered = (status == "active") ? nowIso : nil
        let ended = (status == "ended" || status == "declined" || status == "missed") ? nowIso : nil
        let payload = CallSessionUpdate(
            status: status,
            is_video: isVideo,
            mimo_joined: mimoJoined,
            answered_at: answered,
            ended_at: ended,
            updated_at: nowIso
        )
        _ = try? await client
            .from("call_sessions")
            .update(payload)
            .eq("id", value: id.uuidString)
            .execute()
    }

    func fetchCallHistory(limit: Int = 50) async -> [CallSessionRecord] {
        guard let client = SupabaseService.shared.client else { return [] }
        return (try? await client
            .from("call_sessions")
            .select()
            .order("started_at", ascending: false)
            .limit(limit)
            .execute()
            .value) ?? []
    }
}
