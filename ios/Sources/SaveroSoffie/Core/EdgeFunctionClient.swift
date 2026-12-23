import Foundation

// MARK: - Centralized Supabase Edge Function HTTP Client

private struct EdgeErrorEnvelope: Decodable, Sendable {
    let error: String?
}

actor EdgeFunctionClient {
    static let shared = EdgeFunctionClient()

    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.default
        config.waitsForConnectivity = false
        self.session = URLSession(configuration: config)
    }

    func post<RequestBody: Encodable & Sendable, ResponseBody: Decodable & Sendable>(
        slug: String,
        body: RequestBody,
        timeout: TimeInterval = 20,
        errorDomain: String = "EdgeFunctionClient"
    ) async throws -> ResponseBody {
        let (data, http) = try await postRaw(slug: slug, body: body, timeout: timeout)
        if !(200..<300).contains(http.statusCode) {
            if let envelope = try? JSONDecoder().decode(EdgeErrorEnvelope.self, from: data),
               let msg = envelope.error, !msg.isEmpty {
                throw NSError(
                    domain: errorDomain,
                    code: http.statusCode,
                    userInfo: [NSLocalizedDescriptionKey: msg]
                )
            }
            throw ServiceError.invalidResponse
        }
        return try JSONDecoder().decode(ResponseBody.self, from: data)
    }

    func postRaw<RequestBody: Encodable & Sendable>(
        slug: String,
        body: RequestBody,
        timeout: TimeInterval = 20
    ) async throws -> (Data, HTTPURLResponse) {
        guard let baseURL = AppConfig.supabaseURL else { throw ServiceError.notConfigured }
        guard let sessionInfo = await SupabaseService.shared.currentSession() else {
            throw ServiceError.unauthenticated
        }

        let endpoint = baseURL.appendingPathComponent("functions/v1/\(slug)")
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.timeoutInterval = timeout
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(sessionInfo.accessToken)", forHTTPHeaderField: "Authorization")
        req.setValue(AppConfig.supabaseAnonKey, forHTTPHeaderField: "apikey")
        req.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw ServiceError.invalidResponse
        }
        return (data, http)
    }

    func postSSE<RequestBody: Encodable & Sendable>(
        slug: String,
        body: RequestBody,
        timeout: TimeInterval = 55,
        errorDomain: String = "EdgeFunctionClient",
        onEvent: @escaping @Sendable (String, Data) async -> Void
    ) async throws {
        guard let baseURL = AppConfig.supabaseURL else { throw ServiceError.notConfigured }
        guard let sessionInfo = await SupabaseService.shared.currentSession() else {
            throw ServiceError.unauthenticated
        }

        let endpoint = baseURL.appendingPathComponent("functions/v1/\(slug)")
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.timeoutInterval = timeout
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        req.setValue("Bearer \(sessionInfo.accessToken)", forHTTPHeaderField: "Authorization")
        req.setValue(AppConfig.supabaseAnonKey, forHTTPHeaderField: "apikey")
        req.httpBody = try JSONEncoder().encode(body)

        let (bytes, response) = try await session.bytes(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw ServiceError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            var collected = Data()
            for try await b in bytes {
                collected.append(b)
                if collected.count > 4096 { break }
            }
            if let envelope = try? JSONDecoder().decode(EdgeErrorEnvelope.self, from: collected),
               let msg = envelope.error, !msg.isEmpty {
                throw NSError(domain: errorDomain, code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: msg])
            }
            throw ServiceError.invalidResponse
        }

        var currentEvent = "message"
        for try await rawLine in bytes.lines {
            if rawLine.hasPrefix("event:") {
                currentEvent = String(rawLine.dropFirst(6)).trimmingCharacters(in: .whitespaces)
            } else if rawLine.hasPrefix("data:") {
                let payloadStr = String(rawLine.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                if let data = payloadStr.data(using: .utf8) {
                    await onEvent(currentEvent, data)
                }
                currentEvent = "message"
            }
        }
    }
}
