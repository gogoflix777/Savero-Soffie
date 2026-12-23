import Foundation

/// Salin file ini menjadi `LocalSecrets.swift` (sudah masuk .gitignore) lalu isi kredensial Supabase Anda.
enum LocalSecretsExample {
    static let supabaseURL = "https://your-project-ref.supabase.co"
    static let supabaseAnonKey = "your-supabase-publishable-or-anon-key"
    static let tmdbApiKey = "your-tmdb-api-key"
    static let stbControlCenterURL = ""
}
