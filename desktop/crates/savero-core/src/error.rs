use thiserror::Error;

/// Domain-level validation and parsing errors in `savero-core`.
#[derive(Debug, Error)]
pub enum CoreError {
    #[error("missing required configuration: {0}")]
    MissingConfig(&'static str),
    #[error("invalid hex color string: {0}")]
    InvalidHexColor(String),
    #[error("invalid url: {0}")]
    InvalidUrl(#[from] url::ParseError),
    #[error("invalid semantic version: {0}")]
    InvalidVersion(#[from] semver::Error),
}
