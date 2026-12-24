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
    #[error("http request failed: {0}")]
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
