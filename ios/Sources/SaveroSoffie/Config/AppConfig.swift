import Foundation

enum AppConfig {
    static var supabaseURL: URL? {
        let raw = LocalSecrets.supabaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        return URL(string: raw)
    }

    static var supabaseAnonKey: String {
        LocalSecrets.supabaseAnonKey.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static var tmdbApiKey: String {
        LocalSecrets.tmdbApiKey.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static var stbControlCenterURL: URL? {
        let raw = LocalSecrets.stbControlCenterURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        return URL(string: raw)
    }

    static var isSupabaseConfigured: Bool {
        supabaseURL != nil && !supabaseAnonKey.isEmpty
    }

    static let oauthRedirectURL = URL(string: "saverosoffie://auth-callback")!
}
