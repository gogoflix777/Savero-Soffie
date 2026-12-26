use thiserror::Error;

/// Unified recoverable error type for `savero-backend`.
#[derive(Debug, Error)]
pub enum BackendError {
    #[error("supabase is not configured")]
    NotConfigured,
    #[error("authentication required")]
    Unauthenticated,
    #[error("authentication failed: {0}")]
    Auth(String),
    #[error("http request failed: {}", format_reqwest_error(.0))]
    Http(#[from] reqwest::Error),
    #[error("server returned status {status}: {body}")]
    ApiStatus { status: u16, body: String },
    #[error("json decode error: {0}")]
    Json(#[from] serde_json::Error),
    #[error("io error: {0}")]
    Io(#[from] std::io::Error),
    #[error("realtime socket error: {0}")]
    Realtime(String),
    #[error("media resolution failed: {0}")]
    Media(String),
    #[error("update verification failed: {0}")]
    Update(String),
}

pub type BackendResult<T> = Result<T, BackendError>;

fn format_reqwest_error(err: &reqwest::Error) -> String {
    use std::error::Error;
    let mut parts = vec![err.to_string()];
    let mut cur = err.source();
    while let Some(src) = cur {
        let s = src.to_string();
        if !parts.iter().any(|p| p.contains(&s)) {
            parts.push(s);
        }
        cur = src.source();
    }
    parts.join(" -> ")
}
