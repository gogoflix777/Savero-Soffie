use std::collections::HashMap;
use std::path::PathBuf;

/// Runtime configuration resolved with strict zero-hardcoded-secrets discipline.
///
/// Resolution priority:
/// 1. Compile-time environment variables injected by GitHub Actions CI (`SAVERO_*`).
/// 2. Runtime OS environment variables (`SAVERO_*` or `VITE_*`).
/// 3. Local `.env` file (`desktop/.env.local` or workspace root `.env`) for local dev only.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AppConfig {
    pub app_version: String,
    pub github_repo: String,
    pub supabase_url: String,
    pub supabase_anon_key: String,
    pub tmdb_api_key: String,
}

impl AppConfig {
    /// Load configuration without ever embedding secrets in tracked source files.
    #[must_use]
    pub fn load() -> Self {
        let dotenv = load_local_dotenv_map();

        let app_version = option_env!("SAVERO_APP_VERSION")
            .filter(|s| !s.trim().is_empty())
            .unwrap_or(env!("CARGO_PKG_VERSION"))
            .trim()
            .to_owned();

        let github_repo = option_env!("SAVERO_GITHUB_REPO")
            .filter(|s| !s.trim().is_empty())
            .unwrap_or("gogoflix777/Savero-Soffie")
            .trim()
            .to_owned();

        let supabase_url = resolve_secret(
            option_env!("SAVERO_SUPABASE_URL"),
            &["SAVERO_SUPABASE_URL", "VITE_SUPABASE_URL"],
            &dotenv,
        )
        .trim_end_matches('/')
        .to_owned();

        let supabase_anon_key = resolve_secret(
            option_env!("SAVERO_SUPABASE_ANON_KEY"),
            &["SAVERO_SUPABASE_ANON_KEY", "VITE_SUPABASE_ANON_KEY"],
            &dotenv,
        );

        let tmdb_api_key = resolve_secret(
            option_env!("SAVERO_TMDB_API_KEY"),
            &["SAVERO_TMDB_API_KEY", "VITE_TMDB_API_KEY"],
            &dotenv,
        );

        Self {
            app_version,
            github_repo,
            supabase_url,
            supabase_anon_key,
            tmdb_api_key,
        }
    }

    #[must_use]
    pub fn is_supabase_configured(&self) -> bool {
        self.supabase_url.starts_with("https://") && !self.supabase_anon_key.is_empty()
    }

    #[must_use]
    pub fn is_tmdb_configured(&self) -> bool {
        !self.tmdb_api_key.is_empty()
    }

    /// Public GitHub Releases `latest.json` endpoint for zero-token auto-updates.
    #[must_use]
    pub fn update_manifest_url(&self) -> String {
        format!(
            "https://github.com/{}/releases/latest/download/latest.json",
            self.github_repo
        )
    }

    /// Fallback GitHub REST API latest release endpoint.
    #[must_use]
    pub fn github_latest_release_api(&self) -> String {
        format!(
            "https://api.github.com/repos/{}/releases/latest",
            self.github_repo
        )
    }

    /// Realtime Phoenix WebSocket URL derived from `supabase_url`.
    #[must_use]
    pub fn realtime_ws_url(&self) -> String {
        let ws_base = self
            .supabase_url
            .replacen("https://", "wss://", 1)
            .replacen("http://", "ws://", 1);
        format!(
            "{ws_base}/realtime/v1/websocket?apikey={}&vsn=1.0.0",
            urlencoding::encode(&self.supabase_anon_key)
        )
    }
}

fn clean_secret_value(raw: &str) -> String {
    raw.trim()
        .trim_matches('"')
        .trim_matches('\'')
        .trim()
        .to_owned()
}

fn resolve_secret(
    compile_time: Option<&'static str>,
    env_keys: &[&str],
    dotenv: &HashMap<String, String>,
) -> String {
    if let Some(val) = compile_time {
        let cleaned = clean_secret_value(val);
        if !cleaned.is_empty() {
            return cleaned;
        }
    }
    for key in env_keys {
        if let Ok(val) = std::env::var(key) {
            let cleaned = clean_secret_value(&val);
            if !cleaned.is_empty() {
                return cleaned;
            }
        }
    }
    for key in env_keys {
        if let Some(val) = dotenv.get(*key) {
            let cleaned = clean_secret_value(val);
            if !cleaned.is_empty() {
                return cleaned;
            }
        }
    }
    String::new()
}

fn load_local_dotenv_map() -> HashMap<String, String> {
    let mut map = HashMap::new();
    let mut candidates: Vec<PathBuf> = Vec::with_capacity(6);
    if let Ok(cwd) = std::env::current_dir() {
        candidates.push(cwd.join(".env.local"));
        candidates.push(cwd.join(".env"));
        if let Some(parent) = cwd.parent() {
            candidates.push(parent.join(".env"));
            if let Some(grand) = parent.parent() {
                candidates.push(grand.join(".env"));
            }
        }
    }
    if let Ok(exe) = std::env::current_exe()
        && let Some(dir) = exe.parent()
    {
        candidates.push(dir.join(".env.local"));
        candidates.push(dir.join(".env"));
    }

    for path in candidates {
        let Ok(contents) = std::fs::read_to_string(&path) else {
            continue;
        };
        for raw_line in contents.lines() {
            let line = raw_line.trim();
            if line.is_empty() || line.starts_with('#') {
                continue;
            }
            let Some((k, v)) = line.split_once('=') else {
                continue;
            };
            let key = k.trim();
            let val = v.trim().trim_matches('"').trim_matches('\'');
            if !key.is_empty() && !val.is_empty() {
                map.entry(key.to_owned()).or_insert_with(|| val.to_owned());
            }
        }
    }
    map
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn realtime_ws_url_converts_https_to_wss() {
        let cfg = AppConfig {
            app_version: "0.1.0".into(),
            github_repo: "gogoflix777/Savero-Soffie".into(),
            supabase_url: "https://example.supabase.co".into(),
            supabase_anon_key: "anon-key-123".into(),
            tmdb_api_key: String::new(),
        };
        assert_eq!(
            cfg.realtime_ws_url(),
            "wss://example.supabase.co/realtime/v1/websocket?apikey=anon-key-123&vsn=1.0.0"
        );
        assert_eq!(
            cfg.update_manifest_url(),
            "https://github.com/gogoflix777/Savero-Soffie/releases/latest/download/latest.json"
        );
    }
}
