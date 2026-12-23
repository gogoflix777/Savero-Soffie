import Foundation

// MARK: - Phase 2 Mimo AI Service (Gemini 2.5 Agent, Multi-Format Soffie Schedule Import, Hermes Dreaming & Flo Sync)

struct MimoAttachmentPayload: Encodable, Sendable {
    let kind: String          // "image" | "pdf" | "excel" | "csv" | "docx" | "text"
    let mimeType: String?
    let fileName: String?
    let base64Data: String?
    let storagePath: String?
    let textContent: String?
}

private struct MimoAgentRequest: Encodable, Sendable {
    let threadId: String
    let senderProfile: String
    let partnerDisplayName: String
    let prompt: String
    let locale: String
    let attachment: MimoAttachmentPayload?
    let forceScheduleImport: Bool
    let skipPersist: Bool
    let voiceCall: Bool
    let stream: Bool
    let enableReminders: Bool
    let reminderLeadMinutes: Int?
}

enum MimoStreamEvent: Sendable {
    case delta(String)
    case status(String)
    case reset
    case done(MimoAgentResponse)
    case error(String)
}

private struct MimoStreamDeltaPayload: Decodable, Sendable {
    let text: String?
}

private struct MimoStreamStatusPayload: Decodable, Sendable {
    let label: String?
}

private struct MimoStreamErrorPayload: Decodable, Sendable {
    let error: String?
}

private struct MimoBriefingRequest: Encodable, Sendable {
    let targetProfile: String
    let force: Bool
    let sendPush: Bool
}

struct MimoBriefingResponse: Decodable, Sendable {
    let ok: Bool?
    let skipped: Bool?
    let reason: String?
    let dateYMD: String?
    let error: String?
}

struct MimoAgentResponse: Decodable, Sendable {
    let ok: Bool?
    let model: String?
    let reply: String?
    let thoughtSummary: String?
    let card: ChatRichCard?
    let toolsUsed: [String]?
    let shiftsImportedCount: Int?
    let tokenUsage: MimoTokenUsageRecord?
    let message: ChatMessageRecord?
    let error: String?

    enum CodingKeys: String, CodingKey {
        case ok, model, reply, thoughtSummary, card, toolsUsed, tokenUsage, message, error
        case shiftsImported
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = try c.decodeIfPresent(Bool.self, forKey: .ok)
        model = try c.decodeIfPresent(String.self, forKey: .model)
        reply = try c.decodeIfPresent(String.self, forKey: .reply)
        thoughtSummary = try c.decodeIfPresent(String.self, forKey: .thoughtSummary)
        card = try c.decodeIfPresent(ChatRichCard.self, forKey: .card)
        toolsUsed = try c.decodeIfPresent([String].self, forKey: .toolsUsed)
        tokenUsage = try c.decodeIfPresent(MimoTokenUsageRecord.self, forKey: .tokenUsage)
        message = try c.decodeIfPresent(ChatMessageRecord.self, forKey: .message)
        error = try c.decodeIfPresent(String.self, forKey: .error)
        if let arr = try? c.decodeIfPresent([ImportedShiftStub].self, forKey: .shiftsImported) {
            shiftsImportedCount = arr.count
        } else {
            shiftsImportedCount = nil
        }
    }

    private struct ImportedShiftStub: Decodable {
        let shift_date: String?
    }
}

private struct MimoDreamRequest: Encodable, Sendable {
    let force: Bool
}

struct MimoDreamResponse: Decodable, Sendable {
    let ok: Bool?
    let skippedLLM: Bool?
    let messagesProcessed: Int?
    let photoStoriesWritten: Int?
    let summary: String?
    let frozenCoreMd: String?
    let error: String?
}

private struct FloTokenRequest: Encodable, Sendable {
    let action: String
    let label: String
}

struct FloSyncTokenResponse: Decodable, Sendable {
    let ok: Bool?
    let token: String?
    let webhookUrl: String?
    let headerName: String?
    let error: String?
}

private struct OtwContextRequest: Encodable, Sendable {
    let action: String
    let threadId: String
    let senderProfile: String
    let partnerDisplayName: String
    let prompt: String
    let pendingOtwContext: String?
    let senderLat: Double?
    let senderLng: Double?
    let senderSpeedMps: Double?
}

struct OtwContextResolution: Decodable, Sendable {
    let ok: Bool?
    let status: String // "not_travel" | "resolved" | "needs_clarification"
    let destinationLabel: String?
    let lat: Double?
    let lng: Double?
    let address: String?
    let questionText: String?
    let suggestedChoices: [String]?
}

private struct VenueDetailRequest: Encodable, Sendable {
    let action: String
    let venueLat: Double
    let venueLng: Double
}

struct VenueDetailResolution: Decodable, Sendable {
    let ok: Bool?
    let title: String?
    let category: String?
    let address: String?
    let mapUrl: String?
    let source: String?
}

private struct FloHistoryExtractRequest: Encodable, Sendable {
    let action: String
    let prompt: String
    let attachment: MimoAttachmentPayload?
}

struct FloHistoryExtractResponse: Decodable, Sendable {
    let ok: Bool?
    let cycles: [ExtractedFloCycleEntry]?
    let note: String?
    let error: String?
}

actor MimoService {
    static let shared = MimoService()

    func askMimo(
        threadId: String,
        senderProfile: CoupleProfile,
        partnerDisplayName: String,
        prompt: String,
        attachment: MimoAttachmentPayload? = nil,
        forceScheduleImport: Bool = false,
        skipPersist: Bool = false,
        voiceCall: Bool = false,
        enableReminders: Bool = true,
        reminderLeadMinutes: Int? = 60
    ) async throws -> MimoAgentResponse {
        let payload = MimoAgentRequest(
            threadId: threadId,
            senderProfile: senderProfile.rawValue,
            partnerDisplayName: partnerDisplayName,
            prompt: prompt,
            locale: AppStrings.localeTag,
            attachment: attachment,
            forceScheduleImport: forceScheduleImport,
            skipPersist: skipPersist,
            voiceCall: voiceCall,
            stream: false,
            enableReminders: enableReminders,
            reminderLeadMinutes: reminderLeadMinutes
        )
        return try await EdgeFunctionClient.shared.post(
            slug: "mimo-agent",
            body: payload,
            timeout: 55,
            errorDomain: "MimoService"
        )
    }

    func streamAskMimo(
        threadId: String,
        senderProfile: CoupleProfile,
        partnerDisplayName: String,
        prompt: String,
        attachment: MimoAttachmentPayload? = nil,
        forceScheduleImport: Bool = false,
        skipPersist: Bool = false,
        enableReminders: Bool = true,
        reminderLeadMinutes: Int? = 60,
        onEvent: @escaping @Sendable (MimoStreamEvent) async -> Void
    ) async throws {
        let payload = MimoAgentRequest(
            threadId: threadId,
            senderProfile: senderProfile.rawValue,
            partnerDisplayName: partnerDisplayName,
            prompt: prompt,
            locale: AppStrings.localeTag,
            attachment: attachment,
            forceScheduleImport: forceScheduleImport,
            skipPersist: skipPersist,
            voiceCall: false,
            stream: true,
            enableReminders: enableReminders,
            reminderLeadMinutes: reminderLeadMinutes
        )

        try await EdgeFunctionClient.shared.postSSE(
            slug: "mimo-agent",
            body: payload,
            timeout: 55,
            errorDomain: "MimoService"
        ) { eventName, data in
            switch eventName {
            case "delta":
                if let p = try? JSONDecoder().decode(MimoStreamDeltaPayload.self, from: data),
                   let t = p.text, !t.isEmpty {
                    await onEvent(.delta(t))
                }
            case "status":
                if let p = try? JSONDecoder().decode(MimoStreamStatusPayload.self, from: data),
                   let lbl = p.label, !lbl.isEmpty {
                    await onEvent(.status(lbl))
                }
            case "reset":
                await onEvent(.reset)
            case "done":
                if let res = try? JSONDecoder().decode(MimoAgentResponse.self, from: data) {
                    await onEvent(.done(res))
                }
            case "error":
                let msg = (try? JSONDecoder().decode(MimoStreamErrorPayload.self, from: data))?.error ?? "Koneksi Mimo terputus."
                await onEvent(.error(msg))
            default:
                break
            }
        }
    }

    func triggerMorningBriefing(
        for profile: CoupleProfile,
        force: Bool = true,
        sendPush: Bool = false
    ) async throws -> MimoBriefingResponse {
        try await EdgeFunctionClient.shared.post(
            slug: "mimo-briefing",
            body: MimoBriefingRequest(
                targetProfile: profile.rawValue,
                force: force,
                sendPush: sendPush
            ),
            timeout: 25,
            errorDomain: "MimoBriefing"
        )
    }

    func runDreaming(force: Bool = false) async throws -> MimoDreamResponse {
        try await EdgeFunctionClient.shared.post(
            slug: "mimo-dream",
            body: MimoDreamRequest(force: force),
            timeout: 35,
            errorDomain: "MimoService"
        )
    }

    func createFloSyncToken(label: String = "Soffie iPhone Shortcuts") async throws -> FloSyncTokenResponse {
        try await EdgeFunctionClient.shared.post(
            slug: "flo-shortcut-sync",
            body: FloTokenRequest(action: "create_token", label: label),
            timeout: 20,
            errorDomain: "MimoService"
        )
    }

    func resolveOtwContext(
        threadId: String,
        senderProfile: CoupleProfile,
        partnerDisplayName: String,
        messageText: String,
        pendingOtwContext: String?,
        senderLat: Double?,
        senderLng: Double?,
        senderSpeedMps: Double?
    ) async throws -> OtwContextResolution {
        let payload = OtwContextRequest(
            action: "resolve_otw_context",
            threadId: threadId,
            senderProfile: senderProfile.rawValue,
            partnerDisplayName: partnerDisplayName,
            prompt: messageText,
            pendingOtwContext: pendingOtwContext,
            senderLat: senderLat,
            senderLng: senderLng,
            senderSpeedMps: senderSpeedMps
        )
        return try await EdgeFunctionClient.shared.post(
            slug: "mimo-agent",
            body: payload,
            timeout: 18,
            errorDomain: "MimoService"
        )
    }

    func resolveVenueDetail(lat: Double, lng: Double) async throws -> VenueDetailResolution {
        try await EdgeFunctionClient.shared.post(
            slug: "mimo-agent",
            body: VenueDetailRequest(action: "resolve_venue_detail", venueLat: lat, venueLng: lng),
            timeout: 12,
            errorDomain: "MimoService"
        )
    }

    func extractFloCycleHistory(
        prompt: String = "",
        attachment: MimoAttachmentPayload? = nil
    ) async throws -> FloHistoryExtractResponse {
        try await EdgeFunctionClient.shared.post(
            slug: "mimo-agent",
            body: FloHistoryExtractRequest(
                action: "extract_flo_history",
                prompt: prompt,
                attachment: attachment
            ),
            timeout: 45,
            errorDomain: "MimoService"
        )
    }
}
