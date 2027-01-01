//! 1:1 Port of `EmbedProviderRegistry.swift` — all 8 verified streaming providers,
//! strict main-frame host whitelist, ad/popup domain list, and FNV-1a deterministic fallback ID.

use crate::models::{AnimeAudioTrack, CinemaMediaType, CinemaPlaybackItem, EmbedProviderId};
use url::Url;

/// Primary host + 8 official VidSrc.sh mirrors per `embed_providers_docs.md`.
pub const VIDSRC_SH_HOSTS: [&str; 9] = [
    "vidsrc.sh",
    "vidsrcme.ru",
    "vidsrcme.su",
    "vidsrc-me.ru",
    "vidsrc-me.su",
    "vidsrc-embed.ru",
    "vidsrc-embed.su",
    "vsrc.su",
    "vidsrc2.ru",
];

const ALLOWED_ROOT_DOMAINS: [&str; 22] = [
    "vidfast.vc",
    "vidfast.pro",
    "vidsrc.mov",
    "vidlink.pro",
    "vidcore.io",
    "vidcore.net",
    "vidcore.to",
    "embedwave.cc",
    "nxsha.app",
    "vidsrc.me",
    "multiembed.mov",
    "streamingnow.mov",
    "2embed.cc",
    "vidsrc.sh",
    "vidsrcme.ru",
    "vidsrcme.su",
    "vidsrc-me.ru",
    "vidsrc-me.su",
    "vidsrc-embed.ru",
    "vidsrc-embed.su",
    "vsrc.su",
    "vidsrc2.ru",
];

/// Known popup/betting/ad-network hosts blocked without touching provider video streams.
pub const BLOCKED_AD_DOMAINS: &[&str] = &[
    "popads.net",
    "popcash.net",
    "exoclick.com",
    "exosrv.com",
    "adsterra.com",
    "highperformanceformat.com",
    "profitablegatecpm.com",
    "hilltopads.com",
    "doubleclick.net",
    "googlesyndication.com",
    "googleadservices.com",
    "histats.com",
    "acscdn.com",
    "onclickalgo.com",
    "trafficjunky.com",
    "juicyads.com",
    "propellerads.com",
    "monetag.com",
    "adtng.com",
    "tsyndicate.com",
    "realsrv.com",
    "bet365.com",
    "1xbet.com",
    "magsrv.com",
    "clickadu.com",
    "galaksion.com",
    "evadav.com",
    "richpush.co",
    "mgid.com",
    "taboola.com",
    "outbrain.com",
    "adskeeper.com",
    "adcash.com",
    "popunderjs.com",
    "onclkds.com",
    "tagivi.com",
    "createlouisville.org",
    "dtscout.com",
    "dtscdn.com",
    "inpagepush.com",
    "zpush.biz",
    "a-ads.com",
    "adsco.re",
    // Caught live in forensic 8-provider WebView2 audit:
    "llvpn.com",
    "yamaexchange.com",
    "intellipopup.com",
    "wallabooks.com",
    "unfortunatelyejectinflected.com",
    "portalfluently.com",
    "workdeadlinededicate.com",
    "crwdcntrl.net",
    "onaudience.com",
    "dtssrv.com",
    "mrktmtrcs.net",
    "mc.yandex.ru",
    "clarity.ms",
];

/// Lightweight origin URLs for concurrent provider latency probing and DNS/TLS preconnect.
#[must_use]
pub const fn provider_origin_url(provider: EmbedProviderId) -> &'static str {
    match provider {
        EmbedProviderId::Vidfast => "https://player.vidfast.vc",
        EmbedProviderId::VidsrcMov => "https://vidsrc.mov",
        EmbedProviderId::Vidlink => "https://vidlink.pro",
        EmbedProviderId::Vidcore => "https://vidcore.to",
        EmbedProviderId::Embedwave => "https://embedwave.cc",
        EmbedProviderId::VidsrcSh => "https://vidsrc.sh",
        EmbedProviderId::Multiembed => "https://multiembed.mov",
        EmbedProviderId::TwoEmbed => "https://www.2embed.cc",
    }
}

#[derive(Debug, Clone, PartialEq)]
pub struct EmbedUrlOptions {
    pub auto_play: bool,
    pub start_at_seconds: Option<f64>,
    pub accent_hex: String,
    pub secondary_hex: String,
    pub subtitle_lang: String,
    pub preferred_quality: String,
    pub vidsrc_sh_mirror_index: usize,
}

impl Default for EmbedUrlOptions {
    fn default() -> Self {
        Self {
            auto_play: true,
            start_at_seconds: None,
            accent_hex: "EB5C72".to_owned(),
            secondary_hex: "1F1E1C".to_owned(),
            subtitle_lang: "id".to_owned(),
            preferred_quality: "auto".to_owned(),
            vidsrc_sh_mirror_index: 0,
        }
    }
}

/// Deterministic FNV-1a 64-bit hash matching `CinemaStableHash.fnv1a64`.
#[must_use]
pub fn fnv1a64(text: &str) -> u64 {
    let mut hash: u64 = 14_695_981_039_346_656_037;
    for byte in text.as_bytes() {
        hash ^= u64::from(*byte);
        hash = hash.wrapping_mul(1_099_511_628_211);
    }
    hash
}

/// Deterministic negative Int32 fallback ID in `-2_000_000_000 ..= -100_000`.
#[must_use]
pub fn negative_tmdb_fallback_id(title: &str) -> i64 {
    let cleaned = title.trim().to_ascii_lowercase();
    let offset = (fnv1a64(&cleaned) % 1_999_900_001) as i64;
    -(100_000 + offset)
}

#[must_use]
pub fn sanitize_hex(raw: &str, fallback: &str) -> String {
    let cleaned = raw.trim().trim_start_matches('#').to_ascii_uppercase();
    if cleaned.len() == 6 && cleaned.chars().all(|c| c.is_ascii_hexdigit()) {
        cleaned
    } else {
        fallback.to_owned()
    }
}

#[must_use]
pub fn is_allowed_provider_host(host: &str) -> bool {
    let lower = host.trim().to_ascii_lowercase();
    if lower.is_empty() {
        return false;
    }
    ALLOWED_ROOT_DOMAINS
        .iter()
        .any(|root| lower == *root || lower.ends_with(&format!(".{root}")))
}

/// Trusted CDN / player infrastructure domains whose scripts are ALWAYS allowed.
const TRUSTED_SCRIPT_DOMAINS: &[&str] = &[
    "localhost",
    "127.0.0.1",
    "dioxus.localhost",
    "dioxus.index.html",
    "gstatic.com",
    "googleapis.com",
    "google.com",
    "youtube.com",
    "youtube-nocookie.com",
    "ytimg.com",
    "cloudflare.com",
    "cloudflareinsights.com",
    "jsdelivr.net",
    "unpkg.com",
    "jwpcdn.com",
    "jwplayer.com",
    "jwpltx.com",
    "cloudfront.net",
    "akamaized.net",
    "fastly.net",
    "b-cdn.net",
    "bunnycdn.com",
    "vimeo.com",
    "supabase.co",
    "livekit.io",
    "hcaptcha.com",
    "recaptcha.net",
    "cloudnestra.com",
    "vidplay.site",
    "megacloud.tv",
    "rabbitstream.net",
    "dokicloud.one",
    "cinesrc.st",
    "videasy.net",
    "stellarconductornexus.com",
    "vidsrc.buzz",
];

/// Throwaway TLDs overwhelmingly used by rotating popunder/click-hijack ad scripts
/// inside streaming embed iframes (e.g. `13uezuu5b.rpf9koe6k15rru.cfd`).
const BLOCKED_AD_SCRIPT_TLDS: &[&str] = &[
    ".cfd", ".sbs", ".cyou", ".buzz", ".icu", ".rest", ".click", ".monster", ".quest", ".bond",
    ".autos", ".boats", ".homes", ".yachts", ".skin", ".makeup", ".hair", ".beauty", ".cam",
    ".lol", ".mom", ".top", ".xyz", ".pw", ".bid", ".uno", ".win", ".vip", ".bar", ".ink", ".shop",
    ".fun", ".site", ".online", ".store", ".space", ".website", ".club", ".work", ".date",
    ".racing", ".loan", ".men", ".trade", ".party", ".review", ".webcam", ".faith", ".gdn", ".kim",
    ".cricket", ".xin", ".cf", ".gq", ".ml", ".ga", ".tk",
];

const BLOCKED_AD_PATH_TOKENS: &[&str] = &[
    "popunder",
    "clickunder",
    "adserver",
    "adsterra",
    "monetag",
    "propeller",
    "exoclick",
    "popads",
    "popcash",
    "inpagepush",
    "zpush",
    "disable-devtool",
    "/aclib",
    "/vast",
    "/vpaid",
    "/preroll",
    "/adcheck.js",
    "/suurl5.php",
    "/jpusher",
    "/sfp.js",
    "/tag.min.js",
];

/// Classifies whether an external `<script>` request inside WebView2 is a popunder /
/// click-hijacking ad script that must be neutralized (with empty 200 OK JS) so native
/// player controls inside provider iframes remain 100% clickable on the very first click.
#[must_use]
pub fn should_block_player_script(raw_url: &str) -> bool {
    let Ok(parsed) = Url::parse(raw_url) else {
        return false;
    };
    let Some(host) = parsed.host_str() else {
        return false;
    };
    let lower = host.to_ascii_lowercase();

    let path_q = format!(
        "{}?{}",
        parsed.path().to_ascii_lowercase(),
        parsed.query().unwrap_or("").to_ascii_lowercase()
    );
    // Block anti-devtools killer scripts AND known first-party adcheck / 32-hex popunder scripts
    // EVEN on allowed/trusted player hosts (e.g. VidSrc.sh's `disable-devtool.js`, `adcheck.js`,
    // `f59d610a61063c7ef3ccdc1fd40d2ae6.js`) so `<video>` never gets killed or ad-hijacked!
    if path_q.contains("disable-devtool") || path_q.contains("/adcheck.js") {
        return true;
    }
    let path_only = parsed.path().to_ascii_lowercase();
    if let Some(stem) = path_only
        .rsplit('/')
        .next()
        .and_then(|f| f.strip_suffix(".js"))
        && stem.len() == 32
        && stem.bytes().all(|b| b.is_ascii_hexdigit())
    {
        return true;
    }

    // Never block our own app, the 8 streaming providers/mirrors, or trusted player CDNs
    if is_allowed_provider_host(&lower)
        || TRUSTED_SCRIPT_DOMAINS
            .iter()
            .any(|root| lower == *root || lower.ends_with(&format!(".{root}")))
    {
        return false;
    }

    if is_blocked_ad_url(raw_url) {
        return true;
    }

    if BLOCKED_AD_SCRIPT_TLDS
        .iter()
        .any(|tld| lower.ends_with(tld))
    {
        return true;
    }

    if BLOCKED_AD_PATH_TOKENS
        .iter()
        .any(|tok| path_q.contains(tok))
    {
        return true;
    }

    // Heuristic for random obfuscated popunder hostnames like `13uezuu5b.rpf9koe6k15rru.<tld>`
    // (3+ labels where the first two labels are long random alphanumeric gibberish containing digits)
    let labels: Vec<&str> = lower.split('.').collect();
    if labels.len() >= 3 {
        let is_obf = |lbl: &str| {
            let digits = lbl.bytes().filter(u8::is_ascii_digit).count();
            let alpha = lbl.bytes().filter(u8::is_ascii_alphabetic).count();
            lbl.len() >= 8 && digits >= 2 && alpha >= 3
        };
        if is_obf(labels[0]) && is_obf(labels[1]) {
            return true;
        }
    }

    false
}

/// Classifies non-script network requests (XHR, Fetch, sub-document iframes) that should be
/// neutralized inside WebView2 to stop VAST XML pre-roll ads, "Skip ad" overlays, and ad trackers
/// without ever interfering with video playlists (`.m3u8`, `.ts`, `.mp4`, `.vtt`, `.srt`).
#[must_use]
pub fn should_block_ad_network_request(raw_url: &str) -> bool {
    let Ok(parsed) = Url::parse(raw_url) else {
        return false;
    };
    let Some(host) = parsed.host_str() else {
        return false;
    };
    let lower = host.to_ascii_lowercase();
    if is_allowed_provider_host(&lower)
        || TRUSTED_SCRIPT_DOMAINS
            .iter()
            .any(|root| lower == *root || lower.ends_with(&format!(".{root}")))
    {
        return false;
    }
    if is_blocked_ad_url(raw_url) {
        return true;
    }
    let path_q = format!(
        "{}?{}",
        parsed.path().to_ascii_lowercase(),
        parsed.query().unwrap_or("").to_ascii_lowercase()
    );
    path_q.contains("/vast")
        || path_q.contains("vastxml")
        || path_q.contains("/vpaid")
        || path_q.contains("/preroll")
        || path_q.contains("/suurl5.php")
        || path_q.contains("/pixel/ase")
}

#[must_use]
pub fn is_blocked_ad_url(raw_url: &str) -> bool {
    let Ok(parsed) = Url::parse(raw_url) else {
        return false;
    };
    let Some(host) = parsed.host_str() else {
        return false;
    };
    let lower = host.to_ascii_lowercase();
    BLOCKED_AD_DOMAINS
        .iter()
        .any(|ad| lower == *ad || lower.ends_with(&format!(".{ad}")))
}

/// Builds the verified embed URL for any of the 8 active streaming providers.
#[must_use]
pub fn build_embed_url(
    provider: EmbedProviderId,
    item: &CinemaPlaybackItem,
    options: &EmbedUrlOptions,
) -> Option<String> {
    let fallback_start = (item.start_at_seconds >= 1.0).then_some(item.start_at_seconds);
    let effective_start = options.start_at_seconds.or(fallback_start);
    let start_sec = effective_start
        .filter(|s| *s >= 1.0)
        .map(|s| s.round() as u64);

    let s = item.season.max(1);
    let e = item.episode.max(1);
    let is_episodic = matches!(
        item.media_type,
        CinemaMediaType::Tv | CinemaMediaType::Anime
    );
    let accent = sanitize_hex(&options.accent_hex, "EB5C72");
    let secondary = sanitize_hex(&options.secondary_hex, "1F1E1C");
    let positive_tmdb = item.tmdb_id.filter(|id| *id > 0).map(|id| id.to_string());
    let clean_imdb = item
        .imdb_id
        .as_deref()
        .map(str::trim)
        .filter(|id| !id.is_empty())
        .map(str::to_owned);
    let media_id = positive_tmdb.clone().or_else(|| clean_imdb.clone());

    match provider {
        EmbedProviderId::Vidfast => {
            let id = media_id?;
            let path = if is_episodic {
                format!("/tv/{id}/{s}/{e}")
            } else {
                format!("/movie/{id}")
            };
            let mut url = Url::parse(&format!("https://player.vidfast.vc{path}")).ok()?;
            {
                let mut q = url.query_pairs_mut();
                q.append_pair("autoPlay", if options.auto_play { "true" } else { "false" });
                q.append_pair("sub", &options.subtitle_lang);
                q.append_pair("theme", &accent);
                q.append_pair("accent", &accent);
                if let Some(sec) = start_sec {
                    q.append_pair("startAt", &sec.to_string());
                }
                if is_episodic {
                    q.append_pair("nextButton", "true");
                    q.append_pair("autoNext", "true");
                }
            }
            Some(url.to_string())
        }
        EmbedProviderId::VidsrcMov => {
            let id = media_id?;
            let path = if is_episodic {
                format!("/embed/tv/{id}/{s}/{e}")
            } else {
                format!("/embed/movie/{id}")
            };
            Some(format!("https://vidsrc.mov{path}"))
        }
        EmbedProviderId::Vidlink => {
            let (path, extra_anime) = if item.media_type == CinemaMediaType::Anime
                && let Some(mal_id) = item.mal_id.filter(|m| *m > 0)
            {
                let audio = item.anime_audio.unwrap_or(AnimeAudioTrack::Sub).as_str();
                (format!("/anime/{mal_id}/{e}/{audio}"), true)
            } else {
                let tmdb = positive_tmdb?;
                let p = if is_episodic {
                    format!("/tv/{tmdb}/{s}/{e}")
                } else {
                    format!("/movie/{tmdb}")
                };
                (p, false)
            };
            let mut url = Url::parse(&format!("https://vidlink.pro{path}")).ok()?;
            {
                let mut q = url.query_pairs_mut();
                if extra_anime {
                    q.append_pair("fallback", "true");
                    q.append_pair("nextbutton", "true");
                } else if is_episodic {
                    q.append_pair("nextbutton", "true");
                }
                q.append_pair("primaryColor", &accent);
                q.append_pair("secondaryColor", &secondary);
                q.append_pair("iconColor", &accent);
                q.append_pair("autoplay", if options.auto_play { "true" } else { "false" });
                if let Some(sec) = start_sec {
                    q.append_pair("startAt", &sec.to_string());
                }
            }
            Some(url.to_string())
        }
        EmbedProviderId::Vidcore => {
            let id = media_id?;
            let path = if is_episodic {
                format!("/tv/{id}/{s}/{e}")
            } else {
                format!("/movie/{id}")
            };
            let mut url = Url::parse(&format!("https://vidcore.to{path}")).ok()?;
            {
                let mut q = url.query_pairs_mut();
                q.append_pair("theme", &accent);
                q.append_pair("autoPlay", if options.auto_play { "true" } else { "false" });
                q.append_pair("sub", &options.subtitle_lang);
                if let Some(sec) = start_sec {
                    q.append_pair("startAt", &sec.to_string());
                }
                if is_episodic {
                    q.append_pair("nextButton", "true");
                }
            }
            Some(url.to_string())
        }
        EmbedProviderId::Embedwave => {
            let tmdb = positive_tmdb?;
            let path = if is_episodic {
                format!("/embed/tv/{tmdb}/{s}/{e}")
            } else {
                format!("/embed/movie/{tmdb}")
            };
            let mut url = Url::parse(&format!("https://embedwave.cc{path}")).ok()?;
            {
                let mut q = url.query_pairs_mut();
                q.append_pair("server", "nxsha");
                if options.auto_play {
                    q.append_pair("autoplay", "1");
                }
            }
            Some(url.to_string())
        }
        EmbedProviderId::VidsrcSh => {
            let id = media_id?;
            let host = VIDSRC_SH_HOSTS[options.vidsrc_sh_mirror_index % VIDSRC_SH_HOSTS.len()];
            let path = if is_episodic {
                format!("/embed/tv/{id}/{s}/{e}")
            } else {
                format!("/embed/movie/{id}")
            };
            let mut url = Url::parse(&format!("https://{host}{path}")).ok()?;
            {
                let mut q = url.query_pairs_mut();
                q.append_pair("autoplay", if options.auto_play { "1" } else { "0" });
                q.append_pair("ds_lang", "id,en");
                if is_episodic {
                    q.append_pair("autonext", "1");
                }
                if let Some(sec) = start_sec {
                    q.append_pair("startAt", &sec.to_string());
                }
            }
            Some(url.to_string())
        }
        EmbedProviderId::Multiembed => {
            let mut url = Url::parse("https://multiembed.mov/").ok()?;
            {
                let mut q = url.query_pairs_mut();
                if let Some(tmdb) = positive_tmdb {
                    q.append_pair("video_id", &tmdb);
                    q.append_pair("tmdb", "1");
                } else {
                    let imdb = clean_imdb?;
                    q.append_pair("video_id", &imdb);
                }
                if is_episodic {
                    q.append_pair("s", &s.to_string());
                    q.append_pair("e", &e.to_string());
                }
            }
            Some(url.to_string())
        }
        EmbedProviderId::TwoEmbed => {
            let id = media_id?;
            if is_episodic {
                Some(format!("https://www.2embed.cc/embedtv/{id}&s={s}&e={e}"))
            } else {
                Some(format!("https://www.2embed.cc/embed/{id}"))
            }
        }
    }
}

/// Clean YouTube trailer / MV embed URL without YouTube branding chrome.
#[must_use]
pub fn build_clean_youtube_embed_url(video_id: &str, muted: bool, start_sec: u64) -> String {
    let mute_flag = if muted { 1 } else { 0 };
    format!(
        "https://www.youtube-nocookie.com/embed/{video_id}?autoplay=1&mute={mute_flag}&controls=0&modestbranding=1&rel=0&playsinline=1&iv_load_policy=3&disablekb=1&loop=1&playlist={video_id}&start={start_sec}"
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample_tv() -> CinemaPlaybackItem {
        CinemaPlaybackItem {
            media_type: CinemaMediaType::Tv,
            tmdb_id: Some(76479),
            imdb_id: Some("tt1190634".into()),
            mal_id: None,
            title: "The Boys".into(),
            poster_path: None,
            backdrop_path: None,
            overview: None,
            season: 1,
            episode: 2,
            total_seasons: Some(4),
            total_episodes: Some(8),
            anime_audio: None,
            start_at_seconds: 120.0,
        }
    }

    #[test]
    fn builds_all_eight_provider_urls_without_sandbox() {
        let item = sample_tv();
        let opts = EmbedUrlOptions::default();
        for provider in EmbedProviderId::ALL {
            let url = build_embed_url(provider, &item, &opts);
            assert!(url.is_some(), "provider {provider:?} returned None");
            let url_str = url.unwrap_or_default();
            assert!(url_str.starts_with("https://"), "bad url: {url_str}");
        }
        let two = build_embed_url(EmbedProviderId::TwoEmbed, &item, &opts).unwrap_or_default();
        assert_eq!(two, "https://www.2embed.cc/embedtv/76479&s=1&e=2");
    }

    #[test]
    fn whitelist_and_ad_blocker_classify_correctly() {
        assert!(is_allowed_provider_host("player.vidfast.vc"));
        assert!(is_allowed_provider_host("vidsrc-embed.su"));
        assert!(!is_allowed_provider_host("bet365.com"));
        assert!(is_blocked_ad_url("https://cdn.popads.net/pop.js"));
        assert!(!is_blocked_ad_url("https://player.vidfast.vc/tv/76479/1/2"));

        // Rotating popunder click-hijack scripts MUST be blocked while real player JS stays allowed
        assert!(should_block_player_script(
            "https://13uezuu5b.rpf9koe6k15rru.cfd/k3ii1goVO52uOzv6pYt/JLkLJ"
        ));
        assert!(should_block_player_script(
            "https://a1b2c3d4e.x9y8z7w6v5.com/kGwqfcBkn1G7/WJXAr"
        ));
        assert!(!should_block_player_script(
            "https://player.vidfast.vc/_next/static/chunks/4bd1b696-1c88c00269cf164c.js"
        ));
        assert!(!should_block_player_script(
            "https://www.gstatic.com/cv/js/sender/v1/cast_sender.js?loadCastFramework=1"
        ));
        assert!(!should_block_player_script(
            "https://vidlink.pro/_next/static/chunks/app.js"
        ));
        assert!(!should_block_player_script(
            "https://web.nxsha.app/_next/static/chunks/player.js"
        ));
        assert!(!should_block_player_script(
            "https://stellarconductornexus.com/embed/iframe_player/assets/vsdec.js"
        ));
        // Anti-devtools killer scripts must be neutralized EVEN on allowed player hosts
        assert!(should_block_player_script(
            "https://stellarconductornexus.com/embed/iframe_player/assets/disable-devtool.js?v=1"
        ));
        // Newly audited multi-provider ad/VAST/popunder scripts must be neutralized
        assert!(should_block_player_script("https://llvpn.com/tag.min.js"));
        assert!(should_block_player_script(
            "https://www.intellipopup.com/me/jpusher.min.js"
        ));
        assert!(should_block_player_script(
            "https://yamaexchange.com/script/suurl5.php?r=9905914"
        ));
        assert!(should_block_player_script(
            "https://vidsrc.sh/assets/adcheck.js?v=1795647930"
        ));
        assert!(should_block_player_script(
            "https://vidsrc.sh/f59d610a61063c7ef3ccdc1fd40d2ae6.js?_=1798543700"
        ));
        assert!(should_block_player_script(
            "https://unfortunatelyejectinflected.com/jelt/abc"
        ));
        assert!(should_block_player_script(
            "https://portalfluently.com/sfp.js"
        ));
        assert!(should_block_ad_network_request(
            "https://t.dtscout.com/idg/?su=51A01798"
        ));
        assert!(should_block_ad_network_request(
            "https://tags.crwdcntrl.net/lt/shared/2/lt.iframe.html?c=3825"
        ));
        assert!(!should_block_ad_network_request(
            "https://moon.goldenkite.top/vd/abc/master.m3u8"
        ));
    }
}
