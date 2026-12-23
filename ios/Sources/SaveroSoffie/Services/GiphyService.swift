import Foundation

// MARK: - GIPHY Sticker Search via Secure Supabase Edge Function (Zero Client API Key, Zero DB Storage)

private struct GiphySearchRequest: Encodable, Sendable {
    let q: String
    let limit: Int
}

private struct GiphySearchResponse: Decodable, Sendable {
    let items: [GiphyStickerItem]
}

actor GiphyService {
    static let shared = GiphyService()

    func fetchStickers(query: String = "", limit: Int = 18) async throws -> [GiphyStickerItem] {
        let decoded: GiphySearchResponse = try await EdgeFunctionClient.shared.post(
            slug: "giphy-search",
            body: GiphySearchRequest(q: query, limit: limit),
            timeout: 15,
            errorDomain: "GiphyService"
        )
        return decoded.items
    }
}
