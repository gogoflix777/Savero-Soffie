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
#[cfg(target_os = "windows")]
use savero_core::embed_providers::should_block_player_script;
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
        r#"<link rel="preconnect" href="https://image.tmdb.org" crossorigin>
<link rel="preconnect" href="https://player.vidfast.vc" crossorigin>
<link rel="preconnect" href="https://vidcore.io" crossorigin>
<link rel="preconnect" href="https://vidlink.pro" crossorigin>
<link rel="preconnect" href="https://vidsrc.mov" crossorigin>
<link rel="preconnect" href="https://vidsrc.sh" crossorigin>
<link rel="preconnect" href="https://opensubtitles-v3.strem.io" crossorigin>
<style>{THEME_CSS}</style>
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

  // Full-Duplex Cinema Telemetry + Multi-Provider Command Relay (VidFast / VidLink / VidCore / VidSrc.sh)
  window.__saveroCinemaPos = {{
    t: 0,
    d: 0,
    playing: true,
    paused: false,
    pausedSinceMs: 0,
    buffering: false,
    providerHasSub: false,
    lastTickMs: 0,
    lastProgressMs: 0
  }};

  window.__saveroResetCinemaPos = function(startAt) {{
    window.__saveroCinemaPos = {{
      t: Number(startAt) || 0,
      d: 0,
      playing: true,
      paused: false,
      pausedSinceMs: 0,
      buffering: false,
      providerHasSub: false,
      lastTickMs: Date.now(),
      lastProgressMs: Date.now()
    }};
  }};

  window.__saveroYtToggleMute = function(iframeId, muted) {{
    var el = document.getElementById(iframeId);
    if (el && el.contentWindow) {{
      try {{ el.contentWindow.postMessage({{ saveroYt: muted ? 'mute' : 'unMute' }}, '*'); }} catch (e) {{}}
    }}
  }};

  function broadcastToCinemaFrames(payloads) {{
    var frames = document.querySelectorAll('iframe.cinema-player-iframe, iframe.nf-player-iframe');
    for (var i = 0; i < frames.length; i++) {{
      var win = frames[i].contentWindow;
      if (!win) continue;
      for (var j = 0; j < payloads.length; j++) {{
        try {{ win.postMessage(payloads[j], '*'); }} catch (e) {{}}
      }}
    }}
  }}

  window.__saveroCinemaCmd = function(action, value) {{
    var st = window.__saveroCinemaPos;
    if (action === 'play') {{
      st.playing = true;
      st.paused = false;
      broadcastToCinemaFrames([
        {{ command: 'play' }},
        {{ type: 'command', command: 'play' }},
        {{ event: 'command', func: 'playVideo', args: [] }},
        {{ action: 'play' }},
        {{ __savero_ctrl: true, action: 'play' }}
      ]);
    }} else if (action === 'pause') {{
      st.playing = false;
      st.paused = true;
      broadcastToCinemaFrames([
        {{ command: 'pause' }},
        {{ type: 'command', command: 'pause' }},
        {{ event: 'command', func: 'pauseVideo', args: [] }},
        {{ action: 'pause' }},
        {{ __savero_ctrl: true, action: 'pause' }}
      ]);
    }} else if (action === 'seek') {{
      var sec = Math.max(0, Number(value) || 0);
      st.t = sec;
      broadcastToCinemaFrames([
        {{ command: 'seek', time: sec }},
        {{ type: 'command', command: 'seek', value: sec }},
        {{ action: 'seek', time: sec, currentTime: sec }},
        {{ __savero_ctrl: true, action: 'seek', value: sec }}
      ]);
    }} else if (action === 'seekDelta') {{
      var nextT = Math.max(0, (st.t || 0) + (Number(value) || 0));
      st.t = nextT;
      broadcastToCinemaFrames([
        {{ command: 'seek', time: nextT }},
        {{ type: 'command', command: 'seek', value: nextT }},
        {{ action: 'seek', time: nextT, currentTime: nextT }},
        {{ __savero_ctrl: true, action: 'seekDelta', value: Number(value) || 0 }}
      ]);
    }} else if (action === 'setQuality') {{
      var qStr = String(value || 'auto');
      var height = parseInt(qStr, 10) || 0;
      broadcastToCinemaFrames([
        {{ command: 'quality', quality: qStr, height: height }},
        {{ type: 'command', command: 'setQuality', value: height }},
        {{ __savero_ctrl: true, action: 'setQuality', value: height }}
      ]);
    }} else if (action === 'setSubtitle') {{
      broadcastToCinemaFrames([
        {{ command: 'subtitle', lang: value }},
        {{ __savero_ctrl: true, action: 'setSubtitle', value: value }}
      ]);
    }}
  }};

  window.addEventListener('message', function(ev) {{
    try {{
      var data = typeof ev.data === 'string' ? JSON.parse(ev.data) : ev.data;
      if (!data || typeof data !== 'object') return;
      var inner = data.data || data;
      var st = window.__saveroCinemaPos;
      var now = Date.now();

      var evName = String(inner.event || inner.player_status || data.event || '').toLowerCase();
      if (evName === 'pause' || evName === 'paused') {{
        st.playing = false;
        if (!st.paused) st.pausedSinceMs = now;
        st.paused = true;
        st.buffering = false;
      }} else if (evName === 'play' || evName === 'playing') {{
        st.playing = true;
        st.paused = false;
        st.pausedSinceMs = 0;
        st.buffering = false;
      }} else if (evName === 'waiting' || evName === 'buffering') {{
        st.buffering = true;
      }}

      if (typeof inner.playing === 'boolean') {{
        st.playing = inner.playing;
        if (!inner.playing && !st.paused) st.pausedSinceMs = now;
        if (inner.playing) st.pausedSinceMs = 0;
        st.paused = !inner.playing;
      }}
      if (typeof inner.paused === 'boolean') {{
        if (inner.paused && !st.paused) st.pausedSinceMs = now;
        if (!inner.paused) st.pausedSinceMs = 0;
        st.paused = inner.paused;
        st.playing = !inner.paused;
      }}

      if (inner.subtitles && Array.isArray(inner.subtitles) && inner.subtitles.length > 0) {{
        st.providerHasSub = true;
      }}
      if (typeof inner.subtitleCue === 'string' && inner.subtitleCue.trim().length > 0) {{
        st.providerHasSub = true;
      }}

      var prog = (inner.progress && typeof inner.progress === 'object') ? inner.progress : inner;
      var t = Number(prog.watched || prog.currentTime || inner.currentTime || inner.time || inner.position || 0);
      var d = Number(prog.duration || inner.duration || inner.totalDuration || 0);
      if (isFinite(t) && t > 0) {{
        if (Math.abs(t - st.t) > 0.05) {{
          st.lastProgressMs = now;
          st.buffering = false;
        }}
        st.t = t;
        st.lastTickMs = now;
      }}
      if (isFinite(d) && d > 0) {{
        st.d = d;
      }}
    }} catch (e) {{}}
  }});

  // Smooth local clock interpolation between provider timeupdate messages (ensures 60fps Danmaku & exact subtitle sync!)
  setInterval(function() {{
    var st = window.__saveroCinemaPos;
    var now = Date.now();
    if (st.playing && !st.paused && st.t > 0 && st.lastTickMs > 0) {{
      var gap = (now - st.lastTickMs) / 1000.0;
      if (gap > 0.08 && gap < 2.2) {{
        st.t += gap;
        st.lastTickMs = now;
      }}
      if (st.lastProgressMs > 0 && (now - st.lastProgressMs) > 6500) {{
        st.buffering = true;
      }}
    }}
  }}, 120);

  // Horizontal wheel scroll helper for cinematic 16:9 shelves
  window.__saveroScrollRail = function(elId, dir) {{
    var el = document.getElementById(elId);
    if (!el) return;
    el.scrollBy({{ left: dir * Math.max(320, el.clientWidth * 0.78), behavior: 'smooth' }});
  }};
}})();
</script>"#
    );

    let app_icon =
        dioxus_desktop::icon_from_memory::<dioxus_desktop::tao::window::Icon>(APP_ICON_PNG).ok();
    let (init_w, init_h) = {
        #[cfg(debug_assertions)]
        {
            preview::requested_window_size().unwrap_or((1320.0, 820.0))
        }
        #[cfg(not(debug_assertions))]
        {
            (1320.0, 820.0)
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
        .with_background_color((10, 10, 12, 255))
        .with_data_directory(storage::app_data_dir().join("webview2-data"))
        // Anti-buffering & GPU hardware-accelerated decode flags for WebView2 Chromium
        .with_windows_browser_args(
            "--autoplay-policy=no-user-gesture-required \
             --enable-quic \
             --enable-gpu-rasterization \
             --ignore-gpu-blocklist \
             --enable-features=CanvasOopRasterization,HardwareMediaKeyHandling \
             --disable-background-timer-throttling \
             --disable-renderer-backgrounding",
        )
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

/// Installs a native Windows WebView2 `WebResourceRequested` script filter (using
/// `ICoreWebView2_22::AddWebResourceRequestedFilterWithRequestSourceKinds` with
/// `REQUEST_SOURCE_KINDS_ALL` so out-of-process cross-origin provider iframes are covered)
/// that neutralizes rotating third-party popunder/click-hijack ad scripts with empty 200 OK JS.
/// Result: every button inside VidFast / VidLink / VidCore / VidSrc responds on the 1st click!
#[cfg(target_os = "windows")]
#[allow(unsafe_code)]
fn install_webview2_ad_shield() {
    use dioxus_desktop::wry::WebViewExtWindows;
    use std::sync::atomic::{AtomicBool, Ordering};
    use webview2_com::Microsoft::Web::WebView2::Win32::{
        COREWEBVIEW2_WEB_RESOURCE_CONTEXT_SCRIPT,
        COREWEBVIEW2_WEB_RESOURCE_REQUEST_SOURCE_KINDS_ALL, ICoreWebView2_22,
    };
    use webview2_com::{WebResourceRequestedEventHandler, take_pwstr};
    use windows_core::{HSTRING, Interface, PWSTR};

    static INSTALLED: AtomicBool = AtomicBool::new(false);
    if INSTALLED.swap(true, Ordering::SeqCst) {
        return;
    }

    let win = dioxus_desktop::window();
    let webview = win.webview.webview();
    let env = win.webview.environment();

    // SAFETY: `webview` and `env` are valid COM interfaces owned by the live Wry WebView2
    // controller on the UI thread; callbacks are invoked synchronously by WebView2 on the UI thread.
    unsafe {
        let all_uri = HSTRING::from("*");
        if let Ok(wv22) = webview.cast::<ICoreWebView2_22>() {
            let _ = wv22.AddWebResourceRequestedFilterWithRequestSourceKinds(
                &all_uri,
                COREWEBVIEW2_WEB_RESOURCE_CONTEXT_SCRIPT,
                COREWEBVIEW2_WEB_RESOURCE_REQUEST_SOURCE_KINDS_ALL,
            );
        } else {
            let _ = webview
                .AddWebResourceRequestedFilter(&all_uri, COREWEBVIEW2_WEB_RESOURCE_CONTEXT_SCRIPT);
        }

        let mut token: i64 = 0;
        let handler = WebResourceRequestedEventHandler::create(Box::new(move |_, args| {
            let Some(args) = args else {
                return Ok(());
            };
            let mut ctx = COREWEBVIEW2_WEB_RESOURCE_CONTEXT_SCRIPT;
            let _ = args.ResourceContext(&mut ctx);
            if ctx != COREWEBVIEW2_WEB_RESOURCE_CONTEXT_SCRIPT {
                return Ok(());
            }

            let req = args.Request()?;
            let mut uri_raw = PWSTR::null();
            req.Uri(&mut uri_raw)?;
            let uri = take_pwstr(uri_raw);
            if should_block_player_script(&uri) {
                let status = HSTRING::from("OK");
                let headers = HSTRING::from(
                    "Content-Type: application/javascript; charset=utf-8\r\nAccess-Control-Allow-Origin: *",
                );
                if let Ok(resp) = env.CreateWebResourceResponse(None, 200, &status, &headers) {
                    let _ = args.SetResponse(&resp);
                }
            }
            Ok(())
        }));
        let _ = webview.add_WebResourceRequested(&handler, &mut token);
    }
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
        #[cfg(target_os = "windows")]
        install_webview2_ad_shield();

        #[cfg(debug_assertions)]
        if let Some(screen) = preview::requested_preview_screen() {
            preview::hydrate_preview_state(state, &screen);
            return;
        }
        spawn(async move {
            let mut eval = document::eval("dioxus.send(window.innerWidth || 1320);");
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
                    span { style: "font-size:13px;color:var(--secondary-ink);", "Menyambungkan ruang Savero & Soffie" }
                }
            } else if is_ready {
                DesktopShell {}
            } else {
                AuthView {}
            }
        }
    }
}
