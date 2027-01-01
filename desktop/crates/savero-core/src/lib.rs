//! Core domain models, 1:1 iOS `ThemeEngine` parity, Cinema embed providers,
//! subtitle parsing, recommendations, and compile-time/local configuration.

pub mod config;
pub mod embed_providers;
pub mod error;
pub mod hls_audio;
pub mod media_segments;
pub mod models;
pub mod recommendation;
pub mod seasonal;
pub mod show_theme;
pub mod subtitles;
pub mod theme;
