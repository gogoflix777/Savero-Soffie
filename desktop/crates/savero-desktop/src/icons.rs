//! Uniform 1.6px-stroke SVG icon set with animated Streak Flame, Equalizer,
//! Morphing Play/Pause, Vinyl Tonearm, and Interactive Triple-Wave Liquid Heart.
//!
//! Strictly zero emoji icons in UI chrome (`unslop` + `impeccable` craft floor + Apple HIG).

use dioxus::prelude::*;
use savero_core::show_theme::HogwartsHouse;

#[component]
pub fn SvgIcon(
    #[props(default = 18)] size: u32,
    #[props(default = "currentColor".to_owned())] color: String,
    #[props(default = false)] filled: bool,
    path: &'static str,
) -> Element {
    let fill = if filled { color.as_str() } else { "none" };
    rsx! {
        svg {
            width: "{size}",
            height: "{size}",
            view_box: "0 0 24 24",
            fill: "{fill}",
            stroke: "{color}",
            stroke_width: "1.5",
            stroke_linecap: "round",
            stroke_linejoin: "round",
            style: "flex-shrink:0;",
            dangerous_inner_html: "{path}",
        }
    }
}

pub const ICON_CHAT: &str =
    r#"<path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z"/>"#;
pub const ICON_MUSIC: &str =
    r#"<path d="M9 18V5l12-2v13"/><circle cx="6" cy="18" r="3"/><circle cx="18" cy="16" r="3"/>"#;
pub const ICON_CINEMA: &str =
    r#"<rect x="2" y="4" width="20" height="16" rx="2"/><path d="m10 9 5 3-5 3V9z"/>"#;
pub const ICON_HEART: &str = r#"<path d="M19 14c1.49-1.46 3-3.21 3-5.5A5.5 5.5 0 0 0 16.5 3c-1.76 0-3 .5-4.5 2-1.5-1.5-2.74-2-4.5-2A5.5 5.5 0 0 0 2 8.5c0 2.3 1.5 4.05 3 5.5l7 7Z"/>"#;
pub const ICON_CALENDAR: &str = r#"<rect x="3" y="4" width="18" height="18" rx="2"/><line x1="16" y1="2" x2="16" y2="6"/><line x1="8" y1="2" x2="8" y2="6"/><line x1="3" y1="10" x2="21" y2="10"/>"#;
pub const ICON_SEARCH: &str =
    r#"<circle cx="11" cy="11" r="8"/><line x1="21" y1="21" x2="16.65" y2="16.65"/>"#;
pub const ICON_SEND: &str =
    r#"<line x1="22" y1="2" x2="11" y2="13"/><polygon points="22 2 15 22 11 13 2 9 22 2"/>"#;
pub const ICON_PHONE: &str = r#"<path d="M22 16.92v3a2 2 0 0 1-2.18 2 19.79 19.79 0 0 1-8.63-3.07 19.5 19.5 0 0 1-6-6 19.79 19.79 0 0 1-3.07-8.67A2 2 0 0 1 4.11 2h3a2 2 0 0 1 2 1.72 12.84 12.84 0 0 0 .7 2.81 2 2 0 0 1-.45 2.11L8.09 9.91a16 16 0 0 0 6 6l1.27-1.27a2 2 0 0 1 2.11-.45 12.84 12.84 0 0 0 2.81.7A2 2 0 0 1 22 16.92z"/>"#;
pub const ICON_VIDEO: &str =
    r#"<polygon points="23 7 16 12 23 17 23 7"/><rect x="1" y="5" width="15" height="14" rx="2"/>"#;
pub const ICON_PLAY: &str = r#"<polygon points="6 4 20 12 6 20 6 4"/>"#;
pub const ICON_SKIP_PREV: &str =
    r#"<polygon points="19 20 9 12 19 4 19 20"/><line x1="5" y1="19" x2="5" y2="5"/>"#;
pub const ICON_SKIP_NEXT: &str =
    r#"<polygon points="5 4 15 12 5 20 5 4"/><line x1="19" y1="5" x2="19" y2="19"/>"#;
pub const ICON_FAST_FORWARD: &str =
    r#"<polygon points="13 19 22 12 13 5 13 19"/><polygon points="2 19 11 12 2 5 2 19"/>"#;
pub const ICON_SHUFFLE: &str = r#"<polyline points="16 3 21 3 21 8"/><line x1="4" y1="20" x2="21" y2="3"/><polyline points="21 16 21 21 16 21"/><line x1="15" y1="15" x2="21" y2="21"/><line x1="4" y1="4" x2="9" y2="9"/>"#;
pub const ICON_REPEAT: &str = r#"<polyline points="17 1 21 5 17 9"/><path d="M3 11V9a4 4 0 0 1 4-4h14"/><polyline points="7 23 3 19 7 15"/><path d="M21 13v2a4 4 0 0 1-4 4H3"/>"#;
pub const ICON_VOLUME: &str = r#"<polygon points="11 5 6 9 2 9 2 15 6 15 11 19 11 5"/><path d="M15.54 8.46a5 5 0 0 1 0 7.07"/><path d="M19.07 4.93a10 10 0 0 1 0 14.14"/>"#;
pub const ICON_VOLUME_MUTE: &str = r#"<polygon points="11 5 6 9 2 9 2 15 6 15 11 19 11 5"/><line x1="23" y1="9" x2="17" y2="15"/><line x1="17" y1="9" x2="23" y2="15"/>"#;
pub const ICON_USERS: &str = r#"<path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M22 21v-2a4 4 0 0 0-3-3.87"/><path d="M16 3.13a4 4 0 0 1 0 7.75"/>"#;
pub const ICON_PLUS: &str =
    r#"<line x1="12" y1="5" x2="12" y2="19"/><line x1="5" y1="12" x2="19" y2="12"/>"#;
pub const ICON_CHECK: &str = r#"<polyline points="20 6 9 17 4 12"/>"#;
pub const ICON_CLOSE: &str =
    r#"<line x1="18" y1="6" x2="6" y2="18"/><line x1="6" y1="6" x2="18" y2="18"/>"#;
pub const ICON_MINIMIZE: &str = r#"<line x1="5" y1="12" x2="19" y2="12"/>"#;
pub const ICON_MAXIMIZE: &str = r#"<rect x="4" y="4" width="16" height="16" rx="2"/>"#;
pub const ICON_REFRESH: &str =
    r#"<polyline points="23 4 23 10 17 10"/><path d="M20.49 15a9 9 0 1 1-2.12-9.36L23 10"/>"#;
pub const ICON_DOWNLOAD: &str = r#"<path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/><polyline points="7 10 12 15 17 10"/><line x1="12" y1="15" x2="12" y2="3"/>"#;
pub const ICON_SUBTITLES: &str = r#"<rect x="2" y="4" width="20" height="16" rx="2"/><path d="M7 15h4M15 15h2M7 11h2M13 11h4"/>"#;
pub const ICON_PIP: &str = r#"<rect x="2" y="4" width="20" height="16" rx="2"/><rect x="11" y="11" width="8" height="6" rx="1"/>"#;
pub const ICON_FULLSCREEN: &str = r#"<polyline points="15 3 21 3 21 9"/><polyline points="9 21 3 21 3 15"/><line x1="21" y1="3" x2="14" y2="10"/><line x1="3" y1="21" x2="10" y2="14"/>"#;
pub const ICON_EXIT_FULLSCREEN: &str = r#"<polyline points="4 14 10 14 10 20"/><polyline points="20 10 14 10 14 4"/><line x1="14" y1="10" x2="21" y2="3"/><line x1="3" y1="21" x2="10" y2="14"/>"#;
pub const ICON_SHARE: &str = r#"<circle cx="18" cy="5" r="3"/><circle cx="6" cy="12" r="3"/><circle cx="18" cy="19" r="3"/><line x1="8.59" y1="13.51" x2="15.42" y2="17.49"/><line x1="15.41" y1="6.51" x2="8.59" y2="10.49"/>"#;
pub const ICON_BACK: &str = r#"<polyline points="15 18 9 12 15 6"/>"#;
pub const ICON_REPLY: &str =
    r#"<polyline points="9 17 4 12 9 7"/><path d="M20 18v-2a4 4 0 0 0-4-4H4"/>"#;
pub const ICON_SUN: &str = r#"<circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.93 4.93l1.41 1.41M17.66 17.66l1.41 1.41M2 12h2M20 12h2M6.34 17.66l-1.41 1.41M19.07 4.93l-1.41 1.41"/>"#;
pub const ICON_MOON: &str = r#"<path d="M21 12.79A9 9 0 1 1 11.21 3 7 7 0 0 0 21 12.79z"/>"#;
pub const ICON_LOGOUT: &str = r#"<path d="M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4"/><polyline points="16 17 21 12 16 7"/><line x1="21" y1="12" x2="9" y2="12"/>"#;
pub const ICON_TRASH: &str = r#"<polyline points="3 6 5 6 21 6"/><path d="M19 6v14a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2V6m3 0V4a2 2 0 0 1 2-2h4a2 2 0 0 1 2 2v2"/>"#;
pub const ICON_PANEL_RIGHT: &str =
    r#"<rect x="3" y="3" width="18" height="18" rx="2"/><line x1="15" y1="3" x2="15" y2="21"/>"#;
pub const ICON_HOME: &str = r#"<path d="m3 9 9-7 9 7v11a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/><polyline points="9 22 9 12 15 12 15 22"/>"#;
pub const ICON_CLOCK: &str =
    r#"<circle cx="12" cy="12" r="10"/><polyline points="12 6 12 12 16 14"/>"#;
pub const ICON_LIST: &str = r#"<line x1="8" y1="6" x2="21" y2="6"/><line x1="8" y1="12" x2="21" y2="12"/><line x1="8" y1="18" x2="21" y2="18"/><line x1="3" y1="6" x2="3.01" y2="6"/><line x1="3" y1="12" x2="3.01" y2="12"/><line x1="3" y1="18" x2="3.01" y2="18"/>"#;
pub const ICON_BOOKMARK: &str =
    r#"<path d="m19 21-7-4-7 4V5a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2v16z"/>"#;
pub const ICON_LYRICS: &str = r#"<path d="M12 1a3 3 0 0 0-3 3v8a3 3 0 0 0 6 0V4a3 3 0 0 0-3-3z"/><path d="M19 10v2a7 7 0 0 1-14 0v-2"/><line x1="12" y1="19" x2="12" y2="23"/><line x1="8" y1="23" x2="16" y2="23"/>"#;
pub const ICON_INFO: &str = r#"<circle cx="12" cy="12" r="10"/><line x1="12" y1="16" x2="12" y2="12"/><line x1="12" y1="8" x2="12.01" y2="8"/>"#;
pub const ICON_SLASH: &str =
    r#"<rect x="3" y="3" width="18" height="18" rx="3"/><line x1="15" y1="8" x2="9" y2="16"/>"#;
pub const ICON_STAR: &str = r#"<polygon points="12 2 15.09 8.26 22 9.27 17 14.14 18.18 21.02 12 17.77 5.82 21.02 7 14.14 2 9.27 8.91 8.26 12 2"/>"#;
pub const ICON_CLOUD_CHECK: &str = r#"<path d="M20 16.58A5 5 0 0 0 18 7h-1.26A8 8 0 1 0 4 15.25"/><polyline points="9 15 11.5 17.5 16 12.5"/>"#;
pub const ICON_PALETTE: &str = r#"<circle cx="13.5" cy="6.5" r=".5" fill="currentColor"/><circle cx="17.5" cy="10.5" r=".5" fill="currentColor"/><circle cx="8.5" cy="7.5" r=".5" fill="currentColor"/><circle cx="6.5" cy="12.5" r=".5" fill="currentColor"/><path d="M12 2C6.5 2 2 6.5 2 12s4.5 10 10 10c.926 0 1.648-.746 1.648-1.688 0-.437-.18-.835-.437-1.125-.29-.289-.438-.652-.438-1.125a1.64 1.64 0 0 1 1.668-1.668h1.996c3.051 0 5.555-2.503 5.555-5.554C21.965 6.012 17.461 2 12 2z"/>"#;
pub const ICON_WALLPAPER: &str = r#"<rect x="3" y="3" width="18" height="18" rx="3"/><circle cx="8.5" cy="8.5" r="1.5"/><path d="m21 15-5-5L5 21"/>"#;
pub const ICON_ROTATE_CCW: &str =
    r#"<polyline points="1 4 1 10 7 10"/><path d="M3.51 15a9 9 0 1 0 2.13-9.36L1 10"/>"#;
pub const ICON_CHEVRON_LEFT: &str = r#"<polyline points="15 18 9 12 15 6"/>"#;
pub const ICON_CHEVRON_RIGHT: &str = r#"<polyline points="9 18 15 12 9 6"/>"#;
pub const ICON_CHEVRON_DOWN: &str = r#"<polyline points="6 9 12 15 18 9"/>"#;
pub const ICON_SNOWFLAKE: &str = r#"<line x1="12" y1="2" x2="12" y2="22"/><line x1="2" y1="12" x2="22" y2="12"/><line x1="4.93" y1="4.93" x2="19.07" y2="19.07"/><line x1="19.07" y1="4.93" x2="4.93" y2="19.07"/><polyline points="9 4 12 7 15 4"/><polyline points="9 20 12 17 15 20"/><polyline points="4 9 7 12 4 15"/><polyline points="20 9 17 12 20 15"/>"#;
pub const ICON_DANMAKU: &str = r#"<rect x="2" y="4" width="20" height="16" rx="3"/><line x1="6" y1="9" x2="13" y2="9"/><line x1="11" y1="14" x2="18" y2="14"/>"#;
pub const ICON_QUALITY: &str = r#"<rect x="2" y="5" width="20" height="14" rx="2"/><path d="M7 9v6M11 9v6M7 12h4M15 9h2a2 2 0 0 1 0 6h-2V9z"/>"#;
pub const ICON_EXPAND: &str = r#"<polyline points="15 3 21 3 21 9"/><polyline points="9 21 3 21 3 15"/><line x1="21" y1="3" x2="14" y2="10"/><line x1="3" y1="21" x2="10" y2="14"/>"#;
pub const ICON_COMPRESS: &str = r#"<polyline points="4 14 10 14 10 20"/><polyline points="20 10 14 10 14 4"/><line x1="14" y1="10" x2="21" y2="3"/><line x1="3" y1="21" x2="10" y2="14"/>"#;
pub const ICON_SEEK_BACK_10: &str = r#"<path d="M4.5 11.5A8 8 0 1 0 7 5.7L4 8.5"/><polyline points="4 4 4 8.5 8.5 8.5"/><text x="12" y="15.2" text-anchor="middle" fill="currentColor" stroke="none" font-size="7.4" font-weight="700" font-family="Segoe UI, sans-serif">10</text>"#;
pub const ICON_SEEK_FWD_10: &str = r#"<path d="M19.5 11.5A8 8 0 1 1 17 5.7L20 8.5"/><polyline points="20 4 20 8.5 15.5 8.5"/><text x="12" y="15.2" text-anchor="middle" fill="currentColor" stroke="none" font-size="7.4" font-weight="700" font-family="Segoe UI, sans-serif">10</text>"#;
pub const ICON_SPEED: &str = r#"<path d="M12 21a9 9 0 1 0-9-9"/><path d="M12 12l4-4"/><circle cx="12" cy="12" r="1.5" fill="currentColor" stroke="none"/><path d="M5.6 18.4l2.1-2.1"/>"#;
pub const ICON_SLIDERS: &str = r#"<line x1="4" y1="6" x2="20" y2="6"/><circle cx="9" cy="6" r="2" fill="currentColor"/><line x1="4" y1="12" x2="20" y2="12"/><circle cx="15" cy="12" r="2" fill="currentColor"/><line x1="4" y1="18" x2="20" y2="18"/><circle cx="11" cy="18" r="2" fill="currentColor"/>"#;
pub const ICON_SMILE: &str = r#"<circle cx="12" cy="12" r="10"/><path d="M8 14s1.5 2 4 2 4-2 4-2"/><line x1="9" y1="9" x2="9.01" y2="9"/><line x1="15" y1="9" x2="15.01" y2="9"/>"#;
pub const ICON_AUDIO_SYNC: &str = r#"<line x1="4" y1="10" x2="4" y2="14"/><line x1="8" y1="6" x2="8" y2="18"/><line x1="12" y1="3" x2="12" y2="21"/><line x1="16" y1="7" x2="16" y2="17"/><line x1="20" y1="10" x2="20" y2="14"/>"#;
pub const ICON_THEATER_WIDE: &str = r#"<rect x="2" y="6" width="20" height="12" rx="2"/><line x1="6" y1="10" x2="6" y2="14"/><line x1="18" y1="10" x2="18" y2="14"/>"#;
pub const ICON_THEATER_DEFAULT: &str =
    r#"<rect x="4" y="5" width="16" height="14" rx="2"/><line x1="14" y1="5" x2="14" y2="19"/>"#;
pub const ICON_TRANSLATE: &str = r#"<path d="m5 8 6 6"/><path d="m4 14 6-6 2-3"/><path d="M2 5h12"/><path d="M7 2h1"/><path d="m22 22-5-10-5 10"/><path d="M14 18h6"/>"#;
pub const ICON_STUDIO: &str = r#"<rect x="2" y="7" width="20" height="14" rx="2"/><path d="M16 7V4a2 2 0 0 0-2-2h-4a2 2 0 0 0-2 2v3"/><line x1="2" y1="13" x2="22" y2="13"/>"#;
pub const ICON_NETWORK: &str =
    r#"<rect x="2" y="7" width="20" height="14" rx="2"/><polyline points="17 2 12 7 7 2"/>"#;
pub const ICON_PERSON: &str =
    r#"<path d="M20 21v-2a4 4 0 0 0-4-4H8a4 4 0 0 0-4 4v2"/><circle cx="12" cy="7" r="4"/>"#;
pub const ICON_TICKET: &str = r#"<path d="M2 9a3 3 0 0 1 0 6v2a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2v-2a3 3 0 0 1 0-6V7a2 2 0 0 0-2-2H4a2 2 0 0 0-2 2Z"/><path d="M13 5v2M13 17v2M13 11v2"/>"#;
pub const ICON_MAP_PIN: &str =
    r#"<path d="M20 10c0 6-8 12-8 12s-8-6-8-12a8 8 0 0 1 16 0Z"/><circle cx="12" cy="10" r="3"/>"#;
pub const ICON_EXTERNAL: &str = r#"<path d="M18 13v6a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h6"/><polyline points="15 3 21 3 21 9"/><line x1="10" y1="14" x2="21" y2="3"/>"#;
pub const ICON_ARROW_DOWN: &str =
    r#"<line x1="12" y1="5" x2="12" y2="19"/><polyline points="19 12 12 19 5 12"/>"#;
pub const ICON_STETHOSCOPE: &str = r#"<path d="M4.8 2.3A.3.3 0 1 0 5 2H4a2 2 0 0 0-2 2v5a6 6 0 0 0 6 6 6 6 0 0 0 6-6V4a2 2 0 0 0-2-2h-1a.2.2 0 1 0 .3.3"/><path d="M8 15v1a6 6 0 0 0 6 6 6 6 0 0 0 6-6v-4"/><circle cx="20" cy="10" r="2"/>"#;
pub const ICON_COFFEE: &str = r#"<path d="M17 8h1a4 4 0 1 1 0 8h-1"/><path d="M3 8h14v9a4 4 0 0 1-4 4H7a4 4 0 0 1-4-4Z"/><line x1="6" y1="2" x2="6" y2="4"/><line x1="10" y1="2" x2="10" y2="4"/><line x1="14" y1="2" x2="14" y2="4"/>"#;
pub const ICON_TAG: &str = r#"<path d="M12 2H2v10l9.29 9.29c.94.94 2.48.94 3.42 0l6.58-6.58c.94-.94.94-2.48 0-3.42L12 2Z"/><path d="M7 7h.01"/>"#;
pub const ICON_LOCK: &str =
    r#"<rect x="3" y="11" width="18" height="11" rx="2"/><path d="M7 11V7a5 5 0 0 1 10 0v4"/>"#;
pub const ICON_EDIT: &str = r#"<path d="M17 3a2.85 2.83 0 1 1 4 4L7.5 20.5 2 22l1.5-5.5Z"/>"#;
pub const ICON_BED: &str = r#"<path d="M2 4v16"/><path d="M2 8h18a2 2 0 0 1 2 2v10"/><path d="M2 17h20"/><path d="M6 8v9"/>"#;
pub const ICON_MORE_VERT: &str = r#"<circle cx="12" cy="5" r="1.4" fill="currentColor" stroke="none"/><circle cx="12" cy="12" r="1.4" fill="currentColor" stroke="none"/><circle cx="12" cy="19" r="1.4" fill="currentColor" stroke="none"/>"#;
pub const ICON_PIN: &str = r#"<path d="M12 17v5"/><path d="M9 10.76a2 2 0 0 1-1.11 1.79l-1.78.9A2 2 0 0 0 5 15.24V16a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1v-.76a2 2 0 0 0-1.11-1.79l-1.78-.9A2 2 0 0 1 15 10.76V7a1 1 0 0 1 1-1 2 2 0 0 0 0-4H8a2 2 0 0 0 0 4 1 1 0 0 1 1 1z"/>"#;
pub const ICON_COPY: &str = r#"<rect x="9" y="9" width="13" height="13" rx="2"/><path d="M5 15H4a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v1"/>"#;
pub const ICON_GRIP: &str = r#"<circle cx="9" cy="6" r="1.2" fill="currentColor" stroke="none"/><circle cx="15" cy="6" r="1.2" fill="currentColor" stroke="none"/><circle cx="9" cy="12" r="1.2" fill="currentColor" stroke="none"/><circle cx="15" cy="12" r="1.2" fill="currentColor" stroke="none"/><circle cx="9" cy="18" r="1.2" fill="currentColor" stroke="none"/><circle cx="15" cy="18" r="1.2" fill="currentColor" stroke="none"/>"#;
pub const ICON_COMPASS: &str = r#"<circle cx="12" cy="12" r="10"/><polygon points="16.24 7.76 14.12 14.12 7.76 16.24 9.88 9.88 16.24 7.76"/>"#;
pub const ICON_TUNE: &str = r#"<path d="M12 3v18"/><path d="M5 8v13"/><path d="M19 6v15"/><circle cx="5" cy="6" r="2"/><circle cx="12" cy="14" r="2"/><circle cx="19" cy="10" r="2"/>"#;
pub const ICON_FILTER: &str = r#"<polygon points="22 3 2 3 10 12.46 10 19 14 21 14 12.46 22 3"/>"#;
pub const ICON_KEYBOARD: &str = r#"<rect x="2" y="4" width="20" height="16" rx="2"/><path d="M6 8h.01M10 8h.01M14 8h.01M18 8h.01M6 12h.01M10 12h.01M14 12h.01M18 12h.01M8 16h8"/>"#;
pub const ICON_DATABASE: &str = r#"<ellipse cx="12" cy="5" rx="9" ry="3"/><path d="M3 5v14a9 3 0 0 0 18 0V5"/><path d="M3 12a9 3 0 0 0 18 0"/>"#;
pub const ICON_CROWN: &str = r#"<path d="m2 18 2-11 5 5 3-7 3 7 5-5 2 11Z"/><path d="M4 21h16"/>"#;
pub const ICON_AWARD: &str = r#"<circle cx="12" cy="8" r="6"/><path d="M15.477 12.89 17 22l-5-3-5 3 1.523-9.11"/>"#;
pub const ICON_SETTINGS_GEAR: &str = r#"<circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 1 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 1 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 1 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9a1.65 1.65 0 0 0 1.51 1H21a2 2 0 1 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z"/>"#;
pub const ICON_CHECK_CIRCLE: &str = r#"<circle cx="12" cy="12" r="9"/><polyline points="9 12 11 14 15 10"/>"#;
pub const ICON_ALERT_CIRCLE: &str = r#"<circle cx="12" cy="12" r="9"/><line x1="12" y1="8" x2="12" y2="12"/><line x1="12" y1="16" x2="12.01" y2="16"/>"#;
pub const ICON_LAYERS: &str = r#"<polygon points="12 2 2 7 12 12 22 7 12 2"/><polyline points="2 17 12 22 22 17"/><polyline points="2 12 12 17 22 12"/>"#;
/// Authentic Netflix-style stacked Episodes icon (front episode frame + layered stack behind).
pub const ICON_EPISODES_STACK: &str = r#"<rect x="2.5" y="7.5" width="14.5" height="12" rx="2"/><path d="M6.5 4.5h12.5a2 2 0 0 1 2 2v9"/><path d="M9.5 1.8h10a2 2 0 0 1 2 2v7.5"/><polygon points="8.2 11.1 12.6 13.5 8.2 15.9 8.2 11.1" fill="currentColor" stroke="none"/>"#;
/// Crisp Server Switcher icon for top-right player corner (dual server nodes + switch indicator).
pub const ICON_SERVER_NODES: &str = r#"<rect x="3" y="4" width="18" height="6" rx="1.8"/><rect x="3" y="14" width="18" height="6" rx="1.8"/><circle cx="7" cy="7" r="1" fill="currentColor" stroke="none"/><circle cx="7" cy="17" r="1" fill="currentColor" stroke="none"/><line x1="11.5" y1="7" x2="17" y2="7"/><line x1="11.5" y1="17" x2="17" y2="17"/>"#;

/// Morphing Fullscreen ↔ Exit-Fullscreen icon with smooth Gravi spring transition.
#[component]
pub fn MorphFullscreenSvg(is_fullscreen: bool, #[props(default = 15)] size: u32) -> Element {
    let cls = if is_fullscreen {
        "morph-pp is-playing"
    } else {
        "morph-pp"
    };
    rsx! {
        span { class: "{cls}", style: "width:{size}px;height:{size}px;",
            svg {
                class: "morph-pp-play",
                width: "{size}",
                height: "{size}",
                view_box: "0 0 24 24",
                fill: "none",
                stroke: "currentColor",
                stroke_width: "1.5",
                stroke_linecap: "round",
                stroke_linejoin: "round",
                dangerous_inner_html: "{ICON_FULLSCREEN}",
            }
            svg {
                class: "morph-pp-pause",
                width: "{size}",
                height: "{size}",
                view_box: "0 0 24 24",
                fill: "none",
                stroke: "currentColor",
                stroke_width: "1.5",
                stroke_linecap: "round",
                stroke_linejoin: "round",
                dangerous_inner_html: "{ICON_EXIT_FULLSCREEN}",
            }
        }
    }
}

/// Smooth morphing Play ↔ Pause icon (dual layered crossfade + scale + slight spring rotate).
#[component]
pub fn MorphPlayPauseSvg(is_playing: bool, #[props(default = 15)] size: u32) -> Element {
    let cls = if is_playing {
        "morph-pp is-playing"
    } else {
        "morph-pp"
    };
    rsx! {
        span { class: "{cls}", style: "width:{size}px;height:{size}px;",
            svg {
                class: "morph-pp-play",
                width: "{size}",
                height: "{size}",
                view_box: "0 0 24 24",
                fill: "currentColor",
                polygon { points: "6,4 20,12 6,20" }
            }
            svg {
                class: "morph-pp-pause",
                width: "{size}",
                height: "{size}",
                view_box: "0 0 24 24",
                fill: "currentColor",
                rect { x: "5", y: "4", width: "4.8", height: "16", rx: "1.4" }
                rect { x: "14.2", y: "4", width: "4.8", height: "16", rx: "1.4" }
            }
        }
    }
}

/// Morphing Plus (+) ↔ Check (✓) icon with Gravi spring rotation & scale overshoot.
#[component]
pub fn MorphPlusCheckSvg(checked: bool, #[props(default = 15)] size: u32) -> Element {
    let cls = if checked {
        "morph-pp is-playing"
    } else {
        "morph-pp"
    };
    rsx! {
        span { class: "{cls}", style: "width:{size}px;height:{size}px;",
            svg {
                class: "morph-pp-play",
                width: "{size}",
                height: "{size}",
                view_box: "0 0 24 24",
                fill: "none",
                stroke: "currentColor",
                stroke_width: "1.5",
                stroke_linecap: "round",
                stroke_linejoin: "round",
                dangerous_inner_html: "{ICON_PLUS}",
            }
            svg {
                class: "morph-pp-pause",
                width: "{size}",
                height: "{size}",
                view_box: "0 0 24 24",
                fill: "none",
                stroke: "currentColor",
                stroke_width: "1.5",
                stroke_linecap: "round",
                stroke_linejoin: "round",
                dangerous_inner_html: "{ICON_CHECK}",
            }
        }
    }
}

/// Morphing Volume (🔊) ↔ Muted (🔇) icon with smooth Gravi spring crossfade.
#[component]
pub fn MorphVolumeSvg(muted: bool, #[props(default = 15)] size: u32) -> Element {
    let cls = if muted {
        "morph-pp is-playing"
    } else {
        "morph-pp"
    };
    rsx! {
        span { class: "{cls}", style: "width:{size}px;height:{size}px;",
            svg {
                class: "morph-pp-play",
                width: "{size}",
                height: "{size}",
                view_box: "0 0 24 24",
                fill: "none",
                stroke: "currentColor",
                stroke_width: "1.5",
                stroke_linecap: "round",
                stroke_linejoin: "round",
                dangerous_inner_html: "{ICON_VOLUME}",
            }
            svg {
                class: "morph-pp-pause",
                width: "{size}",
                height: "{size}",
                view_box: "0 0 24 24",
                fill: "none",
                stroke: "currentColor",
                stroke_width: "1.5",
                stroke_linecap: "round",
                stroke_linejoin: "round",
                dangerous_inner_html: "{ICON_VOLUME_MUTE}",
            }
        }
    }
}

/// Morphing Sun ↔ Moon theme toggle icon with Gravi spring rotation.
#[component]
pub fn MorphThemeSvg(is_light: bool, #[props(default = 16)] size: u32) -> Element {
    let cls = if is_light {
        "morph-pp is-playing"
    } else {
        "morph-pp"
    };
    rsx! {
        span { class: "{cls}", style: "width:{size}px;height:{size}px;",
            svg {
                class: "morph-pp-play",
                width: "{size}",
                height: "{size}",
                view_box: "0 0 24 24",
                fill: "none",
                stroke: "currentColor",
                stroke_width: "1.5",
                stroke_linecap: "round",
                stroke_linejoin: "round",
                dangerous_inner_html: "{ICON_SUN}",
            }
            svg {
                class: "morph-pp-pause",
                width: "{size}",
                height: "{size}",
                view_box: "0 0 24 24",
                fill: "none",
                stroke: "currentColor",
                stroke_width: "1.5",
                stroke_linecap: "round",
                stroke_linejoin: "round",
                dangerous_inner_html: "{ICON_MOON}",
            }
        }
    }
}

/// Interactive Triple-Wave Glass Liquid Heart (100% GPU-compositor HTML waves + static SVG glass rim,
/// eliminating 60fps main-thread SVG clipPath layout thrash while keeping the 1:1 iOS liquid heart look).
#[component]
pub fn InteractiveLiquidHeartSvg(
    percentage: f64,
    #[props(default = false)] is_full_glow: bool,
    #[props(default = 0)] pulse_token: u32,
) -> Element {
    let pct = percentage.clamp(0.0, 100.0);
    // Heart interior spans y = 14 (top) to y = 104 (tip) in 120x114 coordinate space
    let liquid_y = 104.0 - (pct / 100.0) * 88.0;
    let stage_cls = if is_full_glow {
        "liquid-heart-wrap full-glow"
    } else {
        "liquid-heart-wrap"
    };
    let pulse_cls = if pulse_token > 0 {
        "liquid-heart-stage jelly-pop"
    } else {
        "liquid-heart-stage"
    };
    let heart_path = "M60 103 C57 100 12 72 12 38 C12 20 25 10 41 10 C50 10 56 15 60 22 C64 15 70 10 79 10 C95 10 108 20 108 38 C108 72 63 100 60 103 Z";

    rsx! {
        div { class: "{stage_cls}",
            div {
                key: "lh-pulse-{pulse_token}",
                class: "{pulse_cls}",
                // Layer 1: Static frosted glass vessel base
                svg {
                    class: "lh-layer-svg",
                    view_box: "0 0 120 114",
                    width: "120",
                    height: "114",
                    path {
                        d: "{heart_path}",
                        fill: "color-mix(in srgb, var(--ink) 7%, var(--canvas))",
                    }
                }
                // Layer 2: GPU-composited clipped wave strips (0 main-thread SVG layouts!)
                div { class: "lh-clip-box",
                    div {
                        class: "lh-level",
                        style: "transform:translate3d(0, {liquid_y:.1}px, 0);",
                        div { class: "lh-wave-strip lh-wave-back",
                            svg { view_box: "0 0 240 120", width: "240", height: "120",
                                path {
                                    d: "M0 6 Q30 0 60 6 T120 6 T180 6 T240 6 L240 120 L0 120 Z",
                                    fill: "color-mix(in srgb, var(--accent) 44%, transparent)",
                                }
                            }
                        }
                        div { class: "lh-wave-strip lh-wave-front",
                            svg { view_box: "0 0 240 120", width: "240", height: "120",
                                defs {
                                    linearGradient { id: "savero-heart-fill", x1: "0%", y1: "0%", x2: "0%", y2: "100%",
                                        stop { offset: "0%", stop_color: "var(--accent)", stop_opacity: "0.95" }
                                        stop { offset: "100%", stop_color: "color-mix(in srgb, var(--accent) 72%, #5A1224)", stop_opacity: "1" }
                                    }
                                }
                                path {
                                    d: "M0 7 Q30 13 60 7 T120 7 T180 7 T240 7 L240 120 L0 120 Z",
                                    fill: "url(#savero-heart-fill)",
                                }
                            }
                        }
                    }
                }
                // Layer 3: Static glass rim, specular arc & crisp tabular percentage
                svg {
                    class: "lh-layer-svg",
                    view_box: "0 0 120 114",
                    width: "120",
                    height: "114",
                    defs {
                        linearGradient { id: "savero-heart-glass", x1: "0%", y1: "0%", x2: "100%", y2: "100%",
                            stop { offset: "0%", stop_color: "#FFFFFF", stop_opacity: "0.34" }
                            stop { offset: "45%", stop_color: "#FFFFFF", stop_opacity: "0.05" }
                            stop { offset: "100%", stop_color: "#FFFFFF", stop_opacity: "0.14" }
                        }
                    }
                    path {
                        d: "M24 35 C24 22 34 17 44 18 C36 22 30 29 29 39 Z",
                        fill: "#FFFFFF",
                        opacity: "0.38",
                    }
                    path {
                        d: "{heart_path}",
                        fill: "url(#savero-heart-glass)",
                        stroke: if is_full_glow { "var(--secondary-accent)" } else { "var(--glass-border)" },
                        stroke_width: "1.8",
                    }
                    text {
                        x: "60",
                        y: "62",
                        text_anchor: "middle",
                        fill: if pct >= 46.0 { "#FFFFFF" } else { "var(--ink)" },
                        font_size: "17",
                        font_weight: "700",
                        font_family: "var(--font-sans)",
                        style: "font-variant-numeric:tabular-nums;text-shadow:0 1px 6px rgba(0,0,0,0.45);",
                        "{pct:.0}%"
                    }
                }
            }
        }
    }
}

/// Animated TikTok-style multi-layer vector Streak Flame SVG (HTML compositor wrapper -> 0 SVG layouts).
#[component]
pub fn StreakFlameSvg(#[props(default = 15)] size: u32) -> Element {
    rsx! {
        span {
            class: "streak-flame-wrap",
            style: "width:{size}px;height:{size}px;",
            svg {
                width: "{size}",
                height: "{size}",
                view_box: "0 0 24 24",
                fill: "none",
                path {
                    d: "M12 2C9.5 6 6.5 8.5 6.5 13.5C6.5 17.5 9 21 12 21C15 21 17.5 17.5 17.5 13.5C17.5 10.8 16.2 8.7 15 7.2C14.8 9.2 13.8 10.3 13 10.5C13.5 7.5 13.2 4.5 12 2Z",
                    fill: "#FF6B2B",
                }
                path {
                    d: "M12 9.5C10.5 12 9.2 13.7 9.2 16C9.2 18.2 10.5 19.8 12 19.8C13.5 19.8 14.8 18.2 14.8 16C14.8 14 13.6 12 12 9.5Z",
                    fill: "#FFD059",
                }
            }
        }
    }
}

/// Spotify-style 3-bar active playback equalizer.
#[component]
pub fn EqualizerBarsSvg(#[props(default = 14)] size: u32) -> Element {
    rsx! {
        div {
            class: "eq-bars",
            style: "width:{size}px;height:{size}px;",
            span { class: "eq-bar b1" }
            span { class: "eq-bar b2" }
            span { class: "eq-bar b3" }
        }
    }
}

/// Geometrically aligned metallic vinyl tonearm SVG.
#[component]
pub fn VinylTonearmSvg(engaged: bool) -> Element {
    let cls = if engaged {
        "vinyl-tonearm engaged"
    } else {
        "vinyl-tonearm"
    };
    rsx! {
        svg {
            class: "{cls}",
            view_box: "0 0 82 138",
            fill: "none",
            circle { cx: "60", cy: "18", r: "14", fill: "#28282C", stroke: "rgba(255,255,255,0.18)", stroke_width: "1.5" }
            circle { cx: "60", cy: "18", r: "6", fill: "#606068" }
            path {
                d: "M60 18 L55 86 L34 114",
                stroke: "#C8C8D0",
                stroke_width: "3.5",
                stroke_linecap: "round",
                stroke_linejoin: "round",
            }
            rect {
                x: "24",
                y: "108",
                width: "13",
                height: "20",
                rx: "3",
                transform: "rotate(35 30 118)",
                fill: "#34343B",
                stroke: "rgba(255,255,255,0.28)",
                stroke_width: "1.2",
            }
        }
    }
}

/// Morphing Theater / Bioskop Mode icon (`t` shortcut).
#[component]
pub fn MorphTheaterSvg(is_theater: bool, #[props(default = 17)] size: u32) -> Element {
    let cls = if is_theater {
        "morph-pp is-playing"
    } else {
        "morph-pp"
    };
    rsx! {
        span { class: "{cls}", style: "width:{size}px;height:{size}px;",
            svg {
                class: "morph-pp-play",
                width: "{size}",
                height: "{size}",
                view_box: "0 0 24 24",
                fill: "none",
                stroke: "currentColor",
                stroke_width: "1.5",
                stroke_linecap: "round",
                stroke_linejoin: "round",
                dangerous_inner_html: "{ICON_THEATER_WIDE}",
            }
            svg {
                class: "morph-pp-pause",
                width: "{size}",
                height: "{size}",
                view_box: "0 0 24 24",
                fill: "none",
                stroke: "currentColor",
                stroke_width: "1.5",
                stroke_linecap: "round",
                stroke_linejoin: "round",
                dangerous_inner_html: "{ICON_THEATER_DEFAULT}",
            }
        }
    }
}

/// Draped Catenary Christmas Neon Hanging Fairy Lights (100% GPU-only opacity pulse, zero layout thrash).
#[component]
pub fn ChristmasNeonGarlandSvg() -> Element {
    // 4 graceful catenary swags across 1440px logical width with 20 alternating warm neon glass bulbs
    // Exact Quadratic Bezier y(t) = 4 + 76*t*(1-t) along `M 0 4 Q 180 42 360 4` so caps hug the cord!
    const BULBS: [(f32, f32, &str, &str, u8); 20] = [
        (36.0, 10.8, "#FFD166", "rgba(255,209,102,0.85)", 0),
        (108.0, 20.0, "#FF4D6D", "rgba(255,77,109,0.85)", 1),
        (180.0, 23.0, "#38E4AE", "rgba(56,228,174,0.82)", 2),
        (252.0, 20.0, "#64D2FF", "rgba(100,210,255,0.84)", 3),
        (324.0, 10.8, "#FFD166", "rgba(255,209,102,0.85)", 0),
        (396.0, 10.8, "#FF4D6D", "rgba(255,77,109,0.85)", 1),
        (468.0, 20.0, "#64D2FF", "rgba(100,210,255,0.84)", 2),
        (540.0, 23.0, "#FFD166", "rgba(255,209,102,0.85)", 3),
        (612.0, 20.0, "#38E4AE", "rgba(56,228,174,0.82)", 0),
        (684.0, 10.8, "#FF4D6D", "rgba(255,77,109,0.85)", 1),
        (756.0, 10.8, "#38E4AE", "rgba(56,228,174,0.82)", 2),
        (828.0, 20.0, "#FFD166", "rgba(255,209,102,0.85)", 3),
        (900.0, 23.0, "#FF4D6D", "rgba(255,77,109,0.85)", 0),
        (972.0, 20.0, "#64D2FF", "rgba(100,210,255,0.84)", 1),
        (1044.0, 10.8, "#FFD166", "rgba(255,209,102,0.85)", 2),
        (1116.0, 10.8, "#64D2FF", "rgba(100,210,255,0.84)", 3),
        (1188.0, 20.0, "#38E4AE", "rgba(56,228,174,0.82)", 0),
        (1260.0, 23.0, "#FFD166", "rgba(255,209,102,0.85)", 1),
        (1332.0, 20.0, "#FF4D6D", "rgba(255,77,109,0.85)", 2),
        (1404.0, 10.8, "#38E4AE", "rgba(56,228,174,0.82)", 3),
    ];

    rsx! {
        div { class: "xmas-neon-garland",
            svg {
                class: "xmas-garland-svg",
                view_box: "0 0 1440 54",
                preserve_aspect_ratio: "none",
                // Curved catenary cord across 4 festive swags
                path {
                    d: "M 0 4 Q 180 42 360 4 Q 540 42 720 4 Q 900 42 1080 4 Q 1260 42 1440 4",
                    fill: "none",
                    stroke: "rgba(255, 255, 255, 0.22)",
                    stroke_width: "1.6",
                }
                path {
                    d: "M 0 5.2 Q 180 43.2 360 5.2 Q 540 43.2 720 5.2 Q 900 43.2 1080 5.2 Q 1260 43.2 1440 5.2",
                    fill: "none",
                    stroke: "rgba(0, 0, 0, 0.45)",
                    stroke_width: "1.2",
                }
            }
            // Neon glass bulbs positioned precisely along the catenary curve (HTML GPU layers for crisp bloom!)
            for (idx, (bx, by, color, glow, phase)) in BULBS.iter().enumerate() {
                {
                    let left_pct = (*bx / 1440.0) * 100.0;
                    let top_px = *by;
                    rsx! {
                        span {
                            key: "xbulb-{idx}",
                            class: "xmas-bulb phase-{phase}",
                            style: "left:{left_pct:.3}%;top:{top_px:.1}px;--bulb-color:{color};--bulb-glow:{glow};",
                            span { class: "xmas-bulb-cap" }
                            span { class: "xmas-bulb-glass" }
                            span { class: "xmas-bulb-halo" }
                        }
                    }
                }
            }
        }
    }
}

/// Delicate Wizarding Wand icon for toggling the exclusive Harry Potter player theme.
pub const ICON_WAND: &str = r#"<path d="M15 4V2"/><path d="M15 16v-2"/><path d="M8 9h2"/><path d="M20 9h2"/><path d="M17.8 11.8 19 13"/><path d="M15 9h.01"/><path d="M17.8 6.2 19 5"/><path d="m3 21 9-9"/><path d="M12.2 6.2 11 5"/>"#;

/// Official-style full-color heraldic Hogwarts & 4 Houses vector SVG crests
/// (bundled locally via `themes/hogwarts/*.svg` + `include_bytes!` fallback -> 0ms offline load!).
#[component]
pub fn HogwartsCrestSvg(house: HogwartsHouse, #[props(default = 16)] size: u32) -> Element {
    let state = use_context::<crate::state::AppState>();
    let src = state.asset_url(&format!("themes/hogwarts/{}.svg", house.slug()));
    rsx! {
        img {
            class: "hp-crest-img",
            src: "{src}",
            alt: "{house.label()}",
            width: "{size}",
            height: "{size}",
            decoding: "async",
            style: "width:{size}px;height:{size}px;object-fit:contain;flex-shrink:0;display:block;",
        }
    }
}

/// Official-style Rotten Tomatoes Tomatometer SVG badge:
/// - Certified Fresh (`certified && pct >= 75`): Gold seal ring + vivid red tomato + green leaf + ribbon
/// - Fresh (`pct >= 60`): Crisp bright red tomato + 5-point green leafy calyx
/// - Rotten (`pct < 60`): Bright green tomato splat
#[component]
pub fn RottenTomatoesSvg(
    pct: u8,
    #[props(default = false)] certified: bool,
    #[props(default = 16)] size: u32,
) -> Element {
    let title_txt = if certified && pct >= 75 {
        format!("Rotten Tomatoes Certified Fresh ({pct}%)")
    } else if pct >= 60 {
        format!("Rotten Tomatoes Fresh ({pct}%)")
    } else {
        format!("Rotten Tomatoes Rotten ({pct}%)")
    };
    if certified && pct >= 75 {
        rsx! {
            svg {
                class: "brand-score-svg rt-svg is-certified",
                width: "{size}",
                height: "{size}",
                view_box: "0 0 32 32",
                role: "img",
                "aria-label": "{title_txt}",
                // Gold Certified Seal Ring
                circle { cx: "16", cy: "15.5", r: "13.5", fill: "#F9C80E", stroke: "#E14B1A", stroke_width: "1.4" }
                circle { cx: "16", cy: "15.5", r: "10.3", fill: "#FA320A" }
                // Tomato sheen highlight
                ellipse { cx: "12.5", cy: "12.5", rx: "2.3", ry: "1.3", transform: "rotate(-28 12.5 12.5)", fill: "rgba(255,255,255,0.34)" }
                // Leafy green calyx
                path {
                    d: "M16 4.6c-.7 2.2-2.6 2.8-4.5 2.5 1.4 1.3 2.5 1.8 3.6 1.5-1.1 1-2.1 2-2.3 3.2 1.6-.7 2.6-1.5 3.2-2.3.6.8 1.6 1.6 3.2 2.3-.2-1.2-1.2-2.2-2.3-3.2 1.1.3 2.2-.2 3.6-1.5-1.9.3-3.8-.3-4.5-2.5z",
                    fill: "#009E49",
                }
                // Crisp center Certified Fresh band + green bottom ribbon
                rect { x: "6.4", y: "13.1", width: "19.2", height: "5.2", rx: "2.2", fill: "#FA320A", stroke: "#FFFFFF", stroke_width: "1.05" }
                path { d: "M4.8 23.4 9 21.8h14l4.2 1.6-2.4 3.4-3.4-1.1H10.6l-3.4 1.1z", fill: "#00A34D" }
                rect { x: "10.2", y: "14.8", width: "11.6", height: "1.8", rx: "0.9", fill: "#FFFFFF" }
            }
        }
    } else if pct >= 60 {
        rsx! {
            svg {
                class: "brand-score-svg rt-svg is-fresh",
                width: "{size}",
                height: "{size}",
                view_box: "0 0 32 32",
                role: "img",
                "aria-label": "{title_txt}",
                path {
                    d: "M16 7.5c-7.2 0-12.5 4.9-12.5 11.4C3.5 25.4 9.1 29.8 16 29.8s12.5-4.4 12.5-10.9C28.5 12.4 23.2 7.5 16 7.5z",
                    fill: "#FA320A",
                }
                ellipse { cx: "11.2", cy: "14.6", rx: "3.1", ry: "1.7", transform: "rotate(-26 11.2 14.6)", fill: "rgba(255,255,255,0.28)" }
                path {
                    d: "M16.2 2.4c-.9 2.8-2.3 4.3-4.2 4.7-1.7-.9-3.9-1.1-5.8-.1 2.1 1.1 3.7 2.2 4.2 3.3-2.1.7-3.8 2-4.6 3.5 2.7-.8 5.2-1.1 7.2-.2-.5 1.8-.3 3.5.7 4.7.8-1.8 2-3.2 3.6-4.1 1.5 1.2 3.2 1.7 5.2 1.2-1.2-1.3-1.8-2.6-1.7-3.9 2-.3 3.9-.1 5.6.9-.9-1.8-2.8-3.4-5.4-4 1-1.3 1.4-2.8.8-4.5-1.4 1.3-2.7 2.1-4.1 2.1-.3-1.4-.7-2.6-1.5-3.6z",
                    fill: "#009E49",
                }
            }
        }
    } else {
        rsx! {
            svg {
                class: "brand-score-svg rt-svg is-rotten",
                width: "{size}",
                height: "{size}",
                view_box: "0 0 32 32",
                role: "img",
                "aria-label": "{title_txt}",
                // Iconic 6-lobed bright green Rotten splat
                path {
                    d: "M16 3.2c2.1 0 3.2 1.9 2.8 4.4-.2 1.5.5 2.5 1.6 2.1 1.8-.7 3.8-2.6 5.6-1.6 1.9 1 1.6 3.8-.4 5.2-1.4 1-1.6 2.1-.3 2.9 2 1.2 4.1 2.2 3.5 4.5-.6 2.2-3.5 2.5-5.6 1.2-1.4-.8-2.4-.4-2.4 1.2 0 2.5-.8 5.7-3.4 5.7-2.5 0-3.1-2.8-3.2-5.1 0-1.5-1-2.1-2.5-1.2-2.2 1.3-5.3 1.8-6.4-.5-1.1-2.2.8-4.2 3.1-5.1 1.5-.6 1.6-1.7.1-2.5-2.1-1.2-4.2-2.9-3.1-5.2 1.1-2.1 4-1.3 5.9.2 1.3 1 2.4.5 2.4-1.1 0-2.5.4-5.1 2.3-5.1z",
                    fill: "#0AC855",
                    stroke: "#078E3D",
                    stroke_width: "1.1",
                }
                circle { cx: "13.2", cy: "13.8", r: "1.7", fill: "rgba(255,255,255,0.28)" }
            }
        }
    }
}

/// Official-style Rotten Tomatoes Popcornmeter (Audience Score) SVG badge:
/// - Verified Hot (`certified && pct >= 60`): Teal shield + golden popcorn + red-striped bucket + gold ribbon
/// - Hot (`pct >= 60`): Upright red-and-white striped bucket overflowing with golden popcorn
/// - Stale (`pct < 60`): Tipped-over green-and-white striped bucket with spilled golden popcorn
#[component]
pub fn PopcornmeterSvg(
    pct: u8,
    #[props(default = false)] certified: bool,
    #[props(default = 16)] size: u32,
) -> Element {
    let title_txt = if certified && pct >= 60 {
        format!("Popcornmeter Verified Hot ({pct}%)")
    } else if pct >= 60 {
        format!("Popcornmeter Hot ({pct}%)")
    } else {
        format!("Popcornmeter Stale ({pct}%)")
    };
    if certified && pct >= 60 {
        rsx! {
            svg {
                class: "brand-score-svg pop-svg is-verified",
                width: "{size}",
                height: "{size}",
                view_box: "0 0 32 32",
                role: "img",
                "aria-label": "{title_txt}",
                // Teal Verified Hot shield
                path {
                    d: "M16 2.4 27 6.8v11.5c0 4.6-4.2 8.2-11 10.6C9.2 26.5 5 22.9 5 18.3V6.8z",
                    fill: "#28A7A1",
                    stroke: "#1B6B68",
                    stroke_width: "1.2",
                }
                // Overflowing golden popcorn crown
                path {
                    d: "M9.8 12.6c-.4-1.5.9-2.8 2.4-2.5.6-1.4 2.4-2 3.8-1.2 1.4-.8 3.2-.2 3.8 1.2 1.5-.3 2.8 1 2.4 2.5z",
                    fill: "#FFD426",
                }
                // Red-and-white striped bucket
                path { d: "M9.5 12.5h13l-1.8 10.6h-9.4z", fill: "#FFFFFF", stroke: "#FA320A", stroke_width: "1.2" }
                path { d: "M13 12.7 13.7 23M16 12.7V23M19 12.7 18.3 23", stroke: "#FA320A", stroke_width: "1.8" }
                // Gold Verified bottom ribbon
                path { d: "M5 24.4 9.5 22.8h13l4.5 1.6-2 3.4-3.5-1.1h-11L7 27.8z", fill: "#F9C80E" }
            }
        }
    } else if pct >= 60 {
        rsx! {
            svg {
                class: "brand-score-svg pop-svg is-hot",
                width: "{size}",
                height: "{size}",
                view_box: "0 0 32 32",
                role: "img",
                "aria-label": "{title_txt}",
                // Fluffy golden popcorn mound
                path {
                    d: "M7.6 12.2c-.8-1.9.7-3.9 2.7-3.7.4-2.1 2.6-3.3 4.5-2.3.8-1.5 2.9-1.5 3.7 0 1.9-1 4.1.2 4.5 2.3 2-.2 3.5 1.8 2.7 3.7z",
                    fill: "#FFD426",
                }
                // Upright red & white striped popcorn bucket
                path {
                    d: "M7.4 11.8h17.2l-2.6 16.4c-.2 1.1-1.1 1.8-2.2 1.8h-7.6c-1.1 0-2-.7-2.2-1.8z",
                    fill: "#FFFFFF",
                    stroke: "#FA320A",
                    stroke_width: "1.6",
                    stroke_linejoin: "round",
                }
                path {
                    d: "M12.2 12.4 13.3 29.5M16 12.4V29.5M19.8 12.4 18.7 29.5",
                    stroke: "#FA320A",
                    stroke_width: "2.3",
                }
            }
        }
    } else {
        rsx! {
            svg {
                class: "brand-score-svg pop-svg is-stale",
                width: "{size}",
                height: "{size}",
                view_box: "0 0 32 32",
                role: "img",
                "aria-label": "{title_txt}",
                // Tipped-over green & white bucket
                path {
                    d: "M4.5 10.6 20.5 8.5c1.1-.1 2 .8 2 2v11.6c0 1.2-.9 2.1-2 2L4.5 22.1c-1-.1-1.7-1-1.7-2v-7.5c0-1 .7-1.9 1.7-2z",
                    fill: "#FFFFFF",
                    stroke: "#0E9F4A",
                    stroke_width: "1.5",
                }
                path { d: "M4 13.8h16.5M4 18.4h16.5", stroke: "#0E9F4A", stroke_width: "2.1" }
                ellipse { cx: "20.5", cy: "16.3", rx: "2.8", ry: "7.3", fill: "#0B7D3A" }
                // Spilled golden popcorn pile on right
                path {
                    d: "M19.4 24.4c-.3-1.4 1-2.6 2.4-2.2.8-1.4 2.8-1.6 3.9-.3 1.4-.5 3 .5 2.9 2 1 .8.8 2.4-.5 2.9h-8.1c-1.1-.4-1.3-1.6-.6-2.4z",
                    fill: "#FFD426",
                }
            }
        }
    }
}

/// Official-style Metacritic circular logo SVG (dark charcoal emblem + score-tiered ring + tilted `m`).
#[component]
pub fn MetacriticSvg(score: u8, #[props(default = 16)] size: u32) -> Element {
    let ring_color = if score >= 61 {
        "#00CE7A"
    } else if score >= 40 {
        "#FFBD3F"
    } else {
        "#FF6874"
    };
    rsx! {
        svg {
            class: "brand-score-svg mc-svg",
            width: "{size}",
            height: "{size}",
            view_box: "0 0 32 32",
            role: "img",
            "aria-label": "Metacritic {score}",
            circle { cx: "16", cy: "16", r: "14.5", fill: "#0E1015", stroke: "{ring_color}", stroke_width: "2.8" }
            g { transform: "rotate(-28 16 16)",
                path {
                    d: "M8.8 21.5V11.2h3.1v1.7c.7-1.2 1.8-1.9 3.3-1.9 1.4 0 2.5.6 3.1 1.9.8-1.2 2-1.9 3.6-1.9 2.3 0 3.7 1.5 3.7 4.1v6.4h-3.2v-5.7c0-1.3-.6-2-1.6-2-1.1 0-1.8.8-1.8 2.1v5.6h-3.2v-5.7c0-1.3-.6-2-1.6-2-1.1 0-1.8.8-1.8 2.1v5.6z",
                    fill: "#FFFFFF",
                }
            }
        }
    }
}

/// Official-palette TIX ID geometric logo SVG (`#001A3A` midnight navy + `#F9CD8A` warm gold wordmark).
/// - `compact: false`: Standalone CTA button logo (Detail Modal / CAM modal booking button)
/// - `compact: true`: Mini badge logo for poster cards & Bioskop pill
#[component]
pub fn TixIdLogoSvg(#[props(default = false)] compact: bool) -> Element {
    if compact {
        rsx! {
            svg {
                class: "tix-id-svg is-compact",
                width: "36",
                height: "13",
                view_box: "0 0 74 26",
                role: "img",
                "aria-label": "TIX ID",
                // Crisp TIX geometric wordmark in warm TIX gold
                path { d: "M3 5h14v3.4h-5.1V21H8.1V8.4H3z", fill: "#F9CD8A" }
                rect { x: "19.5", y: "5", width: "3.8", height: "16", rx: "0.6", fill: "#F9CD8A" }
                path { d: "M26.2 5h4.5l3.7 5.6L38.1 5h4.4l-5.7 8 6 8h-4.6l-3.8-5.7L30.5 21h-4.4l5.9-8z", fill: "#F9CD8A" }
                // Subtle gold corner wing accent on X
                polygon { points: "38.2,4.2 43.2,4.2 43.2,8.5", fill: "#FFFFFF", opacity: "0.9" }
                // Crisp white ID mark
                rect { x: "48.2", y: "5", width: "3.6", height: "16", rx: "0.6", fill: "#FFFFFF" }
                path { d: "M54.8 5h6.6c4.6 0 7.6 3.1 7.6 8s-3 8-7.6 8h-6.6zm3.6 3.2v9.6h2.9c2.5 0 4-1.8 4-4.8s-1.5-4.8-4-4.8z", fill: "#FFFFFF" }
            }
        }
    } else {
        rsx! {
            svg {
                class: "tix-id-svg is-button",
                width: "62",
                height: "20",
                view_box: "0 0 96 30",
                role: "img",
                "aria-label": "TIX ID",
                // Iconic TIX (gold) + ID (crisp white) geometric ticket emblem
                path { d: "M4 5.5h17v4.1h-6.3V24.5h-4.5V9.6H4z", fill: "#F9CD8A" }
                rect { x: "24", y: "5.5", width: "4.6", height: "19", rx: "0.8", fill: "#F9CD8A" }
                path { d: "M32 5.5h5.5l4.4 6.7 4.4-6.7h5.3l-6.9 9.5 7.2 9.5h-5.5l-4.6-6.8-4.6 6.8h-5.3l7.1-9.5z", fill: "#F9CD8A" }
                // Subtle diagonal highlight accent on upper-right of X
                polygon { points: "47.2,4.6 52.8,4.6 52.8,9.8", fill: "#FFFFFF", opacity: "0.88" }
                // Vertical subtle divider
                rect { x: "57.2", y: "7", width: "1.4", height: "16", rx: "0.7", fill: "rgba(249,205,138,0.38)" }
                // Crisp ID wordmark
                rect { x: "63.5", y: "5.5", width: "4.4", height: "19", rx: "0.8", fill: "#FFFFFF" }
                path { d: "M71.8 5.5h8.2c5.8 0 9.6 3.8 9.6 9.5s-3.8 9.5-9.6 9.5h-8.2zm4.4 3.9v11.2h3.6c3.2 0 5.1-2.1 5.1-5.6s-1.9-5.6-5.1-5.6z", fill: "#FFFFFF" }
            }
        }
    }
}
