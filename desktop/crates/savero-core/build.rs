//! Ensures Cargo invalidates cached artifacts whenever CI release env vars change.

fn main() {
    for key in [
        "SAVERO_APP_VERSION",
        "SAVERO_GITHUB_REPO",
        "SAVERO_SUPABASE_URL",
        "SAVERO_SUPABASE_ANON_KEY",
        "SAVERO_TMDB_API_KEY",
    ] {
        println!("cargo:rerun-if-env-changed={key}");
    }
}
