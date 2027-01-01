//! Borderless Apple-Style Hierarchical Settings Modal (`SettingsModalView`).
//!
//! 5 clean sidebar categories + collapsible sub-setting disclosures + live search,
//! zero white borders, zero `backdrop-filter`, zero exposed API/provider names,
//! supporting all 8 curated presets (including Netflix & Spotify).

use crate::icons::{
    HogwartsCrestSvg, ICON_CHEVRON_RIGHT, ICON_CLOSE, ICON_CLOUD_CHECK, ICON_DATABASE,
    ICON_DOWNLOAD, ICON_KEYBOARD, ICON_LOGOUT, ICON_MOON, ICON_PALETTE, ICON_PLAY, ICON_REFRESH,
    ICON_ROTATE_CCW, ICON_SEARCH, ICON_SUBTITLES, ICON_SUN, ICON_TRASH, ICON_TUNE, ICON_USERS,
    ICON_WALLPAPER, ICON_WAND, SvgIcon,
};
use crate::state::AppState;
use dioxus::prelude::*;
use savero_backend::auth::AuthClient;
use savero_backend::storage::{self, DesktopCacheStats, DesktopPreferences};
use savero_backend::updater::{self, UpdateCheckOutcome};
use savero_core::models::{
    CINEMA_PLATFORMS, CoupleProfile, EmbedProviderId, LiveChatAnchor, LiveChatAuthorFilter,
    PictureZoomPreset, SecondarySubtitlePosition, SoundPreset,
};
use savero_core::seasonal::SeasonalThemeKind;
use savero_core::show_theme::HogwartsHouse;
use savero_core::theme::{ACCENT_SWATCHES, CHAT_WALLPAPERS, CURATED_PRESETS, PRIMARY_SWATCHES};
use std::collections::HashSet;

pub(crate) const QUALITY_OPTIONS: [(&str, &str); 5] = [
    ("auto", "Auto"),
    ("2160p", "4K"),
    ("1080p", "1080p"),
    ("720p", "720p"),
    ("480p", "480p"),
];

pub(crate) const SUB_FONT_OPTIONS: [(&str, &str); 4] = [
    ("Netflix Sans", "Netflix (Arial)"),
    ("Open Sans", "Open Sans"),
    ("Consolas", "Consolas"),
    ("Serif", "Serif"),
];

pub(crate) const SUB_EDGE_OPTIONS: [(&str, &str); 5] = [
    ("drop_shadow", "Drop Shadow"),
    ("outline", "Uniform"),
    ("raised", "Timbul"),
    ("depressed", "Cekung"),
    ("none", "Polos"),
];

pub(crate) const SUB_COLOR_OPTIONS: [(&str, &str); 3] = [
    ("#FFFFFF", "Putih"),
    ("#F7E353", "Kuning"),
    ("#A6F0FF", "Cyan"),
];

const AUTO_SUB_LANG_OPTIONS: [(&str, &str); 4] = [
    ("id", "Bahasa Indonesia (id)"),
    ("en", "English (en)"),
    ("ms", "Melayu (ms)"),
    ("off", "Matikan (off)"),
];

const SECONDARY_SUB_COLOR_OPTIONS: [(&str, &str); 4] = [
    ("#FDE68A", "Emas Hangat"),
    ("#E2E8F0", "Perak Lembut"),
    ("#BAE6FD", "Biru Langit"),
    ("#FFFFFF", "Putih"),
];

const SECONDARY_SUB_LANG_OPTIONS: [(Option<&str>, &str); 5] = [
    (None, "Matikan"),
    (Some("en"), "English (en)"),
    (Some("id"), "Indonesia (id)"),
    (Some("ko"), "Korea (ko)"),
    (Some("ja"), "Jepang (ja)"),
];

const LIVE_CHAT_SPEED_OPTIONS: [(u8, &str); 3] = [
    (12, "12 dtk (Santai)"),
    (9, "9 dtk (Normal)"),
    (6, "6 dtk (Cepat)"),
];

const GLOBAL_SHORTCUTS: [(&[&[&str]], &str); 4] = [
    (&[&["Ctrl", "K"]], "Fokus pencarian cepat Cinema"),
    (&[&["Ctrl", "D"]], "Buka halaman Jelajah & Filter Cinema"),
    (&[&["Ctrl", ","]], "Buka atau tutup jendela Pengaturan"),
    (
        &[&["Alt", "←"], &["Alt", "→"]],
        "Navigasi riwayat Kembali / Maju",
    ),
];

const PLAYER_SHORTCUTS: [(&[&str], &str); 14] = [
    (&["Space", "K"], "Putar atau jeda pemutaran"),
    (&["←", "→"], "Mundur atau maju 10 detik"),
    (&["↑", "↓"], "Naikkan atau turunkan volume"),
    (&["M"], "Bisukan atau nyalakan suara"),
    (&["F"], "Masuk atau keluar layar penuh (Fullscreen)"),
    (&["T"], "Alihkan Mode Bioskop (Theater)"),
    (&["S"], "Lewati Intro / Recap saat tombol muncul"),
    (&["N"], "Putar episode berikutnya"),
    (&["["], "Tunda subtitle 0.25 detik (sub muncul duluan)"),
    (&["]"], "Percepat subtitle 0.25 detik (sub telat muncul)"),
    (&["\\"], "Reset timing subtitle ke Pas"),
    (&["C"], "Tulis pesan Live Chat cepat"),
    (&["L"], "Tampilkan atau sembunyikan Live Chat"),
    (&["Esc"], "Tutup popover, keluar layar penuh, atau lewati intro"),
];

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
enum SettingsCategory {
    Appearance,
    Playback,
    Subtitles,
    SocialLive,
    SystemAccount,
}

impl SettingsCategory {
    const ALL: [Self; 5] = [
        Self::Appearance,
        Self::Playback,
        Self::Subtitles,
        Self::SocialLive,
        Self::SystemAccount,
    ];

    #[must_use]
    const fn id(self) -> &'static str {
        match self {
            Self::Appearance => "appearance",
            Self::Playback => "playback",
            Self::Subtitles => "subtitles",
            Self::SocialLive => "social_live",
            Self::SystemAccount => "system_account",
        }
    }

    #[must_use]
    const fn label(self) -> &'static str {
        match self {
            Self::Appearance => "Tampilan",
            Self::Playback => "Pemutaran",
            Self::Subtitles => "Subtitle",
            Self::SocialLive => "Sosial & Live",
            Self::SystemAccount => "Sistem & Akun",
        }
    }

    #[must_use]
    const fn subtitle(self) -> &'static str {
        match self {
            Self::Appearance => "Tema warna termasuk Netflix & Spotify, wallpaper chat, tema musiman, dan intro.",
            Self::Playback => "Server, kualitas, rasio gambar, suara, otomatisasi episode, dan pratinjau beranda.",
            Self::Subtitles => "Bahasa otomatis, gaya standar Netflix, subtitle kedua, dan offset lokal.",
            Self::SocialLive => "Sinkronisasi Nonton Bareng pasangan dan pengaturan Live Chat.",
            Self::SystemAccount => "Versi aplikasi, pembaruan otomatis, cache lokal, dan pintasan keyboard.",
        }
    }

    #[must_use]
    const fn icon(self) -> &'static str {
        match self {
            Self::Appearance => ICON_PALETTE,
            Self::Playback => ICON_TUNE,
            Self::Subtitles => ICON_SUBTITLES,
            Self::SocialLive => ICON_USERS,
            Self::SystemAccount => ICON_DATABASE,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
enum SettingItemId {
    ThemeMode,
    ThemePresets,
    ThemeSwatches,
    ChatWallpaper,
    SeasonalTheme,
    HarryPotterTheme,
    StartupIntro,
    PreferredProvider,
    PreferredQuality,
    EpisodeAutomation,
    PictureSoundDefaults,
    HomeHoverDefaults,
    SubLanguage,
    SubAppearance,
    DoubleSubtitles,
    SubLocalOffsets,
    WatchPartySettings,
    LiveChatSettings,
    AccountUpdate,
    StorageCache,
    KeyboardShortcuts,
}

#[derive(Debug, Clone, Copy)]
struct SettingIndexEntry {
    id: SettingItemId,
    category: SettingsCategory,
    title: &'static str,
    desc: &'static str,
    keywords: &'static str,
    collapsible: bool,
}

const SETTINGS_INDEX: [SettingIndexEntry; 21] = [
    // 1. Tampilan
    SettingIndexEntry {
        id: SettingItemId::ThemeMode,
        category: SettingsCategory::Appearance,
        title: "Mode Gelap & Terang",
        desc: "Beralih cepat antara tampilan gelap nyaman di mata atau mode terang.",
        keywords: "tampilan tema theme dark light mode gelap terang",
        collapsible: false,
    },
    SettingIndexEntry {
        id: SettingItemId::ThemePresets,
        category: SettingsCategory::Appearance,
        title: "Preset Tema Kurasi",
        desc: "Pilih palet warna siap pakai termasuk Netflix & Spotify untuk akun aktif.",
        keywords: "tampilan tema preset netflix spotify charcoal linen obsidian porcelain pine sandstone warna",
        collapsible: false,
    },
    SettingIndexEntry {
        id: SettingItemId::ThemeSwatches,
        category: SettingsCategory::Appearance,
        title: "Warna Aksen & Latar Kustom",
        desc: "Sesuaikan warna aksen tombol dan kanvas utama secara mandiri.",
        keywords: "tampilan warna aksen accent latar kanvas primary swatch kustom",
        collapsible: true,
    },
    SettingIndexEntry {
        id: SettingItemId::ChatWallpaper,
        category: SettingsCategory::Appearance,
        title: "Wallpaper Chat & Pratinjau",
        desc: "Atur latar percakapan pasangan beserta tingkat redup wallpaper.",
        keywords: "tampilan wallpaper chat redupkan dimming pratinjau doodle twilight sakura ocean forest sand",
        collapsible: true,
    },
    SettingIndexEntry {
        id: SettingItemId::SeasonalTheme,
        category: SettingsCategory::Appearance,
        title: "Tema Musiman & Perayaan",
        desc: "Efek musiman otomatis sesuai kalender atau pilih tema perayaan untuk pratinjau.",
        keywords: "tema musiman seasonal natal christmas salju snow tahun baru imlek valentine ramadan lebaran hut ri anniversary halloween otomatis",
        collapsible: true,
    },
    SettingIndexEntry {
        id: SettingItemId::HarryPotterTheme,
        category: SettingsCategory::Appearance,
        title: "Tema Harry Potter & Asrama Hogwarts",
        desc: "Aktifkan nuansa Hogwarts di player dan pilih asrama untuk Savero & Soffie.",
        keywords: "tema harry potter wizarding world hogwarts asrama house gryffindor slytherin ravenclaw hufflepuff savero soffie",
        collapsible: true,
    },
    SettingIndexEntry {
        id: SettingItemId::StartupIntro,
        category: SettingsCategory::Appearance,
        title: "Intro Sinematik & Chime Pembuka",
        desc: "Animasi pembuka saat membuka aplikasi dan nada chime harmonik.",
        keywords: "intro sinematik startup buka app chime suara harmonik pratinjau replay",
        collapsible: true,
    },
    // 2. Pemutaran
    SettingIndexEntry {
        id: SettingItemId::PreferredProvider,
        category: SettingsCategory::Playback,
        title: "Server Streaming Default",
        desc: "Pilih server pemutaran utama yang dicoba lebih dulu saat membuka tayangan.",
        keywords: "player kualitas server streaming utama cepat anime cadangan",
        collapsible: false,
    },
    SettingIndexEntry {
        id: SettingItemId::PreferredQuality,
        category: SettingsCategory::Playback,
        title: "Kualitas Video Default",
        desc: "Target resolusi stream pilihan (tersimpan otomatis saat diubah di player).",
        keywords: "player kualitas video resolusi quality auto 4k 2160p 1080p 720p 480p hd",
        collapsible: false,
    },
    SettingIndexEntry {
        id: SettingItemId::EpisodeAutomation,
        category: SettingsCategory::Playback,
        title: "Episode, Skip Intro & Filter Anime",
        desc: "Putar episode berikutnya otomatis, lewati intro, dan filter episode filler anime.",
        keywords: "episode skip auto next intro opening recap anime filler canon sembunyikan lewati otomatis",
        collapsible: false,
    },
    SettingIndexEntry {
        id: SettingItemId::PictureSoundDefaults,
        category: SettingsCategory::Playback,
        title: "Rasio Gambar & Mode Suara Default",
        desc: "Zoom gambar default (Normal hingga 133%) dan preset pemrosesan suara.",
        keywords: "player gambar rasio zoom crop letterbox sound suara audio dialog malam night",
        collapsible: true,
    },
    SettingIndexEntry {
        id: SettingItemId::HomeHoverDefaults,
        category: SettingsCategory::Playback,
        title: "Beranda, Studio Hub & Pratinjau Hover",
        desc: "Pilihan studio utama di Beranda serta perilaku trailer otomatis saat hover.",
        keywords: "beranda jelajah discover studio hub platform default netflix prime video disney apple tv max crunchyroll hover trailer youtube bisu mute",
        collapsible: true,
    },
    // 3. Subtitle
    SettingIndexEntry {
        id: SettingItemId::SubLanguage,
        category: SettingsCategory::Subtitles,
        title: "Bahasa & Sumber Subtitle Otomatis",
        desc: "Bahasa subtitle bawaan serta prioritas sumber subtitle saat tayangan dimulai.",
        keywords: "subtitle bahasa language indonesia id english en melayu ms matikan off bawaan prioritas",
        collapsible: false,
    },
    SettingIndexEntry {
        id: SettingItemId::SubAppearance,
        category: SettingsCategory::Subtitles,
        title: "Gaya Subtitle Utama",
        desc: "Pratinjau langsung standar Netflix, jenis font, bayangan tepi, warna, ukuran, dan posisi.",
        keywords: "subtitle gaya netflix font arial open sans consolas serif bayangan drop shadow outline warna ukuran latar jendela opacity posisi vertikal",
        collapsible: false,
    },
    SettingIndexEntry {
        id: SettingItemId::DoubleSubtitles,
        category: SettingsCategory::Subtitles,
        title: "Subtitle Kedua (Double Sub)",
        desc: "Atur posisi, skala font, warna teks, dan bahasa default untuk subtitle kedua.",
        keywords: "subtitle double sub dual kedua posisi atas tengah tumpuk skala font warna emas perak biru putih bahasa en id ko ja",
        collapsible: true,
    },
    SettingIndexEntry {
        id: SettingItemId::SubLocalOffsets,
        category: SettingsCategory::Subtitles,
        title: "Offset Subtitle Lokal Tersimpan",
        desc: "Lihat jumlah penyesuaian timing subtitle lokal dan tombol reset.",
        keywords: "subtitle offset lokal sinkronisasi sync timing reset hapus",
        collapsible: true,
    },
    // 4. Sosial & Live
    SettingIndexEntry {
        id: SettingItemId::WatchPartySettings,
        category: SettingsCategory::SocialLive,
        title: "Nonton Bareng Pasangan",
        desc: "Sinkronisasi buffering, gabung otomatis saat telepon, dan toleransi drift.",
        keywords: "nonton bareng watch party buffering tunggu jeda otomatis gabung telepon call drift sinkronisasi",
        collapsible: false,
    },
    SettingIndexEntry {
        id: SettingItemId::LiveChatSettings,
        category: SettingsCategory::SocialLive,
        title: "Live Chat (Posisi, Opasitas & Filter)",
        desc: "Aktifkan Live Chat, pilih posisi anchor, transparansi, kecepatan, dan filter riwayat.",
        keywords: "live chat danmaku aktifkan anchor posisi panel kanan kiri bawah atas melayang opasitas kecepatan filter penulis timestamp auto scroll",
        collapsible: true,
    },
    // 5. Sistem & Akun
    SettingIndexEntry {
        id: SettingItemId::AccountUpdate,
        category: SettingsCategory::SystemAccount,
        title: "Akun, Versi & Pembaruan",
        desc: "Informasi versi aplikasi, cek pembaruan terverifikasi, dan keluar akun.",
        keywords: "akun account keluar logout sign out versi version update pembaruan cek pasang",
        collapsible: false,
    },
    SettingIndexEntry {
        id: SettingItemId::StorageCache,
        category: SettingsCategory::SystemAccount,
        title: "Penyimpanan & Cache Lokal",
        desc: "Pantau dan bersihkan cache audio, subtitle, artwork, beranda, ulasan, dan anime.",
        keywords: "penyimpanan storage cache lokal bersihkan hapus clear audio subtitle artwork skip beranda ulasan kritikus anime filler kb mb disk",
        collapsible: true,
    },
    SettingIndexEntry {
        id: SettingItemId::KeyboardShortcuts,
        category: SettingsCategory::SystemAccount,
        title: "Pintasan Keyboard",
        desc: "Daftar shortcut global aplikasi dan kontrol cepat di dalam Cinema Player.",
        keywords: "pintasan keyboard shortcut hotkey ctrl+k ctrl+d ctrl+, alt space k m f t s n c l esc [ ] \\ tunda percepat subtitle offset",
        collapsible: true,
    },
];

/// Case-insensitive multi-token search matcher across setting title, description, and keywords.
/// Returns `true` for empty queries, or when every whitespace-separated token appears in at least
/// one of `title`, `desc`, or `keywords`.
#[must_use]
pub fn matches_settings_query(query: &str, title: &str, desc: &str, keywords: &str) -> bool {
    let trimmed = query.trim();
    if trimmed.is_empty() {
        return true;
    }
    let q_lc = trimmed.to_lowercase();
    let title_lc = title.to_lowercase();
    let desc_lc = desc.to_lowercase();
    let kw_lc = keywords.to_lowercase();

    q_lc.split_whitespace().all(|token| {
        title_lc.contains(token) || desc_lc.contains(token) || kw_lc.contains(token)
    })
}

#[must_use]
fn format_bytes_human(bytes: u64) -> String {
    const KB: f64 = 1024.0;
    const MB: f64 = 1024.0 * 1024.0;
    const GB: f64 = 1024.0 * 1024.0 * 1024.0;
    if bytes == 0 {
        return "0 KB".to_owned();
    }
    let b = bytes as f64;
    if b < MB {
        let kb = (b / KB).max(0.1);
        if kb < 10.0 {
            format!("{kb:.1} KB")
        } else {
            format!("{:.0} KB", kb.round())
        }
    } else if b < GB {
        format!("{:.1} MB", b / MB)
    } else {
        format!("{:.2} GB", b / GB)
    }
}

fn clear_cache_and_refresh(
    mut state: AppState,
    mut cache_stats: Signal<DesktopCacheStats>,
    bucket: &'static str,
    label: &'static str,
) {
    storage::clear_desktop_cache_bucket(bucket);
    match bucket {
        "critic" => state.critic_reviews_cache.write().clear(),
        "filler" => state.anime_filler_cache.write().clear(),
        "all" => {
            state.critic_reviews_cache.write().clear();
            state.anime_filler_cache.write().clear();
        }
        _ => {}
    }
    cache_stats.set(storage::inspect_desktop_cache_stats());
    state.show_toast(format!("Cache {label} dibersihkan"));
}

#[component]
fn SgToggle(
    checked: bool,
    label: &'static str,
    on_toggle: EventHandler<MouseEvent>,
) -> Element {
    rsx! {
        button {
            r#type: "button",
            role: "switch",
            "aria-checked": if checked { "true" } else { "false" },
            "aria-label": "{label}",
            class: if checked { "sg-switch active" } else { "sg-switch" },
            onclick: move |ev| on_toggle.call(ev),
            span { class: "sg-switch-thumb" }
        }
    }
}

#[component]
pub fn SettingsModalView() -> Element {
    let mut state = use_context::<AppState>();
    let mut active_cat = use_signal(|| SettingsCategory::Appearance);
    let mut search_q = use_signal(String::new);
    let mut expanded_subs = use_signal(HashSet::<SettingItemId>::new);
    let checking_upd = use_signal(|| false);
    let cache_stats = use_signal(storage::inspect_desktop_cache_stats);

    let prefs = (state.prefs)();
    let cfg = (state.config)();
    let profile = (state.profile)();
    let cloud_synced = (state.theme_cloud_synced)();
    let profile_label = profile.map_or("Akun", CoupleProfile::as_str);

    let q_raw = search_q();
    let q_trimmed = q_raw.trim().to_owned();
    let is_searching = !q_trimmed.is_empty();

    let matched_entries: Vec<&SettingIndexEntry> = if is_searching {
        SETTINGS_INDEX
            .iter()
            .filter(|entry| {
                matches_settings_query(&q_trimmed, entry.title, entry.desc, entry.keywords)
            })
            .collect()
    } else {
        let cur_cat = active_cat();
        SETTINGS_INDEX
            .iter()
            .filter(|entry| entry.category == cur_cat)
            .collect()
    };

    let total_search_matches = if is_searching {
        matched_entries.len()
    } else {
        0
    };

    let count_for_cat = |cat: SettingsCategory| -> usize {
        if !is_searching {
            return 0;
        }
        SETTINGS_INDEX
            .iter()
            .filter(|entry| {
                entry.category == cat
                    && matches_settings_query(&q_trimmed, entry.title, entry.desc, entry.keywords)
            })
            .count()
    };

    let selected_cat = active_cat();

    rsx! {
        div { class: "sg-shell stage-fade",
            // 1. Top Header Strip (`sg-head`)
            div { class: "sg-head",
                div { class: "sg-head-left",
                    if let Some(p) = profile {
                        img {
                            class: "sg-avatar",
                            src: state.chibi_url(p, &(state.my_mood)()),
                            alt: "{profile_label}",
                        }
                    }
                    div { class: "sg-head-copy",
                        span { class: "sg-title", "Pengaturan ({profile_label})" }
                        span { class: "sg-sync-pill presence-pill",
                            SvgIcon {
                                path: ICON_CLOUD_CHECK,
                                size: 12,
                                color: if cloud_synced {
                                    "var(--sem-success)".to_owned()
                                } else {
                                    "var(--secondary-ink)".to_owned()
                                },
                            }
                            span {
                                if cloud_synced {
                                    "Cloud Sync"
                                } else {
                                    "v{cfg.app_version}"
                                }
                            }
                        }
                    }
                }

                div { class: "sg-head-right",
                    div { class: "sg-search-wrap",
                        SvgIcon { path: ICON_SEARCH, size: 14, color: "var(--muted-ink)".to_owned() }
                        input {
                            class: "sg-search-input",
                            r#type: "text",
                            placeholder: "Cari pengaturan, shortcut, tema…",
                            value: "{q_raw}",
                            oninput: move |ev| search_q.set(ev.value()),
                        }
                        if !q_raw.is_empty() {
                            button {
                                class: "sg-search-clear",
                                r#type: "button",
                                title: "Bersihkan pencarian",
                                "aria-label": "Bersihkan pencarian",
                                onclick: move |_| search_q.set(String::new()),
                                SvgIcon { path: ICON_CLOSE, size: 13 }
                            }
                        }
                    }

                    button {
                        class: "atv-circle-btn sg-close-btn",
                        r#type: "button",
                        title: "Tutup Pengaturan",
                        "aria-label": "Tutup Pengaturan",
                        onclick: move |_| state.settings_open.set(false),
                        SvgIcon { path: ICON_CLOSE, size: 15 }
                    }
                }
            }

            // 2. 2-Pane Body (`sg-body`)
            div { class: "sg-body",
                // Left Sidebar (`sg-nav`)
                aside { class: "sg-nav",
                    if is_searching {
                        div { class: "sg-nav-item active sg-nav-search-active",
                            SvgIcon { path: ICON_SEARCH, size: 15 }
                            span { class: "sg-nav-label truncate", "Hasil Pencarian" }
                            span { class: "sg-nav-badge tnum", "{total_search_matches}" }
                        }
                        div { class: "sg-nav-sep" }
                    }

                    for cat in SettingsCategory::ALL {
                        {
                            let cat_matches = count_for_cat(cat);
                            let is_active = !is_searching && selected_cat == cat;
                            let is_dim = is_searching && cat_matches == 0;
                            let item_cls = if is_active {
                                "sg-nav-item active"
                            } else if is_dim {
                                "sg-nav-item is-dim"
                            } else {
                                "sg-nav-item"
                            };
                            rsx! {
                                button {
                                    key: "sg-nav-{cat.id()}",
                                    r#type: "button",
                                    class: "{item_cls}",
                                    onclick: move |_| {
                                        if is_searching {
                                            search_q.set(String::new());
                                        }
                                        active_cat.set(cat);
                                    },
                                    SvgIcon { path: cat.icon(), size: 15 }
                                    span { class: "sg-nav-label truncate", "{cat.label()}" }
                                    if is_searching && cat_matches > 0 {
                                        span { class: "sg-nav-badge tnum", "{cat_matches}" }
                                    }
                                }
                            }
                        }
                    }
                }

                // Right Content Pane (`sg-main`)
                div { class: "sg-main",
                    if is_searching {
                        div { class: "sg-search-banner",
                            div { class: "sg-search-banner-copy",
                                SvgIcon { path: ICON_SEARCH, size: 15 }
                                span { class: "sg-search-banner-text",
                                    "Hasil Pencarian: {total_search_matches} pengaturan untuk \"{q_trimmed}\""
                                }
                            }
                            button {
                                class: "btn-ghost",
                                r#type: "button",
                                onclick: move |_| search_q.set(String::new()),
                                "Reset"
                            }
                        }
                    } else {
                        div { class: "sg-pane-head",
                            div { class: "sg-pane-title-row",
                                SvgIcon { path: selected_cat.icon(), size: 17 }
                                h2 { class: "sg-pane-title", "{selected_cat.label()}" }
                            }
                            p { class: "sg-pane-sub", "{selected_cat.subtitle()}" }
                        }
                    }

                    if is_searching && matched_entries.is_empty() {
                        div { class: "sg-empty",
                            div { class: "sg-empty-icon",
                                SvgIcon { path: ICON_SEARCH, size: 22, color: "var(--muted-ink)".to_owned() }
                            }
                            div { class: "sg-empty-title",
                                "Tidak ada pengaturan yang cocok dengan \"{q_trimmed}\""
                            }
                            p { class: "sg-empty-sub",
                                "Coba kata kunci lain seperti tema, subtitle, double sub, live chat, hogwarts, cache, atau shortcut."
                            }
                            button {
                                class: "btn-secondary",
                                r#type: "button",
                                onclick: move |_| search_q.set(String::new()),
                                SvgIcon { path: ICON_ROTATE_CCW, size: 14 }
                                "Reset Pencarian"
                            }
                        }
                    } else {
                        div { class: "sg-stack",
                            for entry in matched_entries {
                                {
                                    let cat = entry.category;
                                    let item_id = entry.id;
                                    let key_id = item_id as u8;
                                    let is_collapsible = entry.collapsible && !is_searching;
                                    let is_open = !is_collapsible || expanded_subs.read().contains(&item_id);
                                    let summary_badge = setting_summary_badge(item_id, &prefs, &cache_stats());
                                    let body = if is_open {
                                        render_setting_body(
                                            item_id,
                                            state,
                                            &prefs,
                                            profile_label,
                                            checking_upd,
                                            cache_stats,
                                        )
                                    } else {
                                        rsx! {}
                                    };
                                    rsx! {
                                        section {
                                            key: "sg-entry-{key_id}",
                                            class: if is_collapsible && !is_open {
                                                "sg-card is-collapsed"
                                            } else {
                                                "sg-card"
                                            },
                                            if is_searching {
                                                div { class: "sg-card-cat-row",
                                                    button {
                                                        r#type: "button",
                                                        class: "sg-cat-pill",
                                                        title: "Buka kategori {cat.label()}",
                                                        onclick: move |_| {
                                                            search_q.set(String::new());
                                                            active_cat.set(cat);
                                                        },
                                                        SvgIcon { path: cat.icon(), size: 12 }
                                                        span { "{cat.label()}" }
                                                    }
                                                }
                                            }
                                            if is_collapsible {
                                                button {
                                                    r#type: "button",
                                                    class: if is_open { "sg-disclosure-head is-open" } else { "sg-disclosure-head" },
                                                    "aria-expanded": if is_open { "true" } else { "false" },
                                                    onclick: move |_| {
                                                        let mut set = expanded_subs.write();
                                                        if !set.remove(&item_id) {
                                                            set.insert(item_id);
                                                        }
                                                    },
                                                    div { class: "sg-disclosure-copy",
                                                        span { class: "sg-disclosure-title", "{entry.title}" }
                                                        if !is_open {
                                                            span { class: "sg-disclosure-desc truncate", "{entry.desc}" }
                                                        }
                                                    }
                                                    div { class: "sg-disclosure-right",
                                                        if !summary_badge.is_empty() {
                                                            span { class: "sg-disclosure-val tnum", "{summary_badge}" }
                                                        }
                                                        span {
                                                            class: if is_open { "sg-disclosure-chev is-open" } else { "sg-disclosure-chev" },
                                                            SvgIcon { path: ICON_CHEVRON_RIGHT, size: 14 }
                                                        }
                                                    }
                                                }
                                                if is_open {
                                                    div { class: "sg-disclosure-body",
                                                        {body}
                                                    }
                                                }
                                            } else {
                                                {body}
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

fn setting_summary_badge(
    id: SettingItemId,
    prefs: &DesktopPreferences,
    stats: &DesktopCacheStats,
) -> String {
    match id {
        SettingItemId::ThemeSwatches => {
            if prefs.theme.custom_accent_hex.is_some() || prefs.theme.custom_primary_hex.is_some() {
                "Kustom".to_owned()
            } else {
                "Preset".to_owned()
            }
        }
        SettingItemId::ChatWallpaper => CHAT_WALLPAPERS
            .iter()
            .find(|w| w.id == prefs.theme.chat_wallpaper)
            .map_or("Polos", |w| w.label)
            .to_owned(),
        SettingItemId::SeasonalTheme => {
            if prefs.seasonal_theme_enabled {
                "Aktif".to_owned()
            } else {
                "Mati".to_owned()
            }
        }
        SettingItemId::HarryPotterTheme => {
            if prefs.show_theme_enabled {
                prefs.hogwarts_house_savero.label().to_owned()
            } else {
                "Mati".to_owned()
            }
        }
        SettingItemId::StartupIntro => {
            if prefs.startup_intro_enabled {
                "Aktif".to_owned()
            } else {
                "Mati".to_owned()
            }
        }
        SettingItemId::PictureSoundDefaults => format!(
            "{} / {}",
            prefs.picture_audio_default.zoom.label(),
            prefs.picture_audio_default.sound_preset.label()
        ),
        SettingItemId::HomeHoverDefaults => {
            if prefs.hover_trailer_enabled {
                "Trailer Aktif".to_owned()
            } else {
                "Trailer Mati".to_owned()
            }
        }
        SettingItemId::DoubleSubtitles => prefs
            .default_secondary_sub_lang
            .as_deref()
            .map(|l| l.to_ascii_uppercase())
            .unwrap_or_else(|| "Mati".to_owned()),
        SettingItemId::SubLocalOffsets => format!("{} item", prefs.subtitle_offsets.len()),
        SettingItemId::LiveChatSettings => {
            if prefs.live_chat_enabled {
                prefs.live_chat_anchor.short_label().to_owned()
            } else {
                "Mati".to_owned()
            }
        }
        SettingItemId::StorageCache => format_bytes_human(stats.total_bytes),
        SettingItemId::KeyboardShortcuts => "15 shortcut".to_owned(),
        _ => String::new(),
    }
}

fn render_setting_body(
    id: SettingItemId,
    state: AppState,
    prefs: &DesktopPreferences,
    profile_label: &str,
    checking_upd: Signal<bool>,
    cache_stats: Signal<DesktopCacheStats>,
) -> Element {
    match id {
        SettingItemId::ThemeMode => render_theme_mode(state, prefs),
        SettingItemId::ThemePresets => render_theme_presets(state, prefs),
        SettingItemId::ThemeSwatches => render_theme_swatches(state, prefs),
        SettingItemId::ChatWallpaper => render_chat_wallpaper(state, prefs, profile_label),
        SettingItemId::SeasonalTheme => render_seasonal_theme(state, prefs),
        SettingItemId::HarryPotterTheme => render_harry_potter_theme(state, prefs),
        SettingItemId::StartupIntro => render_startup_intro(state, prefs),
        SettingItemId::PreferredProvider => render_preferred_provider(state, prefs),
        SettingItemId::PreferredQuality => render_preferred_quality(state, prefs),
        SettingItemId::EpisodeAutomation => rsx! {
            {render_auto_next_episode(state, prefs)}
            div { class: "sg-divider" }
            {render_auto_skip_intro(state, prefs)}
            div { class: "sg-divider" }
            {render_anime_filler(state, prefs)}
        },
        SettingItemId::PictureSoundDefaults => rsx! {
            {render_default_zoom(state, prefs)}
            div { class: "sg-divider" }
            {render_default_sound_mode(state, prefs)}
        },
        SettingItemId::HomeHoverDefaults => rsx! {
            {render_default_platform(state, prefs)}
            div { class: "sg-divider" }
            {render_hover_trailer_enabled(state, prefs)}
            div { class: "sg-divider" }
            {render_hover_trailer_muted(state, prefs)}
        },
        SettingItemId::SubLanguage => render_sub_language(state, prefs),
        SettingItemId::SubAppearance => render_sub_appearance(state, prefs),
        SettingItemId::DoubleSubtitles => render_double_subtitles(state, prefs),
        SettingItemId::SubLocalOffsets => render_sub_local_offsets(state, prefs),
        SettingItemId::WatchPartySettings => rsx! {
            {render_wp_auto_wait(state, prefs)}
            div { class: "sg-divider" }
            {render_wp_auto_join_call(state, prefs)}
            div { class: "sg-divider" }
            {render_wp_drift_tolerance(state, prefs)}
        },
        SettingItemId::LiveChatSettings => rsx! {
            {render_live_chat_enabled_anchor(state, prefs)}
            div { class: "sg-divider" }
            {render_live_chat_motion(state, prefs)}
            div { class: "sg-divider" }
            {render_live_chat_behavior(state, prefs)}
        },
        SettingItemId::AccountUpdate => {
            render_account_update(state, checking_upd, profile_label)
        }
        SettingItemId::StorageCache => render_storage_cache(state, cache_stats),
        SettingItemId::KeyboardShortcuts => render_keyboard_shortcuts(),
    }
}

// ============================================================================
// Category 1: Tampilan
// ============================================================================

fn render_theme_mode(state: AppState, prefs: &DesktopPreferences) -> Element {
    let is_light = prefs.theme.resolve().is_light;
    rsx! {
        div { class: "sg-row",
            div { class: "sg-row-copy",
                div { class: "sg-row-title", "Mode Gelap & Terang" }
                div { class: "sg-row-desc",
                    "Pilih tampilan gelap untuk sesi nonton malam atau terang untuk membaca santai."
                }
            }
            div { class: "sg-seg",
                button {
                    r#type: "button",
                    class: if !is_light { "sg-seg-btn active" } else { "sg-seg-btn" },
                    onclick: move |_| {
                        let mut next = (state.prefs)();
                        if next.theme.resolve().is_light {
                            next.theme.preset_id = "warm-charcoal".to_owned();
                            next.theme.theme_mode = "dark".to_owned();
                            next.theme.custom_primary_hex = None;
                            next.theme.custom_accent_hex = None;
                            next.theme.custom_secondary_hex = None;
                            state.save_prefs(next);
                        }
                    },
                    SvgIcon { path: ICON_MOON, size: 13 }
                    span { "Gelap" }
                }
                button {
                    r#type: "button",
                    class: if is_light { "sg-seg-btn active" } else { "sg-seg-btn" },
                    onclick: move |_| {
                        let mut next = (state.prefs)();
                        if !next.theme.resolve().is_light {
                            next.theme.preset_id = "warm-linen".to_owned();
                            next.theme.theme_mode = "light".to_owned();
                            next.theme.custom_primary_hex = None;
                            next.theme.custom_accent_hex = None;
                            next.theme.custom_secondary_hex = None;
                            state.save_prefs(next);
                        }
                    },
                    SvgIcon { path: ICON_SUN, size: 13 }
                    span { "Terang" }
                }
            }
        }
    }
}

fn render_theme_presets(state: AppState, prefs: &DesktopPreferences) -> Element {
    rsx! {
        div { class: "sg-card-head",
            div { class: "sg-row-copy",
                div { class: "sg-card-title", "Preset Tema Kurasi" }
                div { class: "sg-card-desc",
                    "Delapan palet termasuk Netflix & Spotify dengan kontras terkalibrasi otomatis."
                }
            }
        }
        div { class: "sg-preset-grid",
            for preset in CURATED_PRESETS {
                {
                    let is_active = prefs.theme.preset_id == preset.id
                        && prefs.theme.custom_primary_hex.is_none()
                        && prefs.theme.custom_accent_hex.is_none();
                    rsx! {
                        button {
                            key: "sg-preset-{preset.id}",
                            r#type: "button",
                            class: if is_active { "studio-preset-btn active" } else { "studio-preset-btn" },
                            onclick: move |_| {
                                let mut next = (state.prefs)();
                                next.theme.preset_id = preset.id.to_owned();
                                next.theme.theme_mode = if preset.primary.relative_luminance() >= 0.34 {
                                    "light".to_owned()
                                } else {
                                    "dark".to_owned()
                                };
                                next.theme.custom_primary_hex = None;
                                next.theme.custom_accent_hex = None;
                                next.theme.custom_secondary_hex = None;
                                state.save_prefs(next);
                            },
                            div { class: "sg-preset-dots",
                                span {
                                    class: "sg-preset-dot",
                                    style: "background:{preset.primary.hex_string()};",
                                }
                                span {
                                    class: "sg-preset-dot",
                                    style: "background:{preset.accent.hex_string()};",
                                }
                            }
                            span { class: "truncate sg-preset-name", "{preset.name}" }
                        }
                    }
                }
            }
        }
    }
}

fn render_theme_swatches(state: AppState, prefs: &DesktopPreferences) -> Element {
    let palette = prefs.theme.resolve();
    let active_accent_hex = palette.accent.hex_string();
    let active_primary_hex = palette.canvas.hex_string();

    rsx! {
        div { class: "sg-swatch-group",
            span { class: "sg-swatch-label", "Warna Aksen" }
            div { class: "studio-swatch-row",
                for (name, col) in ACCENT_SWATCHES {
                    {
                        let hex = col.hex_string();
                        let active = active_accent_hex.eq_ignore_ascii_case(&hex);
                        rsx! {
                            button {
                                key: "sg-acc-{name}",
                                r#type: "button",
                                class: if active { "studio-swatch active" } else { "studio-swatch" },
                                title: "{name}",
                                "aria-label": "Warna aksen {name}",
                                style: "background:{hex};",
                                onclick: move |_| {
                                    let mut next = (state.prefs)();
                                    next.theme.custom_accent_hex = Some(hex.clone());
                                    state.save_prefs(next);
                                },
                            }
                        }
                    }
                }
            }
        }

        div { class: "sg-divider" }

        div { class: "sg-swatch-group",
            span { class: "sg-swatch-label", "Warna Latar" }
            div { class: "studio-swatch-row",
                for (name, col) in PRIMARY_SWATCHES {
                    {
                        let hex = col.hex_string();
                        let active = active_primary_hex.eq_ignore_ascii_case(&hex);
                        rsx! {
                            button {
                                key: "sg-pri-{name}",
                                r#type: "button",
                                class: if active { "studio-swatch active" } else { "studio-swatch" },
                                title: "{name}",
                                "aria-label": "Warna latar {name}",
                                style: "background:{hex};",
                                onclick: move |_| {
                                    let mut next = (state.prefs)();
                                    next.theme.custom_primary_hex = Some(hex.clone());
                                    next.theme.theme_mode = if col.relative_luminance() >= 0.34 {
                                        "light".to_owned()
                                    } else {
                                        "dark".to_owned()
                                    };
                                    state.save_prefs(next);
                                },
                            }
                        }
                    }
                }
            }
        }
    }
}

fn render_chat_wallpaper(
    state: AppState,
    prefs: &DesktopPreferences,
    profile_label: &str,
) -> Element {
    let palette = prefs.theme.resolve();
    let dim_pct = (f64::from(prefs.theme.wallpaper_dimming) / 72.0 * 100.0).clamp(0.0, 100.0);
    let wp_bg = prefs.theme.chat_wallpaper_css();
    let wp_is_doodle = prefs.theme.chat_wallpaper == "softDoodle";
    let wp_dim_alpha = if prefs.theme.chat_wallpaper == "none" {
        0.0
    } else {
        f64::from(prefs.theme.wallpaper_dimming) / 100.0
    };
    let wp_dim_color = if palette.is_light {
        format!(
            "rgba(255,255,255,{:.2})",
            (0.45 - wp_dim_alpha * 0.55).clamp(0.0, 0.55)
        )
    } else {
        format!("rgba(0,0,0,{wp_dim_alpha:.2})")
    };

    rsx! {
        div { class: "sg-card-head",
            div { class: "sg-title-with-icon",
                SvgIcon { path: ICON_WALLPAPER, size: 15 }
                span { class: "sg-card-title", "Wallpaper Chat" }
            }
        }

        div {
            class: "studio-chat-preview",
            style: if wp_is_doodle {
                format!("background-color:var(--canvas);background-image:{wp_bg};background-size:22px 22px;")
            } else {
                format!("background:{wp_bg};")
            },
            div { style: "position:absolute;inset:0;background:{wp_dim_color};pointer-events:none;" }
            div { style: "position:relative;z-index:1;display:flex;flex-direction:column;gap:8px;",
                div {
                    style: "align-self:flex-start;max-width:78%;padding:8px 12px;border-radius:14px;border-bottom-left-radius:4px;background:var(--incoming-bubble);color:var(--incoming-ink);font-size:12px;",
                    "Tema baru tampil tenang dan nyaman di layar laptop"
                }
                div {
                    style: "align-self:flex-end;max-width:78%;padding:8px 12px;border-radius:14px;border-bottom-right-radius:4px;background:var(--accent);color:var(--accent-ink);font-size:12px;font-weight:500;",
                    "Tersimpan otomatis khusus akun {profile_label}"
                }
            }
        }

        div { class: "sg-pill-row",
            for wp in CHAT_WALLPAPERS {
                {
                    let active = prefs.theme.chat_wallpaper == wp.id;
                    rsx! {
                        button {
                            key: "sg-wp-{wp.id}",
                            r#type: "button",
                            class: if active { "sg-pill active" } else { "sg-pill" },
                            onclick: move |_| {
                                let mut next = (state.prefs)();
                                next.theme.chat_wallpaper = wp.id.to_owned();
                                state.save_prefs(next);
                            },
                            "{wp.label}"
                        }
                    }
                }
            }
        }

        if prefs.theme.chat_wallpaper != "none" {
            div { class: "sg-slider-row",
                span { class: "sg-slider-label", "Redupkan" }
                input {
                    class: "range-slider",
                    style: "background:linear-gradient(90deg, var(--accent) {dim_pct:.1}%, color-mix(in srgb, var(--ink) 16%, transparent) {dim_pct:.1}%);",
                    r#type: "range",
                    min: "0",
                    max: "72",
                    value: "{prefs.theme.wallpaper_dimming}",
                    oninput: move |ev| {
                        if let Ok(v) = ev.value().parse::<u8>() {
                            let mut next = (state.prefs)();
                            next.theme.wallpaper_dimming = v.min(72);
                            state.save_prefs(next);
                        }
                    },
                }
                span { class: "sg-slider-val tnum", "{prefs.theme.wallpaper_dimming}%" }
            }
        }
    }
}

// ============================================================================
// Category 2: Beranda & Jelajah
// ============================================================================

fn render_default_platform(state: AppState, prefs: &DesktopPreferences) -> Element {
    rsx! {
        div { class: "sg-card-head",
            div { class: "sg-row-copy",
                div { class: "sg-card-title", "Default Studio Hub Platform" }
                div { class: "sg-card-desc",
                    "Studio yang dibuka otomatis pada rak Studio Hub di Beranda Cinema."
                }
            }
        }

        div { class: "sg-pill-row",
            for plat in CINEMA_PLATFORMS {
                {
                    let active = prefs.preferred_platform_id.eq_ignore_ascii_case(plat.id);
                    rsx! {
                        button {
                            key: "sg-plat-{plat.id}",
                            r#type: "button",
                            class: if active { "sg-pill active" } else { "sg-pill" },
                            onclick: move |_| {
                                let mut next = (state.prefs)();
                                next.preferred_platform_id = plat.id.to_owned();
                                state.save_prefs(next);
                                state.load_platform_catalog(plat.id.to_owned(), "all", None);
                            },
                            "{plat.label}"
                        }
                    }
                }
            }
        }
    }
}

// ============================================================================
// Category 3: Hover & Trailer
// ============================================================================

fn render_hover_trailer_enabled(state: AppState, prefs: &DesktopPreferences) -> Element {
    rsx! {
        div { class: "sg-row",
            div { class: "sg-row-copy",
                div { class: "sg-row-title", "Putar Trailer YouTube Otomatis Saat Hover" }
                div { class: "sg-row-desc",
                    "Memutar cuplikan trailer saat kursor berhenti di atas kartu film atau serial di Beranda dan Jelajah."
                }
            }
            SgToggle {
                checked: prefs.hover_trailer_enabled,
                label: "Putar trailer YouTube otomatis saat hover",
                on_toggle: move |_| {
                    let mut next = (state.prefs)();
                    next.hover_trailer_enabled = !next.hover_trailer_enabled;
                    state.save_prefs(next);
                },
            }
        }
    }
}

fn render_hover_trailer_muted(state: AppState, prefs: &DesktopPreferences) -> Element {
    rsx! {
        div { class: "sg-row",
            div { class: "sg-row-copy",
                div { class: "sg-row-title", "Bisukan Trailer Hover Secara Default" }
                div { class: "sg-row-desc",
                    "Trailer dimulai tanpa suara; kamu tetap bisa menyalakan audio lewat tombol speaker di sudut kartu."
                }
            }
            SgToggle {
                checked: prefs.hover_trailer_muted_default,
                label: "Bisukan trailer hover secara default",
                on_toggle: move |_| {
                    let mut next = (state.prefs)();
                    next.hover_trailer_muted_default = !next.hover_trailer_muted_default;
                    state.save_prefs(next);
                },
            }
        }
    }
}

// ============================================================================
// Category 4: Player & Kualitas
// ============================================================================

fn render_preferred_provider(mut state: AppState, prefs: &DesktopPreferences) -> Element {
    let health = (state.provider_health)();

    rsx! {
        div { class: "sg-card-head",
            div { class: "sg-row-copy",
                div { class: "sg-card-title", "Server Streaming Default" }
                div { class: "sg-card-desc",
                    "Pilih satu dari 8 server utama. Server tetap bisa diganti langsung kapan saja di dalam player."
                }
            }
        }

        div { class: "sg-pill-row",
            for prov in EmbedProviderId::ALL {
                {
                    let active = prefs.preferred_provider == prov;
                    let ping_ms = health
                        .iter()
                        .find(|h| h.provider == prov && h.ok)
                        .and_then(|h| h.ping_ms);
                    rsx! {
                        button {
                            key: "sg-prov-{prov.as_str()}",
                            r#type: "button",
                            class: if active { "sg-pill active" } else { "sg-pill" },
                            onclick: move |_| {
                                let mut next = (state.prefs)();
                                next.preferred_provider = prov;
                                state.save_prefs(next);
                                if state.active_playback.peek().is_none() {
                                    state.active_provider.set(prov);
                                }
                            },
                            span { "{prov.display_name()}" }
                            if let Some(ms) = ping_ms {
                                span { class: "sg-pill-sub tnum", "{ms}ms" }
                            } else if prov.has_builtin_subtitles() {
                                span { class: "sg-pill-sub", "Sub" }
                            }
                        }
                    }
                }
            }
        }
    }
}

fn render_preferred_quality(state: AppState, prefs: &DesktopPreferences) -> Element {
    rsx! {
        div { class: "sg-card-head",
            div { class: "sg-row-copy",
                div { class: "sg-card-title", "Kualitas Video Default" }
                div { class: "sg-card-desc",
                    "Otomatis tersimpan juga setiap kali kamu mengganti resolusi di dalam player."
                }
            }
        }

        div { class: "sg-pill-row",
            for (q_val, q_lbl) in QUALITY_OPTIONS {
                {
                    let active = prefs.preferred_quality.eq_ignore_ascii_case(q_val);
                    rsx! {
                        button {
                            key: "sg-qual-{q_val}",
                            r#type: "button",
                            class: if active { "sg-pill active" } else { "sg-pill" },
                            onclick: move |_| {
                                let mut next = (state.prefs)();
                                next.preferred_quality = q_val.to_owned();
                                state.save_prefs(next);
                            },
                            "{q_lbl}"
                        }
                    }
                }
            }
        }
    }
}

fn render_default_zoom(state: AppState, prefs: &DesktopPreferences) -> Element {
    let cur_zoom = prefs.picture_audio_default.zoom;
    rsx! {
        div { class: "sg-card-head",
            div { class: "sg-row-copy",
                div { class: "sg-card-title", "Default Picture Zoom" }
                div { class: "sg-card-desc",
                    "Mengatur pembesaran frame video bawaan tanpa memotong subtitle atau kontrol HUD."
                }
            }
        }

        div { class: "sg-pill-row",
            for preset in PictureZoomPreset::ALL {
                {
                    let active = cur_zoom == preset;
                    rsx! {
                        button {
                            key: "sg-zoom-{preset.as_str()}",
                            r#type: "button",
                            class: if active { "sg-pill active" } else { "sg-pill" },
                            onclick: move |_| {
                                let mut pa = (state.prefs)().picture_audio_default;
                                pa.zoom = preset;
                                state.set_cinema_picture_audio(pa, true);
                            },
                            "{preset.label()}"
                        }
                    }
                }
            }
        }
    }
}

fn render_default_sound_mode(state: AppState, prefs: &DesktopPreferences) -> Element {
    let cur_sound = prefs.picture_audio_default.sound_preset;
    rsx! {
        div { class: "sg-card-head",
            div { class: "sg-row-copy",
                div { class: "sg-card-title", "Default Mode Suara" }
                div { class: "sg-card-desc", "{cur_sound.subtitle()}" }
            }
        }

        div { class: "sg-pill-row",
            for preset in SoundPreset::ALL {
                {
                    let active = cur_sound == preset;
                    rsx! {
                        button {
                            key: "sg-snd-{preset.as_str()}",
                            r#type: "button",
                            class: if active { "sg-pill active" } else { "sg-pill" },
                            title: "{preset.subtitle()}",
                            onclick: move |_| {
                                let mut pa = (state.prefs)().picture_audio_default;
                                pa.sound_preset = preset;
                                state.set_cinema_picture_audio(pa, true);
                            },
                            "{preset.label()}"
                        }
                    }
                }
            }
        }
    }
}

// ============================================================================
// Category 5: Subtitle & Double Sub
// ============================================================================

fn render_sub_language(state: AppState, prefs: &DesktopPreferences) -> Element {
    rsx! {
        div { class: "sg-card-head",
            div { class: "sg-row-copy",
                div { class: "sg-card-title", "Bahasa Subtitle Otomatis" }
                div { class: "sg-card-desc",
                    "Bahasa utama yang dipilih secara otomatis ketika tayangan baru dimulai."
                }
            }
        }

        div { class: "sg-pill-row",
            for (lang_code, lang_lbl) in AUTO_SUB_LANG_OPTIONS {
                {
                    let active = prefs.auto_subtitle_lang.eq_ignore_ascii_case(lang_code);
                    rsx! {
                        button {
                            key: "sg-sublang-{lang_code}",
                            r#type: "button",
                            class: if active { "sg-pill active" } else { "sg-pill" },
                            onclick: move |_| {
                                let mut next = (state.prefs)();
                                next.auto_subtitle_lang = lang_code.to_owned();
                                state.save_prefs(next);
                            },
                            "{lang_lbl}"
                        }
                    }
                }
            }
        }

        div { class: "sg-divider" }

        div { class: "sg-row",
            div { class: "sg-row-copy",
                div { class: "sg-row-title", "Prioritaskan Subtitle Bawaan Server" }
                div { class: "sg-row-desc",
                    "Otomatis mencari subtitle cadangan hanya bila server aktif tidak menyediakan teks."
                }
            }
            SgToggle {
                checked: prefs.prefer_provider_subtitles,
                label: "Prioritaskan subtitle bawaan provider",
                on_toggle: move |_| {
                    let mut next = (state.prefs)();
                    next.prefer_provider_subtitles = !next.prefer_provider_subtitles;
                    state.save_prefs(next);
                },
            }
        }
    }
}

fn render_sub_appearance(state: AppState, prefs: &DesktopPreferences) -> Element {
    let sub = &prefs.subtitle_appearance;
    let sec = &prefs.secondary_subtitle_appearance;

    let font_pct = ((f64::from(sub.font_size_px) - 16.0) / 18.0 * 100.0).clamp(0.0, 100.0);
    let bg_pct = (f64::from(sub.bg_opacity_pct) / 85.0 * 100.0).clamp(0.0, 100.0);
    let vpos_pct = ((f64::from(sub.bottom_offset_px.clamp(20, 80)) - 20.0) / 60.0 * 100.0)
        .clamp(0.0, 100.0);

    let pri_preview_px = sub.font_size_px.clamp(16, 22);
    let sec_preview_px = (f64::from(pri_preview_px)
        * (f64::from(sec.font_scale_pct.clamp(65, 105)) / 100.0))
        .round()
        .clamp(12.0, 21.0) as u8;
    let preview_bottom_pad = 6 + ((u32::from(sub.bottom_offset_px.clamp(20, 80)) - 20) * 18 / 60);
    let sub_bg_alpha = f64::from(sub.bg_opacity_pct.min(85)) / 100.0;
    let sec_is_top = sec.position == SecondarySubtitlePosition::TopCenter;

    let pri_style = format!(
        "font-family:{};font-size:{pri_preview_px}px;color:{};text-shadow:{};-webkit-text-stroke:{};paint-order:stroke fill;background:rgba(0,0,0,{sub_bg_alpha:.2});padding:4px 12px;border-radius:5px;font-weight:700;letter-spacing:0.008em;line-height:1.28;text-align:center;",
        sub.css_font_stack(),
        sub.text_color,
        sub.css_text_shadow(),
        sub.css_text_stroke(),
    );
    let sec_style = format!(
        "font-family:{};font-size:{sec_preview_px}px;color:{};text-shadow:{};-webkit-text-stroke:{};paint-order:stroke fill;background:rgba(0,0,0,{:.2});padding:3px 10px;border-radius:5px;font-weight:700;letter-spacing:0.006em;line-height:1.26;text-align:center;",
        sub.css_font_stack(),
        sec.text_color,
        sub.css_text_shadow(),
        sub.css_text_stroke(),
        f64::from(sec.bg_opacity_pct.min(85)) / 100.0,
    );

    rsx! {
        div { class: "sg-card-head",
            div { class: "sg-row-copy",
                div { class: "sg-card-title", "Gaya Subtitle (Standar Netflix)" }
                div { class: "sg-card-desc",
                    "Pratinjau langsung subtitle utama dan subtitle kedua dengan tata letak layar 16:9."
                }
            }
            span { class: "sg-preview-tag tnum",
                "Bawah {sub.css_bottom_pct():.1}%"
            }
        }

        // Live Dual-Track Netflix Subtitle Preview Stage
        div {
            class: "sg-sub-preview sub-preview-stage",
            style: "padding-bottom:{preview_bottom_pad}px;",
            if sec_is_top {
                div { class: "sg-sub-preview-top",
                    span { style: "{sec_style}",
                        "We drove ten hours on a single tank."
                    }
                }
            }
            div { class: "sg-sub-preview-bottom",
                if !sec_is_top {
                    span { style: "{sec_style}",
                        "We drove ten hours on a single tank."
                    }
                }
                span { style: "{pri_style}",
                    "Kita berkendara sepuluh jam"
                    br {}
                    em { "dengan satu tangki saja." }
                }
            }
        }

        div { class: "sg-sub-controls",
            div { class: "sg-inline-group",
                span { class: "sg-inline-label", "Font" }
                div { class: "sg-pill-row",
                    for (f_id, f_lbl) in SUB_FONT_OPTIONS {
                        button {
                            key: "sg-sf-{f_id}",
                            r#type: "button",
                            class: if sub.font_family == f_id { "sg-pill active" } else { "sg-pill" },
                            onclick: move |_| {
                                let mut next = (state.prefs)();
                                next.subtitle_appearance.font_family = f_id.to_owned();
                                state.cinema_sync_subtitle_style(&next.subtitle_appearance);
                                state.save_prefs(next);
                            },
                            "{f_lbl}"
                        }
                    }
                }
            }

            div { class: "sg-inline-group",
                span { class: "sg-inline-label", "Bayangan" }
                div { class: "sg-pill-row",
                    for (edge_id, edge_lbl) in SUB_EDGE_OPTIONS {
                        button {
                            key: "sg-se-{edge_id}",
                            r#type: "button",
                            class: if sub.edge_style == edge_id { "sg-pill active" } else { "sg-pill" },
                            onclick: move |_| {
                                let mut next = (state.prefs)();
                                next.subtitle_appearance.edge_style = edge_id.to_owned();
                                state.cinema_sync_subtitle_style(&next.subtitle_appearance);
                                state.save_prefs(next);
                            },
                            "{edge_lbl}"
                        }
                    }
                }
            }

            div { class: "sg-inline-group",
                span { class: "sg-inline-label", "Warna" }
                div { class: "sg-pill-row",
                    for (c_hex, c_lbl) in SUB_COLOR_OPTIONS {
                        button {
                            key: "sg-sc-{c_hex}",
                            r#type: "button",
                            class: if sub.text_color.eq_ignore_ascii_case(c_hex) { "sg-pill active" } else { "sg-pill" },
                            onclick: move |_| {
                                let mut next = (state.prefs)();
                                next.subtitle_appearance.text_color = c_hex.to_owned();
                                state.cinema_sync_subtitle_style(&next.subtitle_appearance);
                                state.save_prefs(next);
                            },
                            span { class: "sg-pill-dot", style: "background:{c_hex};" }
                            span { "{c_lbl}" }
                        }
                    }
                }
            }

            div { class: "sg-slider-row",
                span { class: "sg-slider-label", "Ukuran Teks" }
                input {
                    class: "range-slider",
                    style: "background:linear-gradient(90deg, var(--accent) {font_pct:.1}%, color-mix(in srgb, var(--ink) 16%, transparent) {font_pct:.1}%);",
                    r#type: "range",
                    min: "16",
                    max: "34",
                    value: "{sub.font_size_px}",
                    oninput: move |ev| {
                        if let Ok(v) = ev.value().parse::<u8>() {
                            let mut next = (state.prefs)();
                            next.subtitle_appearance.font_size_px = v.clamp(16, 34);
                            state.cinema_sync_subtitle_style(&next.subtitle_appearance);
                            state.save_prefs(next);
                        }
                    },
                }
                span { class: "sg-slider-val tnum", "{sub.font_size_px}px" }
            }

            div { class: "sg-slider-row",
                span { class: "sg-slider-label", "Latar Jendela" }
                input {
                    class: "range-slider",
                    style: "background:linear-gradient(90deg, var(--accent) {bg_pct:.1}%, color-mix(in srgb, var(--ink) 16%, transparent) {bg_pct:.1}%);",
                    r#type: "range",
                    min: "0",
                    max: "85",
                    value: "{sub.bg_opacity_pct}",
                    oninput: move |ev| {
                        if let Ok(v) = ev.value().parse::<u8>() {
                            let mut next = (state.prefs)();
                            next.subtitle_appearance.bg_opacity_pct = v.min(85);
                            state.cinema_sync_subtitle_style(&next.subtitle_appearance);
                            state.save_prefs(next);
                        }
                    },
                }
                span { class: "sg-slider-val tnum", "{sub.bg_opacity_pct}%" }
            }

            div { class: "sg-slider-row",
                span { class: "sg-slider-label", "Posisi Vertikal" }
                input {
                    class: "range-slider",
                    style: "background:linear-gradient(90deg, var(--accent) {vpos_pct:.1}%, color-mix(in srgb, var(--ink) 16%, transparent) {vpos_pct:.1}%);",
                    r#type: "range",
                    min: "20",
                    max: "80",
                    value: "{sub.bottom_offset_px}",
                    oninput: move |ev| {
                        if let Ok(v) = ev.value().parse::<u8>() {
                            let mut next = (state.prefs)();
                            next.subtitle_appearance.bottom_offset_px = v.clamp(20, 80);
                            state.cinema_sync_subtitle_style(&next.subtitle_appearance);
                            state.save_prefs(next);
                        }
                    },
                }
                span { class: "sg-slider-val tnum", "{sub.bottom_offset_px}px" }
            }
        }
    }
}

fn render_double_subtitles(state: AppState, prefs: &DesktopPreferences) -> Element {
    let sec = &prefs.secondary_subtitle_appearance;
    let scale_pct = ((f64::from(sec.font_scale_pct.clamp(65, 105)) - 65.0) / 40.0 * 100.0)
        .clamp(0.0, 100.0);

    rsx! {
        div { class: "sg-card-head",
            div { class: "sg-row-copy",
                div { class: "sg-card-title", "Double Subtitles (Subtitle Kedua)" }
                div { class: "sg-card-desc",
                    "Tampilkan dua bahasa sekaligus di layar tanpa mengganggu sinkronisasi Live Chat."
                }
            }
        }

        div { class: "sg-sub-controls",
            div { class: "sg-inline-group",
                span { class: "sg-inline-label", "Posisi" }
                div { class: "sg-pill-row",
                    for pos in SecondarySubtitlePosition::ALL {
                        button {
                            key: "sg-secpos-{pos.as_str()}",
                            r#type: "button",
                            class: if sec.position == pos { "sg-pill active" } else { "sg-pill" },
                            onclick: move |_| {
                                let mut next = (state.prefs)();
                                next.secondary_subtitle_appearance.position = pos;
                                state.save_prefs(next);
                            },
                            "{pos.label()}"
                        }
                    }
                }
            }

            div { class: "sg-slider-row",
                span { class: "sg-slider-label", "Skala Font" }
                input {
                    class: "range-slider",
                    style: "background:linear-gradient(90deg, var(--accent) {scale_pct:.1}%, color-mix(in srgb, var(--ink) 16%, transparent) {scale_pct:.1}%);",
                    r#type: "range",
                    min: "65",
                    max: "105",
                    value: "{sec.font_scale_pct}",
                    oninput: move |ev| {
                        if let Ok(v) = ev.value().parse::<u8>() {
                            let mut next = (state.prefs)();
                            next.secondary_subtitle_appearance.font_scale_pct = v.clamp(65, 105);
                            state.save_prefs(next);
                        }
                    },
                }
                span { class: "sg-slider-val tnum", "{sec.font_scale_pct}%" }
            }

            div { class: "sg-inline-group",
                span { class: "sg-inline-label", "Warna" }
                div { class: "sg-pill-row",
                    for (hex, lbl) in SECONDARY_SUB_COLOR_OPTIONS {
                        button {
                            key: "sg-seccol-{hex}",
                            r#type: "button",
                            class: if sec.text_color.eq_ignore_ascii_case(hex) { "sg-pill active" } else { "sg-pill" },
                            onclick: move |_| {
                                let mut next = (state.prefs)();
                                next.secondary_subtitle_appearance.text_color = hex.to_owned();
                                state.save_prefs(next);
                            },
                            span { class: "sg-pill-dot", style: "background:{hex};" }
                            span { "{lbl}" }
                        }
                    }
                }
            }

            div { class: "sg-inline-group",
                span { class: "sg-inline-label", "Bahasa Kedua" }
                div { class: "sg-pill-row",
                    for (lang_opt, lang_lbl) in SECONDARY_SUB_LANG_OPTIONS {
                        {
                            let active = match (prefs.default_secondary_sub_lang.as_deref(), lang_opt) {
                                (None, None) => true,
                                (Some(a), Some(b)) => a.eq_ignore_ascii_case(b),
                                _ => false,
                            };
                            let key_id = lang_opt.unwrap_or("off");
                            rsx! {
                                button {
                                    key: "sg-seclang-{key_id}",
                                    r#type: "button",
                                    class: if active { "sg-pill active" } else { "sg-pill" },
                                    onclick: move |_| {
                                        let mut next = (state.prefs)();
                                        next.default_secondary_sub_lang = lang_opt.map(str::to_owned);
                                        state.save_prefs(next);
                                    },
                                    "{lang_lbl}"
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

fn render_sub_local_offsets(mut state: AppState, prefs: &DesktopPreferences) -> Element {
    let saved_count = prefs.subtitle_offsets.len();

    rsx! {
        div { class: "sg-row",
            div { class: "sg-row-copy",
                div { class: "sg-row-title", "Offset Subtitle Lokal Tersimpan" }
                div { class: "sg-row-desc tnum",
                    if saved_count == 0 {
                        "Belum ada penyesuaian offset subtitle lokal yang tersimpan di perangkat ini."
                    } else {
                        "{saved_count} tayangan memiliki offset subtitle lokal tersimpan."
                    }
                }
            }
            button {
                r#type: "button",
                class: "btn-secondary",
                disabled: saved_count == 0,
                onclick: move |_| {
                    let mut next = (state.prefs)();
                    next.subtitle_offsets.clear();
                    state.save_prefs(next);
                    state.cinema_sub_offset_sec.set(0.0);
                    state.show_toast("Semua offset subtitle lokal telah direset");
                },
                SvgIcon { path: ICON_ROTATE_CCW, size: 13 }
                "Reset Semua Offset Lokal"
            }
        }
    }
}

// ============================================================================
// Category 6: Episode & Skip
// ============================================================================

fn render_auto_next_episode(state: AppState, prefs: &DesktopPreferences) -> Element {
    rsx! {
        div { class: "sg-row",
            div { class: "sg-row-copy",
                div { class: "sg-row-title", "Putar Episode Berikutnya Otomatis" }
                div { class: "sg-row-desc",
                    "Menampilkan kartu hitung mundur 5 detik menjelang akhir episode untuk lanjut otomatis."
                }
            }
            SgToggle {
                checked: prefs.auto_next_episode,
                label: "Putar episode berikutnya otomatis",
                on_toggle: move |_| {
                    let mut next = (state.prefs)();
                    next.auto_next_episode = !next.auto_next_episode;
                    state.save_prefs(next);
                },
            }
        }
    }
}

fn render_auto_skip_intro(state: AppState, prefs: &DesktopPreferences) -> Element {
    rsx! {
        div { class: "sg-row",
            div { class: "sg-row-copy",
                div { class: "sg-row-title", "Lewati Intro Otomatis" }
                div { class: "sg-row-desc",
                    "Otomatis melompati segmen pembuka (Intro / Opening) saat cap waktu tersedia."
                }
            }
            SgToggle {
                checked: prefs.auto_skip_intro,
                label: "Lewati intro otomatis",
                on_toggle: move |_| {
                    let mut next = (state.prefs)();
                    next.auto_skip_intro = !next.auto_skip_intro;
                    state.save_prefs(next);
                },
            }
        }
    }
}

fn render_anime_filler(state: AppState, prefs: &DesktopPreferences) -> Element {
    rsx! {
        div { class: "sg-row",
            div { class: "sg-row-copy",
                div { class: "sg-row-title", "Sembunyikan Episode Filler Anime" }
                div { class: "sg-row-desc",
                    "Menyaring episode Filler dan Recap di daftar episode agar fokus pada alur Canon."
                }
            }
            SgToggle {
                checked: prefs.hide_anime_filler,
                label: "Sembunyikan episode filler anime",
                on_toggle: move |_| state.toggle_hide_anime_filler(),
            }
        }

        div { class: "sg-divider" }

        div { class: "sg-row",
            div { class: "sg-row-copy",
                div { class: "sg-row-title", "Lewati Episode Filler Otomatis" }
                div { class: "sg-row-desc",
                    "Saat Auto-Next aktif, langsung melompat ke episode Canon berikutnya."
                }
            }
            SgToggle {
                checked: prefs.auto_skip_anime_filler,
                label: "Lewati episode filler otomatis",
                on_toggle: move |_| state.toggle_auto_skip_anime_filler(),
            }
        }
    }
}

// ============================================================================
// Category 7: Live Chat
// ============================================================================

fn render_live_chat_enabled_anchor(state: AppState, prefs: &DesktopPreferences) -> Element {
    rsx! {
        div { class: "sg-row",
            div { class: "sg-row-copy",
                div { class: "sg-row-title", "Aktifkan Live Chat (Danmaku & Panel)" }
                div { class: "sg-row-desc",
                    "Tampilkan pesan Live Chat pasangan yang tersinkronisasi dengan detik tayangan."
                }
            }
            SgToggle {
                checked: prefs.live_chat_enabled,
                label: "Aktifkan Live Chat",
                on_toggle: move |_| state.toggle_live_chat_enabled(),
            }
        }

        div { class: "sg-divider" }

        div { class: "sg-card-head",
            div { class: "sg-row-copy",
                div { class: "sg-row-title", "Default Posisi Anchor" }
                div { class: "sg-row-desc",
                    "Area tengah bawah selalu dijaga bebas agar subtitle standar Netflix tetap bersih."
                }
            }
        }

        div { class: "sg-pill-row",
            for anchor in LiveChatAnchor::ALL {
                button {
                    key: "sg-lc-anc-{anchor.as_str()}",
                    r#type: "button",
                    class: if prefs.live_chat_anchor == anchor { "sg-pill active" } else { "sg-pill" },
                    onclick: move |_| state.set_live_chat_anchor(anchor),
                    "{anchor.label()}"
                }
            }
        }
    }
}

fn render_live_chat_motion(state: AppState, prefs: &DesktopPreferences) -> Element {
    let op = prefs.live_chat_opacity_pct.clamp(35, 100);
    let op_pct = ((f64::from(op) - 35.0) / 65.0 * 100.0).clamp(0.0, 100.0);

    rsx! {
        div { class: "sg-slider-row",
            span { class: "sg-slider-label", "Opasitas" }
            input {
                class: "range-slider",
                style: "background:linear-gradient(90deg, var(--accent) {op_pct:.1}%, color-mix(in srgb, var(--ink) 16%, transparent) {op_pct:.1}%);",
                r#type: "range",
                min: "35",
                max: "100",
                value: "{op}",
                oninput: move |ev| {
                    if let Ok(v) = ev.value().parse::<u8>() {
                        state.set_live_chat_opacity(v);
                    }
                },
            }
            span { class: "sg-slider-val tnum", "{op}%" }
        }

        div { class: "sg-divider" }

        div { class: "sg-inline-group",
            span { class: "sg-inline-label", "Kecepatan" }
            div { class: "sg-pill-row",
                for (sec, lbl) in LIVE_CHAT_SPEED_OPTIONS {
                    button {
                        key: "sg-lc-spd-{sec}",
                        r#type: "button",
                        class: if prefs.live_chat_speed_sec == sec { "sg-pill active" } else { "sg-pill" },
                        onclick: move |_| state.set_live_chat_speed(sec),
                        "{lbl}"
                    }
                }
            }
        }
    }
}

fn render_live_chat_behavior(state: AppState, prefs: &DesktopPreferences) -> Element {
    rsx! {
        div { class: "sg-inline-group",
            span { class: "sg-inline-label", "Filter Penulis" }
            div { class: "sg-pill-row",
                for filter in LiveChatAuthorFilter::ALL {
                    button {
                        key: "sg-lc-flt-{filter.as_str()}",
                        r#type: "button",
                        class: if prefs.live_chat_author_filter == filter { "sg-pill active" } else { "sg-pill" },
                        onclick: move |_| state.set_live_chat_author_filter(filter),
                        "{filter.label()}"
                    }
                }
            }
        }

        div { class: "sg-divider" }

        div { class: "sg-row",
            div { class: "sg-row-copy",
                div { class: "sg-row-title", "Tampilkan Timestamp di Replay" }
                div { class: "sg-row-desc",
                    "Sertakan cap waktu detik tayangan pada setiap baris pesan saat mode Rekaman Live Chat."
                }
            }
            SgToggle {
                checked: prefs.live_chat_show_timestamps_in_replay,
                label: "Tampilkan timestamp di replay Live Chat",
                on_toggle: move |_| {
                    let cur = (state.prefs)().live_chat_show_timestamps_in_replay;
                    state.set_live_chat_show_ts_in_replay(!cur);
                },
            }
        }

        div { class: "sg-divider" }

        div { class: "sg-row",
            div { class: "sg-row-copy",
                div { class: "sg-row-title", "Auto-Scroll ke Pesan Terbaru" }
                div { class: "sg-row-desc",
                    "Otomatis menggulir panel Live Chat mengikuti pesan terbaru yang masuk."
                }
            }
            SgToggle {
                checked: prefs.live_chat_auto_scroll,
                label: "Auto-scroll Live Chat",
                on_toggle: move |_| {
                    let cur = (state.prefs)().live_chat_auto_scroll;
                    state.set_live_chat_auto_scroll(!cur);
                },
            }
        }
    }
}

// ============================================================================
// Category 8: Nonton Bareng
// ============================================================================

fn render_wp_auto_wait(state: AppState, prefs: &DesktopPreferences) -> Element {
    rsx! {
        div { class: "sg-row",
            div { class: "sg-row-copy",
                div { class: "sg-row-title", "Otomatis Tunggu Saat Pasangan Buffering" }
                div { class: "sg-row-desc",
                    "Menjeda video sementara ketika jaringan pasangan melambat, lalu melanjutkan bersamaan begitu siap."
                }
            }
            SgToggle {
                checked: prefs.watch_party_auto_wait_buffering,
                label: "Otomatis tunggu saat pasangan buffering",
                on_toggle: move |_| {
                    let mut next = (state.prefs)();
                    next.watch_party_auto_wait_buffering = !next.watch_party_auto_wait_buffering;
                    state.save_prefs(next);
                },
            }
        }
    }
}

fn render_wp_auto_join_call(state: AppState, prefs: &DesktopPreferences) -> Element {
    rsx! {
        div { class: "sg-row",
            div { class: "sg-row-copy",
                div { class: "sg-row-title", "Otomatis Gabung Saat Telepon Aktif" }
                div { class: "sg-row-desc",
                    "Membuka tayangan Nonton Bareng secara otomatis bila pasangan memulai film saat sedang telepon."
                }
            }
            SgToggle {
                checked: prefs.watch_party_auto_join_in_call,
                label: "Otomatis gabung Nonton Bareng saat telepon aktif",
                on_toggle: move |_| {
                    let mut next = (state.prefs)();
                    next.watch_party_auto_join_in_call = !next.watch_party_auto_join_in_call;
                    state.save_prefs(next);
                },
            }
        }
    }
}

fn render_wp_drift_tolerance(state: AppState, prefs: &DesktopPreferences) -> Element {
    let drift_clamped = if prefs.watch_party_drift_tolerance_sec.is_finite() {
        prefs.watch_party_drift_tolerance_sec.clamp(1.0, 3.5)
    } else {
        1.8
    };
    let drift_tenths = (drift_clamped * 10.0).round() as u32;
    let drift_pct = ((drift_clamped - 1.0) / 2.5 * 100.0).clamp(0.0, 100.0);

    rsx! {
        div { class: "sg-card-head",
            div { class: "sg-row-copy",
                div { class: "sg-card-title", "Toleransi Drift Sinkronisasi" }
                div { class: "sg-card-desc",
                    "Selisih maksimum sebelum player melakukan koreksi seek otomatis agar tidak sering re-buffering."
                }
            }
        }

        div { class: "sg-slider-row",
            span { class: "sg-slider-label", "Batas Drift" }
            input {
                class: "range-slider",
                style: "background:linear-gradient(90deg, var(--accent) {drift_pct:.1}%, color-mix(in srgb, var(--ink) 16%, transparent) {drift_pct:.1}%);",
                r#type: "range",
                min: "10",
                max: "35",
                step: "1",
                value: "{drift_tenths}",
                oninput: move |ev| {
                    if let Ok(tenths) = ev.value().parse::<u32>() {
                        let sec = f64::from(tenths.clamp(10, 35)) / 10.0;
                        let mut next = (state.prefs)();
                        next.watch_party_drift_tolerance_sec = sec;
                        state.save_prefs(next);
                    }
                },
            }
            span { class: "sg-slider-val tnum", "{drift_clamped:.1} dtk" }
        }
    }
}

// ============================================================================
// Category 9: Tema Musiman & Intro
// ============================================================================

fn render_seasonal_theme(state: AppState, prefs: &DesktopPreferences) -> Element {
    rsx! {
        div { class: "sg-row",
            div { class: "sg-row-copy",
                div { class: "sg-row-title", "Tema Musiman & Efek Perayaan" }
                div { class: "sg-row-desc",
                    "Otomatis menyesuaikan tanggal (Natal + fisika salju, Imlek, Ramadan, Anniversary, dll.)."
                }
            }
            SgToggle {
                checked: prefs.seasonal_theme_enabled,
                label: "Tema musiman dan efek perayaan",
                on_toggle: move |_| state.toggle_seasonal_theme(),
            }
        }

        if prefs.seasonal_theme_enabled {
            div { class: "sg-divider" }

            div { class: "sg-card-head",
                span { class: "sg-swatch-label", "Override Musiman (Otomatis atau Pratinjau)" }
            }

            div { class: "sg-pill-row",
                button {
                    r#type: "button",
                    class: if prefs.seasonal_theme_override.is_none() { "sg-pill active" } else { "sg-pill" },
                    onclick: move |_| {
                        let mut next = (state.prefs)();
                        next.seasonal_theme_override = None;
                        state.save_prefs(next);
                        state.refresh_seasonal_theme();
                    },
                    "Otomatis sesuai tanggal"
                }
                for kind in SeasonalThemeKind::ALL_FESTIVE {
                    {
                        let kid = kind.id();
                        let is_ov = prefs.seasonal_theme_override.as_deref() == Some(kid);
                        rsx! {
                            button {
                                key: "sg-seas-{kid}",
                                r#type: "button",
                                class: if is_ov { "sg-pill active" } else { "sg-pill" },
                                onclick: move |_| {
                                    let mut next = (state.prefs)();
                                    next.seasonal_theme_override = Some(kid.to_owned());
                                    state.save_prefs(next);
                                    state.refresh_seasonal_theme();
                                },
                                "{kind.label()}"
                            }
                        }
                    }
                }
            }
        }
    }
}

fn render_harry_potter_theme(state: AppState, prefs: &DesktopPreferences) -> Element {
    let savero_house = prefs.hogwarts_house_savero;
    let soffie_house = prefs.hogwarts_house_soffie;

    rsx! {
        div { class: "sg-row",
            div { class: "sg-row-copy",
                div { class: "sg-title-with-icon",
                    SvgIcon { path: ICON_WAND, size: 15 }
                    span { class: "sg-row-title", "Tema Khusus Harry Potter (Wizarding World)" }
                }
                div { class: "sg-row-desc",
                    "Menyesuaikan palet player, tirai pemutaran, dan lambang asrama saat menonton film atau serial Harry Potter."
                }
            }
            SgToggle {
                checked: prefs.show_theme_enabled,
                label: "Tema khusus Harry Potter",
                on_toggle: move |_| {
                    let mut next = (state.prefs)();
                    next.show_theme_enabled = !next.show_theme_enabled;
                    state.save_prefs(next);
                },
            }
        }

        if prefs.show_theme_enabled {
            div { class: "sg-divider" }

            div { class: "sg-house-grid",
                // Savero Hogwarts House
                div { class: "sg-house-block",
                    div { class: "sg-house-header",
                        img {
                            class: "sg-house-avatar",
                            src: state.chibi_url(CoupleProfile::Savero, "bahagia"),
                            alt: "Savero",
                        }
                        div { class: "sg-row-copy",
                            div { class: "sg-row-title", "Asrama Savero ({savero_house.label()})" }
                            div { class: "sg-row-desc",
                                "{savero_house.dorm_location()} — {savero_house.motto_id()}"
                            }
                        }
                    }
                    div { class: "sg-house-pills",
                        for house in HogwartsHouse::ALL {
                            {
                                let active = savero_house == house;
                                rsx! {
                                    button {
                                        key: "sg-hp-sav-{house.slug()}",
                                        r#type: "button",
                                        class: if active { "sg-house-btn active" } else { "sg-house-btn" },
                                        title: "{house.dorm_location()} — {house.motto_id()}",
                                        onclick: move |_| {
                                            let mut next = (state.prefs)();
                                            next.set_hogwarts_house_for(CoupleProfile::Savero, house);
                                            state.save_prefs(next);
                                        },
                                        HogwartsCrestSvg { house, size: 17 }
                                        span { "{house.label()}" }
                                    }
                                }
                            }
                        }
                    }
                }

                // Soffie Hogwarts House
                div { class: "sg-house-block",
                    div { class: "sg-house-header",
                        img {
                            class: "sg-house-avatar",
                            src: state.chibi_url(CoupleProfile::Soffie, "bahagia"),
                            alt: "Soffie",
                        }
                        div { class: "sg-row-copy",
                            div { class: "sg-row-title", "Asrama Soffie ({soffie_house.label()})" }
                            div { class: "sg-row-desc",
                                "{soffie_house.dorm_location()} — {soffie_house.motto_id()}"
                            }
                        }
                    }
                    div { class: "sg-house-pills",
                        for house in HogwartsHouse::ALL {
                            {
                                let active = soffie_house == house;
                                rsx! {
                                    button {
                                        key: "sg-hp-sof-{house.slug()}",
                                        r#type: "button",
                                        class: if active { "sg-house-btn active" } else { "sg-house-btn" },
                                        title: "{house.dorm_location()} — {house.motto_id()}",
                                        onclick: move |_| {
                                            let mut next = (state.prefs)();
                                            next.set_hogwarts_house_for(CoupleProfile::Soffie, house);
                                            state.save_prefs(next);
                                        },
                                        HogwartsCrestSvg { house, size: 17 }
                                        span { "{house.label()}" }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

fn render_startup_intro(mut state: AppState, prefs: &DesktopPreferences) -> Element {
    rsx! {
        div { class: "sg-row",
            div { class: "sg-row-copy",
                div { class: "sg-row-title", "Intro Sinematik Saat Buka App" }
                div { class: "sg-row-desc",
                    "Animasi pita cahaya Savero & Soffie (~1,5 dtk) mengikuti warna aksen profil (tekan Esc untuk lewati)."
                }
            }
            div { class: "sg-row-ctrl",
                button {
                    r#type: "button",
                    class: "btn-secondary",
                    title: "Putar pratinjau intro sinematik sekarang",
                    onclick: move |_| {
                        state.settings_open.set(false);
                        let next_tok = state.startup_intro_replay_tok.peek().wrapping_add(1).max(1);
                        state.startup_intro_replay_tok.set(next_tok);
                    },
                    SvgIcon { path: ICON_PLAY, size: 13 }
                    "Pratinjau Intro"
                }
                SgToggle {
                    checked: prefs.startup_intro_enabled,
                    label: "Intro sinematik saat buka app",
                    on_toggle: move |_| {
                        let mut next = (state.prefs)();
                        next.startup_intro_enabled = !next.startup_intro_enabled;
                        state.save_prefs(next);
                    },
                }
            }
        }

        div { class: "sg-divider" }

        div { class: "sg-row",
            div { class: "sg-row-copy",
                div { class: "sg-row-title", "Chime Harmonik Lembut" }
                div { class: "sg-row-desc",
                    "Memutar nada pembuka singkat dan halus ketika intro sinematik berjalan."
                }
            }
            SgToggle {
                checked: prefs.startup_intro_sound_enabled,
                label: "Chime harmonik lembut pada intro",
                on_toggle: move |_| {
                    let mut next = (state.prefs)();
                    next.startup_intro_sound_enabled = !next.startup_intro_sound_enabled;
                    state.save_prefs(next);
                },
            }
        }
    }
}

// ============================================================================
// Category 10: Penyimpanan, Pintasan & Akun
// ============================================================================

fn render_storage_cache(
    state: AppState,
    mut cache_stats: Signal<DesktopCacheStats>,
) -> Element {
    let stats = cache_stats();
    let total_label = format_bytes_human(stats.total_bytes);
    let sub_meta = if stats.subtitle_files == 0 {
        "0 file".to_owned()
    } else {
        format!("{} file", stats.subtitle_files)
    };

    let buckets: [(&'static str, &'static str, String, u64); 6] = [
        ("audio", "Audio", "Cache lokal stream musik".to_owned(), stats.audio_bytes),
        ("subtitles", "Subtitle", sub_meta, stats.subtitle_bytes),
        (
            "artworks",
            "Artwork & Skip",
            "Poster, logo, dan segmen intro".to_owned(),
            stats.artwork_bytes,
        ),
        (
            "home",
            "Beranda",
            "Snapshot cepat Beranda Cinema".to_owned(),
            stats.home_bytes,
        ),
        (
            "critic",
            "Ulasan Kritikus",
            "Skor RT, Metacritic, dan ulasan".to_owned(),
            stats.critic_bytes,
        ),
        (
            "filler",
            "Anime Filler",
            "Peta episode Canon & Filler".to_owned(),
            stats.filler_bytes,
        ),
    ];

    rsx! {
        div { class: "sg-card-head",
            div { class: "sg-row-copy",
                div { class: "sg-title-with-icon",
                    SvgIcon { path: ICON_DATABASE, size: 15 }
                    span { class: "sg-card-title", "Penyimpanan & Cache Lokal" }
                }
                div { class: "sg-card-desc tnum",
                    "Total ruang cache lokal: {total_label} (tidak menghapus sesi login maupun preferensi)."
                }
            }
            div { class: "sg-row-ctrl",
                button {
                    r#type: "button",
                    class: "icon-btn",
                    title: "Hitung ulang ukuran cache",
                    "aria-label": "Hitung ulang ukuran cache",
                    onclick: move |_| cache_stats.set(storage::inspect_desktop_cache_stats()),
                    SvgIcon { path: ICON_REFRESH, size: 14 }
                }
                button {
                    r#type: "button",
                    class: "btn-secondary",
                    disabled: stats.total_bytes == 0,
                    onclick: move |_| clear_cache_and_refresh(state, cache_stats, "all", "semua"),
                    SvgIcon { path: ICON_TRASH, size: 13 }
                    "Bersihkan Semua Cache"
                }
            }
        }

        div { class: "sg-cache-list",
            for (bucket_id, title, detail, bytes) in buckets {
                {
                    let size_lbl = format_bytes_human(bytes);
                    rsx! {
                        div { key: "sg-cache-{bucket_id}", class: "sg-cache-row",
                            div { class: "sg-row-copy",
                                div { class: "sg-cache-title-line",
                                    span { class: "sg-row-title", "{title}" }
                                    span { class: "sg-cache-meta", "{detail}" }
                                }
                            }
                            div { class: "sg-cache-right",
                                span { class: "sg-cache-size tnum", "{size_lbl}" }
                                button {
                                    r#type: "button",
                                    class: "btn-ghost",
                                    disabled: bytes == 0,
                                    onclick: move |_| clear_cache_and_refresh(state, cache_stats, bucket_id, title),
                                    "Bersihkan"
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

fn render_keyboard_shortcuts() -> Element {
    rsx! {
        div { class: "sg-card-head",
            div { class: "sg-title-with-icon",
                SvgIcon { path: ICON_KEYBOARD, size: 15 }
                span { class: "sg-card-title", "Pintasan Keyboard" }
            }
        }

        div { class: "sg-shortcut-grid",
            div { class: "sg-shortcut-group",
                div { class: "sg-shortcut-group-title", "Global" }
                for (idx, (chords, desc)) in GLOBAL_SHORTCUTS.iter().enumerate() {
                    div { key: "sg-gsc-{idx}", class: "sg-shortcut-row",
                        span { class: "sg-shortcut-desc", "{desc}" }
                        div { class: "sg-shortcut-keys",
                            for (ci, chord) in chords.iter().enumerate() {
                                span { key: "sg-gc-{idx}-{ci}", class: "sg-kbd-chord",
                                    if ci > 0 {
                                        span { class: "sg-kbd-sep", "/" }
                                    }
                                    for (ki, key_lbl) in chord.iter().enumerate() {
                                        span { key: "sg-gk-{idx}-{ci}-{ki}", class: "sg-kbd-unit",
                                            if ki > 0 {
                                                span { class: "sg-kbd-plus", "+" }
                                            }
                                            kbd { class: "sg-kbd", "{key_lbl}" }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            div { class: "sg-shortcut-group",
                div { class: "sg-shortcut-group-title", "Player" }
                for (idx, (keys, desc)) in PLAYER_SHORTCUTS.iter().enumerate() {
                    div { key: "sg-psc-{idx}", class: "sg-shortcut-row",
                        span { class: "sg-shortcut-desc", "{desc}" }
                        div { class: "sg-shortcut-keys",
                            for (ki, key_lbl) in keys.iter().enumerate() {
                                span { key: "sg-pk-{idx}-{ki}", class: "sg-kbd-unit",
                                    if ki > 0 {
                                        span { class: "sg-kbd-sep", "/" }
                                    }
                                    kbd { class: "sg-kbd", "{key_lbl}" }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

fn render_account_update(
    mut state: AppState,
    mut checking_upd: Signal<bool>,
    profile_label: &str,
) -> Element {
    let cfg = (state.config)();
    let available = (state.available_update)();
    let upd_pct = (state.update_progress)();
    let upd_status = (state.update_status)();

    let check_now = move |_| {
        checking_upd.set(true);
        let cfg_now = (state.config)();
        spawn(async move {
            match updater::check_for_update(&cfg_now).await {
                Ok(UpdateCheckOutcome::Available(manifest)) => {
                    state
                        .update_status
                        .set(format!("Versi baru v{} tersedia", manifest.version));
                    state.available_update.set(Some(manifest));
                }
                Ok(UpdateCheckOutcome::UpToDate { current }) => {
                    state
                        .update_status
                        .set(format!("Sudah versi terbaru (v{current})"));
                    state.show_toast("Aplikasi sudah di versi terbaru");
                }
                Err(e) => {
                    state.update_status.set(format!("Cek update: {e}"));
                }
            }
            checking_upd.set(false);
        });
    };

    let install_update = move |_| {
        let Some(manifest) = (state.available_update)() else {
            return;
        };
        state.update_progress.set(Some(1));
        spawn(async move {
            match updater::download_and_verify_installer(&manifest, |pct| {
                state.update_progress.set(Some(pct));
            })
            .await
            {
                Ok(path) => {
                    let _ = updater::spawn_silent_installer_and_exit(&path);
                }
                Err(e) => {
                    state.update_progress.set(None);
                    state.show_toast(format!("Gagal memasang update: {e}"));
                }
            }
        });
    };

    let sign_out = move |_| {
        let cfg_now = (state.config)();
        let token = (state.session)()
            .map(|s| s.access_token)
            .unwrap_or_default();
        spawn(async move {
            let auth = AuthClient::new(cfg_now);
            auth.sign_out(&token).await;
            state.settings_open.set(false);
            state.session.set(None);
            state.profile.set(None);
            state.supabase.set(None);
            state.realtime_handle.set(None);
        });
    };

    rsx! {
        div { class: "sg-account-row",
            div { class: "sg-row-copy",
                div { class: "sg-card-title", "Savero & Soffie Desktop v{cfg.app_version}" }
                div { class: "sg-row-desc",
                    "Masuk sebagai {profile_label} — {upd_status}"
                }
            }
            div { class: "sg-account-actions",
                button {
                    r#type: "button",
                    class: "btn-secondary",
                    disabled: checking_upd(),
                    onclick: check_now,
                    SvgIcon { path: ICON_REFRESH, size: 14 }
                    if checking_upd() { "Memeriksa..." } else { "Cek Update" }
                }
                if let Some(upd) = &available {
                    button {
                        r#type: "button",
                        class: "btn-primary",
                        disabled: upd_pct.is_some(),
                        onclick: install_update,
                        SvgIcon { path: ICON_DOWNLOAD, size: 14 }
                        if let Some(p) = upd_pct {
                            "Mengunduh {p}%"
                        } else {
                            "Pasang v{upd.version}"
                        }
                    }
                }
                button {
                    r#type: "button",
                    class: "btn-ghost sg-logout-btn",
                    style: "color:var(--sem-danger);",
                    onclick: sign_out,
                    SvgIcon { path: ICON_LOGOUT, size: 14 }
                    "Keluar"
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{
        SETTINGS_INDEX, SettingsCategory, format_bytes_human, matches_settings_query,
    };

    #[test]
    fn empty_or_whitespace_query_matches_everything() {
        assert!(matches_settings_query(
            "",
            "Mode Gelap",
            "Beralih tema",
            "dark light"
        ));
        assert!(matches_settings_query(
            "   \t  ",
            "Subtitle",
            "Gaya Netflix",
            "font"
        ));
    }

    #[test]
    fn case_insensitive_and_multi_token_matching_works() {
        assert!(matches_settings_query(
            "HOGWARTS",
            "Tema Khusus Harry Potter & Asrama Hogwarts",
            "Pilih asrama",
            "gryffindor slytherin"
        ));
        assert!(matches_settings_query(
            "double emas",
            "Double Subtitles (Subtitle Kedua)",
            "Atur posisi dan warna",
            "dual emas perak biru"
        ));
        assert!(matches_settings_query(
            "Ctrl+K",
            "Pintasan Keyboard",
            "Daftar shortcut",
            "ctrl+k ctrl+d space"
        ));
        assert!(!matches_settings_query(
            "double xyznotfound",
            "Double Subtitles",
            "Subtitle kedua",
            "dual bahasa"
        ));
    }

    #[test]
    fn settings_index_covers_all_five_categories_and_key_queries() {
        assert_eq!(SettingsCategory::ALL.len(), 5);
        for cat in SettingsCategory::ALL {
            let count = SETTINGS_INDEX
                .iter()
                .filter(|entry| entry.category == cat)
                .count();
            assert!(count > 0);
        }

        let probe_queries = [
            "wallpaper",
            "netflix",
            "spotify",
            "hover trailer",
            "server",
            "double sub",
            "filler",
            "danmaku",
            "buffering",
            "hogwarts",
            "cache",
            "ctrl+k",
            "update",
        ];
        for q in probe_queries {
            let any_hit = SETTINGS_INDEX.iter().any(|entry| {
                matches_settings_query(q, entry.title, entry.desc, entry.keywords)
            });
            assert!(any_hit);
        }
    }

    #[test]
    fn format_bytes_human_produces_clean_kb_mb_gb_labels() {
        assert_eq!(format_bytes_human(0), "0 KB");
        assert_eq!(format_bytes_human(512), "0.5 KB");
        assert_eq!(format_bytes_human(25 * 1024), "25 KB");
        assert_eq!(format_bytes_human(3 * 1024 * 1024), "3.0 MB");
        assert_eq!(format_bytes_human(2 * 1024 * 1024 * 1024), "2.00 GB");
    }
}
