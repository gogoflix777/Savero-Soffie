#![cfg_attr(all(target_os = "windows", not(test)), windows_subsystem = "windows")]

mod icons;
#[cfg(debug_assertions)]
mod preview;
mod state;
mod views;

use dioxus::prelude::*;
use dioxus_desktop::{Config, LogicalSize, WindowBuilder};
use savero_backend::auth::AuthClient;
use savero_backend::storage;
use savero_backend::youtube_music::{YouTubeMusicClient, spawn_local_media_server};
use savero_core::config::AppConfig;
use savero_core::embed_providers::is_blocked_ad_url;
use state::AppState;
use std::path::PathBuf;
use std::sync::OnceLock;
use views::auth::AuthView;
use views::shell::DesktopShell;

const THEME_CSS: &str = include_str!("../../../assets/theme.css");
const APP_ICON_PNG: &[u8] = include_bytes!("../../../assets/logo-couple-3d.png");

struct BootContext {
    config: AppConfig,
    local_port: u16,
    ytm: YouTubeMusicClient,
}

static BOOT_CTX: OnceLock<BootContext> = OnceLock::new();

fn resolve_assets_dir() -> PathBuf {
    if let Ok(exe) = std::env::current_exe()
        && let Some(dir) = exe.parent()
    {
        let installed = dir.join("assets");
        if installed.is_dir() {
            return installed;
        }
    }
    if let Ok(cwd) = std::env::current_dir() {
        for cand in [cwd.join("assets"), cwd.join("desktop").join("assets")] {
            if cand.is_dir() {
                return cand;
            }
        }
    }
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("..")
        .join("assets")
}

fn main() {
    tracing_subscriber::fmt()
        .with_env_filter(
            tracing_subscriber::EnvFilter::try_from_default_env()
                .unwrap_or_else(|_| tracing_subscriber::EnvFilter::new("info")),
        )
        .init();

    let config = AppConfig::load();
    let ytm = YouTubeMusicClient::new();
    let assets_dir = resolve_assets_dir();

    // Start dedicated background Tokio runtime for our local loopback media & asset proxy
    let (port_tx, port_rx) = std::sync::mpsc::channel::<u16>();
    let ytm_proxy = ytm.clone();
    std::thread::spawn(move || {
        if let Ok(rt) = tokio::runtime::Builder::new_multi_thread()
            .enable_all()
            .worker_threads(2)
            .build()
        {
            rt.block_on(async move {
                let port = spawn_local_media_server(ytm_proxy, assets_dir)
                    .await
                    .unwrap_or(0);
                let _ = port_tx.send(port);
                std::future::pending::<()>().await;
            });
        }
    });
    let local_port = port_rx.recv().unwrap_or(0);

    let _ = BOOT_CTX.set(BootContext {
        config,
        local_port,
        ytm,
    });

    let custom_head = format!(
        r#"<style>{THEME_CSS}</style>
<script src="http://127.0.0.1:{local_port}/asset/vendor/livekit-client.umd.min.js" defer></script>
<script>
(function() {{
  // Layer 4 Popup Shield: suppress stray window.open popups without breaking embed players
  try {{ window.open = function() {{ return null; }}; }} catch (e) {{}}
  // Global Music Audio Engine Bridge (smooth seeking, volume & state sync)
  window.__saveroAudio = null;
  window.__saveroSetAudio = function(src, play, vol) {{
    var el = document.getElementById('savero-global-audio');
    if (!el) return;
    if (src && el.getAttribute('data-src') !== src) {{
      el.setAttribute('data-src', src);
      el.src = src;
      el.load();
    }}
    if (typeof vol === 'number') el.volume = Math.max(0, Math.min(1, vol));
    if (play) {{ el.play().catch(function(){{}}); }} else {{ el.pause(); }}
  }};
  window.__saveroSeekAudio = function(sec) {{
    var el = document.getElementById('savero-global-audio');
    if (el && isFinite(sec)) el.currentTime = Math.max(0, sec);
  }};
  // LiveKit WebRTC Desktop Call Bridge
  window.__saveroLiveKitRoom = null;
  window.__saveroJoinCall = async function(url, token, isVideo) {{
    try {{
      if (!window.LivekitClient) return 'LiveKit SDK belum termuat';
      if (window.__saveroLiveKitRoom) {{
        await window.__saveroLiveKitRoom.disconnect();
      }}
      var room = new window.LivekitClient.Room({{ adaptiveStream: true, dynacast: true }});
      room.on(window.LivekitClient.RoomEvent.TrackSubscribed, function(track) {{
        var host = document.getElementById('savero-call-remote-media');
        if (!host) return;
        var el = track.attach();
        el.style.width = '100%';
        el.style.height = '100%';
        el.style.objectFit = 'cover';
        el.style.borderRadius = '14px';
        host.appendChild(el);
      }});
      await room.connect(url, token);
      await room.localParticipant.setMicrophoneEnabled(true);
      if (isVideo) await room.localParticipant.setCameraEnabled(true);
      window.__saveroLiveKitRoom = room;
      return 'OK';
    }} catch (err) {{
      return String(err && err.message ? err.message : err);
    }}
  }};
  window.__saveroLeaveCall = async function() {{
    try {{
      if (window.__saveroLiveKitRoom) {{
        await window.__saveroLiveKitRoom.disconnect();
        window.__saveroLiveKitRoom = null;
      }}
      var host = document.getElementById('savero-call-remote-media');
      if (host) host.innerHTML = '';
    }} catch (e) {{}}
  }};
  window.__saveroToggleMic = async function(enabled) {{
    try {{
      if (window.__saveroLiveKitRoom) {{
        await window.__saveroLiveKitRoom.localParticipant.setMicrophoneEnabled(!!enabled);
      }}
    }} catch (e) {{}}
  }};
  // Cinema postMessage telemetry relay (VidFast / VidLink / VidCore / VidSrc.sh)
  window.__saveroCinemaPos = {{ t: 0, d: 0 }};
  window.addEventListener('message', function(ev) {{
    try {{
      var data = typeof ev.data === 'string' ? JSON.parse(ev.data) : ev.data;
      if (!data || typeof data !== 'object') return;
      var inner = data.data || data;
      var t = Number(inner.currentTime || inner.time || inner.position || 0);
      var d = Number(inner.duration || inner.totalDuration || 0);
      if (isFinite(t) && t > 0) window.__saveroCinemaPos.t = t;
      if (isFinite(d) && d > 0) window.__saveroCinemaPos.d = d;
    }} catch (e) {{}}
  }});
}})();
</script>"#
    );

    let app_icon =
        dioxus_desktop::icon_from_memory::<dioxus_desktop::tao::window::Icon>(APP_ICON_PNG).ok();
    let (init_w, init_h) = {
        #[cfg(debug_assertions)]
        {
            preview::requested_window_size().unwrap_or((1240.0, 780.0))
        }
        #[cfg(not(debug_assertions))]
        {
            (1240.0, 780.0)
        }
    };
    let mut wb = WindowBuilder::new()
        .with_title("Savero & Soffie")
        .with_decorations(false)
        .with_inner_size(LogicalSize::new(init_w, init_h))
        .with_min_inner_size(LogicalSize::new(720.0, 560.0));
    if let Some(ico) = app_icon.clone() {
        wb = wb.with_window_icon(Some(ico.clone()));
        #[cfg(target_os = "windows")]
        {
            use dioxus_desktop::tao::platform::windows::WindowBuilderExtWindows;
            wb = wb.with_taskbar_icon(Some(ico));
        }
    }

    let mut cfg = Config::new()
        .with_window(wb)
        .with_menu(None)
        .with_background_color((20, 19, 18, 255))
        .with_data_directory(storage::app_data_dir().join("webview2-data"))
        .with_windows_browser_args("--autoplay-policy=no-user-gesture-required")
        .with_custom_head(custom_head)
        // Layer 2 Navigation Shield: never allow main window to be hijacked by ad redirects
        .with_navigation_handler(|url| {
            if is_blocked_ad_url(url) {
                return false;
            }
            url.starts_with("dioxus://")
                || url.starts_with("http://dioxus.localhost")
                || url.starts_with("http://127.0.0.1")
                || url.starts_with("about:blank")
        });
    if let Some(ico) = app_icon {
        cfg = cfg.with_icon(ico);
    }

    dioxus::LaunchBuilder::desktop().with_cfg(cfg).launch(app);
}

fn app() -> Element {
    let boot = BOOT_CTX.get();
    let cfg = boot
        .map(|b| b.config.clone())
        .unwrap_or_else(AppConfig::load);
    let port = boot.map(|b| b.local_port).unwrap_or(0);
    let ytm = boot.map(|b| b.ytm.clone()).unwrap_or_default();

    let mut state = use_context_provider(|| AppState::init(cfg, port, ytm));

    // Cold-launch restore DPAPI-encrypted session automatically (or debug preview fixture)
    use_effect(move || {
        #[cfg(debug_assertions)]
        if let Some(screen) = preview::requested_preview_screen() {
            preview::hydrate_preview_state(state, &screen);
            return;
        }
        spawn(async move {
            let mut eval = document::eval("dioxus.send(window.innerWidth || 1240);");
            if let Ok(vw) = eval.recv::<f64>().await
                && vw <= 920.0
            {
                state.music_right_open.set(false);
            }
            if let Some(saved) = storage::load_session() {
                let auth = AuthClient::new((state.config)());
                match auth.ensure_valid_session(saved).await {
                    Ok(valid) => {
                        state.hydrate_after_auth(valid);
                        return;
                    }
                    Err(_) => {
                        storage::clear_session();
                    }
                }
            }
            state.bootstrapping.set(false);
        });
    });

    let palette = (state.prefs)().theme.resolve();
    let theme_style = palette.to_inline_style();
    let is_bootstrapping = (state.bootstrapping)();
    let is_ready = (state.session)().is_some()
        && (state.profile)().is_some()
        && !(state.needs_profile_claim)();

    rsx! {
        div { class: "app-root", style: "{theme_style}",
            if is_bootstrapping {
                div {
                    style: "flex:1;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:14px;",
                    img {
                        src: "{state.asset_url(\"logo-couple-3d.png\")}",
                        style: "width:56px;height:56px;border-radius:14px;object-fit:cover;",
                    }
                    div { class: "spinner" }
                    span { style: "font-size:13px;color:var(--secondary-ink);", "Menyambungkan ruang Savero & Soffie..." }
                }
            } else if is_ready {
                DesktopShell {}
            } else {
                AuthView {}
            }
        }
    }
}
