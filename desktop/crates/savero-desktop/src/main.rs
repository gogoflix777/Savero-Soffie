#![cfg_attr(all(target_os = "windows", not(test)), windows_subsystem = "windows")]

#[global_allocator]
static GLOBAL: mimalloc::MiMalloc = mimalloc::MiMalloc;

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
use savero_core::embed_providers::{should_block_ad_network_request, should_block_player_script};
use state::AppState;
use std::path::PathBuf;
use std::sync::OnceLock;
use views::auth::AuthView;
use views::shell::DesktopShell;

const APP_ICON_PNG: &[u8] = include_bytes!("../../../assets/logo-couple-3d.png");

/// In `dev` / `dev-fast`, loads `theme.css` directly from disk so CSS tweaks require zero Rust
/// recompilation. In `--release`, embeds `theme.css` inside the standalone binary.
fn load_theme_css() -> std::borrow::Cow<'static, str> {
    #[cfg(debug_assertions)]
    {
        let disk_path = concat!(env!("CARGO_MANIFEST_DIR"), "/../../assets/theme.css");
        if let Ok(css) = std::fs::read_to_string(disk_path) {
            return std::borrow::Cow::Owned(css);
        }
        std::borrow::Cow::Borrowed("")
    }
    #[cfg(not(debug_assertions))]
    {
        std::borrow::Cow::Borrowed(include_str!("../../../assets/theme.css"))
    }
}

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

    // Record any unexpected panic location & payload to `%LOCALAPPDATA%/SaveroSoffie/crash.log`
    std::panic::set_hook(Box::new(|info| {
        let loc = info
            .location()
            .map(|l| format!("{}:{}:{}", l.file(), l.line(), l.column()))
            .unwrap_or_else(|| "unknown".to_owned());
        let msg = if let Some(s) = info.payload().downcast_ref::<&str>() {
            (*s).to_owned()
        } else if let Some(s) = info.payload().downcast_ref::<String>() {
            s.clone()
        } else {
            "non-string panic payload".to_owned()
        };
        let line = format!(
            "[{}] PANIC at {}: {}\n",
            chrono::Utc::now().to_rfc3339(),
            loc,
            msg
        );
        eprintln!("{line}");
        let log_path = storage::app_data_dir().join("crash.log");
        let _ = std::fs::OpenOptions::new()
            .create(true)
            .append(true)
            .open(&log_path)
            .and_then(|mut f| std::io::Write::write_all(&mut f, line.as_bytes()));
    }));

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

    let theme_css = load_theme_css();
    let custom_head = format!(
        r#"<link rel="preconnect" href="https://image.tmdb.org" crossorigin>
<link rel="preconnect" href="https://player.vidfast.vc" crossorigin>
<link rel="preconnect" href="https://vidcore.to" crossorigin>
<link rel="preconnect" href="https://vidlink.pro" crossorigin>
<link rel="preconnect" href="https://vidsrc.mov" crossorigin>
<link rel="preconnect" href="https://vidsrc.sh" crossorigin>
<link rel="preconnect" href="https://embedwave.cc" crossorigin>
<link rel="dns-prefetch" href="https://multiembed.mov">
<link rel="preconnect" href="https://opensubtitles-v3.strem.io" crossorigin>
<link rel="preconnect" href="https://www.youtube-nocookie.com" crossorigin>
<link rel="preconnect" href="https://www.youtube.com" crossorigin>
<link rel="preconnect" href="https://i.ytimg.com" crossorigin>
<link rel="preconnect" href="https://s.ytimg.com" crossorigin>
<link rel="preconnect" href="https://www.google.com" crossorigin>
<style>{theme_css}</style>
<script>
(function() {{
  // Layer 4 Popup Shield: suppress stray window.open popups without breaking embed players
  try {{ window.open = function() {{ return null; }}; }} catch (e) {{}}
  window.__saveroLocalPort = {local_port};

  // Lazy-load LiveKit SDK on-demand ONLY when user initiates or joins a Call (zero startup V8 bloat!)
  window.__saveroLiveKitPromise = null;
  window.__saveroEnsureLiveKit = function() {{
    if (window.LivekitClient) return Promise.resolve(window.LivekitClient);
    if (window.__saveroLiveKitPromise) return window.__saveroLiveKitPromise;
    window.__saveroLiveKitPromise = new Promise(function(resolve, reject) {{
      var s = document.createElement('script');
      s.src = 'http://127.0.0.1:{local_port}/asset/vendor/livekit-client.umd.min.js';
      s.async = true;
      s.onload = function() {{
        if (window.LivekitClient) resolve(window.LivekitClient);
        else reject(new Error('LiveKit SDK tidak tersedia'));
      }};
      s.onerror = function() {{
        window.__saveroLiveKitPromise = null;
        reject(new Error('Gagal memuat LiveKit SDK'));
      }};
      document.head.appendChild(s);
    }});
    return window.__saveroLiveKitPromise;
  }};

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

  // LiveKit WebRTC Desktop Call Bridge (lazy-loads LiveKit SDK only on first call!)
  window.__saveroLiveKitRoom = null;
  window.__saveroJoinCall = async function(url, token, isVideo) {{
    try {{
      var lk = await window.__saveroEnsureLiveKit();
      if (!lk) return 'LiveKit SDK belum termuat';
      if (window.__saveroLiveKitRoom) {{
        await window.__saveroLiveKitRoom.disconnect();
      }}
      var room = new lk.Room({{ adaptiveStream: true, dynacast: true }});
      room.on(lk.RoomEvent.TrackSubscribed, function(track) {{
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

  // Full-Duplex Cinema Telemetry + Dual-Slot Subframe Video Bridge Relay (VidFast / VidLink / VidCore / VidSrc)
  window.__saveroActiveSlot = 0;
  window.__saveroSlotCaptured = {{ 0: {{ sub: null, hls: null }}, 1: {{ sub: null, hls: null }} }};
  window.__saveroExternalSubActive = false;
  window.__saveroLastSubStyle = null;
  window.__saveroCinemaPos = {{
    t: 0,
    d: 0,
    buffered: 0,
    playing: true,
    paused: false,
    pausedSinceMs: 0,
    buffering: false,
    providerHasSub: false,
    bridgeReady: false,
    frameReady: false,
    needsUserPlay: false,
    providerBlocked: false,
    preloadReady: false,
    preloadBlocked: false,
    volume: 1,
    muted: false,
    rate: 1,
    fit: 'contain',
    nativeChrome: false,
    nativeSubs: [],
    audioTracks: [],
    vw: 0,
    vh: 0,
    capturedSub: null,
    capturedHls: null,
    audioClip: null,
    audioClipError: null,
    osFullscreen: null,
    lastTickMs: 0,
    lastProgressMs: 0
  }};

  window.__saveroOsFullscreenSync = function(isFs) {{
    if (window.__saveroCinemaPos) {{
      window.__saveroCinemaPos.osFullscreen = !!isFs;
    }}
    if (window.__saveroSetFsPerfMode) {{
      window.__saveroSetFsPerfMode(!!isFs);
    }}
  }};

  window.__saveroDesiredVolume = 1.0;
  window.__saveroDesiredMuted = false;
  window.__saveroDesiredQuality = 0;

  window.__saveroResetCinemaPos = function(startAt, activeSlot, preloadedReady, extSubActive, resetAudioFull, desiredQuality) {{
    if (typeof activeSlot === 'number') {{
      window.__saveroActiveSlot = activeSlot ? 1 : 0;
    }}
    if (typeof extSubActive === 'boolean') {{
      window.__saveroExternalSubActive = extSubActive;
    }}
    if (resetAudioFull === true) {{
      window.__saveroDesiredVolume = 1.0;
      window.__saveroDesiredMuted = false;
    }}
    if (typeof desiredQuality === 'string' || typeof desiredQuality === 'number') {{
      window.__saveroDesiredQuality = parseInt(String(desiredQuality), 10) || 0;
    }}
    var pre = !!preloadedReady;
    var activeS = window.__saveroActiveSlot ? 1 : 0;
    var otherS = activeS === 0 ? 1 : 0;
    if (!window.__saveroSlotCaptured) {{
      window.__saveroSlotCaptured = {{ 0: {{ sub: null, hls: null }}, 1: {{ sub: null, hls: null }} }};
    }}
    var restoredSub = null;
    var restoredHls = null;
    if (pre) {{
      var slotBuf = window.__saveroSlotCaptured[activeS] || {{ sub: null, hls: null }};
      restoredSub = slotBuf.sub || null;
      restoredHls = slotBuf.hls || null;
      window.__saveroSlotCaptured[otherS] = {{ sub: null, hls: null }};
    }} else {{
      window.__saveroSlotCaptured[activeS] = {{ sub: null, hls: null }};
    }}
    var prevVol = resetAudioFull === true
      ? 1.0
      : ((typeof window.__saveroDesiredVolume === 'number')
        ? window.__saveroDesiredVolume
        : ((window.__saveroCinemaPos && typeof window.__saveroCinemaPos.volume === 'number')
          ? window.__saveroCinemaPos.volume : 1));
    var prevMuted = resetAudioFull === true ? false : !!window.__saveroDesiredMuted;
    window.__saveroCinemaPos = {{
      t: Number(startAt) || 0,
      d: 0,
      buffered: Number(startAt) || 0,
      playing: true,
      paused: false,
      pausedSinceMs: 0,
      buffering: false,
      providerHasSub: false,
      bridgeReady: pre,
      frameReady: pre,
      needsUserPlay: false,
      providerBlocked: false,
      preloadReady: false,
      preloadBlocked: false,
      volume: prevVol,
      muted: prevMuted,
      rate: 1,
      fit: 'contain',
      nativeChrome: false,
      nativeSubs: [],
      audioTracks: [],
      vw: 0,
      vh: 0,
      qualities: [],
      capturedSub: restoredSub,
      capturedHls: restoredHls,
      audioClip: null,
      audioClipError: null,
      osFullscreen: null,
      lastTickMs: Date.now(),
      lastProgressMs: Date.now()
    }};
  }};

  function slotIndexForSource(srcWin) {{
    if (!srcWin) return -1;
    var f0 = document.getElementById('savero-cinema-slot-0');
    var f1 = document.getElementById('savero-cinema-slot-1');
    var cur = srcWin;
    for (var depth = 0; depth < 6 && cur; depth++) {{
      if (f0 && cur === f0.contentWindow) return 0;
      if (f1 && cur === f1.contentWindow) return 1;
      try {{
        if (cur === cur.parent || cur === window) break;
        cur = cur.parent;
      }} catch (_) {{ break; }}
    }}
    return -1;
  }}

  window.__saveroSlotMsg = function(slotIdx, payload) {{
    var f = document.getElementById('savero-cinema-slot-' + (slotIdx ? 1 : 0));
    if (f && f.contentWindow) {{
      try {{ f.contentWindow.postMessage(payload, '*'); }} catch (_) {{}}
    }}
  }};

  window.__saveroSwapActiveSlot = function(newSlot, vol, muted, quality) {{
    var next = newSlot ? 1 : 0;
    var prev = next === 0 ? 1 : 0;
    window.__saveroActiveSlot = next;
    // Mute & pause outgoing slot smoothly during its 320ms crossfade-out
    window.__saveroSlotMsg(prev, {{ __savero_ctrl: true, action: 'preloadHold' }});
    // Wake preloaded slot cleanly at t=0 with user's exact volume/mute & quality
    window.__saveroSlotMsg(next, {{
      __savero_ctrl: true,
      action: 'activatePreloaded',
      value: {{ volume: vol, muted: !!muted, quality: quality || 'auto' }}
    }});
  }};

  // Smooth Sliding Episode Active Indicator (GPU translate3d, ZERO sidebar remount!)
  window.__saveroSyncEpisodeSlider = function(smoothScroll) {{
    var run = function() {{
      var list = document.getElementById('cw-side-list');
      var slider = document.getElementById('cw-side-active-slider');
      if (!list || !slider) return;
      var active = list.querySelector('.cw-side-ep.active');
      if (!active) {{
        slider.style.opacity = '0';
        return;
      }}
      var top = active.offsetTop;
      var h = active.offsetHeight;
      if (h > 10) {{
        slider.style.transform = 'translate3d(0,' + top + 'px,0)';
        slider.style.height = h + 'px';
        slider.style.opacity = '1';
      }}
      if (smoothScroll && active.scrollIntoView) {{
        try {{ active.scrollIntoView({{ behavior: 'smooth', block: 'nearest' }}); }} catch (_) {{}}
      }}
    }};
    requestAnimationFrame(function() {{ requestAnimationFrame(run); }});
  }};

  // Seamless Uniform-Scale GPU Player Mode Morph (Normal <-> Theater) & Spring Fullscreen Settle
  // ZERO black fade veil, ZERO opacity dim, ZERO aspect-ratio distortion, ZERO Dioxus IPC race!
  window.__saveroModePrevRects = null;
  window.__saveroModeAnimTok = 0;
  window.__saveroCapturePlayerModeRect = function() {{
    var box = document.querySelector('.cw-player-box');
    var rail = document.querySelector('.cw-side-rail');
    var info = document.querySelector('.cw-info-section');
    if (!box) {{
      window.__saveroModePrevRects = null;
      return false;
    }}
    var br = box.getBoundingClientRect();
    var rr = rail ? rail.getBoundingClientRect() : null;
    var ir = info ? info.getBoundingClientRect() : null;
    window.__saveroModePrevRects = {{
      wasTheater: box.classList.contains('theater'),
      box: {{ cx: br.left + br.width * 0.5, cy: br.top + br.height * 0.5, w: br.width, h: br.height }},
      rail: rr ? {{ x: rr.left, y: rr.top }} : null,
      info: ir ? {{ x: ir.left, y: ir.top }} : null
    }};
    return true;
  }};

  window.__saveroAnimatePlayerMode = function(expectedTheater) {{
    var prev = window.__saveroModePrevRects;
    window.__saveroModePrevRects = null;
    var tok = ++window.__saveroModeAnimTok;
    var tries = 0;
    var runFlip = function() {{
      if (tok !== window.__saveroModeAnimTok) return;
      var box = document.querySelector('.cw-player-box');
      if (!box || !prev || !prev.box || prev.box.w <= 80) return;
      var isNowTheater = box.classList.contains('theater');
      // Wait cleanly until Dioxus commits the `.theater` class change (eliminates IPC race!)
      if (typeof expectedTheater === 'boolean' && isNowTheater !== expectedTheater && tries < 10) {{
        tries++;
        requestAnimationFrame(runFlip);
        return;
      }}
      if (typeof expectedTheater === 'boolean') {{
        window.__saveroTheaterMode = expectedTheater;
        if (window.__saveroCinemaCmd) window.__saveroCinemaCmd('theaterMode', expectedTheater);
      }}
      var nr = box.getBoundingClientRect();
      if (nr.width <= 80) return;
      var newCx = nr.left + nr.width * 0.5;
      var newCy = nr.top + nr.height * 0.5;
      var dx = prev.box.cx - newCx;
      var dy = prev.box.cy - newCy;
      // Strict uniform scale (both Normal & Theater stages are 16:9 -> 0% aspect stretching!)
      var s = Math.max(0.55, Math.min(1.65, prev.box.w / nr.width));
      var moved = Math.abs(dx) > 1.5 || Math.abs(dy) > 1.5 || Math.abs(s - 1.0) > 0.01;
      if (moved) {{
        box.classList.add('is-mode-morphing');
        box.style.transition = 'none';
        box.style.transformOrigin = 'center center';
        box.style.transform = 'translate3d(' + dx.toFixed(1) + 'px,' + dy.toFixed(1) + 'px,0) scale(' + s.toFixed(4) + ')';
        void box.offsetWidth;
        box.style.transition = 'transform 380ms cubic-bezier(0.22, 1, 0.36, 1), border-radius 340ms cubic-bezier(0.22, 1, 0.36, 1)';
        box.style.transform = 'translate3d(0,0,0) scale(1)';
        setTimeout(function() {{
          if (box) {{
            box.classList.remove('is-mode-morphing');
            box.style.transition = '';
            box.style.transform = '';
            box.style.transformOrigin = '';
          }}
          if (window.__saveroRefreshSnowMask) window.__saveroRefreshSnowMask();
          if (window.__saveroSyncEpisodeSlider) window.__saveroSyncEpisodeSlider(false);
        }}, 400);
      }}
      var rail = document.querySelector('.cw-side-rail');
      if (rail && prev.rail) {{
        var nrr = rail.getBoundingClientRect();
        var rdx = Math.max(-460, Math.min(460, prev.rail.x - nrr.left));
        var rdy = Math.max(-320, Math.min(320, prev.rail.y - nrr.top));
        if (Math.abs(rdx) > 2 || Math.abs(rdy) > 2) {{
          rail.style.transition = 'none';
          rail.style.transform = 'translate3d(' + rdx.toFixed(1) + 'px,' + rdy.toFixed(1) + 'px,0)';
          void rail.offsetWidth;
          rail.style.transition = 'transform 380ms cubic-bezier(0.22, 1, 0.36, 1)';
          rail.style.transform = 'translate3d(0,0,0)';
          setTimeout(function() {{
            if (rail) {{
              rail.style.transition = '';
              rail.style.transform = '';
            }}
          }}, 400);
        }}
      }}
      var info = document.querySelector('.cw-info-section');
      if (info && prev.info) {{
        var nir = info.getBoundingClientRect();
        var idy = Math.max(-280, Math.min(280, prev.info.y - nir.top));
        if (Math.abs(idy) > 2) {{
          info.style.transition = 'none';
          info.style.transform = 'translate3d(0,' + idy.toFixed(1) + 'px,0)';
          void info.offsetWidth;
          info.style.transition = 'transform 380ms cubic-bezier(0.22, 1, 0.36, 1)';
          info.style.transform = 'translate3d(0,0,0)';
          setTimeout(function() {{
            if (info) {{
              info.style.transition = '';
              info.style.transform = '';
            }}
          }}, 400);
        }}
      }}
    }};
    requestAnimationFrame(runFlip);
  }};

  window.__saveroAnimateFullscreenSettle = function(entering) {{
    var tok = ++window.__saveroModeAnimTok;
    requestAnimationFrame(function() {{
      requestAnimationFrame(function() {{
        if (tok !== window.__saveroModeAnimTok) return;
        var box = document.querySelector('.cw-player-box');
        if (box) {{
          var startScale = entering ? 0.968 : 1.028;
          box.classList.add('is-mode-morphing');
          box.style.transition = 'none';
          box.style.transformOrigin = 'center center';
          box.style.transform = 'translate3d(0,0,0) scale(' + startScale + ')';
          void box.offsetWidth;
          box.style.transition = 'transform 300ms cubic-bezier(0.22, 1, 0.36, 1)';
          box.style.transform = 'translate3d(0,0,0) scale(1)';
          setTimeout(function() {{
            if (box) {{
              box.classList.remove('is-mode-morphing');
              box.style.transition = '';
              box.style.transform = '';
              box.style.transformOrigin = '';
            }}
            if (window.__saveroRefreshSnowMask) window.__saveroRefreshSnowMask();
            if (window.__saveroSyncEpisodeSlider) window.__saveroSyncEpisodeSlider(false);
          }}, 320);
        }}
        if (!entering) {{
          var targets = [document.querySelector('.cw-side-rail'), document.querySelector('.cw-info-section')];
          for (var ti = 0; ti < targets.length; ti++) {{
            var el = targets[ti];
            if (!el) continue;
            el.style.transition = 'none';
            el.style.opacity = '0.35';
            el.style.transform = 'translate3d(0, 14px, 0)';
            void el.offsetWidth;
            el.style.transition = 'transform 320ms cubic-bezier(0.22, 1, 0.36, 1), opacity 280ms ease-out';
            el.style.opacity = '1';
            el.style.transform = 'translate3d(0, 0, 0)';
          }}
          setTimeout(function() {{
            for (var cj = 0; cj < targets.length; cj++) {{
              if (targets[cj]) {{
                targets[cj].style.transition = '';
                targets[cj].style.opacity = '';
                targets[cj].style.transform = '';
              }}
            }}
          }}, 340);
        }}
      }});
    }});
  }};

  window.__saveroYtToggleMute = function(iframeId, muted) {{
    var el = document.getElementById(iframeId);
    if (el && el.contentWindow) {{
      try {{ el.contentWindow.postMessage({{ saveroYt: muted ? 'mute' : 'unMute' }}, '*'); }} catch (e) {{}}
    }}
  }};

  window.__saveroYtPoolLoad = function(vid, muted, startSec) {{
    var el = document.getElementById('yt-shared-portal-trailer');
    if (el && el.contentWindow && vid) {{
      try {{ el.contentWindow.postMessage({{ saveroYtLoad: {{ vid: String(vid), muted: !!muted, start: startSec || 0 }} }}, '*'); }} catch (e) {{}}
    }}
  }};

  window.__saveroYtPoolStop = function() {{
    var el = document.getElementById('yt-shared-portal-trailer');
    if (el && el.contentWindow) {{
      try {{ el.contentWindow.postMessage({{ saveroYt: 'stopVideo' }}, '*'); }} catch (e) {{}}
    }}
  }};

  function broadcastToCinemaFrames(payloads) {{
    var activeFrame = document.getElementById('savero-cinema-slot-' + (window.__saveroActiveSlot || 0));
    var frames = activeFrame
      ? [activeFrame]
      : document.querySelectorAll('iframe.cinema-player-iframe.is-active-slot, iframe.nf-player-iframe.is-active-slot');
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
      st.pausedSinceMs = 0;
      broadcastToCinemaFrames([
        {{ __savero_ctrl: true, action: 'play' }},
        {{ command: 'play' }},
        {{ type: 'command', command: 'play' }},
        {{ event: 'command', func: 'playVideo', args: [] }},
        {{ action: 'play' }}
      ]);
    }} else if (action === 'triggerPlay') {{
      st.playing = true;
      st.paused = false;
      st.pausedSinceMs = 0;
      broadcastToCinemaFrames([
        {{ __savero_ctrl: true, action: 'triggerPlay' }},
        {{ __savero_ctrl: true, action: 'play' }},
        {{ command: 'play' }},
        {{ type: 'command', command: 'play' }},
        {{ action: 'play' }}
      ]);
    }} else if (action === 'pause') {{
      st.playing = false;
      if (!st.paused) st.pausedSinceMs = Date.now();
      st.paused = true;
      broadcastToCinemaFrames([
        {{ __savero_ctrl: true, action: 'pause' }},
        {{ command: 'pause' }},
        {{ type: 'command', command: 'pause' }},
        {{ event: 'command', func: 'pauseVideo', args: [] }},
        {{ action: 'pause' }}
      ]);
    }} else if (action === 'toggle') {{
      window.__saveroCinemaCmd(st.paused ? 'play' : 'pause');
    }} else if (action === 'seek') {{
      var sec = Math.max(0, Number(value) || 0);
      st.t = sec;
      st.lastTickMs = Date.now();
      // When our native subframe bridge is attached, send ONLY a single clean bridge seek
      // so VidFast/VidCore's own postMessage listeners don't fire 3 duplicate concurrent seeks!
      broadcastToCinemaFrames(st.bridgeReady ? [
        {{ __savero_ctrl: true, action: 'seek', value: sec }}
      ] : [
        {{ __savero_ctrl: true, action: 'seek', value: sec }},
        {{ command: 'seek', time: sec }},
        {{ type: 'command', command: 'seek', value: sec }},
        {{ action: 'seek', time: sec, currentTime: sec }}
      ]);
    }} else if (action === 'seekDelta') {{
      var delta = Number(value) || 0;
      var nextT = Math.max(0, Math.min(st.d > 0 ? st.d : 1e9, (st.t || 0) + delta));
      st.t = nextT;
      st.lastTickMs = Date.now();
      broadcastToCinemaFrames([
        {{ __savero_ctrl: true, action: 'seekDelta', value: delta }},
        {{ command: 'seek', time: nextT }},
        {{ type: 'command', command: 'seek', value: nextT }},
        {{ action: 'seek', time: nextT, currentTime: nextT }}
      ]);
    }} else if (action === 'volume') {{
      var v = Math.max(0, Math.min(1, Number(value)));
      if (isFinite(v)) {{
        st.volume = v;
        window.__saveroDesiredVolume = v;
        if (v > 0) {{ st.muted = false; window.__saveroDesiredMuted = false; }}
        broadcastToCinemaFrames([{{ __savero_ctrl: true, action: 'volume', value: v }}]);
      }}
    }} else if (action === 'muted') {{
      st.muted = !!value;
      window.__saveroDesiredMuted = !!value;
      broadcastToCinemaFrames([{{ __savero_ctrl: true, action: 'muted', value: !!value }}]);
    }} else if (action === 'rate') {{
      var r = Math.max(0.25, Math.min(3.0, Number(value) || 1.0));
      st.rate = r;
      broadcastToCinemaFrames([{{ __savero_ctrl: true, action: 'rate', value: r }}]);
    }} else if (action === 'fit') {{
      var fitMode = value === 'cover' ? 'cover' : 'contain';
      st.fit = fitMode;
      broadcastToCinemaFrames([{{ __savero_ctrl: true, action: 'fit', value: fitMode }}]);
    }} else if (action === 'hudVisible') {{
      broadcastToCinemaFrames([{{ __savero_ctrl: true, action: 'hudVisible', value: !!value }}]);
    }} else if (action === 'setNativeSub') {{
      broadcastToCinemaFrames([{{ __savero_ctrl: true, action: 'setNativeSub', value: value }}]);
    }} else if (action === 'setAudioTrack') {{
      broadcastToCinemaFrames([{{ __savero_ctrl: true, action: 'setAudioTrack', value: value }}]);
    }} else if (action === 'autoSyncMode') {{
      window.__saveroExternalSubActive = !!(value && value.externalSub);
      broadcastToCinemaFrames([{{ __savero_ctrl: true, action: 'autoSyncMode', value: value }}]);
    }} else if (action === 'captureAudioClip') {{
      st.audioClip = null;
      st.audioClipError = null;
      broadcastToCinemaFrames([{{ __savero_ctrl: true, action: 'captureAudioClip', value: value }}]);
    }} else if (action === 'subtitleStyle') {{
      window.__saveroLastSubStyle = value || null;
      broadcastToCinemaFrames([{{ __savero_ctrl: true, action: 'subtitleStyle', value: value }}]);
    }} else if (action === 'pictureAudio') {{
      window.__saveroLastPictureAudio = value || null;
      broadcastToCinemaFrames([{{ __savero_ctrl: true, action: 'pictureAudio', value: value }}]);
    }} else if (action === 'toggleNativeChrome') {{
      st.nativeChrome = !!value;
      broadcastToCinemaFrames([{{ __savero_ctrl: true, action: 'toggleNativeChrome', value: !!value }}]);
    }} else if (action === 'setQuality') {{
      var qStr = String(value || 'auto');
      var height = parseInt(qStr, 10) || 0;
      window.__saveroDesiredQuality = height;
      broadcastToCinemaFrames([
        {{ __savero_ctrl: true, action: 'setQuality', value: height }},
        {{ command: 'quality', quality: qStr, height: height }},
        {{ type: 'command', command: 'setQuality', value: height }}
      ]);
    }} else if (action === 'prewarmTime') {{
      broadcastToCinemaFrames([{{ __savero_ctrl: true, action: 'prewarmTime', value: value }}]);
    }} else if (action === 'theaterMode') {{
      window.__saveroTheaterMode = !!value;
      broadcastToCinemaFrames([{{ __savero_ctrl: true, action: 'theaterMode', value: !!value }}]);
    }} else if (action === 'clearHlsCache') {{
      if (window.__saveroLocalPort) {{
        fetch('http://127.0.0.1:' + window.__saveroLocalPort + '/hls/clear', {{ method: 'POST' }}).catch(function(){{}});
      }}
    }} else if (action === 'setSubtitle') {{
      broadcastToCinemaFrames([
        {{ __savero_ctrl: true, action: 'setSubtitle', value: value }},
        {{ command: 'subtitle', lang: value }}
      ]);
    }}
  }};

  window.addEventListener('message', function(ev) {{
    try {{
      var data = typeof ev.data === 'string' ? JSON.parse(ev.data) : ev.data;
      if (!data || typeof data !== 'object') return;
      // Clean YouTube trailer ready signal -> smoothly fade out static poster so video paints cleanly!
      if (data.__saveroTrailerReady) {{
        var stage = document.getElementById('nf-portal-media-stage');
        if (stage && (!data.vid || stage.getAttribute('data-yt-vid') === data.vid)) {{
          stage.classList.add('trailer-ready');
        }}
        return;
      }}
      var st = window.__saveroCinemaPos;
      var now = Date.now();

      // Instant 0ms subframe handshake: reply immediately with externalSub & Netflix subtitle style
      // BEFORE the new provider iframe loads video metadata or enables native captions!
      if (data.__saveroBridgeHello) {{
        var helloSlot = slotIndexForSource(ev.source);
        if (helloSlot !== -1 && helloSlot === (window.__saveroActiveSlot || 0)) {{
          var initVol = (typeof window.__saveroDesiredVolume === 'number' && isFinite(window.__saveroDesiredVolume))
            ? window.__saveroDesiredVolume : 1.0;
          var initMuted = !!window.__saveroDesiredMuted;
          window.__saveroSlotMsg(helloSlot, {{
            __savero_ctrl: true,
            action: 'initAudio',
            value: {{ volume: initVol, muted: initMuted, localPort: {local_port}, theaterMode: !!window.__saveroTheaterMode }}
          }});
          if (typeof window.__saveroDesiredQuality === 'number') {{
            window.__saveroSlotMsg(helloSlot, {{
              __savero_ctrl: true,
              action: 'setQuality',
              value: window.__saveroDesiredQuality
            }});
          }}
          window.__saveroSlotMsg(helloSlot, {{
            __savero_ctrl: true,
            action: 'autoSyncMode',
            value: {{ active: false, externalSub: !!window.__saveroExternalSubActive }}
          }});
          if (window.__saveroExternalSubActive) {{
            window.__saveroSlotMsg(helloSlot, {{
              __savero_ctrl: true,
              action: 'setNativeSub',
              value: {{ index: -1, label: 'Off' }}
            }});
          }}
          if (window.__saveroLastSubStyle) {{
            window.__saveroSlotMsg(helloSlot, {{
              __savero_ctrl: true,
              action: 'subtitleStyle',
              value: window.__saveroLastSubStyle
            }});
          }}
          if (window.__saveroLastPictureAudio) {{
            window.__saveroSlotMsg(helloSlot, {{
              __savero_ctrl: true,
              action: 'pictureAudio',
              value: window.__saveroLastPictureAudio
            }});
          }}
        }}
        return;
      }}

      // Priority 1: Direct Native Subframe Video Bridge telemetry (strictly slot-isolated!)
      if (data.__saveroBridge) {{
        var srcSlot = slotIndexForSource(ev.source);
        if (!window.__saveroSlotCaptured) {{
          window.__saveroSlotCaptured = {{ 0: {{ sub: null, hls: null }}, 1: {{ sub: null, hls: null }} }};
        }}
        if (srcSlot !== -1 && srcSlot !== (window.__saveroActiveSlot || 0)) {{
          // Preload background slot: preserve its captured HLS/VTT per-slot so Auto-Next swap
          // inherits them at 0ms, while still enforcing silent pause-at-0 hold!
          var bgBuf = window.__saveroSlotCaptured[srcSlot] || {{ sub: null, hls: null }};
          if (data.capturedSub && typeof data.capturedSub.text === 'string' && data.capturedSub.text.length > 20) {{
            bgBuf.sub = data.capturedSub;
          }}
          if (data.capturedHls && typeof data.capturedHls.url === 'string' && data.capturedHls.url.length > 8) {{
            var bgPrev = bgBuf.hls;
            var bgPrevMaster = bgPrev && typeof bgPrev.body === 'string' && bgPrev.body.indexOf('#EXT-X-STREAM-INF') !== -1;
            var bgNextMaster = typeof data.capturedHls.body === 'string' && data.capturedHls.body.indexOf('#EXT-X-STREAM-INF') !== -1;
            if (!bgPrevMaster || bgNextMaster) {{
              bgBuf.hls = data.capturedHls;
            }}
          }}
          window.__saveroSlotCaptured[srcSlot] = bgBuf;
          window.__saveroSlotMsg(srcSlot, {{ __savero_ctrl: true, action: 'preloadHold' }});
          if (data.providerBlocked) {{
            st.preloadBlocked = true;
          }} else if (data.ready && (data.preloadReady || data.frameReady || (Number(data.buffered) || 0) >= 0.8)) {{
            st.preloadReady = true;
          }}
          return;
        }}
        if (typeof data.ready === 'boolean') st.bridgeReady = data.ready;
        if (window.__saveroExternalSubActive && data.extSubEnforced !== true) {{
          var activeS = window.__saveroActiveSlot || 0;
          window.__saveroSlotMsg(activeS, {{
            __savero_ctrl: true,
            action: 'autoSyncMode',
            value: {{ active: false, externalSub: true }}
          }});
          window.__saveroSlotMsg(activeS, {{
            __savero_ctrl: true,
            action: 'setNativeSub',
            value: {{ index: -1, label: 'Off' }}
          }});
        }}
        if (typeof data.frameReady === 'boolean') st.frameReady = data.frameReady;
        if (typeof data.needsUserPlay === 'boolean') st.needsUserPlay = data.needsUserPlay;
        if (typeof data.providerBlocked === 'boolean') st.providerBlocked = data.providerBlocked;
        if (typeof data.t === 'number' && isFinite(data.t) && data.t >= 0) {{
          if (Math.abs(data.t - st.t) > 0.04) {{
            st.lastProgressMs = now;
          }}
          st.t = data.t;
          st.lastTickMs = now;
        }}
        if (typeof data.d === 'number' && isFinite(data.d) && data.d > 0) {{
          st.d = data.d;
        }}
        if (typeof data.buffered === 'number' && isFinite(data.buffered) && data.buffered >= 0) {{
          st.buffered = data.buffered;
        }}
        if (typeof data.paused === 'boolean') {{
          if (data.paused && !st.paused) st.pausedSinceMs = now;
          if (!data.paused) st.pausedSinceMs = 0;
          st.paused = data.paused;
          st.playing = !data.paused;
        }}
        if (typeof data.buffering === 'boolean') {{
          st.buffering = data.buffering;
        }}
        if (typeof data.volume === 'number' && isFinite(data.volume)) st.volume = data.volume;
        if (typeof data.muted === 'boolean') st.muted = data.muted;
        if (typeof data.rate === 'number' && isFinite(data.rate)) st.rate = data.rate;
        if (typeof data.fit === 'string') st.fit = data.fit;
        if (typeof data.vw === 'number' && data.vw > 0) st.vw = data.vw;
        if (typeof data.vh === 'number' && data.vh > 0) st.vh = data.vh;
        if (Array.isArray(data.qualities)) st.qualities = data.qualities;
        if (typeof data.audioDspSupported === 'boolean') st.audioDspSupported = data.audioDspSupported;
        if (Array.isArray(data.nativeSubs)) {{
          st.nativeSubs = data.nativeSubs;
          if (data.nativeSubs.length > 0) st.providerHasSub = true;
        }}
        if (Array.isArray(data.audioTracks)) {{
          st.audioTracks = data.audioTracks;
        }}
        if (data.capturedSub && typeof data.capturedSub.text === 'string' && data.capturedSub.text.length > 20) {{
          st.capturedSub = data.capturedSub;
        }}
        if (data.capturedHls && typeof data.capturedHls.url === 'string' && data.capturedHls.url.length > 8) {{
          var prevHls = st.capturedHls;
          var prevIsMaster = prevHls && typeof prevHls.body === 'string' && prevHls.body.indexOf('#EXT-X-STREAM-INF') !== -1;
          var nextIsMaster = typeof data.capturedHls.body === 'string' && data.capturedHls.body.indexOf('#EXT-X-STREAM-INF') !== -1;
          if (!prevIsMaster || nextIsMaster) {{
            st.capturedHls = data.capturedHls;
          }}
        }}
        if (data.audioClip && typeof data.audioClip.base64 === 'string') {{
          st.audioClip = data.audioClip;
        }}
        if (data.audioClipError) {{
          st.audioClipError = data.audioClipError;
        }}
        if (data.ambient && Array.isArray(data.ambient.l) && Array.isArray(data.ambient.r)) {{
          var ambEl = document.getElementById('cw-theater-backdrop');
          if (ambEl) {{
            var al = data.ambient.l, ar = data.ambient.r, ac = data.ambient.c || al;
            ambEl.style.setProperty('--savero-amb-l', 'rgba(' + al[0] + ',' + al[1] + ',' + al[2] + ',0.92)');
            ambEl.style.setProperty('--savero-amb-r', 'rgba(' + ar[0] + ',' + ar[1] + ',' + ar[2] + ',0.92)');
            ambEl.style.setProperty('--savero-amb-c', 'rgba(' + ac[0] + ',' + ac[1] + ',' + ac[2] + ',0.72)');
            ambEl.classList.add('has-live-ambient');
          }}
        }}
        return;
      }}

      var inner = data.data || data;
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

  // On-demand smooth clock interpolation (ZERO always-on setInterval when idle or outside Cinema!)
  window.__saveroReadCinemaPos = function() {{
    var p = window.__saveroCinemaPos || {{}};
    var now = Date.now();
    var t = Number(p.t) || 0;
    if (p.playing && !p.paused && t > 0 && p.lastTickMs > 0) {{
      var gap = (now - p.lastTickMs) / 1000.0;
      if (gap > 0.08 && gap < 2.2) {{
        t += gap;
        p.t = t;
        p.lastTickMs = now;
      }}
      if (p.lastProgressMs > 0 && (now - p.lastProgressMs) > 6500) {{
        p.buffering = true;
      }}
    }}
    var pSec = (p.paused && p.pausedSinceMs > 0) ? ((now - p.pausedSinceMs) / 1000.0) : 0;
    var osFs = p.osFullscreen;
    p.osFullscreen = null;
    var csub = p.capturedSub || null;
    p.capturedSub = null;
    var chls = p.capturedHls || null;
    p.capturedHls = null;
    var aclip = p.audioClip || null;
    p.audioClip = null;
    var aerr = p.audioClipError || null;
    p.audioClipError = null;
    return JSON.stringify({{
      t: t,
      d: p.d || 0,
      buffered: p.buffered || 0,
      pSec: pSec,
      buf: !!p.buffering,
      provSub: !!p.providerHasSub,
      paused: !!p.paused,
      bridge: !!p.bridgeReady,
      frameReady: !!p.frameReady,
      needsPlay: !!p.needsUserPlay,
      blocked: !!p.providerBlocked,
      preloadReady: !!p.preloadReady,
      preloadBlocked: !!p.preloadBlocked,
      vol: typeof p.volume === 'number' ? p.volume : 1,
      muted: !!p.muted,
      rate: typeof p.rate === 'number' ? p.rate : 1,
      fit: p.fit === 'cover',
      vw: p.vw || 0,
      vh: p.vh || 0,
      qualities: Array.isArray(p.qualities) ? p.qualities : [],
      audioDsp: p.audioDspSupported !== false,
      osFs: osFs,
      subs: Array.isArray(p.nativeSubs) ? p.nativeSubs : [],
      audioTracks: Array.isArray(p.audioTracks) ? p.audioTracks : [],
      capturedSub: csub,
      capturedHls: chls,
      audioClip: aclip,
      audioClipError: aerr
    }});
  }};

  // Pause non-essential CSS animations immediately when minimized or hidden
  window.__saveroSetAppHidden = function(hidden) {{
    try {{
      if (document.body) document.body.classList.toggle('app-hidden', !!hidden);
    }} catch (e) {{}}
  }};
  document.addEventListener('visibilitychange', function() {{
    window.__saveroSetAppHidden(document.hidden);
  }}, {{ passive: true }});

  // Dynamic Rail Edge-Fade (Left/Right Shadow) & Lazy Infinite-Scroll Observer
  var railLoadThrottle = new Map();
  function updateRailFade(rail) {{
    if (!rail || !rail.closest) return;
    var wrap = rail.closest('.atv-rail-wrap');
    if (!wrap) return;
    var sl = rail.scrollLeft || 0;
    var maxScroll = Math.max(0, (rail.scrollWidth || 0) - (rail.clientWidth || 0));
    wrap.classList.toggle('has-left', sl > 10);
    wrap.classList.toggle('has-right', maxScroll > 8 && sl < maxScroll - 10);
    if (rail.id && maxScroll > 40 && (maxScroll - sl) <= 440) {{
      var now = Date.now();
      var prevTs = railLoadThrottle.get(rail.id) || 0;
      if (now - prevTs > 650) {{
        railLoadThrottle.set(rail.id, now);
        if (window.__saveroNotifyRailEnd) window.__saveroNotifyRailEnd(rail.id);
      }}
    }}
  }}

  window.__saveroSyncRailFades = function() {{
    var rails = document.querySelectorAll('.atv-rail-wrap .atv-rail');
    for (var i = 0; i < rails.length; i++) {{
      updateRailFade(rails[i]);
    }}
  }};

  window.__saveroResetRail = function(elId) {{
    var el = document.getElementById(elId);
    if (!el) return;
    el.scrollLeft = 0;
    railLoadThrottle.delete(elId);
    requestAnimationFrame(function() {{ updateRailFade(el); }});
  }};

  // Horizontal wheel/button scroll helper for cinematic shelves (also nudges infinite-scroll near end)
  window.__saveroScrollRail = function(elId, dir) {{
    var el = document.getElementById(elId);
    if (!el) return;
    if (window.__saveroForceCloseHover) window.__saveroForceCloseHover();
    var step = Math.max(320, el.clientWidth * 0.78);
    el.scrollBy({{ left: dir * step, behavior: 'smooth' }});
    if (dir > 0) {{
      var projected = (el.scrollLeft || 0) + step;
      var maxScroll = Math.max(0, (el.scrollWidth || 0) - (el.clientWidth || 0));
      if (maxScroll - projected <= 520 && window.__saveroNotifyRailEnd) {{
        var now = Date.now();
        var prevTs = railLoadThrottle.get(elId) || 0;
        if (now - prevTs > 650) {{
          railLoadThrottle.set(elId, now);
          window.__saveroNotifyRailEnd(elId);
        }}
      }}
    }}
    setTimeout(function() {{ updateRailFade(el); }}, 260);
  }};

  window.addEventListener('resize', function() {{
    requestAnimationFrame(function() {{ window.__saveroSyncRailFades(); }});
  }}, {{ passive: true }});

  // Global Scroll & Pointer Velocity Tracker (feeds Hover Scroll-Guard + Real Physics Snow Engine)
  window.__saveroScrollVel = {{ vx: 0, vy: 0, lastMs: 0, railEl: null, mouseX: -999, mouseY: -999, mouseVx: 0, mouseVy: 0, lastMouseMs: 0 }};
  var lastMainScrollTop = 0;
  var lastMainScrollMs = 0;
  var cachedOverlayTopbar = null;
  var railScrollMap = new WeakMap();

  document.addEventListener('scroll', function(ev) {{
    var t = ev.target;
    if (!t || !t.classList) return;
    var now = performance.now();
    if (t.classList.contains('atv-cinema-scroll') || t.classList.contains('atv-detail-page')) {{
      var curTop = t.scrollTop || 0;
      var dt = Math.max(8, now - (lastMainScrollMs || now - 16));
      var dy = curTop - lastMainScrollTop;
      lastMainScrollTop = curTop;
      lastMainScrollMs = now;
      window.__saveroScrollVel.vy = Math.max(-90, Math.min(90, (dy / dt) * 16));
      window.__saveroScrollVel.lastMs = Date.now();
      if (!cachedOverlayTopbar || !cachedOverlayTopbar.isConnected) {{
        cachedOverlayTopbar = document.querySelector('.atv-topbar.overlay-mode');
      }}
      if (cachedOverlayTopbar) cachedOverlayTopbar.classList.toggle('topbar-scrolled', curTop > 24);
      if (t.classList.contains('atv-cinema-scroll')) {{
        t.classList.toggle('is-scrolled', curTop > 440);
      }}
      if (window.__saveroSeasonalEngine && window.__saveroSeasonalEngine.onScrollImpulse) {{
        window.__saveroSeasonalEngine.onScrollImpulse(0, dy);
      }}
    }} else if (t.classList.contains('atv-rail')) {{
      updateRailFade(t);
      var prev = railScrollMap.get(t) || {{ left: t.scrollLeft || 0, ms: now - 16 }};
      var rdt = Math.max(8, now - prev.ms);
      var dx = (t.scrollLeft || 0) - prev.left;
      railScrollMap.set(t, {{ left: t.scrollLeft || 0, ms: now }});
      window.__saveroScrollVel.vx = Math.max(-90, Math.min(90, (dx / rdt) * 16));
      window.__saveroScrollVel.railEl = t;
      window.__saveroScrollVel.lastMs = Date.now();
      if (window.__saveroSeasonalEngine && window.__saveroSeasonalEngine.onScrollImpulse) {{
        window.__saveroSeasonalEngine.onScrollImpulse(dx, 0, t);
      }}
    }}
  }}, true);

  document.addEventListener('pointermove', function(e) {{
    var sv = window.__saveroScrollVel;
    var now = performance.now();
    if (sv.lastMouseMs > 0) {{
      var dt = Math.max(8, now - sv.lastMouseMs);
      sv.mouseVx = Math.max(-60, Math.min(60, ((e.clientX - sv.mouseX) / dt) * 16));
      sv.mouseVy = Math.max(-60, Math.min(60, ((e.clientY - sv.mouseY) / dt) * 16));
    }}
    sv.mouseX = e.clientX;
    sv.mouseY = e.clientY;
    sv.lastMouseMs = now;
  }}, {{ passive: true }});

  // Card Rect Reader + Scroll-Guard + Active Hover check for Snappy Netflix Hover Portal
  // Reads outer unscaled `.atv-16x9-card` box so FLIP coordinates never jitter against CSS :hover scale!
  window.__saveroCanHoverExpand = function(elId) {{
    var sv = window.__saveroScrollVel;
    var scrolling = sv && (Date.now() - (sv.lastMs || 0)) < 220;
    var el = elId ? document.getElementById(elId) : null;
    if (!el) return JSON.stringify({{ ok: false, scrolling: scrolling }});
    var outer = el.closest ? (el.closest('.atv-16x9-card') || el) : el;
    var hovered = !outer.matches || outer.matches(':hover');
    var r = outer.getBoundingClientRect();
    return JSON.stringify({{
      ok: !scrolling && hovered && r.width > 40 && r.height > 24 && r.bottom > 40 && r.top < window.innerHeight - 20 && r.right > 32 && r.left < window.innerWidth - 32,
      scrolling: scrolling,
      left: r.left,
      top: r.top,
      width: r.width,
      height: r.height,
      vw: window.innerWidth,
      vh: window.innerHeight
    }});
  }};

  // 1-Frame Zero-Flash Spring Overshoot FLIP Shared-Element Morph Engine (Hover -> Modal, Modal -> Player, Theater Mode)
  var SPRING_OVERSHOOT_EASING = 'linear(0, 0.011 1.6%, 0.044 3.4%, 0.175 6.8%, 0.722 16.5%, 0.935 21.3%, 1.036 25.1%, 1.074 28.4%, 1.079 31.8%, 1.055 37.5%, 1.008 46.2%, 0.991 53.6%, 0.990 60.4%, 1.001 74.5%, 1)';
  var SPRING_SMOOTH_EASING = 'cubic-bezier(0.16, 1, 0.3, 1)';
  window.__saveroFlipSrc = null;

  window.__saveroFlipCaptureRect = function(left, top, width, height) {{
    window.__saveroFlipSrc = {{ left: left, top: top, width: width, height: height, ts: Date.now() }};
  }};

  window.__saveroFlipCaptureEl = function(selectorOrId) {{
    var el = document.getElementById(selectorOrId) || document.querySelector(selectorOrId);
    if (!el) return;
    var r = el.getBoundingClientRect();
    if (r.width > 10 && r.height > 10) {{
      window.__saveroFlipSrc = {{ left: r.left, top: r.top, width: r.width, height: r.height, ts: Date.now() }};
    }}
  }};

  window.__saveroPortalCancelAnim = function() {{
    var sh = document.querySelector('.nf-portal-shell');
    var inner = sh ? sh.querySelector('.nf-portal-card-inner') : null;
    if (sh && sh.getAnimations) sh.getAnimations().forEach(function(a) {{ try {{ a.cancel(); }} catch (_) {{}} }});
    if (inner && inner.getAnimations) inner.getAnimations().forEach(function(a) {{ try {{ a.cancel(); }} catch (_) {{}} }});
  }};

  window.__saveroFlipPlay = function(targetSelector, durationMs, gentle) {{
    var src = window.__saveroFlipSrc;
    window.__saveroFlipSrc = null;
    if (!src || (Date.now() - src.ts) > 1800) return;
    var runFlip = function(attempts) {{
      var target = document.querySelector(targetSelector);
      if (!target || !target.animate) {{
        if (attempts < 4) requestAnimationFrame(function() {{ runFlip(attempts + 1); }});
        return;
      }}
      var dst = target.getBoundingClientRect();
      if (dst.width < 20 || dst.height < 20) {{
        if (attempts < 4) requestAnimationFrame(function() {{ runFlip(attempts + 1); }});
        return;
      }}
      var dx = (src.left + src.width * 0.5) - (dst.left + dst.width * 0.5);
      var dy = (src.top + src.height * 0.5) - (dst.top + dst.height * 0.5);
      var sx = Math.max(0.24, Math.min(2.1, src.width / dst.width));
      var sy = Math.max(0.24, Math.min(2.1, src.height / dst.height));
      if (Math.abs(dx) < 2 && Math.abs(dy) < 2 && Math.abs(sx - 1) < 0.02 && Math.abs(sy - 1) < 0.02) return;
      target.animate([
        {{ transform: 'translate3d(' + dx.toFixed(1) + 'px,' + dy.toFixed(1) + 'px,0) scale(' + sx.toFixed(3) + ',' + sy.toFixed(3) + ')', opacity: gentle ? 0.88 : 0.78 }},
        {{ transform: 'translate3d(0,0,0) scale(1,1)', opacity: 1 }}
      ], {{
        duration: durationMs || 480,
        easing: gentle ? SPRING_SMOOTH_EASING : SPRING_OVERSHOOT_EASING,
        fill: 'backwards'
      }});
    }};
    requestAnimationFrame(function() {{ runFlip(0); }});
  }};

  window.__saveroBurstSnowAtRect = function(left, top, width) {{
    if (window.__saveroSeasonalEngine && window.__saveroSeasonalEngine.burstAt) {{
      window.__saveroSeasonalEngine.burstAt(left, top, width);
    }}
  }};

  // -------------------------------------------------------------------------
  // Ultra-Fast GPU-Friendly Seasonal Canvas Engine (ZERO DOM queries / ZERO reflow in rAF!)
  // Sculpted snowdrifts on cards/bars are pure GPU-composited CSS SVG overlays for 120fps scroll,
  // while this lightweight Canvas renders silky 3-layer snowfall + rich multi-sprite snow splash bursts!
  // -------------------------------------------------------------------------
  (function initSeasonalEngine() {{
    var mode = 'off';
    var paused = false;
    var raf = 0;
    var lastTs = 0;
    var canvas = null;
    var ctx = null;
    var dpr = 1;
    var cw = 0;
    var ch = 0;
    var particles = [];
    var splashes = [];
    var sprites = null;
    var lastTrailMs = 0;
    var playerMask = null;
    var lastMaskCheckMs = 0;

    function refreshPlayerMask() {{
      var box = document.querySelector('.cw-player-box');
      if (!box) {{
        playerMask = null;
        return;
      }}
      var r = box.getBoundingClientRect();
      if (r.width > 40 && r.height > 40 && r.bottom > 0 && r.top < (ch || window.innerHeight)) {{
        var cs = getComputedStyle(box);
        var rad = parseFloat(cs.borderTopLeftRadius) || 0;
        playerMask = {{ x: r.left, y: r.top, w: r.width, h: r.height, r: rad }};
      }} else {{
        playerMask = null;
      }}
    }}
    window.__saveroRefreshSnowMask = refreshPlayerMask;
    window.addEventListener('resize', refreshPlayerMask, {{ passive: true }});

    function ensureSprites() {{
      if (sprites) return sprites;
      // 1. Velvety bokeh snow orb
      var orb = document.createElement('canvas');
      orb.width = 24; orb.height = 24;
      var g1 = orb.getContext('2d');
      var rg = g1.createRadialGradient(12, 12, 1, 12, 12, 11);
      rg.addColorStop(0, 'rgba(255,255,255,0.98)');
      rg.addColorStop(0.5, 'rgba(232,245,255,0.72)');
      rg.addColorStop(1, 'rgba(210,235,255,0)');
      g1.fillStyle = rg;
      g1.fillRect(0, 0, 24, 24);

      // 2. Delicate 6-point crystalline snowflake
      var cry = document.createElement('canvas');
      cry.width = 28; cry.height = 28;
      var g2 = cry.getContext('2d');
      g2.translate(14, 14);
      g2.strokeStyle = 'rgba(255,255,255,0.95)';
      g2.lineCap = 'round';
      g2.lineWidth = 1.45;
      for (var a = 0; a < 6; a++) {{
        g2.save();
        g2.rotate((a * Math.PI) / 3);
        g2.beginPath();
        g2.moveTo(0, 0);
        g2.lineTo(0, -10.5);
        g2.moveTo(0, -5.5);
        g2.lineTo(-2.6, -7.8);
        g2.moveTo(0, -5.5);
        g2.lineTo(2.6, -7.8);
        g2.stroke();
        g2.restore();
      }}

      // 3. Crisp 4-point diamond ice glint for snow splashes
      var spk = document.createElement('canvas');
      spk.width = 24; spk.height = 24;
      var g3 = spk.getContext('2d');
      var sg = g3.createRadialGradient(12, 12, 0.5, 12, 12, 10);
      sg.addColorStop(0, 'rgba(255,255,255,1)');
      sg.addColorStop(0.45, 'rgba(215,240,255,0.65)');
      sg.addColorStop(1, 'rgba(180,225,255,0)');
      g3.fillStyle = sg;
      g3.beginPath();
      g3.moveTo(12, 1);
      g3.quadraticCurveTo(13.4, 10.6, 23, 12);
      g3.quadraticCurveTo(13.4, 13.4, 12, 23);
      g3.quadraticCurveTo(10.6, 13.4, 1, 12);
      g3.quadraticCurveTo(10.6, 10.6, 12, 1);
      g3.closePath();
      g3.fill();

      sprites = {{ orb: orb, crystal: cry, sparkle: spk }};
      return sprites;
    }}

    function ensureCanvas() {{
      if (canvas && document.contains(canvas)) return true;
      if (!document.body) return false;
      canvas = document.getElementById('savero-seasonal-canvas');
      if (!canvas) {{
        canvas = document.createElement('canvas');
        canvas.id = 'savero-seasonal-canvas';
        canvas.className = 'savero-seasonal-canvas';
        document.body.appendChild(canvas);
      }}
      ctx = canvas.getContext('2d');
      resizeCanvas();
      return !!ctx;
    }}

    function resizeCanvas() {{
      if (!canvas) return;
      // Cap seasonal atmospheric canvas backing buffer to 1x DPR (saves 36–75% GPU VRAM & fillrate
      // on 125–200% Windows HiDPI displays while 1–4px falling snowflakes stay visually crisp!)
      dpr = 1;
      cw = window.innerWidth || 1280;
      ch = window.innerHeight || 720;
      canvas.width = cw;
      canvas.height = ch;
      canvas.style.width = cw + 'px';
      canvas.style.height = ch + 'px';
      if (ctx) ctx.setTransform(1, 0, 0, 1, 0, 0);
    }}
    window.addEventListener('resize', resizeCanvas, {{ passive: true }});

    function spawnParticle(randomY) {{
      var depth = Math.random();
      var r = mode === 'snow' ? (1.2 + depth * 2.4) : (mode === 'lanterns' ? (6 + depth * 6) : (2.2 + depth * 4.2));
      var x = Math.random() * (cw || 1280);
      var y = randomY ? Math.random() * (ch || 720) : (mode === 'lanterns' || mode === 'embers' ? (ch + 16) : -16);
      var baseVy = mode === 'snow' ? (20 + depth * 48) :
                   mode === 'lanterns' ? -(16 + depth * 28) :
                   mode === 'embers' ? -(22 + depth * 44) :
                   mode === 'stars' ? (8 + depth * 16) :
                   mode === 'fireworks' ? (18 + depth * 40) : (26 + depth * 46);
      var palette = mode === 'petals' ? ['#FFB7C5', '#FF8DA6', '#FFD6E0'] :
                    mode === 'ribbons' ? ['#E53935', '#FFFFFF', '#FF6F60'] :
                    mode === 'confetti' ? ['#EB5C72', '#FFD166', '#FFFFFF', '#7BDFF2'] :
                    mode === 'lanterns' ? ['#FF6B35', '#FFB627', '#E63946'] :
                    mode === 'stars' ? ['#FFE599', '#FFF8DC', '#DAA256'] :
                    mode === 'embers' ? ['#FF7B00', '#FFB703', '#E85D04'] :
                    mode === 'fireworks' ? ['#FFD166', '#FFF3B0', '#7BDFF2', '#FF8FA3'] : ['#FFFFFF'];
      return {{
        x: x, y: y,
        vx: (Math.random() - 0.5) * 16,
        vy: baseVy,
        r: r,
        depth: depth,
        kind: (mode === 'snow' && depth > 0.72) ? 'crystal' : 'orb',
        phase: Math.random() * Math.PI * 2,
        rot: Math.random() * Math.PI * 2,
        vrot: (Math.random() - 0.5) * 1.8,
        alpha: 0.22 + depth * 0.50,
        color: palette[Math.floor(Math.random() * palette.length)]
      }};
    }}

    function seedParticles() {{
      particles = [];
      splashes = [];
      var count = mode === 'snow' ? 44 : (mode === 'lanterns' ? 18 : 34);
      for (var i = 0; i < count; i++) particles.push(spawnParticle(true));
    }}

    function spawnSplashParticle(x, y, vx, vy, kind, size, maxLife) {{
      if (splashes.length >= 72) splashes.shift();
      splashes.push({{
        x: x, y: y, vx: vx, vy: vy,
        kind: kind,
        size: size,
        rot: Math.random() * Math.PI * 2,
        vrot: (Math.random() - 0.5) * 5.2,
        phase: Math.random() * Math.PI * 2,
        life: maxLife,
        maxLife: maxLife,
        gravity: kind === 'sparkle' ? 58 : (kind === 'crystal' ? 92 : 138),
        drag: kind === 'sparkle' ? 2.6 : 1.7
      }});
    }}

    // Rich celebratory snow splash fan when hovering/opening a card's snowbank ridge!
    function burstAt(left, top, width) {{
      if (mode !== 'snow' || paused) return;
      var w = Math.max(40, width || 260);
      // 1. Arcing powder mist + drifting soft flakes across the snowbank crest
      for (var i = 0; i < 18; i++) {{
        var frac = (i + Math.random() * 0.6) / 18;
        var spread = (frac - 0.5) * 2.0;
        spawnSplashParticle(
          left + frac * w,
          top - 1 - Math.random() * 4,
          spread * (75 + Math.random() * 75) + (Math.random() - 0.5) * 28,
          -45 - Math.random() * 95 - (1 - Math.abs(spread)) * 38,
          'orb',
          5.5 + Math.random() * 6.5,
          0.65 + Math.random() * 0.55
        );
      }}
      // 2. Spinning delicate 6-point ice crystals
      for (var c = 0; c < 7; c++) {{
        var cf = 0.12 + Math.random() * 0.76;
        var cs = (cf - 0.5) * 2.0;
        spawnSplashParticle(
          left + cf * w,
          top - 2,
          cs * (65 + Math.random() * 65),
          -65 - Math.random() * 80,
          'crystal',
          9.5 + Math.random() * 6.5,
          0.85 + Math.random() * 0.55
        );
      }}
      // 3. Crisp twinkling diamond ice sparkles
      for (var s = 0; s < 7; s++) {{
        var sf = 0.1 + Math.random() * 0.8;
        spawnSplashParticle(
          left + sf * w,
          top - 3 - Math.random() * 6,
          (sf - 0.5) * 110 + (Math.random() - 0.5) * 35,
          -36 - Math.random() * 72,
          'sparkle',
          9 + Math.random() * 8,
          0.48 + Math.random() * 0.36
        );
      }}
    }}

    // Radial snow-crystal splash on click or cursor gust (zero DOM queries!)
    function burstPoint(x, y, intensity) {{
      if (mode !== 'snow' || paused) return;
      var n = Math.min(18, Math.max(6, Math.round(intensity || 12)));
      for (var i = 0; i < n; i++) {{
        var ang = (Math.PI * 2 * i) / n + (Math.random() - 0.5) * 0.45;
        var spd = 38 + Math.random() * 86;
        var kind = i % 4 === 0 ? 'sparkle' : (i % 3 === 0 ? 'crystal' : 'orb');
        spawnSplashParticle(
          x + (Math.random() - 0.5) * 6,
          y + (Math.random() - 0.5) * 6,
          Math.cos(ang) * spd,
          Math.sin(ang) * spd - 36,
          kind,
          kind === 'crystal' ? (9 + Math.random() * 5) : (kind === 'sparkle' ? (8 + Math.random() * 7) : (5 + Math.random() * 5)),
          kind === 'sparkle' ? (0.42 + Math.random() * 0.28) : (0.62 + Math.random() * 0.45)
        );
      }}
    }}

    function onScrollImpulse(dx, dy) {{
      if (mode !== 'snow' || paused) return;
      var speed = Math.hypot(dx, dy);
      if (speed < 22) return;
      var now = performance.now();
      if (now - lastTrailMs < 65) return;
      lastTrailMs = now;
      var count = Math.min(5, Math.floor(speed / 18));
      for (var i = 0; i < count; i++) {{
        var rx = 40 + Math.random() * Math.max(120, cw - 80);
        var ry = 80 + Math.random() * Math.max(120, ch - 140);
        var kind = i === 0 ? 'sparkle' : (i === 1 ? 'crystal' : 'orb');
        spawnSplashParticle(
          rx, ry,
          Math.max(-130, Math.min(130, -dx * 1.9)) + (Math.random() - 0.5) * 34,
          Math.max(-110, Math.min(60, -dy * 1.35)) - 18,
          kind,
          kind === 'crystal' ? 10 : (kind === 'sparkle' ? 10 : 6),
          0.55 + Math.random() * 0.35
        );
      }}
    }}

    document.addEventListener('pointerdown', function(e) {{
      if (mode !== 'snow' || paused || document.hidden) return;
      if (e.button !== 0) return;
      if (e.target && e.target.closest && e.target.closest('.atv-cinema-scroll')) {{
        burstPoint(e.clientX, e.clientY, 12);
      }}
    }}, {{ passive: true }});

    function step(ts) {{
      if (mode === 'off' || paused || document.hidden || window.matchMedia('(prefers-reduced-motion: reduce)').matches) {{
        raf = 0;
        if (ctx) ctx.clearRect(0, 0, cw, ch);
        return;
      }}
      // Cap decorative seasonal snowfall canvas to silky ~30fps (32ms cadence) + yield during active
      // scroll bursts so Cinema scrolling & hover blooms get 100% GPU compositor priority (65% less GPU load!)
      if (lastTs && (ts - lastTs) < 32) {{
        raf = requestAnimationFrame(step);
        return;
      }}
      var sv0 = window.__saveroScrollVel;
      if (sv0 && (Date.now() - (sv0.lastMs || 0)) < 52) {{
        raf = requestAnimationFrame(step);
        return;
      }}
      var dt = lastTs ? Math.min(0.05, (ts - lastTs) / 1000.0) : 0.033;
      lastTs = ts;
      if (!ensureCanvas()) {{ raf = requestAnimationFrame(step); return; }}

      ctx.clearRect(0, 0, cw, ch);

      // Refresh cached player rect lazily (~450ms) when watch player exists (ZERO scroll-event DOM reflow!)
      if (ts - lastMaskCheckMs > 450) {{
        lastMaskCheckMs = ts;
        refreshPlayerMask();
      }}
      var clippedPlayer = false;
      if (playerMask && playerMask.w > 40 && playerMask.h > 40) {{
        ctx.save();
        ctx.beginPath();
        ctx.rect(0, 0, cw, ch);
        var mr = Math.min(playerMask.r, playerMask.w * 0.5, playerMask.h * 0.5);
        if (ctx.roundRect) {{
          ctx.roundRect(playerMask.x, playerMask.y, playerMask.w, playerMask.h, mr);
        }} else {{
          ctx.rect(playerMask.x, playerMask.y, playerMask.w, playerMask.h);
        }}
        ctx.clip('evenodd');
        clippedPlayer = true;
      }}

      var sv = window.__saveroScrollVel || {{}};
      var scrollAge = Date.now() - (sv.lastMs || 0);
      var windX = scrollAge < 220 ? (-sv.vx * 1.5) : 0;
      var windY = scrollAge < 220 ? (-sv.vy * 1.1) : 0;
      var mouseActive = (Date.now() - (sv.lastMouseMs || 0)) < 180;
      var mx = sv.mouseX || -999;
      var my = sv.mouseY || -999;
      var mvx = mouseActive ? (sv.mouseVx || 0) : 0;
      var mvy = mouseActive ? (sv.mouseVy || 0) : 0;

      if (mode === 'snow') {{
        var sp = ensureSprites();

        // Gentle sparkling powder trail when sweeping cursor swiftly across the screen
        if (mouseActive && Math.hypot(mvx, mvy) > 22 && (ts - lastTrailMs) > 48) {{
          lastTrailMs = ts;
          spawnSplashParticle(
            mx + (Math.random() - 0.5) * 10,
            my + (Math.random() - 0.5) * 10,
            mvx * 1.1 + (Math.random() - 0.5) * 24,
            mvy * 0.8 - 18,
            Math.random() < 0.45 ? 'sparkle' : 'orb',
            6 + Math.random() * 5,
            0.45 + Math.random() * 0.25
          );
        }}

        // 1. Silky 3-layer falling snow (ZERO DOM reflow, pure GPU sprite blits!)
        for (var i = 0; i < particles.length; i++) {{
          var p = particles[i];
          var sway = Math.sin(ts * 0.0011 + p.phase) * (10 + p.depth * 14);
          var dxM = p.x - mx;
          var dyM = p.y - my;
          var distSq = dxM * dxM + dyM * dyM;
          if (distSq < 9600 && distSq > 1) {{
            var dist = Math.sqrt(distSq);
            var push = (1 - dist / 98) * (1.1 + Math.hypot(mvx, mvy) * 0.22);
            p.vx += (dxM / dist) * push * 24 * dt + mvx * 1.2 * dt;
            p.vy += mvy * 0.75 * dt;
          }}
          p.vx += (sway + windX * (0.35 + p.depth * 0.65) - p.vx) * 2.1 * dt;
          p.vy += ((20 + p.depth * 48) + windY * 0.30 - p.vy) * 2.0 * dt;
          p.x += p.vx * dt;
          p.y += p.vy * dt;
          p.rot += p.vrot * dt;

          if (p.y > ch + 20 || p.x < -28 || p.x > cw + 28) {{
            particles[i] = spawnParticle(false);
            continue;
          }}
          ctx.globalAlpha = p.alpha;
          if (p.kind === 'crystal') {{
            var csz = p.r * 3.8;
            ctx.save();
            ctx.translate(p.x, p.y);
            ctx.rotate(p.rot);
            ctx.drawImage(sp.crystal, -csz * 0.5, -csz * 0.5, csz, csz);
            ctx.restore();
          }} else {{
            var sz = p.r * 2.5;
            ctx.drawImage(sp.orb, p.x - sz * 0.5, p.y - sz * 0.5, sz, sz);
          }}
        }}

        // 2. Crisp Multi-Sprite Percikan Salju (powder orbs + rotating ice crystals + twinkling sparkles!)
        for (var j = splashes.length - 1; j >= 0; j--) {{
          var sf = splashes[j];
          sf.life -= dt;
          if (sf.life <= 0) {{ splashes.splice(j, 1); continue; }}
          var dragFactor = Math.max(0.75, 1 - sf.drag * dt);
          sf.vx *= dragFactor;
          sf.vy = sf.vy * dragFactor + sf.gravity * dt;
          sf.x += (sf.vx + Math.sin(ts * 0.006 + sf.phase) * 9) * dt;
          sf.y += sf.vy * dt;
          sf.rot += sf.vrot * dt;

          var tNorm = sf.life / sf.maxLife;
          var easeOut = tNorm < 0.2 ? (tNorm / 0.2) : (tNorm > 0.85 ? ((1 - tNorm) / 0.15) : 1);
          var twinkle = sf.kind === 'sparkle' ? (0.55 + 0.45 * Math.sin(ts * 0.024 + sf.phase)) : 1;
          var curSize = sf.size * (0.55 + 0.55 * Math.sin(Math.min(1, 1 - tNorm) * Math.PI * 0.65));

          ctx.globalAlpha = Math.max(0, Math.min(1, easeOut * twinkle * 0.94));
          if (sf.kind === 'orb') {{
            ctx.drawImage(sp.orb, sf.x - curSize * 0.5, sf.y - curSize * 0.5, curSize, curSize);
          }} else {{
            ctx.save();
            ctx.translate(sf.x, sf.y);
            ctx.rotate(sf.rot);
            var img = sf.kind === 'crystal' ? sp.crystal : sp.sparkle;
            ctx.drawImage(img, -curSize * 0.5, -curSize * 0.5, curSize, curSize);
            ctx.restore();
          }}
        }}
        ctx.globalAlpha = 1;
      }} else {{
        // Other 7 Celebrations (fireworks, lanterns, petals, stars, ribbons, confetti, embers)
        for (var q = 0; q < particles.length; q++) {{
          var pt = particles[q];
          var sway2 = Math.sin(ts * 0.0016 + pt.phase) * 18;
          pt.x += (pt.vx + sway2 + windX * 0.5) * dt;
          pt.y += (pt.vy + windY * 0.25) * dt;
          pt.rot += pt.vrot * dt;
          var out = (pt.vy > 0 && pt.y > ch + 22) || (pt.vy < 0 && pt.y < -26) || pt.x < -30 || pt.x > cw + 30;
          if (out) {{
            particles[q] = spawnParticle(false);
            continue;
          }}
          ctx.save();
          ctx.translate(pt.x, pt.y);
          ctx.rotate(pt.rot);
          ctx.globalAlpha = mode === 'stars' ? (pt.alpha * (0.55 + 0.45 * Math.sin(ts * 0.004 + pt.phase))) : pt.alpha;
          ctx.fillStyle = pt.color;
          if (mode === 'lanterns') {{
            ctx.beginPath();
            ctx.roundRect(-pt.r * 0.55, -pt.r * 0.72, pt.r * 1.1, pt.r * 1.44, pt.r * 0.35);
            ctx.fill();
          }} else if (mode === 'petals' || mode === 'ribbons' || mode === 'confetti') {{
            ctx.beginPath();
            ctx.ellipse(0, 0, pt.r * 1.25, pt.r * 0.58, 0, 0, Math.PI * 2);
            ctx.fill();
          }} else {{
            ctx.beginPath();
            ctx.arc(0, 0, pt.r * 0.72, 0, Math.PI * 2);
            ctx.fill();
          }}
          ctx.restore();
        }}
      }}
      if (clippedPlayer) ctx.restore();
      raf = requestAnimationFrame(step);
    }}

    function syncLoop() {{
      var active = mode !== 'off' && !paused && !document.hidden;
      if (active) {{
        if (!raf) {{
          lastTs = 0;
          raf = requestAnimationFrame(step);
        }}
      }} else if (raf) {{
        cancelAnimationFrame(raf);
        raf = 0;
        if (ctx) ctx.clearRect(0, 0, cw, ch);
      }}
    }}

    document.addEventListener('visibilitychange', syncLoop, {{ passive: true }});

    window.__saveroSeasonalEngine = {{
      setMode: function(nextMode) {{
        var m = String(nextMode || 'off');
        if (m === mode) {{ syncLoop(); return; }}
        mode = m;
        if (mode !== 'off') {{
          ensureCanvas();
          seedParticles();
        }} else if (ctx) {{
          ctx.clearRect(0, 0, cw, ch);
          particles = [];
          splashes = [];
        }}
        syncLoop();
      }},
      setPaused: function(p) {{
        paused = !!p;
        if (paused && ctx) ctx.clearRect(0, 0, cw, ch);
        syncLoop();
      }},
      onScrollImpulse: onScrollImpulse,
      burstAt: burstAt,
      burstPoint: burstPoint
    }};

    window.__saveroSetFsPerfMode = function(isFs) {{
      var active = !!isFs;
      document.documentElement.dataset.cinemaFs = active ? '1' : '0';
      if (window.__saveroSeasonalEngine && window.__saveroSeasonalEngine.setPaused) {{
        window.__saveroSeasonalEngine.setPaused(active);
      }}
    }};
  }})();

  // Subtle Netflix-inspired warm couple chime (Web Audio API, zero external assets)
  window.__saveroPlayCoupleChime = function() {{
    try {{
      var Ctx = window.AudioContext || window.webkitAudioContext;
      if (!Ctx) return;
      var ctx = window.__saveroChimeCtx || (window.__saveroChimeCtx = new Ctx());
      if (ctx.state === 'suspended') ctx.resume().catch(function(){{}});
      var now = ctx.currentTime + 0.01;
      [523.25, 659.25].forEach(function(freq, idx) {{
        var osc = ctx.createOscillator();
        var gain = ctx.createGain();
        osc.type = 'sine';
        osc.frequency.setValueAtTime(freq, now + idx * 0.09);
        gain.gain.setValueAtTime(0.0001, now + idx * 0.09);
        gain.gain.exponentialRampToValueAtTime(0.065, now + idx * 0.09 + 0.03);
        gain.gain.exponentialRampToValueAtTime(0.0001, now + idx * 0.09 + 0.48);
        osc.connect(gain);
        gain.connect(ctx.destination);
        osc.start(now + idx * 0.09);
        osc.stop(now + idx * 0.09 + 0.52);
      }});
    }} catch (e) {{}}
  }};

  // 120fps Zero-Rerender YouTube-style Scrubber Hover Preview Tooltip
  function fmtSec(s) {{
    s = Math.max(0, Math.floor(s || 0));
    var h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), sec = s % 60;
    var mm = (h > 0 && m < 10 ? '0' : '') + m;
    var ss = (sec < 10 ? '0' : '') + sec;
    return h > 0 ? (h + ':' + mm + ':' + ss) : (mm + ':' + ss);
  }}
  document.addEventListener('pointermove', function(e) {{
    var sc = e.target && e.target.closest ? e.target.closest('[data-savero-scrubber="1"]') : null;
    if (!sc) return;
    var r = sc.getBoundingClientRect();
    if (!r.width) return;
    var pct = Math.max(0, Math.min(1, (e.clientX - r.left) / r.width));
    var dur = Number(sc.getAttribute('data-dur')) || 0;
    sc.style.setProperty('--hover-pct', (pct * 100).toFixed(2) + '%');
    var tip = sc.querySelector('.pro-scrub-tooltip');
    if (tip && dur > 0) {{
      tip.textContent = fmtSec(pct * dur);
      var clampedLeft = Math.max(26, Math.min(r.width - 26, e.clientX - r.left));
      tip.style.left = clampedLeft.toFixed(1) + 'px';
    }}
  }}, {{ passive: true }});

  // -------------------------------------------------------------------------
  // Smooth Progressive Poster Reveal (Zero Harsh Pop-In, Zero Idle Polling!)
  // -------------------------------------------------------------------------
  var REVEAL_SEL = '.atv-16x9-img, .atv-cw-img, .atv-top10-poster img, .atv-episode-still, .cw-side-thumb img, .sp-album-art-wrap img, .sp-quick-art, .sp-track-cover, .kita-memory-img-wrap img, .atv-hero-img, .atv-hero-thumb img, .atv-cast-photo img, .atv-poster-card img';
  function markImgReady(img) {{
    if (!img || img.nodeType !== 1) return;
    if (!img.classList.contains('img-ready')) {{
      img.classList.add('img-ready');
      var host = img.parentElement;
      if (host) host.classList.add('img-loaded');
    }}
  }}
  function sweepCompleteImgs(root) {{
    try {{
      var imgs = (root && root.querySelectorAll) ? root.querySelectorAll(REVEAL_SEL) : [];
      for (var i = 0; i < imgs.length; i++) {{
        if (imgs[i].complete) markImgReady(imgs[i]);
      }}
    }} catch (e) {{}}
  }}
  document.addEventListener('load', function(e) {{
    var t = e.target;
    if (t && t.tagName === 'IMG') markImgReady(t);
  }}, true);
  document.addEventListener('error', function(e) {{
    var t = e.target;
    if (t && t.tagName === 'IMG') markImgReady(t);
  }}, true);
  function initImgReveal() {{
    if (document.body) document.body.classList.add('js-img-reveal');
    sweepCompleteImgs(document);
    try {{
      new MutationObserver(function(muts) {{
        for (var m = 0; m < muts.length; m++) {{
          var nodes = muts[m].addedNodes;
          for (var n = 0; n < nodes.length; n++) {{
            var nd = nodes[n];
            if (!nd || nd.nodeType !== 1) continue;
            if (nd.tagName === 'IMG') {{
              if (nd.complete) markImgReady(nd);
            }} else if (nd.firstElementChild && nd.getElementsByTagName) {{
              var imgs = nd.getElementsByTagName('img');
              for (var i = 0; i < imgs.length; i++) {{
                if (imgs[i].complete) markImgReady(imgs[i]);
              }}
            }}
          }}
        }}
      }}).observe(document.documentElement, {{ childList: true, subtree: true }});
    }} catch (e) {{}}
  }}
  if (document.readyState === 'loading') {{
    document.addEventListener('DOMContentLoaded', initImgReveal, {{ once: true }});
  }} else {{
    initImgReveal();
  }}

  // -------------------------------------------------------------------------
  // Apple macOS/iOS Rubber-Band Overscroll Spring Physics (120fps GPU-Only)
  // Wakes rAF ONLY when bouncing at scroll edge; 0% CPU and 0 layers at rest!
  // -------------------------------------------------------------------------
  var V_SCROLLER_SEL = '.atv-cinema-scroll, .cw-page-scroll, .mac-page-scroll, .music-main, .cw-side-list, .wa-timeline';
  var H_SCROLLER_SEL = '.atv-rail, .atv-poster-rail, .atv-cast-rail, .sp-shelf';
  var bounceMap = new WeakMap();
  var activeBounces = new Set();
  var bounceRaf = 0;
  var lastBounceTs = 0;

  function rubberBand(raw, maxPull) {{
    var sign = raw < 0 ? -1 : 1;
    var a = Math.abs(raw);
    return sign * maxPull * (1.0 - 1.0 / (1.0 + a / (maxPull * 1.45)));
  }}

  function stepBounces(ts) {{
    var dt = lastBounceTs ? Math.min(0.032, (ts - lastBounceTs) / 1000.0) : 0.016;
    lastBounceTs = ts;
    var now = performance.now();
    activeBounces.forEach(function(el) {{
      var st = bounceMap.get(el);
      if (!st || !document.contains(el)) {{
        activeBounces.delete(el);
        return;
      }}
      if (now - st.lastWheelMs < 72) {{
        var rx = rubberBand(st.rawX, 44);
        var ry = rubberBand(st.rawY, 34);
        st.x = rx;
        st.y = ry;
        el.style.transform = 'translate3d(' + rx.toFixed(2) + 'px,' + ry.toFixed(2) + 'px,0)';
        return;
      }}
      // Critically-damped Apple spring return (k=290, c=25)
      st.rawX = 0;
      st.rawY = 0;
      var ax = -290.0 * st.x - 25.0 * st.vx;
      var ay = -290.0 * st.y - 25.0 * st.vy;
      st.vx += ax * dt;
      st.vy += ay * dt;
      st.x += st.vx * dt;
      st.y += st.vy * dt;
      if (Math.abs(st.x) < 0.2 && Math.abs(st.y) < 0.2 && Math.abs(st.vx) < 0.6 && Math.abs(st.vy) < 0.6) {{
        st.x = 0; st.y = 0; st.vx = 0; st.vy = 0;
        el.style.transform = '';
        activeBounces.delete(el);
      }} else {{
        el.style.transform = 'translate3d(' + st.x.toFixed(2) + 'px,' + st.y.toFixed(2) + 'px,0)';
      }}
    }});
    if (activeBounces.size > 0) {{
      bounceRaf = requestAnimationFrame(stepBounces);
    }} else {{
      bounceRaf = 0;
      lastBounceTs = 0;
    }}
  }}

  function kickBounce(el, addX, addY) {{
    var st = bounceMap.get(el);
    if (!st) {{
      st = {{ rawX: 0, rawY: 0, x: 0, y: 0, vx: 0, vy: 0, lastWheelMs: 0 }};
      bounceMap.set(el, st);
    }}
    st.rawX = Math.max(-240, Math.min(240, st.rawX + addX));
    st.rawY = Math.max(-220, Math.min(220, st.rawY + addY));
    st.vx = 0;
    st.vy = 0;
    st.lastWheelMs = performance.now();
    activeBounces.add(el);
    if (!bounceRaf) bounceRaf = requestAnimationFrame(stepBounces);
  }}

  document.addEventListener('wheel', function(e) {{
    if (document.hidden || e.ctrlKey) return;
    var target = e.target;
    if (!target || !target.closest) return;
    var dx = e.shiftKey && Math.abs(e.deltaY) > 0 ? e.deltaY : e.deltaX;
    var dy = e.shiftKey ? 0 : e.deltaY;

    // Immediately arm scroll-guard on ANY wheel/trackpad tick so hover portals never hijack scrolling!
    if (window.__saveroScrollVel) {{
      window.__saveroScrollVel.lastMs = Date.now();
    }}

    // 0. Hover Portal Scroll Pass-Through: NEVER trap vertical or horizontal scrolling over a hovering card!
    var hoverPortal = target.closest('.nf-portal-shell:not(.is-modal)');
    if (hoverPortal) {{
      hoverPortal.style.pointerEvents = 'none';
      if (window.__saveroDismissHover) window.__saveroDismissHover();
      var forwarded = false;
      if (Math.abs(dx) > Math.abs(dy) && Math.abs(dx) > 0.5) {{
        var rid = hoverPortal.getAttribute('data-rail-id');
        var railEl = rid ? document.getElementById(rid) : null;
        if (railEl && railEl.scrollWidth > railEl.clientWidth + 2) {{
          railEl.scrollLeft += dx;
          updateRailFade(railEl);
          forwarded = true;
        }}
      }}
      if (!forwarded && Math.abs(dy) > 0.5) {{
        var mainSc = document.querySelector('.atv-cinema-scroll');
        if (mainSc) {{
          mainSc.scrollTop += dy;
        }}
      }}
      return;
    }}

    // 1. Horizontal rail edge bounce
    if (Math.abs(dx) > Math.abs(dy) && Math.abs(dx) > 1) {{
      var hEl = target.closest(H_SCROLLER_SEL);
      if (hEl && hEl.scrollWidth > hEl.clientWidth + 2) {{
        var atLeft = hEl.scrollLeft <= 1 && dx < 0;
        var atRight = (hEl.scrollLeft + hEl.clientWidth >= hEl.scrollWidth - 2) && dx > 0;
        if (atLeft || atRight) {{
          kickBounce(hEl, -dx * 0.42, 0);
          return;
        }}
      }}
    }}

    // 2. Vertical page/list edge bounce
    if (Math.abs(dy) > 1) {{
      var vEl = target.closest(V_SCROLLER_SEL);
      if (vEl && vEl.scrollHeight > vEl.clientHeight + 2) {{
        var atTop = vEl.scrollTop <= 1 && dy < 0;
        var atBottom = (vEl.scrollTop + vEl.clientHeight >= vEl.scrollHeight - 2) && dy > 0;
        if (atTop || atBottom) {{
          kickBounce(vEl, 0, -dy * 0.36);
        }}
      }}
    }}
  }}, {{ passive: true }});

  // -------------------------------------------------------------------------
  // Universal Apple-Grade Springy Overshoot Sliding Pill / Underline Engine
  // Pure CSS `::before` pseudo-element driven by CSS custom properties ->
  // ZERO child DOM mutation (100% Dioxus-safe), 0% idle CPU, true overshoot spring!
  // -------------------------------------------------------------------------
  var SLIDER_TRACK_SEL = '.atv-nav-pills, .atv-cat-pills, .cw-season-pills, .atv-studio-bar, .atv-micro-seg, .cw-tabs, .cw-seg-track, .pro-seg-group, .segmented-control, .hp-dorm-pills, .gf-search-filters, .sp-pill-group';
  var sliderSyncQueued = false;

  function syncSingleSlider(track) {{
    if (!track || !track.querySelector) return;
    var active = track.querySelector(':scope > .active');
    if (!active) {{
      track.style.setProperty('--sl-op', '0');
      return;
    }}
    var x = active.offsetLeft;
    var y = active.offsetTop;
    var w = active.offsetWidth;
    var h = active.offsetHeight;
    if (w < 4 || h < 4) {{
      track.style.setProperty('--sl-op', '0');
      return;
    }}
    var hadInit = track.getAttribute('data-sl-init') === '1';
    track.style.setProperty('--sl-x', x + 'px');
    track.style.setProperty('--sl-y', y + 'px');
    track.style.setProperty('--sl-w', w + 'px');
    track.style.setProperty('--sl-h', h + 'px');
    track.style.setProperty('--sl-op', '1');
    if (!hadInit) {{
      track.setAttribute('data-sl-init', '1');
      requestAnimationFrame(function() {{
        requestAnimationFrame(function() {{
          if (document.contains(track)) track.setAttribute('data-sl-ready', '1');
        }});
      }});
    }}
  }}

  window.__saveroSyncSliders = function() {{
    if (sliderSyncQueued) return;
    sliderSyncQueued = true;
    requestAnimationFrame(function() {{
      sliderSyncQueued = false;
      var tracks = document.querySelectorAll(SLIDER_TRACK_SEL);
      for (var i = 0; i < tracks.length; i++) {{
        syncSingleSlider(tracks[i]);
      }}
    }});
  }};

  function initSlidingIndicators() {{
    var SLIDER_HOST_SEL = '.atv-cinema-scroll, .cw-page, .music-shell, .mac-page-scroll, .wa-drawer, .atv-detail-page, .atv-search-page, .atv-entity-page, .settings-sheet';
    window.__saveroSyncSliders();
    try {{
      new MutationObserver(function(muts) {{
        var need = false;
        for (var i = 0; i < muts.length && !need; i++) {{
          var m = muts[i];
          if (m.type === 'attributes') {{
            if (m.target && m.target.parentElement && m.target.parentElement.matches && m.target.parentElement.matches(SLIDER_TRACK_SEL)) {{
              need = true;
            }}
          }} else if (m.addedNodes && m.addedNodes.length) {{
            if (m.target && m.target.matches && m.target.matches(SLIDER_TRACK_SEL)) {{
              need = true;
              break;
            }}
            for (var k = 0; k < m.addedNodes.length; k++) {{
              var nd = m.addedNodes[k];
              if (!nd || nd.nodeType !== 1 || !nd.matches) continue;
              if (nd.matches(SLIDER_TRACK_SEL) || nd.matches(SLIDER_HOST_SEL)) {{
                need = true;
                break;
              }}
            }}
          }}
        }}
        if (need) window.__saveroSyncSliders();
      }}).observe(document.documentElement, {{
        subtree: true,
        childList: true,
        attributes: true,
        attributeFilter: ['class']
      }});
    }} catch (e) {{}}
    window.addEventListener('resize', window.__saveroSyncSliders, {{ passive: true }});
    document.addEventListener('click', function(ev) {{
      if (ev.target && ev.target.closest && ev.target.closest(SLIDER_TRACK_SEL)) {{
        setTimeout(window.__saveroSyncSliders, 18);
      }}
    }}, {{ capture: true, passive: true }});
  }}

  if (document.readyState === 'loading') {{
    document.addEventListener('DOMContentLoaded', initSlidingIndicators, {{ once: true }});
  }} else {{
    initSlidingIndicators();
  }}
}})();
</script>"#
    );

    let app_icon =
        dioxus_desktop::icon_from_memory::<dioxus_desktop::tao::window::Icon>(APP_ICON_PNG).ok();
    let ((init_w, init_h), start_maximized) = {
        #[cfg(debug_assertions)]
        {
            match preview::requested_window_size() {
                Some(sz) => (sz, false),
                None => ((1320.0, 820.0), true),
            }
        }
        #[cfg(not(debug_assertions))]
        {
            ((1320.0, 820.0), true)
        }
    };
    let mut wb = WindowBuilder::new()
        .with_title("Savero & Soffie")
        .with_decorations(false)
        .with_inner_size(LogicalSize::new(init_w, init_h))
        .with_min_inner_size(LogicalSize::new(720.0, 560.0))
        .with_maximized(start_maximized);
    if let Some(ico) = app_icon.clone() {
        wb = wb.with_window_icon(Some(ico.clone()));
        #[cfg(target_os = "windows")]
        {
            use dioxus_desktop::tao::platform::windows::WindowBuilderExtWindows;
            wb = wb.with_taskbar_icon(Some(ico));
        }
    }

    let webview_data_dir = {
        #[cfg(debug_assertions)]
        {
            if preview::requested_preview_screen().is_some() {
                std::env::temp_dir().join("savero-preview-wv2")
            } else {
                storage::app_data_dir().join("webview2-data")
            }
        }
        #[cfg(not(debug_assertions))]
        {
            storage::app_data_dir().join("webview2-data")
        }
    };

    let mut cfg = Config::new()
        .with_window(wb)
        .with_menu(None)
        .with_background_color((10, 10, 12, 255))
        .with_data_directory(webview_data_dir)
        // Clean Chromium WebView2 flags: preserve Windows DirectComposition + Hardware MPO on
        // Optimus/hybrid GPUs while stripping unneeded background browser services for lowest RAM.
        .with_windows_browser_args(
            "--autoplay-policy=no-user-gesture-required \
             --enable-quic \
             --enable-preconnect \
             --ignore-gpu-blocklist \
             --enable-features=HardwareMediaKeyHandling \
             --disable-features=CalculateNativeWinOcclusion,InterestFeedContentSuggestions,Translate,OptimizationHints,MediaRouter,AutofillServerCommunication \
             --disable-component-update \
             --disable-domain-reliability",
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

#[cfg(target_os = "windows")]
static OS_FULLSCREEN_ACTIVE: std::sync::atomic::AtomicBool =
    std::sync::atomic::AtomicBool::new(false);

#[cfg(target_os = "windows")]
static FS_SUBCLASS_INSTALLED: std::sync::atomic::AtomicBool =
    std::sync::atomic::AtomicBool::new(false);

/// LIFO Win32 subclass hook layered above `tao`'s own subclass so that while True OS Fullscreen
/// is active, `WM_NCCALCSIZE` returns `0` with the exact untouched `rcMonitor` bounds (bypassing
/// `tao`'s `+9px/-9px/+1px` `MARKER_UNDECORATED_SHADOW` & `rcWork` insets!) and `WM_NCHITTEST`
/// returns `HTCLIENT` (zero stray resize cursors at screen edges).
#[cfg(target_os = "windows")]
#[allow(unsafe_code)]
unsafe extern "system" fn savero_fullscreen_subclass_proc(
    hwnd: windows_sys::Win32::Foundation::HWND,
    umsg: u32,
    wparam: windows_sys::Win32::Foundation::WPARAM,
    lparam: windows_sys::Win32::Foundation::LPARAM,
    _uidsubclass: usize,
    _dwrefdata: usize,
) -> windows_sys::Win32::Foundation::LRESULT {
    use std::sync::atomic::Ordering;
    use windows_sys::Win32::UI::Shell::DefSubclassProc;
    use windows_sys::Win32::UI::WindowsAndMessaging::{HTCLIENT, WM_NCCALCSIZE, WM_NCHITTEST};

    if OS_FULLSCREEN_ACTIVE.load(Ordering::SeqCst) {
        if umsg == WM_NCCALCSIZE && wparam != 0 {
            return 0;
        }
        if umsg == WM_NCHITTEST {
            return HTCLIENT as isize;
        }
    }
    // SAFETY: Delegates directly to the next subclass / `tao` window procedure in normal mode.
    unsafe { DefSubclassProc(hwnd, umsg, wparam, lparam) }
}

pub fn is_os_fullscreen_active(win: &dioxus_desktop::tao::window::Window) -> bool {
    #[cfg(target_os = "windows")]
    {
        OS_FULLSCREEN_ACTIVE.load(std::sync::atomic::Ordering::SeqCst) || win.fullscreen().is_some()
    }
    #[cfg(not(target_os = "windows"))]
    {
        win.fullscreen().is_some()
    }
}

/// True OS Fullscreen helper operating directly on a `tao::window::Window` so it is 100% safe
/// to call from both Dioxus UI handlers AND native WebView2 COM callbacks (outside Dioxus runtime).
/// On Windows, pairs our zero-inset `WM_NCCALCSIZE` subclass hook + Windows 11 DWM border/corner
/// stripping (`DWMWCP_DONOTROUND`, `DWMWA_COLOR_NONE`) + atomic `WS_POPUP` `SetWindowPos` to full
/// physical `rcMonitor` — guaranteeing exact `0px` edges on all 4 sides (left/right/top/bottom)!
#[allow(unsafe_code)]
pub fn apply_os_fullscreen_on_window(win: &dioxus_desktop::tao::window::Window, enable: bool) {
    #[cfg(target_os = "windows")]
    {
        use dioxus_desktop::tao::platform::windows::WindowExtWindows;
        use std::sync::{Mutex, OnceLock, atomic::Ordering};
        use windows_sys::Win32::Foundation::HWND;
        use windows_sys::Win32::Graphics::Dwm::{
            DWMWA_BORDER_COLOR, DWMWA_COLOR_DEFAULT, DWMWA_COLOR_NONE,
            DWMWA_WINDOW_CORNER_PREFERENCE, DWMWCP_DEFAULT, DWMWCP_DONOTROUND,
            DwmSetWindowAttribute,
        };
        use windows_sys::Win32::Graphics::Gdi::{
            GetMonitorInfoW, MONITOR_DEFAULTTONEAREST, MONITORINFO, MonitorFromWindow,
        };
        use windows_sys::Win32::UI::Shell::SetWindowSubclass;
        use windows_sys::Win32::UI::WindowsAndMessaging::{
            GWL_EXSTYLE, GWL_STYLE, GetWindowLongW, GetWindowPlacement, HWND_TOP, SW_SHOWMAXIMIZED,
            SWP_FRAMECHANGED, SWP_NOMOVE, SWP_NOOWNERZORDER, SWP_NOSIZE, SWP_NOZORDER,
            SWP_SHOWWINDOW, SetWindowLongW, SetWindowPlacement, SetWindowPos, ShowWindow,
            WINDOWPLACEMENT, WS_BORDER, WS_CAPTION, WS_DLGFRAME, WS_EX_CLIENTEDGE,
            WS_EX_DLGMODALFRAME, WS_EX_STATICEDGE, WS_EX_WINDOWEDGE, WS_MAXIMIZE, WS_MAXIMIZEBOX,
            WS_MINIMIZEBOX, WS_POPUP, WS_SYSMENU, WS_THICKFRAME,
        };

        struct SavedWinState {
            style: i32,
            ex_style: i32,
            placement: WINDOWPLACEMENT,
            was_maximized: bool,
        }
        static SAVED_WIN: OnceLock<Mutex<Option<SavedWinState>>> = OnceLock::new();

        if OS_FULLSCREEN_ACTIVE.load(Ordering::SeqCst) == enable {
            return;
        }
        let hwnd = win.hwnd() as HWND;
        if hwnd.is_null() {
            return;
        }
        let lock = SAVED_WIN.get_or_init(|| Mutex::new(None));

        if enable {
            // SAFETY: `hwnd` is the valid native top-level Win32 handle of our live `tao::Window`.
            // Installing the subclass hook + setting `OS_FULLSCREEN_ACTIVE = true` BEFORE
            // `SetWindowPos(SWP_FRAMECHANGED)` ensures `WM_NCCALCSIZE` returns exact `rcMonitor`
            // bounds (0px left, 0px right, 0px top, 0px bottom).
            unsafe {
                if !FS_SUBCLASS_INSTALLED.swap(true, Ordering::SeqCst) {
                    let _ = SetWindowSubclass(
                        hwnd,
                        Some(savero_fullscreen_subclass_proc),
                        0x5A7E_F500,
                        0,
                    );
                }

                let style = GetWindowLongW(hwnd, GWL_STYLE);
                let ex_style = GetWindowLongW(hwnd, GWL_EXSTYLE);
                let mut placement: WINDOWPLACEMENT = std::mem::zeroed();
                placement.length = std::mem::size_of::<WINDOWPLACEMENT>() as u32;
                let _ = GetWindowPlacement(hwnd, &mut placement);
                let was_maximized = win.is_maximized() || (style & (WS_MAXIMIZE as i32)) != 0;

                if let Ok(mut guard) = lock.lock() {
                    *guard = Some(SavedWinState {
                        style,
                        ex_style,
                        placement,
                        was_maximized,
                    });
                }

                let hmon = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
                let mut mi: MONITORINFO = std::mem::zeroed();
                mi.cbSize = std::mem::size_of::<MONITORINFO>() as u32;
                if GetMonitorInfoW(hmon, &mut mi) != 0 {
                    let rc = mi.rcMonitor;
                    OS_FULLSCREEN_ACTIVE.store(true, Ordering::SeqCst);

                    let strip_style = (WS_CAPTION
                        | WS_BORDER
                        | WS_DLGFRAME
                        | WS_THICKFRAME
                        | WS_MAXIMIZE
                        | WS_MINIMIZEBOX
                        | WS_MAXIMIZEBOX
                        | WS_SYSMENU) as i32;
                    let strip_ex = (WS_EX_DLGMODALFRAME
                        | WS_EX_WINDOWEDGE
                        | WS_EX_CLIENTEDGE
                        | WS_EX_STATICEDGE) as i32;
                    let fs_style = (style & !strip_style) | (WS_POPUP as i32);
                    SetWindowLongW(hwnd, GWL_STYLE, fs_style);
                    SetWindowLongW(hwnd, GWL_EXSTYLE, ex_style & !strip_ex);

                    let corner = DWMWCP_DONOTROUND;
                    let _ = DwmSetWindowAttribute(
                        hwnd,
                        DWMWA_WINDOW_CORNER_PREFERENCE as u32,
                        (&raw const corner).cast(),
                        std::mem::size_of::<i32>() as u32,
                    );
                    let border_none = DWMWA_COLOR_NONE;
                    let _ = DwmSetWindowAttribute(
                        hwnd,
                        DWMWA_BORDER_COLOR as u32,
                        (&raw const border_none).cast(),
                        std::mem::size_of::<u32>() as u32,
                    );

                    SetWindowPos(
                        hwnd,
                        HWND_TOP,
                        rc.left,
                        rc.top,
                        rc.right - rc.left,
                        rc.bottom - rc.top,
                        SWP_FRAMECHANGED | SWP_NOOWNERZORDER | SWP_SHOWWINDOW,
                    );
                }
            }
            win.set_focus();
        } else {
            let saved = lock.lock().ok().and_then(|mut g| g.take());
            OS_FULLSCREEN_ACTIVE.store(false, Ordering::SeqCst);
            if let Some(st) = saved {
                // SAFETY: Restores the exact Win32 window styles, DWM attributes, and placement.
                unsafe {
                    let corner = DWMWCP_DEFAULT;
                    let _ = DwmSetWindowAttribute(
                        hwnd,
                        DWMWA_WINDOW_CORNER_PREFERENCE as u32,
                        (&raw const corner).cast(),
                        std::mem::size_of::<i32>() as u32,
                    );
                    let border_def = DWMWA_COLOR_DEFAULT;
                    let _ = DwmSetWindowAttribute(
                        hwnd,
                        DWMWA_BORDER_COLOR as u32,
                        (&raw const border_def).cast(),
                        std::mem::size_of::<u32>() as u32,
                    );
                    SetWindowLongW(hwnd, GWL_STYLE, st.style);
                    SetWindowLongW(hwnd, GWL_EXSTYLE, st.ex_style);
                    let _ = SetWindowPlacement(hwnd, &st.placement);
                    if st.was_maximized {
                        let _ = ShowWindow(hwnd, SW_SHOWMAXIMIZED);
                    }
                    SetWindowPos(
                        hwnd,
                        std::ptr::null_mut(),
                        0,
                        0,
                        0,
                        0,
                        SWP_NOMOVE
                            | SWP_NOSIZE
                            | SWP_NOZORDER
                            | SWP_NOOWNERZORDER
                            | SWP_FRAMECHANGED,
                    );
                }
            } else {
                win.set_fullscreen(None);
            }
        }
    }

    #[cfg(not(target_os = "windows"))]
    {
        use dioxus_desktop::tao::window::Fullscreen;
        use std::sync::atomic::{AtomicBool, Ordering};
        static PRE_FS_MAXIMIZED: AtomicBool = AtomicBool::new(false);

        if win.fullscreen().is_some() == enable {
            return;
        }
        if enable {
            PRE_FS_MAXIMIZED.store(win.is_maximized(), Ordering::SeqCst);
            let monitor = win.current_monitor();
            win.set_fullscreen(Some(Fullscreen::Borderless(monitor)));
            win.set_focus();
        } else {
            let was_max = PRE_FS_MAXIMIZED.swap(false, Ordering::SeqCst);
            win.set_fullscreen(None);
            if was_max && !win.is_maximized() {
                win.set_maximized(true);
            }
        }
    }
}

/// True OS Fullscreen helper callable from inside Dioxus UI event handlers.
pub fn apply_os_fullscreen(enable: bool) {
    let ctx = dioxus_desktop::window();
    apply_os_fullscreen_on_window(&ctx.window, enable);
}

/// Subframe Video Bridge injected cleanly into streaming provider iframes via official
/// WebView2 `ICoreWebView2_4::add_FrameCreated` + `ICoreWebView2Frame2::ExecuteScript`.
/// Hooks the live `<video>` element, streams real telemetry (time, duration, buffered, volume,
/// rate, native subtitle tracks), executes our Pro HUD commands directly on `<video>`, hides
/// bulky provider UI controls ONLY once `<video>` is ready, and protects + gently lifts
/// provider built-in subtitles so they never collide with our scrubber.
#[cfg(target_os = "windows")]
const SAVERO_SUBFRAME_VIDEO_BRIDGE_JS: &str = r#"
(function() {
  if (window.__saveroBridgeInstalled) return;
  try {
    var h = (location.hostname || '').toLowerCase();
    if (!h || h === '127.0.0.1' || h === 'localhost' || h.indexOf('dioxus') !== -1 || h.indexOf('youtube') !== -1 || h.indexOf('youtu.be') !== -1) {
      return;
    }
  } catch (e) { return; }
  window.__saveroBridgeInstalled = true;
  // Subframe Popup Shield: block stray window.open() popunders inside EVERY nested provider iframe!
  try { window.open = function() { return null; }; } catch (e) {}

  var nativeChromeForced = false;
  var bridgeEverReady = false;
  var readyInitDone = false;
  var currentFit = 'contain';
  var attachedVideo = null;
  var isBuffering = false;
  var lastTagMs = 0;
  var tagTimer = null;
  var lastSubsSig = '';
  var lastAudioSig = '';
  var discoveredAudioTracks = [];
  var audioScanDone = false;
  var audioScanBusy = false;
  var activeAudioId = '';
  var autoSubSucceeded = false;
  var autoSubTries = 0;
  var autoSubLastMs = 0;
  var autoPlayAttempted = false;
  var activeSubOverride = null; // { index, label } while provider async switches
  var externalSubActive = false;
  var seenSubUrls = {};
  var seenHlsUrls = {};
  var lastCapturedHlsPayload = null;
  var lastCapturedSubPayload = null;
  var activeRecorder = null;
  var desiredQualityHeight = 0; // 0 = Auto, or 2160 / 1080 / 720 / 480
  var qualityApplyBusy = false;
  var detectedQualityHeights = [];
  var lastQualitiesSig = '';
  function recordQualityHeights(list) {
    try {
      if (!Array.isArray(list)) return;
      var map = {};
      for (var i = 0; i < detectedQualityHeights.length; i++) map[detectedQualityHeights[i]] = true;
      for (var j = 0; j < list.length; j++) {
        var h = parseInt(list[j], 10) || 0;
        if (h >= 240 && h <= 4320) map[h] = true;
      }
      detectedQualityHeights = Object.keys(map)
        .map(function(k) { return parseInt(k, 10); })
        .sort(function(a, b) { return b - a; });
    } catch (e) {}
  }
  function extractManifestQualityHeights(txt) {
    if (!txt || typeof txt !== 'string') return;
    var hs = [];
    if (txt.indexOf('#EXT-X-STREAM-INF') !== -1) {
      var m3 = txt.match(/RESOLUTION=\d+x(\d+)/gi) || [];
      for (var i = 0; i < m3.length; i++) {
        var rm = m3[i].match(/x(\d+)/i);
        if (rm) hs.push(parseInt(rm[1], 10));
      }
    }
    if (txt.indexOf('<MPD') !== -1 || txt.indexOf('<Representation') !== -1) {
      var mp = txt.match(/height="(\d+)"/gi) || [];
      for (var j = 0; j < mp.length; j++) {
        var hm = mp[j].match(/"(\d+)"/);
        if (hm) hs.push(parseInt(hm[1], 10));
      }
    }
    if (hs.length) recordQualityHeights(hs);
  }
  function scanLiveQualityHeights(v) {
    try {
      var hs = [];
      var hlsList = findLiveHlsInstances(v);
      for (var i = 0; i < hlsList.length; i++) {
        var lvls = hlsList[i].levels || [];
        for (var j = 0; j < lvls.length; j++) {
          if (lvls[j] && lvls[j].height) hs.push(lvls[j].height);
        }
      }
      var radios = document.querySelectorAll('[role="menuitemradio"]');
      for (var r = 0; r < radios.length; r++) {
        var rm = (radios[r].textContent || '').trim().match(/^(\d{3,4})p$/i);
        if (rm) hs.push(parseInt(rm[1], 10));
      }
      if (v && v.videoHeight >= 240 && !detectedQualityHeights.length && !hs.length) {
        hs.push(v.videoHeight);
      }
      if (hs.length) recordQualityHeights(hs);
    } catch (e) {}
    return detectedQualityHeights.slice();
  }
  var userAudioLocked = false;
  var targetInitVol = 1.0;
  var targetInitMuted = false;
  var audioEnforceUntilMs = 0;
  // Auto quality cap: on <=1080p screens, avoid stalled 4K (2160p) variants over offshore proxies when 1080p/720p exists
  var preferredMaxHeight = (Math.max(window.screen ? window.screen.width : 1920, window.screen ? window.screen.height : 1080) <= 1920) ? 1080 : 0;

  function enforceInitialAudio(v) {
    if (!v || preloadHoldMode || userAudioLocked) return;
    try {
      var mp = document.querySelector('media-player');
      if (!targetInitMuted) {
        if (v.hasAttribute && v.hasAttribute('muted')) {
          try { v.removeAttribute('muted'); } catch (e) {}
        }
        if (v.muted) v.muted = false;
        if (Math.abs((v.volume || 0) - targetInitVol) > 0.02) {
          v.volume = targetInitVol;
        }
        if (mp) {
          if (mp.hasAttribute && mp.hasAttribute('muted')) {
            try { mp.removeAttribute('muted'); } catch (e) {}
          }
          try { if (mp.muted) mp.muted = false; } catch (e) {}
          try {
            if (typeof mp.volume === 'number' && Math.abs(mp.volume - targetInitVol) > 0.02) {
              mp.volume = targetInitVol;
            }
          } catch (e) {}
        }
      } else {
        if (!v.muted) v.muted = true;
        if (mp) {
          try { if (!mp.muted) mp.muted = true; } catch (e) {}
        }
      }
    } catch (e) {}
  }

  var saveroLocalPort = Number(window.__saveroLocalPort) || 0;
  var theaterAmbientMode = false;
  var ambientCanvas = null;
  var ambientCtx = null;
  var ambientCanvasBlocked = false;
  var lastAmbientSampleMs = 0;

  function sampleAmbientEdgeColors(v) {
    try {
      if (!theaterAmbientMode || ambientCanvasBlocked || preloadHoldMode || !v) return null;
      if (v.paused || v.readyState < 2 || (v.videoWidth || 0) < 64 || (v.videoHeight || 0) < 64) return null;
      var now = Date.now();
      if (now - lastAmbientSampleMs < 850) return null;
      lastAmbientSampleMs = now;
      if (!ambientCanvas) {
        ambientCanvas = document.createElement('canvas');
        ambientCanvas.width = 12;
        ambientCanvas.height = 6;
        ambientCtx = ambientCanvas.getContext('2d', { willReadFrequently: true });
      }
      if (!ambientCtx) return null;
      ambientCtx.drawImage(v, 0, 0, 12, 6);
      var img = ambientCtx.getImageData(0, 0, 12, 6).data;
      var avgBand = function(xStart, xEnd) {
        var r = 0, g = 0, b = 0, n = 0;
        for (var y = 0; y < 6; y++) {
          for (var x = xStart; x < xEnd; x++) {
            var p = (y * 12 + x) * 4;
            r += img[p];
            g += img[p + 1];
            b += img[p + 2];
            n++;
          }
        }
        if (!n) return [24, 24, 30];
        r /= n; g /= n; b /= n;
        // Rich YouTube Ambient Mode tone curve: gentle chroma boost + soft ceiling so dark/bright scenes feel velvety
        var avg = (r + g + b) / 3;
        var sat = 1.38;
        r = avg + (r - avg) * sat;
        g = avg + (g - avg) * sat;
        b = avg + (b - avg) * sat;
        var lum = 0.299 * r + 0.587 * g + 0.114 * b;
        var scale = 1.0;
        if (lum > 155) scale = 155 / lum;
        else if (lum > 8 && lum < 36) scale = 36 / lum;
        return [
          Math.max(12, Math.min(210, Math.round(r * scale))),
          Math.max(12, Math.min(210, Math.round(g * scale))),
          Math.max(14, Math.min(215, Math.round(b * scale)))
        ];
      };
      return {
        l: avgBand(0, 3),
        c: avgBand(3, 9),
        r: avgBand(9, 12)
      };
    } catch (e) {
      ambientCanvasBlocked = true;
      return null;
    }
  }
  var preconnectedOrigins = {};
  var preconnectedCount = 0;
  var hlsProxyDisabledGlobally = false;
  var hlsProxySessionsByUrl = {};
  var hlsSegLookup = {};
  var hlsSegLookupCount = 0;
  var activeMediaSession = null;
  var prewarmedTargets = {};
  var tunedHlsInstances = (typeof WeakSet !== 'undefined') ? new WeakSet() : null;

  function ensurePreconnect(rawUrl) {
    try {
      if (!rawUrl || preconnectedCount >= 12) return;
      var u = new URL(String(rawUrl), location.href);
      if (u.protocol !== 'https:' && u.protocol !== 'http:') return;
      if (u.origin === location.origin) return;
      if (u.hostname === '127.0.0.1' || u.hostname === 'localhost') return;
      if (preconnectedOrigins[u.origin]) return;
      preconnectedOrigins[u.origin] = 1;
      preconnectedCount++;
      var head = document.head || document.documentElement;
      if (!head) return;
      var l1 = document.createElement('link');
      l1.rel = 'preconnect';
      l1.href = u.origin;
      l1.crossOrigin = 'anonymous';
      head.appendChild(l1);
      var l2 = document.createElement('link');
      l2.rel = 'dns-prefetch';
      l2.href = u.origin;
      head.appendChild(l2);
    } catch (e) {}
  }

  function optimizeMasterM3u8(txt, maxH, exactTargetH, baseUrl) {
    try {
      if (!txt || txt.indexOf('#EXT-X-STREAM-INF') === -1) return null;
      var lines = txt.split(/\r?\n/);
      var header = [];
      var variants = [];
      var i = 0;
      while (i < lines.length) {
        var ln = lines[i];
        if (ln.indexOf('#EXT-X-STREAM-INF') === 0 && i + 1 < lines.length) {
          var uri = lines[i + 1];
          var m = ln.match(/RESOLUTION=\d+x(\d+)/i);
          var h = m ? parseInt(m[1], 10) : 0;
          var bm = ln.match(/BANDWIDTH=(\d+)/i);
          var bw = bm ? parseInt(bm[1], 10) : 0;
          variants.push({ inf: ln, uri: uri, h: h, bw: bw });
          i += 2;
        } else {
          header.push(ln);
          i += 1;
        }
      }
      if (variants.length < 2) return null;
      var chosen = variants.slice();
      if (exactTargetH && exactTargetH > 0) {
        // Explicit user quality lock: place closest matching resolution FIRST so HLS starts directly at target!
        chosen.sort(function(a, b) {
          var da = a.h > 0 ? Math.abs(a.h - exactTargetH) : 99999;
          var db = b.h > 0 ? Math.abs(b.h - exactTargetH) : 99999;
          if (da !== db) return da - db;
          return b.bw - a.bw;
        });
      } else {
        // Auto mode + Fast-Start ABR (Netflix/YouTube pattern):
        // 1) Cap 4K on <=1080p screens so offshore proxies never stall on giant 2160p chunks.
        // 2) Order descending (1080p, 720p, 480p...), then place a 720p mid-tier FIRST so segment #0
        //    decodes 2x faster (~1 MB), while 1080p sits at index 1 for seamless ABR ramp on segment #2!
        if (maxH && maxH > 0) {
          var within = variants.filter(function(v) { return v.h > 0 && v.h <= maxH; });
          if (within.length) chosen = within;
        }
        chosen.sort(function(a, b) {
          if (b.h !== a.h) return b.h - a.h;
          return b.bw - a.bw;
        });
        if (chosen.length >= 2 && chosen[0].h >= 1000) {
          var fastIdx = -1;
          for (var fi = 1; fi < chosen.length; fi++) {
            if (chosen[fi].h >= 540 && chosen[fi].h <= 760) {
              fastIdx = fi;
              break;
            }
          }
          if (fastIdx > 0) {
            var fastVariant = chosen.splice(fastIdx, 1)[0];
            chosen.unshift(fastVariant);
          }
        }
      }
      // Preconnect real media variant CDN origins immediately before hls.js fetches them!
      try {
        var resolvedBase = baseUrl ? new URL(String(baseUrl), location.href).href : location.href;
        for (var pk = 0; pk < Math.min(2, chosen.length); pk++) {
          ensurePreconnect(new URL(chosen[pk].uri.trim(), resolvedBase).href);
        }
      } catch (e) {}
      var out = header.slice();
      for (var k = 0; k < chosen.length; k++) {
        out.push(chosen[k].inf);
        out.push(chosen[k].uri);
      }
      return out.join('\n');
    } catch (e) {
      return null;
    }
  }

  function pollHlsProxyStatus(session, attempt) {
    if (!session || !session.sid || session.verified || session.failed || hlsProxyDisabledGlobally || !saveroLocalPort) {
      return;
    }
    var delays = [350, 800, 1400, 2200, 3500, 5000];
    if (attempt >= delays.length) return;
    setTimeout(function() {
      if (!session || session.verified || session.failed || hlsProxyDisabledGlobally || !saveroLocalPort) return;
      var fn = window.__saveroOrigFetch || window.fetch;
      if (typeof fn !== 'function') return;
      fn.call(window, 'http://127.0.0.1:' + saveroLocalPort + '/hls/status?sid=' + session.sid)
        .then(function(r) { return r && r.ok ? r.json() : null; })
        .then(function(st) {
          if (!st) return;
          if (st.verified) {
            session.verified = true;
            session.failed = false;
          } else if (st.failed || st.exists === false) {
            session.failed = true;
          } else {
            pollHlsProxyStatus(session, attempt + 1);
          }
        })
        .catch(function() {
          hlsProxyDisabledGlobally = true;
        });
    }, delays[attempt]);
  }

  function registerSessionWithRustProxy(session) {
    if (!session || session.registerSent || session.skipProxy || preloadHoldMode) return;
    if (hlsProxyDisabledGlobally || !saveroLocalPort || !session.segments || session.segments.length < 2) return;
    var fn = window.__saveroOrigFetch || window.fetch;
    if (typeof fn !== 'function') return;
    session.registerSent = true;
    var urls = [];
    for (var i = 0; i < session.segments.length; i++) urls.push(session.segments[i].url);
    var canaryIdx = 1;
    try {
      var curT = attachedVideo && isFinite(attachedVideo.currentTime) ? attachedVideo.currentTime : 0;
      if (curT > 12) {
        for (var ci = 0; ci < session.segments.length; ci++) {
          if (session.segments[ci].start >= curT) {
            canaryIdx = Math.min(ci + 1, session.segments.length - 1);
            break;
          }
        }
      }
    } catch (e) {}
    fn.call(window, 'http://127.0.0.1:' + saveroLocalPort + '/hls/register', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        segments: urls,
        origin: location.origin || '',
        referer: location.href || '',
        userAgent: navigator.userAgent || '',
        canaryIdx: canaryIdx
      })
    }).then(function(r) { return r && r.ok ? r.json() : null; })
      .then(function(res) {
        if (!res || !res.sid) {
          session.failed = true;
          return;
        }
        session.sid = Number(res.sid) || 0;
        session.verified = !!res.verified;
        session.failed = !!res.failed;
        if (!session.verified && !session.failed) {
          pollHlsProxyStatus(session, 0);
        }
      })
      .catch(function() {
        hlsProxyDisabledGlobally = true;
      });
  }

  function ingestMediaPlaylistForPrefetch(playlistUrl, rawM3u8) {
    try {
      if (!rawM3u8 || rawM3u8.indexOf('#EXTINF:') === -1) return;
      var absPlaylist = String(playlistUrl || '');
      try { absPlaylist = new URL(absPlaylist, location.href).href; } catch (e) {}
      if (!absPlaylist) return;
      if (hlsProxySessionsByUrl[absPlaylist]) {
        activeMediaSession = hlsProxySessionsByUrl[absPlaylist];
        registerSessionWithRustProxy(activeMediaSession);
        return;
      }
      var hasByterange = rawM3u8.indexOf('#EXT-X-BYTERANGE') !== -1;
      var lines = rawM3u8.split(/\r?\n/);
      var segs = [];
      var accSec = 0;
      var pendingDur = -1;
      for (var i = 0; i < lines.length; i++) {
        var ln = lines[i].trim();
        if (!ln) continue;
        if (ln.indexOf('#EXTINF:') === 0) {
          var dVal = parseFloat(ln.slice(8).split(',')[0]);
          if (isFinite(dVal) && dVal > 0) pendingDur = dVal;
        } else if (ln.charAt(0) !== '#' && pendingDur > 0) {
          try {
            var segUrl = new URL(ln, absPlaylist).href;
            segs.push({ url: segUrl, start: accSec, dur: pendingDur });
            accSec += pendingDur;
          } catch (e) {}
          pendingDur = -1;
        }
      }
      if (!segs.length) return;
      ensurePreconnect(segs[0].url);

      // Keep lookup table bounded on multi-episode sessions
      if (hlsSegLookupCount > 5500) {
        hlsSegLookup = {};
        hlsSegLookupCount = 0;
      }
      var session = {
        playlistUrl: absPlaylist,
        segments: segs,
        sid: 0,
        verified: false,
        failed: false,
        errCount: 0,
        skipProxy: hasByterange,
        registerSent: false
      };
      hlsProxySessionsByUrl[absPlaylist] = session;
      activeMediaSession = session;
      for (var k = 0; k < segs.length; k++) {
        hlsSegLookup[segs[k].url] = { session: session, idx: k };
        hlsSegLookupCount++;
      }
      registerSessionWithRustProxy(session);
    } catch (e) {}
  }

  function prewarmTargetTimestamp(targetSec) {
    try {
      var target = Number(targetSec);
      if (!isFinite(target) || target <= 0 || preloadHoldMode) return;
      var sess = activeMediaSession;
      if (!sess || !sess.segments || !sess.segments.length) return;
      var dedupKey = sess.playlistUrl + '@' + Math.round(target);
      if (prewarmedTargets[dedupKey]) return;
      prewarmedTargets[dedupKey] = 1;

      // Pick 2..3 segments spanning [target - 0.8 .. target + 11.0] so Skip Intro lands < 1s!
      var indices = [];
      for (var i = 0; i < sess.segments.length && indices.length < 3; i++) {
        var seg = sess.segments[i];
        var segEnd = seg.start + seg.dur;
        if (segEnd >= target - 0.8 && seg.start <= target + 11.0) {
          indices.push(i);
        }
      }
      if (!indices.length) return;

      var fn = window.__saveroOrigFetch || window.fetch;
      if (typeof fn !== 'function') return;

      if (sess.sid && sess.verified && !sess.failed && !sess.skipProxy && !hlsProxyDisabledGlobally && saveroLocalPort) {
        fn.call(window, 'http://127.0.0.1:' + saveroLocalPort + '/hls/prewarm', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ sid: sess.sid, indices: indices })
        }).catch(function(){});
      } else {
        // Standalone fallback: gently warm Chromium's HTTP cache for the post-intro chunks!
        for (var j = 0; j < indices.length; j++) {
          var u = sess.segments[indices[j]].url;
          fn.call(window, u, { priority: 'low', mode: 'cors', credentials: 'omit' })
            .then(function(r) { return r && r.ok ? r.arrayBuffer() : null; })
            .catch(function(){});
        }
      }
    } catch (e) {}
  }

  function tuneLiveHlsInstances(v) {
    try {
      var hlsList = findLiveHlsInstances(v);
      for (var i = 0; i < hlsList.length; i++) {
        var hls = hlsList[i];
        var cfg = hls && hls.config;
        if (!cfg || typeof cfg !== 'object') continue;
        var modeTag = preloadHoldMode ? 'preload' : 'active';
        if (hls.__saveroTunedMode !== modeTag) {
          hls.__saveroTunedMode = modeTag;
          if (tunedHlsInstances) tunedHlsInstances.add(hls);
          cfg.startFragPrefetch = true;
          cfg.lowLatencyMode = false;
          cfg.backBufferLength = 25;
          cfg.fragLoadingRetryDelay = 300;
          cfg.fragLoadingMaxRetry = 6;
          cfg.fragLoadingMaxRetryTimeout = 8000;
          cfg.manifestLoadingRetryDelay = 350;
          cfg.levelLoadingRetryDelay = 350;
          cfg.nudgeMaxRetry = 8;
          cfg.abrEwmaDefaultEstimate = Math.max(Number(cfg.abrEwmaDefaultEstimate) || 500000, 4500000);
          cfg.abrBandWidthUpFactor = 0.85;
          cfg.abrEwmaFastVoD = 2.0;
          cfg.abrEwmaSlowVoD = 5.0;
          if (cfg.fragLoadPolicy && cfg.fragLoadPolicy.default) {
            var fp = cfg.fragLoadPolicy.default;
            if (fp.errorRetry) {
              fp.errorRetry.retryDelayMs = 300;
              fp.errorRetry.maxNumRetry = Math.max(Number(fp.errorRetry.maxNumRetry) || 6, 6);
            }
            if (fp.timeoutRetry) {
              fp.timeoutRetry.retryDelayMs = 300;
              fp.timeoutRetry.maxNumRetry = Math.max(Number(fp.timeoutRetry.maxNumRetry) || 6, 6);
            }
          }
          if (preloadHoldMode) {
            // Keep preloaded Episode N+1 lightweight (~6s) so it never steals active bandwidth!
            cfg.maxBufferLength = 6;
            cfg.maxMaxBufferLength = 10;
          } else {
            // Deep VOD cushion (55-120s) absorbs offshore proxy hiccups without stalling!
            cfg.maxBufferLength = Math.max(Number(cfg.maxBufferLength) || 30, 55);
            cfg.maxMaxBufferLength = Math.max(Number(cfg.maxMaxBufferLength) || 60, 120);
            cfg.maxBufferSize = Math.max(Number(cfg.maxBufferSize) || 60000000, 90000000);
          }
        }
        // Fast-Start ABR seamless ramp: once first 720p frame renders in Auto mode, nudge next
        // segment smoothly up to 1080p WITHOUT flushing segment #0 and while keeping ABR active!
        if (!preloadHoldMode && desiredQualityHeight === 0 && !hls.__saveroFastRampDone
            && v && (v.videoHeight || 0) > 0 && (v.currentTime || 0) >= 0.12
            && hls.autoLevelEnabled !== false && Array.isArray(hls.levels) && hls.levels.length > 1) {
          var capH = preferredMaxHeight > 0 ? preferredMaxHeight : 1080;
          var bestHighIdx = -1;
          var bestHighH = 0;
          var bestHighBw = 0;
          for (var li = 0; li < hls.levels.length; li++) {
            var lv = hls.levels[li];
            var lh = Number(lv && lv.height) || 0;
            var lbw = Number(lv && lv.bitrate) || 0;
            if (lh > 0 && lh <= capH && (lh > bestHighH || (lh === bestHighH && lbw > bestHighBw))) {
              bestHighH = lh;
              bestHighBw = lbw;
              bestHighIdx = li;
            }
          }
          hls.__saveroFastRampDone = true;
          if (bestHighIdx >= 0 && bestHighH > (v.videoHeight || 0) + 120 && 'nextLoadLevel' in hls) {
            try { hls.nextLoadLevel = bestHighIdx; } catch (e) {}
          }
        }
      }
    } catch (e) {}
  }

  function maybeReportCapturedHls(url, body) {
    try {
      var u = String(url || '').trim();
      if (!u || seenHlsUrls[u]) return;
      var absUrl = u;
      try { absUrl = new URL(u, location.href).href; } catch (e) {}
      if (seenHlsUrls[absUrl]) return;
      var txt = typeof body === 'string' ? body.trim() : '';
      if (txt && txt.indexOf('#EXTM3U') === -1) return;
      seenHlsUrls[u] = 1;
      seenHlsUrls[absUrl] = 1;
      var payloadHls = {
        url: absUrl.slice(0, 600),
        origin: location.origin || '',
        referer: location.href || '',
        body: txt ? txt.slice(0, 260000) : ''
      };
      var prevMaster = lastCapturedHlsPayload && typeof lastCapturedHlsPayload.body === 'string'
        && lastCapturedHlsPayload.body.indexOf('#EXT-X-STREAM-INF') !== -1;
      var nextMaster = txt.indexOf('#EXT-X-STREAM-INF') !== -1;
      if (!prevMaster || nextMaster) {
        lastCapturedHlsPayload = payloadHls;
      }
      window.top.postMessage({
        __saveroBridge: true,
        capturedHls: payloadHls
      }, '*');
    } catch (e) {}
  }

  function looksLikeHlsUrl(url) {
    var u = String(url || '').toLowerCase();
    if (!u || u.indexOf('thumb') !== -1 || u.indexOf('sprite') !== -1) return false;
    return u.indexOf('.m3u8') !== -1 || u.indexOf('master.txt') !== -1 || u.indexOf('playlist.m3u') !== -1 || u.indexOf('.mpd') !== -1;
  }

  // Passive VTT/SRT subtitle response interceptor + live TextTrack.cues extractor
  // (captures full provider subtitle timeline for instant alass alignment AND lets Groq Whisper
  // shift even built-in VidFast subtitles!)
  function maybeReportCapturedSubtitle(url, text) {
    try {
      if (!text || text.length < 40 || text.indexOf('-->') === -1) return;
      if (text.indexOf('#xywh=') !== -1) return; // Ignore scrubbing thumbnail sprite VTTs
      var u = String(url || '');
      if (seenSubUrls[u] === text.length) return;
      seenSubUrls[u] = text.length;
      var payloadSub = { url: u.slice(0, 260), text: text.slice(0, 650000) };
      lastCapturedSubPayload = payloadSub;
      window.top.postMessage({
        __saveroBridge: true,
        capturedSub: payloadSub
      }, '*');
    } catch (e) {}
  }

  function looksLikeSubUrl(url) {
    var u = String(url || '').toLowerCase();
    if (!u || u.indexOf('thumb') !== -1 || u.indexOf('sprite') !== -1 || u.indexOf('bif') !== -1) {
      return false;
    }
    if (u.indexOf('/wyzie?') !== -1) return false; // Track list JSON, not VTT body
    return u.indexOf('.vtt') !== -1 || u.indexOf('.srt') !== -1
      || u.indexOf('/wyzie/') !== -1 || u.indexOf('subtitle') !== -1
      || u.indexOf('opensubtitles') !== -1 || u.indexOf('sub.') !== -1;
  }

  function fmtVttTs(sec) {
    var s = Math.max(0, Number(sec) || 0);
    var h = Math.floor(s / 3600);
    var m = Math.floor((s % 3600) / 60);
    var rem = s - h * 3600 - m * 60;
    var hh = (h < 10 ? '0' : '') + h;
    var mm = (m < 10 ? '0' : '') + m;
    var ss = (rem < 10 ? '0' : '') + rem.toFixed(3);
    return hh + ':' + mm + ':' + ss;
  }

  function extractActiveTrackCues(v) {
    try {
      if (!v || !v.textTracks) return false;
      var tt = v.textTracks;
      var active = null;
      for (var i = 0; i < tt.length; i++) {
        if (tt[i].mode === 'showing') { active = tt[i]; break; }
      }
      if (!active) {
        for (var j = 0; j < tt.length; j++) {
          if (tt[j].mode === 'hidden' && tt[j].cues && tt[j].cues.length >= 10) {
            active = tt[j];
            break;
          }
        }
      }
      if (!active || !active.cues || active.cues.length < 10) return false;
      var lines = ['WEBVTT', ''];
      for (var k = 0; k < active.cues.length; k++) {
        var c = active.cues[k];
        var txt = String(c.text || '').trim();
        if (!txt || c.endTime <= c.startTime) continue;
        lines.push(fmtVttTs(c.startTime) + ' --> ' + fmtVttTs(c.endTime));
        lines.push(txt);
        lines.push('');
      }
      if (lines.length > 30) {
        var vtt = lines.join('\n');
        var tag = 'texttrack://' + (active.language || active.label || 'active');
        maybeReportCapturedSubtitle(tag, vtt);
        return true;
      }
    } catch (e) {}
    return false;
  }

  try {
    if (typeof window.fetch === 'function' && !window.__saveroFetchHooked) {
      window.__saveroFetchHooked = true;
      var origFetch = window.fetch;
      window.__saveroOrigFetch = origFetch;
      window.fetch = function(input, init) {
        var reqUrl = typeof input === 'string' ? input : (input && input.url ? input.url : '');
        var reqMethod = (init && init.method ? String(init.method) : (input && input.method ? String(input.method) : 'GET')).toUpperCase();
        var absReqUrl = reqUrl;
        try { if (reqUrl) absReqUrl = new URL(reqUrl, location.href).href; } catch (e) {}

        // Tier 3 Parallel Rust Prefetcher acceleration for registered HLS media segments (with 0-retry fallback!)
        if (reqMethod === 'GET' && absReqUrl && !hlsProxyDisabledGlobally && saveroLocalPort) {
          var segEntry = hlsSegLookup[absReqUrl];
          var canProxyFetch = !!(segEntry && segEntry.session && segEntry.session.sid
            && segEntry.session.verified && !segEntry.session.failed && !segEntry.session.skipProxy);
          if (canProxyFetch && init && init.credentials === 'include') canProxyFetch = false;
          if (canProxyFetch && init && init.headers) {
            try {
              var hdrs = new Headers(init.headers);
              if (hdrs.has('range') || hdrs.has('authorization')) canProxyFetch = false;
            } catch (e) {}
          }
          if (canProxyFetch) {
            var selfFetch = this;
            var origFetchArgs = arguments;
            var pUrl = 'http://127.0.0.1:' + saveroLocalPort + '/hls/seg?sid=' + segEntry.session.sid + '&idx=' + segEntry.idx;
            var pInit = (init && init.signal) ? { signal: init.signal } : undefined;
            return origFetch.call(window, pUrl, pInit).then(function(pRes) {
              if (pRes && pRes.ok) return pRes;
              if (pRes && pRes.headers && pRes.headers.get('X-Savero-Fallback') === '1') {
                segEntry.session.failed = true;
              } else {
                segEntry.session.errCount = (segEntry.session.errCount || 0) + 1;
                if (segEntry.session.errCount >= 2) segEntry.session.failed = true;
              }
              return origFetch.apply(selfFetch, origFetchArgs);
            }).catch(function(err) {
              if (err && err.name === 'AbortError') throw err;
              segEntry.session.errCount = (segEntry.session.errCount || 0) + 1;
              if (segEntry.session.errCount >= 2) segEntry.session.failed = true;
              return origFetch.apply(selfFetch, origFetchArgs);
            });
          }
        }

        var p = origFetch.apply(this, arguments);
        var urlLooksSub = looksLikeSubUrl(reqUrl);
        var urlLooksHls = looksLikeHlsUrl(reqUrl);
        if (urlLooksSub || urlLooksHls) {
          return p.then(function(res) {
            try {
              if (!res || !res.ok) return res;
              if (urlLooksHls) {
                return res.clone().text().then(function(txt) {
                  var finalHlsUrl = res.url || reqUrl;
                  if (txt) extractManifestQualityHeights(txt);
                  if (txt && txt.trim().indexOf('#EXTM3U') === 0) {
                    ensurePreconnect(finalHlsUrl);
                    maybeReportCapturedHls(finalHlsUrl, txt);
                    if (txt.indexOf('#EXTINF:') !== -1) {
                      ingestMediaPlaylistForPrefetch(finalHlsUrl, txt);
                    }
                    var opt = optimizeMasterM3u8(txt, preferredMaxHeight, desiredQualityHeight, finalHlsUrl);
                    if (opt) {
                      return new Response(opt, {
                        status: res.status,
                        statusText: res.statusText,
                        headers: res.headers
                      });
                    }
                  }
                  return res;
                }).catch(function() { return res; });
              }
              res.clone().text().then(function(txt) {
                if (txt && txt.trim().indexOf('#EXTM3U') === 0) {
                  var finalUrl2 = res.url || reqUrl;
                  ensurePreconnect(finalUrl2);
                  maybeReportCapturedHls(finalUrl2, txt);
                  if (txt.indexOf('#EXTINF:') !== -1) {
                    ingestMediaPlaylistForPrefetch(finalUrl2, txt);
                  }
                } else {
                  ensurePreconnect(res.url || reqUrl);
                  maybeReportCapturedSubtitle(reqUrl, txt);
                }
              }).catch(function(){});
            } catch (e) {}
            return res;
          });
        }
        return p.then(function(res) {
          try {
            if (!res || !res.ok || !res.headers) return res;
            var ct = String(res.headers.get('content-type') || '').toLowerCase();
            if (ct.indexOf('mpegurl') !== -1) {
              res.clone().text().then(function(txt) {
                if (txt && txt.trim().indexOf('#EXTM3U') === 0) {
                  var hUrl = res.url || reqUrl;
                  ensurePreconnect(hUrl);
                  extractManifestQualityHeights(txt);
                  maybeReportCapturedHls(hUrl, txt);
                  if (txt.indexOf('#EXTINF:') !== -1) {
                    ingestMediaPlaylistForPrefetch(hUrl, txt);
                  }
                }
              }).catch(function(){});
            } else if (ct.indexOf('text/vtt') !== -1 || ct.indexOf('subrip') !== -1) {
              res.clone().text().then(function(txt) {
                ensurePreconnect(res.url || reqUrl);
                maybeReportCapturedSubtitle(res.url || reqUrl, txt);
              }).catch(function(){});
            }
          } catch (e) {}
          return res;
        });
      };
    }
    if (window.XMLHttpRequest && !window.__saveroXhrHooked) {
      window.__saveroXhrHooked = true;
      var origOpen = XMLHttpRequest.prototype.open;
      var origSend = XMLHttpRequest.prototype.send;
      var origSetHeader = XMLHttpRequest.prototype.setRequestHeader;
      var origAbort = XMLHttpRequest.prototype.abort;
      XMLHttpRequest.prototype.open = function(m, u) {
        this.__saveroMethod = String(m || 'GET').toUpperCase();
        this.__saveroUrl = String(u || '');
        this.__saveroHasSensitiveHeader = false;
        this.__saveroAborted = false;
        this.__saveroProxiedSess = null;
        return origOpen.apply(this, arguments);
      };
      XMLHttpRequest.prototype.setRequestHeader = function(name, value) {
        try {
          var low = String(name || '').toLowerCase();
          if (low === 'range' || low === 'authorization' || low.indexOf('x-') === 0) {
            this.__saveroHasSensitiveHeader = true;
          }
        } catch (e) {}
        return origSetHeader.apply(this, arguments);
      };
      XMLHttpRequest.prototype.abort = function() {
        this.__saveroAborted = true;
        return origAbort.apply(this, arguments);
      };
      XMLHttpRequest.prototype.send = function() {
        var xhr = this;
        // Tier 3 Parallel Rust Prefetcher acceleration for hls.js XhrLoader segments!
        // Strictly skips cookies (`withCredentials`), `Range`/`Authorization` headers, and unverified sessions.
        if (xhr.__saveroMethod === 'GET' && !xhr.__saveroHasSensitiveHeader && !xhr.withCredentials
            && !hlsProxyDisabledGlobally && saveroLocalPort && xhr.__saveroUrl) {
          try {
            var absXhrUrl = new URL(xhr.__saveroUrl, location.href).href;
            var segX = hlsSegLookup[absXhrUrl];
            if (segX && segX.session && segX.session.sid && segX.session.verified
                && !segX.session.failed && !segX.session.skipProxy) {
              var savedRt = xhr.responseType;
              var savedTm = xhr.timeout;
              var proxyXhrUrl = 'http://127.0.0.1:' + saveroLocalPort + '/hls/seg?sid=' + segX.session.sid + '&idx=' + segX.idx;
              origOpen.call(xhr, 'GET', proxyXhrUrl, true);
              if (savedRt) { try { xhr.responseType = savedRt; } catch (e) {} }
              if (savedTm) { try { xhr.timeout = savedTm; } catch (e) {} }
              xhr.__saveroProxiedSess = segX.session;
              xhr.addEventListener('loadend', function() {
                try {
                  if (xhr.__saveroAborted || !xhr.__saveroProxiedSess) return;
                  if (xhr.status >= 400 || xhr.status === 0) {
                    var fb = '';
                    try { fb = xhr.getResponseHeader('X-Savero-Fallback') || ''; } catch (e) {}
                    xhr.__saveroProxiedSess.errCount = (xhr.__saveroProxiedSess.errCount || 0) + 1;
                    if (fb === '1' || xhr.__saveroProxiedSess.errCount >= 2) {
                      xhr.__saveroProxiedSess.failed = true;
                    }
                  }
                } catch (e) {}
              }, { once: true });
              return origSend.apply(this, arguments);
            }
          } catch (e) {}
        }

        var xhrUrlLooksHls = looksLikeHlsUrl(xhr.__saveroUrl);
        var xhrUrlLooksSub = looksLikeSubUrl(xhr.__saveroUrl);
        xhr.addEventListener('readystatechange', function() {
          try {
            if (xhr.readyState !== 4 || xhr.status < 200 || xhr.status >= 300) return;
            if (xhr.responseType && xhr.responseType !== '' && xhr.responseType !== 'text') return;
            var ct = '';
            try { ct = String(xhr.getResponseHeader('content-type') || '').toLowerCase(); } catch (e) {}
            var isHlsCt = ct.indexOf('mpegurl') !== -1;
            var isSubCt = ct.indexOf('text/vtt') !== -1 || ct.indexOf('subrip') !== -1;
            if (!xhrUrlLooksHls && !xhrUrlLooksSub && !isHlsCt && !isSubCt) return;
            var rawTxt = xhr.responseText;
            if (typeof rawTxt !== 'string') return;
            if (xhrUrlLooksHls || isHlsCt || rawTxt.trim().indexOf('#EXTM3U') === 0 || rawTxt.indexOf('<MPD') !== -1) {
              extractManifestQualityHeights(rawTxt);
              if (rawTxt.trim().indexOf('#EXTM3U') === 0) {
                var finalXhrHls = xhr.responseURL || xhr.__saveroUrl;
                ensurePreconnect(finalXhrHls);
                maybeReportCapturedHls(finalXhrHls, rawTxt);
                if (rawTxt.indexOf('#EXTINF:') !== -1) {
                  ingestMediaPlaylistForPrefetch(finalXhrHls, rawTxt);
                }
                var optX = optimizeMasterM3u8(rawTxt, preferredMaxHeight, desiredQualityHeight, finalXhrHls);
                if (optX && !xhr.__saveroM3u8Patched) {
                  xhr.__saveroM3u8Patched = true;
                  try {
                    Object.defineProperty(xhr, 'responseText', { configurable: true, get: function() { return optX; } });
                    Object.defineProperty(xhr, 'response', { configurable: true, get: function() { return optX; } });
                  } catch (e) {}
                }
              }
            } else {
              ensurePreconnect(xhr.responseURL || xhr.__saveroUrl);
              maybeReportCapturedSubtitle(xhr.responseURL || xhr.__saveroUrl, rawTxt);
            }
          } catch (e) {}
        });
        return origSend.apply(this, arguments);
      };
    }
  } catch (e) {}

  function scanExistingSubResources() {
    try {
      var entries = performance.getEntriesByType ? performance.getEntriesByType('resource') : [];
      // 1. Capture HLS master/media `.m3u8` URL immediately for silent background audio extraction
      if (!Object.keys(seenHlsUrls).length) {
        for (var h = 0; h < entries.length; h++) {
          var hu = entries[h].name || '';
          if (looksLikeHlsUrl(hu)) {
            maybeReportCapturedHls(hu, '');
            break;
          }
        }
      }
      // 2. Capture full subtitle VTT/SRT timeline
      if (attachedVideo && extractActiveTrackCues(attachedVideo)) return;
      var fetched = 0;
      for (var i = entries.length - 1; i >= 0 && fetched < 4; i--) {
        var u = entries[i].name || '';
        if (looksLikeSubUrl(u) && !seenSubUrls[u]) {
          seenSubUrls[u] = 1;
          fetched++;
          (function(targetUrl) {
            fetch(targetUrl).then(function(r) { return r.ok ? r.text() : ''; }).then(function(t) {
              if (t) maybeReportCapturedSubtitle(targetUrl, t);
            }).catch(function(){});
          })(u);
        }
      }
    } catch (e) {}
  }

  function ensureStyle() {
    if (document.getElementById('savero-pro-bridge-css')) return;
    var st = document.createElement('style');
    st.id = 'savero-pro-bridge-css';
    st.textContent = [
      'html.savero-pro-hud, html.savero-pro-hud body { overflow: hidden !important; background: #000 !important; }',
      'html.savero-pro-hud video::-webkit-media-controls, html.savero-pro-hud video::-webkit-media-controls-enclosure { display: none !important; opacity: 0 !important; }',
      // CRITICAL: VidFast nests `.vf-subtitles` INSIDE `.vf-controls`!
      // Use `visibility: hidden` (NEVER `opacity: 0`) on container wrappers so descendant `.vf-subtitles`
      // overrides cleanly with `visibility: visible !important` while all VidFast chrome stays 100% invisible!
      'html.savero-pro-hud .vf-controls:not(:has(video)), html.savero-pro-hud .vf-controls-container:not(:has(video)) {',
      '  visibility: hidden !important; pointer-events: none !important; background: transparent !important;',
      '}',
      'html.savero-pro-hud .vf-bottom-controls, html.savero-pro-hud .vf-top-controls, html.savero-pro-hud .vf-header, html.savero-pro-hud .vf-title,',
      'html.savero-pro-hud .vf-server-button, html.savero-pro-hud .vf-server-selector, html.savero-pro-hud .vf-server-menu, html.savero-pro-hud .vf-server-list, html.savero-pro-hud .vf-play-button,',
      'html.savero-pro-hud .vf-progress-bar, html.savero-pro-hud .vf-overlay-play, html.savero-pro-hud .vf-settings-button,',
      'html.savero-pro-hud .vf-subtitles-button, html.savero-pro-hud .vf-button, html.savero-pro-hud .vf-loading, html.savero-pro-hud .vf-loader, html.savero-pro-hud .vf-watermark, html.savero-pro-hud .vf-logo,',
      'html.savero-pro-hud [class*="skip-intro" i]:not(:has(video)), html.savero-pro-hud [class*="skipintro" i]:not(:has(video)), html.savero-pro-hud [class*="skip_intro" i]:not(:has(video)), html.savero-pro-hud [class*="skip-outro" i]:not(:has(video)), html.savero-pro-hud [class*="skip-button" i]:not(:has(video)),',
      // VidCore (`vidcore.to`) player chrome & bottom bar / clock / pills / server scrim
      'html.savero-pro-hud .vc-bottom, html.savero-pro-hud .vc-controls, html.savero-pro-hud .vc-bar, html.savero-pro-hud .vc-top, html.savero-pro-hud .vc-header,',
      'html.savero-pro-hud .vc-seek-pair, html.savero-pro-hud .vc-clock, html.savero-pro-hud .vc-utilities, html.savero-pro-hud .vc-scrim, html.savero-pro-hud .vc-servers,',
      'html.savero-pro-hud .vc-progress, html.savero-pro-hud .vc-title, html.savero-pro-hud .vc-spinner, html.savero-pro-hud .ui-caption-head, html.savero-pro-hud .ui-caption-foot,',
      // MultiEmbed (`streamingnow.mov`) purple SERVERS button, loader & in-page VAST / Skip Ad overlays
      'html.savero-pro-hud .sources-toggle-header-container, html.savero-pro-hud .sources-toggle, html.savero-pro-hud .sources-toggle-2, html.savero-pro-hud .sources-toggle-3,',
      'html.savero-pro-hud .js-sourcelist-toggle-3, html.savero-pro-hud .sources-list, html.savero-pro-hud .main-loader, html.savero-pro-hud .loader-holder, html.savero-pro-hud .loading-text,',
      'html.savero-pro-hud [class*="vast" i]:not(:has(video)):not(:has(iframe)), html.savero-pro-hud [class*="preroll" i]:not(:has(video)):not(:has(iframe)), html.savero-pro-hud [class*="skip-ad" i]:not(:has(video)), html.savero-pro-hud [class*="skip_ad" i]:not(:has(video)),',
      'html.savero-pro-hud [id*="skip-ad" i]:not(:has(video)), html.savero-pro-hud [id*="ad-overlay" i]:not(:has(video)):not(:has(iframe)), html.savero-pro-hud [class*="ad-overlay" i]:not(:has(video)):not(:has(iframe)),',
      // VidSrc.sh / VidSrc.mov / 2Embed (`vidsrc.buzz`) chrome + invisible fullscreen click-hijack <a>
      'html.savero-pro-hud #vs-title, html.savero-pro-hud #bigback, html.savero-pro-hud #bigplay, html.savero-pro-hud #bigfwd,',
      'html.savero-pro-hud #bPlay, html.savero-pro-hud #bBack, html.savero-pro-hud #bFwd, html.savero-pro-hud #bMute, html.savero-pro-hud #bLang,',
      'html.savero-pro-hud #bSubs, html.savero-pro-hud #bPip, html.savero-pro-hud #bCast, html.savero-pro-hud #bFs, html.savero-pro-hud #bSet, html.savero-pro-hud #bShare, html.savero-pro-hud #rgo,',
      'html.savero-pro-hud a[id^="lk"], html.savero-wrapper-quiet a[id^="lk"],',
      // VidLink (`vidlink.pro`) Vidstack / custom React control bars
      'html.savero-pro-hud [class*="video-layout_controls"]:not(:has(video)), html.savero-pro-hud .vds-buffering-indicator,',
      'html.savero-pro-hud [class*="MuiPopover"], html.savero-pro-hud [class*="MuiMenu"], html.savero-pro-hud [class*="server-list" i], html.savero-pro-hud [class*="server-menu" i], html.savero-pro-hud [class*="ServerSelector" i], html.savero-pro-hud [role="menu"], html.savero-pro-hud [role="listbox"],',
      'html.savero-pro-hud .art-bottom, html.savero-pro-hud .art-controls, html.savero-pro-hud .art-mask, html.savero-pro-hud .art-layer-top, html.savero-pro-hud .art-loading, html.savero-pro-hud .art-state,',
      'html.savero-pro-hud .jw-controls:not(:has(video)), html.savero-pro-hud .jw-controls-backdrop:not(:has(video)), html.savero-pro-hud .jw-display:not(:has(video)), html.savero-pro-hud .jw-title, html.savero-pro-hud .jw-logo,',
      'html.savero-pro-hud .vjs-control-bar, html.savero-pro-hud .vjs-big-play-button, html.savero-pro-hud .vjs-loading-spinner, html.savero-pro-hud .vjs-title-bar,',
      'html.savero-pro-hud .plyr__controls, html.savero-pro-hud .plyr__control--overlaid,',
      'html.savero-pro-hud .cinematic-pill, html.savero-pro-hud .cinematic-play-button, html.savero-pro-hud .wrapper-theme-control,',
      'html.savero-pro-hud .emb-btn, html.savero-pro-hud [class*="vds-controls"]:not(:has(video)), html.savero-pro-hud [class*="vds-buffering"], html.savero-pro-hud media-controls:not(:has(video)),',
      'html.savero-pro-hud [data-savero-hidden-ui="1"]:not(:has(video)):not(:has(iframe)) {',
      '  opacity: 0 !important; visibility: hidden !important; pointer-events: none !important;',
      '}',
      // ABSOLUTE ANTI-BLACKSCREEN IMMUNITY: Guarantee <video> and EVERY ancestor of <video> / <iframe>
      // stay 100% visible & undimmed so Chromium NEVER suspends video decoding or blacks out any provider!
      // Split <video> so Fase 2 Picture filters apply cleanly via `--savero-video-filter` (strictly `none` when neutral for MPO!).
      'html.savero-pro-hud :has(> video), html.savero-pro-hud :has(video), html.savero-pro-hud :has(iframe) {',
      '  opacity: 1 !important; visibility: visible !important; filter: none !important;',
      '}',
      'html.savero-pro-hud video {',
      '  opacity: 1 !important; visibility: visible !important; filter: var(--savero-video-filter, none) !important;',
      '  transform-origin: center center !important; transition: transform 260ms cubic-bezier(0.22, 1, 0.36, 1) !important;',
      '}',
      'html.savero-wrapper-quiet header, html.savero-wrapper-quiet .emb-btn, html.savero-wrapper-quiet [class*="emb-"],',
      'html.savero-wrapper-quiet .sources-toggle-header-container, html.savero-wrapper-quiet .sources-toggle, html.savero-wrapper-quiet .sources-toggle-2, html.savero-wrapper-quiet .sources-toggle-3,',
      'html.savero-wrapper-quiet .js-sourcelist-toggle-3, html.savero-wrapper-quiet .sources-list, html.savero-wrapper-quiet .main-loader, html.savero-wrapper-quiet #vs-title,',
      'html.savero-wrapper-quiet [class*="vast" i], html.savero-wrapper-quiet [class*="skip-ad" i], html.savero-wrapper-quiet [class*="skip_ad" i],',
      'html.savero-wrapper-quiet [data-savero-hidden-ui="1"] {',
      '  opacity: 0 !important; visibility: hidden !important; pointer-events: none !important;',
      '}',
      // Authentic Netflix Web Player + Indonesian Timed Text Style Guide Subtitle Styling:
      // Netflix Sans / Helvetica Neue / Arial Bold, pure #FFFFFF, 0% transparent window,
      // soft ambient black Drop Shadow (ZERO cartoon outline stroke!), 8.2% bottom title-safe zone,
      // 2.50vw relative 16:9 sizing & balanced max-42ch lines!
      'html.savero-pro-hud:not(.savero-ext-sub-active) .vf-subtitles,',
      'html.savero-pro-hud:not(.savero-ext-sub-active) .vf-subtitles *,',
      'html.savero-pro-hud:not(.savero-ext-sub-active) .vc-cue,',
      'html.savero-pro-hud:not(.savero-ext-sub-active) .vc-captions,',
      'html.savero-pro-hud:not(.savero-ext-sub-active) .vc-captions *,',
      'html.savero-pro-hud:not(.savero-ext-sub-active) .vds-captions,',
      'html.savero-pro-hud:not(.savero-ext-sub-active) .vds-captions *,',
      'html.savero-pro-hud:not(.savero-ext-sub-active) [data-part="cue"],',
      'html.savero-pro-hud:not(.savero-ext-sub-active) .jw-captions,',
      'html.savero-pro-hud:not(.savero-ext-sub-active) .jw-captions *,',
      'html.savero-pro-hud:not(.savero-ext-sub-active) .vjs-text-track-display,',
      'html.savero-pro-hud:not(.savero-ext-sub-active) .art-subtitle,',
      'html.savero-pro-hud:not(.savero-ext-sub-active) [class*="subtitle" i]:not(button):not([role="button"]):not([class*="button" i]):not([class*="menu" i]):not([class*="panel" i]),',
      'html.savero-pro-hud:not(.savero-ext-sub-active) [class*="caption" i]:not(button):not([role="button"]):not([class*="button" i]):not([class*="menu" i]):not([class*="panel" i]) {',
      '  opacity: 1 !important; visibility: visible !important;',
      '  font-family: var(--savero-sub-font, "Netflix Sans", "Helvetica Neue", Helvetica, Arial, "Noto Sans", sans-serif) !important;',
      '  font-size: var(--savero-sub-size, clamp(16px, 2.50vw, 46px)) !important;',
      '  font-weight: 700 !important; letter-spacing: 0.004em !important; line-height: 1.32 !important;',
      '  -webkit-font-smoothing: antialiased !important;',
      '  color: var(--savero-sub-color, #FFFFFF) !important;',
      '  text-shadow: var(--savero-sub-shadow, 0 0 7px rgba(0,0,0,0.92), 0 2px 4px rgba(0,0,0,0.95), 0 1px 2px rgba(0,0,0,0.98), 0 0 12px rgba(0,0,0,0.50)) !important;',
      '  -webkit-text-stroke: var(--savero-sub-stroke, 0px transparent) !important;',
      '  paint-order: stroke fill !important;',
      '  box-shadow: none !important; text-wrap: balance !important;',
      '  transition: transform 280ms cubic-bezier(0.22, 1, 0.36, 1) !important;',
      '}',
      'html.savero-pro-hud:not(.savero-ext-sub-active) .vf-subtitles,',
      'html.savero-pro-hud:not(.savero-ext-sub-active) .vc-captions,',
      'html.savero-pro-hud:not(.savero-ext-sub-active) .vds-captions,',
      'html.savero-pro-hud:not(.savero-ext-sub-active) .jw-captions,',
      'html.savero-pro-hud:not(.savero-ext-sub-active) .art-subtitle {',
      '  background: var(--savero-sub-bg, transparent) !important;',
      '  background-color: var(--savero-sub-bg, transparent) !important;',
      '  padding: var(--savero-sub-pad, 0) !important; border-radius: var(--savero-sub-radius, 0) !important;',
      '  max-width: min(74%, 42ch) !important; margin-left: auto !important; margin-right: auto !important;',
      '  bottom: var(--savero-sub-bottom, 8.2%) !important;',
      '}',
      'html.savero-pro-hud:not(.savero-ext-sub-active) .vf-subtitles *,',
      'html.savero-pro-hud:not(.savero-ext-sub-active) .vc-captions *,',
      'html.savero-pro-hud:not(.savero-ext-sub-active) .vds-captions *,',
      'html.savero-pro-hud:not(.savero-ext-sub-active) [data-part="cue"],',
      'html.savero-pro-hud:not(.savero-ext-sub-active) .jw-captions * {',
      '  background: transparent !important; background-color: transparent !important; padding: 0 !important;',
      '}',
      'html.savero-pro-hud:not(.savero-ext-sub-active) .vf-subtitles i,',
      'html.savero-pro-hud:not(.savero-ext-sub-active) .vf-subtitles em {',
      '  font-style: italic !important;',
      '}',
      'html.savero-pro-hud.savero-hud-up:not(.savero-ext-sub-active) .vf-subtitles,',
      'html.savero-pro-hud.savero-hud-up:not(.savero-ext-sub-active) .vc-captions,',
      'html.savero-pro-hud.savero-hud-up:not(.savero-ext-sub-active) .vds-captions,',
      'html.savero-pro-hud.savero-hud-up:not(.savero-ext-sub-active) .jw-captions,',
      'html.savero-pro-hud.savero-hud-up:not(.savero-ext-sub-active) .vjs-text-track-display,',
      'html.savero-pro-hud.savero-hud-up:not(.savero-ext-sub-active) .art-subtitle,',
      'html.savero-pro-hud.savero-hud-up:not(.savero-ext-sub-active) [class*="subtitle" i]:not(button):not([role="button"]):not([class*="button" i]):not([class*="menu" i]):not([class*="panel" i]),',
      'html.savero-pro-hud.savero-hud-up:not(.savero-ext-sub-active) [class*="caption" i]:not(button):not([role="button"]):not([class*="button" i]):not([class*="menu" i]):not([class*="panel" i]) {',
      '  transform: translate3d(0, -62px, 0) !important;',
      '}',
      // TOTAL ZERO DOUBLE-SUBTITLE SUPPRESSION: when our external/stitched subtitle overlay is active,
      // hide EVERY provider subtitle layer across VidFast, VidCore, VidLink/Vidstack, JW, VJS, Art, Plyr,
      // Tailwind cue overlays, and HTML5 `video::cue` (strictly preserving `<video>`/`<iframe>` ancestors!).
      'html.savero-ext-sub-active video::cue,',
      'html.savero-pro-hud.savero-ext-sub-active video::cue {',
      '  opacity: 0 !important; color: transparent !important; text-shadow: none !important;',
      '  -webkit-text-stroke: 0 transparent !important; background: transparent !important;',
      '  background-color: transparent !important; visibility: hidden !important;',
      '}',
      'html.savero-ext-sub-active .vf-subtitles, html.savero-ext-sub-active .vf-subtitles *,',
      'html.savero-ext-sub-active .vc-cue, html.savero-ext-sub-active .vc-cue *,',
      'html.savero-ext-sub-active .vc-captions, html.savero-ext-sub-active .vc-captions *,',
      'html.savero-ext-sub-active .vc-subtitle, html.savero-ext-sub-active .vc-subtitle *,',
      'html.savero-ext-sub-active .vc-sub, html.savero-ext-sub-active .vc-sub *,',
      'html.savero-ext-sub-active .ui-caption, html.savero-ext-sub-active .ui-caption *,',
      'html.savero-ext-sub-active .ui-caption-cue, html.savero-ext-sub-active .ui-caption-box,',
      'html.savero-ext-sub-active .jw-captions, html.savero-ext-sub-active .jw-captions *,',
      'html.savero-ext-sub-active .vjs-text-track-display, html.savero-ext-sub-active .vjs-text-track-display *,',
      'html.savero-ext-sub-active .art-subtitle, html.savero-ext-sub-active .art-subtitle *,',
      'html.savero-ext-sub-active .plyr__captions, html.savero-ext-sub-active .plyr__captions *,',
      'html.savero-ext-sub-active .vds-captions, html.savero-ext-sub-active .vds-captions *,',
      'html.savero-ext-sub-active media-captions, html.savero-ext-sub-active media-captions *,',
      'html.savero-ext-sub-active [data-media-captions], html.savero-ext-sub-active [data-part="captions"],',
      'html.savero-ext-sub-active [data-part="cue-display"], html.savero-ext-sub-active [data-part="cue"],',
      'html.savero-ext-sub-active [data-savero-hidden-sub="1"]:not(:has(video)):not(:has(iframe)),',
      'html.savero-ext-sub-active [class*="subtitle" i]:not(button):not([role="button"]):not([class*="button" i]):not([class*="menu" i]):not([class*="panel" i]):not(:has(video)):not(:has(iframe)),',
      'html.savero-ext-sub-active [class*="caption" i]:not(button):not([role="button"]):not([class*="button" i]):not([class*="menu" i]):not([class*="panel" i]):not(:has(video)):not(:has(iframe)),',
      'html.savero-ext-sub-active [class*="cue" i]:not(button):not([role="button"]):not([class*="button" i]):not([class*="menu" i]):not([class*="panel" i]):not(:has(video)):not(:has(iframe)) {',
      '  display: none !important; opacity: 0 !important; visibility: hidden !important; pointer-events: none !important;',
      '}'
    ].join('\n');
    (document.head || document.documentElement).appendChild(st);
  }

  function isSubNode(el) {
    if (!el || !el.tagName) return false;
    var tag = el.tagName.toUpperCase();
    if (tag === 'BUTTON') return false;
    var cls = typeof el.className === 'string' ? el.className.toLowerCase() : '';
    if (cls.indexOf('button') !== -1 || cls.indexOf('btn') !== -1 || cls.indexOf('menu') !== -1 || cls.indexOf('popover') !== -1) {
      return false;
    }
    var id = (el.id || '').toLowerCase();
    return cls.indexOf('vf-subtitles') !== -1 || cls.indexOf('jw-captions') !== -1 || cls.indexOf('vjs-text-track') !== -1
      || cls.indexOf('art-subtitle') !== -1 || cls.indexOf('subtitle') !== -1 || cls.indexOf('caption') !== -1
      || id.indexOf('subtitle') !== -1 || id.indexOf('caption') !== -1;
  }

  function tagProviderChrome(force) {
    if (nativeChromeForced) return;
    var now = Date.now();
    if (!force && (now - lastTagMs) < 900) return;
    lastTagMs = now;
    try {
      var vh = window.innerHeight || 600;
      var btns = document.querySelectorAll('button:not([data-savero-hidden-ui]), [role="slider"]:not([data-savero-hidden-ui]), [role="progressbar"]:not([data-savero-hidden-ui])');
      for (var i = 0; i < btns.length; i++) {
        var b = btns[i];
        if (!b || isSubNode(b) || b.querySelector('video')) continue;
        b.setAttribute('data-savero-hidden-ui', '1');
        var p = b.parentElement;
        for (var up = 0; up < 3 && p && p !== document.body; up++) {
          if (p.hasAttribute('data-savero-hidden-ui') || p.querySelector('video, .vf-subtitles, .jw-captions, .art-subtitle') || isSubNode(p)) break;
          var r = p.getBoundingClientRect();
          if (r.height > 0 && r.height < vh * 0.24 && (r.bottom > vh * 0.72 || r.top < vh * 0.22)) {
            p.setAttribute('data-savero-hidden-ui', '1');
          }
          p = p.parentElement;
        }
      }
      // Hide top "You're Watching", floating logos/watermarks, and non-button provider chrome cleanly
      var overlays = document.querySelectorAll(
        'header:not([data-savero-hidden-ui]), [class*="title" i]:not([data-savero-hidden-ui]), [class*="header" i]:not([data-savero-hidden-ui]), [class*="watch" i]:not([data-savero-hidden-ui]), [class*="watermark" i]:not([data-savero-hidden-ui]), [class*="logo" i]:not([data-savero-hidden-ui]), [class*="spinner" i]:not([data-savero-hidden-ui]), [class*="loader" i]:not([data-savero-hidden-ui]), svg:not([data-savero-hidden-ui])'
      );
      for (var j = 0; j < overlays.length; j++) {
        var n = overlays[j];
        if (!n || isSubNode(n) || n.querySelector('video, .vf-subtitles, .jw-captions, .art-subtitle')) continue;
        if (n.closest && (n.closest('.vf-subtitles') || n.closest('.jw-captions') || n.closest('.art-subtitle'))) continue;
        if (n.tagName && n.tagName.toUpperCase() === 'SVG') {
          n.setAttribute('data-savero-hidden-ui', '1');
          continue;
        }
        var nr = n.getBoundingClientRect();
        if (nr.height > 0 && nr.height < vh * 0.25 && (nr.top < vh * 0.25 || nr.bottom > vh * 0.72)) {
          n.setAttribute('data-savero-hidden-ui', '1');
        }
      }
      // Hide provider loading splashes, stray "2x" badges, SERVERS pills, "Skip ad" overlays,
      // and fullscreen invisible click-hijack <a> tags cleanly across ALL 8 providers!
      var vw = window.innerWidth || 1000;
      var anchors = document.querySelectorAll('a:not([data-savero-hidden-ui])');
      for (var a = 0; a < anchors.length; a++) {
        var an = anchors[a];
        if (!an || an.querySelector('video, iframe')) continue;
        var ar = an.getBoundingClientRect();
        if (ar.width > vw * 0.55 && ar.height > vh * 0.55) {
          an.setAttribute('data-savero-hidden-ui', '1');
        }
      }
      var genericNodes = document.querySelectorAll('div:not([data-savero-hidden-ui]), span:not([data-savero-hidden-ui]), p:not([data-savero-hidden-ui]), a:not([data-savero-hidden-ui])');
      for (var g = 0; g < genericNodes.length; g++) {
        var gn = genericNodes[g];
        if (!gn || isSubNode(gn) || gn.querySelector('video, iframe, .vf-subtitles, .jw-captions, .art-subtitle')) continue;
        if (gn.closest && (gn.closest('.vf-subtitles') || gn.closest('.jw-captions') || gn.closest('.art-subtitle'))) continue;
        var rawTxt = (gn.textContent || '').trim();
        if (rawTxt.length >= 2 && rawTxt.length <= 72 && (
          /^(fetching|loading|one moment|please wait|initializing|resolving|vrapid|vblaze|vfast|vcloud|autoembed|select server|switch server|servers|skip\s*ad|skip\s*intro|skip\s*outro|skip\s*opening|skip\s*recap|ad\s*\d|2x|1\.5x)/i.test(rawTxt)
        )) {
          // If an inline VAST "Skip ad" overlay appeared before script block, click it once to restore stream brightness & hide!
          if (/^skip\s*ad/i.test(rawTxt) && !gn.__saveroAdSkipped) {
            gn.__saveroAdSkipped = true;
            try { gn.click(); } catch (e) {}
            var adWrap = gn.parentElement;
            if (adWrap && adWrap !== document.body && !adWrap.querySelector('video, iframe')) {
              adWrap.setAttribute('data-savero-hidden-ui', '1');
            }
          }
          gn.setAttribute('data-savero-hidden-ui', '1');
        }
      }
      // Remove any full-frame dark ad-dimmer overlay that sits on top of <video> (not containing <video>)
      if (attachedVideo) {
        ensureVideoPathVisible(attachedVideo);
        var dimmers = document.querySelectorAll('div:not([data-savero-hidden-ui])');
        for (var dm = 0; dm < dimmers.length; dm++) {
          var dn = dimmers[dm];
          if (!dn || dn === attachedVideo || dn.contains(attachedVideo) || isSubNode(dn) || dn.querySelector('video, iframe, .vf-subtitles, .jw-captions, .art-subtitle')) continue;
          var dr = dn.getBoundingClientRect();
          if (dr.width > vw * 0.78 && dr.height > vh * 0.78) {
            var dcs = getComputedStyle(dn);
            if (dcs.backgroundColor && dcs.backgroundColor !== 'rgba(0, 0, 0, 0)' && dcs.backgroundColor !== 'transparent') {
              dn.setAttribute('data-savero-hidden-ui', '1');
            }
          }
        }
      }
    } catch (e) {}
  }

  function ensureVideoPathVisible(v) {
    try {
      if (!v) return;
      var p = v;
      while (p && p !== document.documentElement) {
        if (p.hasAttribute && p.hasAttribute('data-savero-hidden-ui')) {
          p.removeAttribute('data-savero-hidden-ui');
        }
        p = p.parentElement;
      }
    } catch (e) {}
  }

  function scheduleTagChrome() {
    if (nativeChromeForced || tagTimer) return;
    tagTimer = setTimeout(function() {
      tagTimer = null;
      if (!nativeChromeForced && document.documentElement.classList.contains('savero-pro-hud')) {
        tagProviderChrome(false);
      }
    }, 320);
  }

  function findVideo(root) {
    if (!root) return null;
    var v = root.querySelector ? root.querySelector('video') : null;
    if (v) return v;
    var all = root.querySelectorAll ? root.querySelectorAll('*') : [];
    for (var i = 0; i < all.length; i++) {
      if (all[i].shadowRoot) {
        var sv = findVideo(all[i].shadowRoot);
        if (sv) return sv;
      }
    }
    return null;
  }

  function readBuffered(v) {
    try {
      var cur = v.currentTime || 0;
      for (var i = 0; i < v.buffered.length; i++) {
        if (v.buffered.start(i) <= cur + 1 && v.buffered.end(i) >= cur) {
          return v.buffered.end(i);
        }
      }
      if (v.buffered.length > 0) return v.buffered.end(v.buffered.length - 1);
    } catch (e) {}
    return v.currentTime || 0;
  }

  function readNativeSubs(v) {
    var list = [];
    try {
      var tt = v.textTracks || [];
      var hasExplicitShowing = false;
      for (var k = 0; k < tt.length; k++) {
        if (tt[k].mode === 'showing') { hasExplicitShowing = true; break; }
      }
      for (var i = 0; i < tt.length; i++) {
        var tr = tt[i];
        if (tr.kind === 'subtitles' || tr.kind === 'captions' || !tr.kind) {
          // VidFast & custom React players render active track via mode === 'hidden' into .vf-subtitles!
          var isAct = hasExplicitShowing ? (tr.mode === 'showing') : (tr.mode === 'hidden');
          if (activeSubOverride !== null) {
            isAct = (activeSubOverride.index === i);
          }
          list.push({
            index: i,
            label: tr.label || tr.language || ('Track ' + (i + 1)),
            lang: tr.language || '',
            showing: isAct
          });
        }
      }
    } catch (e) {}
    return list;
  }

  function clickVidFastSubtitleByLabel(targetLabel) {
    try {
      var subBtn = document.querySelector('.vf-subtitles-button');
      if (!subBtn) return false;
      var want = String(targetLabel || 'Off').trim().toLowerCase();
      var wantIndo = want === 'indonesian' || want.indexOf('indones') !== -1 || want === 'id' || want === 'ind';
      var findItem = function() {
        // Use textContent (NOT innerText, which returns "" under visibility:hidden!)
        var nodes = document.querySelectorAll('div, li, button, [role="menuitem"]');
        var exact = null;
        var indoBest = null;
        var partial = null;
        for (var i = 0; i < nodes.length; i++) {
          var el = nodes[i];
          if (!el || el.children.length > 3) continue;
          var txt = (el.textContent || '').trim().toLowerCase();
          if (!txt || txt.length > 56) continue;
          if (txt === want || (want === 'off' && (txt === 'disabled' || txt === 'none' || txt === 'mati'))) {
            if (el.querySelector && el.querySelector('svg')) { exact = el; break; }
            if (!exact) exact = el;
          } else if (wantIndo && txt.indexOf('indones') !== -1) {
            if (txt.indexOf('1') !== -1 && !indoBest) indoBest = el;
            if (!partial) partial = el;
          } else if (want.length >= 4 && txt.indexOf(want) === 0 && !partial) {
            partial = el;
          }
        }
        return exact || indoBest || partial;
      };

      subBtn.click();
      setTimeout(function() {
        var item = findItem();
        if (item) {
          item.click();
          if (item.parentElement && item.parentElement !== document.body && !item.querySelector('svg')) {
            try { item.parentElement.click(); } catch (e) {}
          }
        }
        setTimeout(function() {
          try { subBtn.click(); } catch (e) {}
          setTimeout(function() {
            activeSubOverride = null;
            if (attachedVideo) postTelemetry(attachedVideo);
          }, 260);
        }, 160);
      }, 200);
      return true;
    } catch (e) {
      return false;
    }
  }

  function isHlsLikeInstance(obj) {
    return !!(obj && typeof obj === 'object'
      && Array.isArray(obj.levels) && obj.levels.length > 1
      && ('currentLevel' in obj));
  }

  function findLiveHlsInstances(v) {
    var found = [];
    var seen = (typeof WeakSet !== 'undefined') ? new WeakSet() : null;
    var addIfHls = function(cand) {
      if (!isHlsLikeInstance(cand)) return;
      if (seen) {
        if (seen.has(cand)) return;
        seen.add(cand);
      } else if (found.indexOf(cand) !== -1) {
        return;
      }
      found.push(cand);
    };
    var inspectObj = function(obj, depth) {
      if (!obj || typeof obj !== 'object' || depth > 2) return;
      if (isHlsLikeInstance(obj)) { addIfHls(obj); return; }
      if (obj.current && isHlsLikeInstance(obj.current)) { addIfHls(obj.current); return; }
      if (obj.instance && isHlsLikeInstance(obj.instance)) { addIfHls(obj.instance); return; }
      if (obj.provider && obj.provider.instance && isHlsLikeInstance(obj.provider.instance)) {
        addIfHls(obj.provider.instance);
        return;
      }
      if (obj.hls && isHlsLikeInstance(obj.hls)) { addIfHls(obj.hls); return; }
      if (obj._hls && isHlsLikeInstance(obj._hls)) { addIfHls(obj._hls); return; }
      if (depth < 2) {
        var subKeys = ['hls', '_hls', 'hlsInstance', 'player', 'provider', 'instance', 'current', 'video'];
        for (var i = 0; i < subKeys.length; i++) {
          try {
            var sv = obj[subKeys[i]];
            if (sv && typeof sv === 'object') inspectObj(sv, depth + 1);
          } catch (e) {}
        }
      }
    };

    // 1. Vidstack <media-player> elements (Server 3 VidLink!)
    try {
      var mps = document.querySelectorAll('media-player');
      for (var m = 0; m < mps.length; m++) {
        inspectObj(mps[m], 0);
      }
    } catch (e) {}

    // 2. React Fiber & DOM property deep walk from <video> up through React component hooks (useRef / useState)
    try {
      var curEl = v || attachedVideo || findVideo(document);
      for (var up = 0; up < 8 && curEl; up++) {
        inspectObj(curEl, 0);
        var propKeys = Object.keys(curEl);
        for (var pk = 0; pk < propKeys.length; pk++) {
          var key = propKeys[pk];
          if (key.indexOf('__reactFiber') === 0 || key.indexOf('__reactInternalInstance') === 0) {
            var fib = curEl[key];
            for (var fDepth = 0; fDepth < 24 && fib; fDepth++) {
              try {
                if (fib.memoizedProps) inspectObj(fib.memoizedProps, 0);
                if (fib.stateNode && fib.stateNode !== curEl) inspectObj(fib.stateNode, 0);
                var ms = fib.memoizedState;
                for (var hSteps = 0; hSteps < 28 && ms; hSteps++) {
                  if (ms.memoizedState && typeof ms.memoizedState === 'object') {
                    inspectObj(ms.memoizedState, 0);
                  }
                  ms = ms.next;
                }
              } catch (e) {}
              fib = fib.return;
            }
          } else if (key.indexOf('__reactProps') === 0) {
            inspectObj(curEl[key], 0);
          }
        }
        curEl = curEl.parentElement;
      }
    } catch (e) {}

    // 3. Global window scan
    try {
      var wKeys = Object.keys(window);
      for (var k = 0; k < wKeys.length; k++) {
        var inst = window[wKeys[k]];
        if (isHlsLikeInstance(inst)) addIfHls(inst);
      }
    } catch (e) {}

    return found;
  }

  function pickBestHlsLevelIndex(levels, targetH) {
    if (!levels || !levels.length) return -1;
    var bestIdx = -1;
    var bestDiff = 999999;
    var bestBw = -1;
    for (var li = 0; li < levels.length; li++) {
      var lv = levels[li];
      var lh = Number(lv && lv.height) || 0;
      if (lh <= 0 && lv && lv.attrs && lv.attrs.RESOLUTION) {
        var rm = String(lv.attrs.RESOLUTION).match(/\d+x(\d+)/i);
        if (rm) lh = parseInt(rm[1], 10) || 0;
      }
      if (lh <= 0) continue;
      var diff = Math.abs(lh - targetH);
      var bw = Number(lv && lv.bitrate) || 0;
      if (diff < bestDiff || (diff === bestDiff && bw > bestBw)) {
        bestDiff = diff;
        bestBw = bw;
        bestIdx = li;
      }
    }
    return bestIdx;
  }

  // Real live multi-provider Quality switcher across ALL 8 Servers:
  // 1) Vidstack `<media-player>` native API (`mp.qualities` + `mp.provider.instance` HLS.js flush — Server 3 VidLink!)
  // 2) React Fiber / DOM / Window live HLS.js instances (Server 1 VidFast, Server 2 VidCore, Server 4–8!)
  // 3) JWPlayer & Video.js quality APIs
  // 4) Label-based menu click fallbacks (VidFast MUI / Vidstack by "Quality" text, zero brittle IDs!)
  function applyProviderQuality(qh, retryCount, isInitSync) {
    var targetH = Number(qh) || 0;
    var attempt = Number(retryCount) || 0;
    desiredQualityHeight = targetH;
    if (targetH > 0) {
      preferredMaxHeight = targetH;
    } else {
      var sw = Math.max(window.screen ? window.screen.width : 1920, window.screen ? window.screen.height : 1080);
      preferredMaxHeight = sw <= 1920 ? 1080 : 0;
    }
    if (qualityApplyBusy && attempt === 0) return;

    var appliedDirect = false;

    // 1. Vidstack `<media-player>` native VideoQualityList + underlying HLS.js flush (Server 3 VidLink!)
    try {
      var mps = document.querySelectorAll('media-player');
      for (var mi = 0; mi < mps.length; mi++) {
        var mp = mps[mi];
        var quals = mp && mp.qualities;
        if (quals && quals.length > 1) {
          if (targetH <= 0) {
            if (!isInitSync && typeof quals.autoSelect === 'function') {
              quals.autoSelect();
              appliedDirect = true;
            }
          } else {
            var qBest = null;
            var qBestDiff = 999999;
            var qBestBw = -1;
            for (var qi = 0; qi < quals.length; qi++) {
              var qObj = quals[qi];
              var qH = Number(qObj && qObj.height) || 0;
              if (qH <= 0) continue;
              var qDiff = Math.abs(qH - targetH);
              var qBw = Number(qObj && qObj.bitrate) || 0;
              if (qDiff < qBestDiff || (qDiff === qBestDiff && qBw > qBestBw)) {
                qBestDiff = qDiff;
                qBestBw = qBw;
                qBest = qObj;
              }
            }
            if (qBest) {
              if (!qBest.selected) qBest.selected = true;
              appliedDirect = true;
            }
          }
        }
      }
    } catch (e) {}

    // 2. Direct live HLS.js instances (Vidstack `mp.provider.instance`, React Fiber `hlsRef.current`, Window!)
    // Zero-flush optimization: if HLS.js is ALREADY playing/loading `bestIdx` (e.g. via `optimizeMasterM3u8`),
    // lock via `nextLevel`/`loadLevel` WITHOUT touching `currentLevel` so we NEVER flush buffered segments!
    try {
      var hlsList = findLiveHlsInstances(attachedVideo);
      for (var hi = 0; hi < hlsList.length; hi++) {
        var hls = hlsList[hi];
        try { if ('autoLevelCapped' in hls) hls.autoLevelCapped = -1; } catch (e) {}
        if (targetH <= 0) {
          if (hls.autoLevelEnabled === false || (!isInitSync && hls.currentLevel !== -1)) {
            hls.currentLevel = -1;
            if ('nextLevel' in hls) hls.nextLevel = -1;
            if ('loadLevel' in hls) hls.loadLevel = -1;
          }
          appliedDirect = true;
        } else {
          var bestIdx = pickBestHlsLevelIndex(hls.levels, targetH);
          if (bestIdx >= 0) {
            var curLvl = typeof hls.currentLevel === 'number' ? hls.currentLevel : -1;
            var loadLvl = typeof hls.loadLevel === 'number' ? hls.loadLevel : -1;
            var alreadyAtTarget = (curLvl === bestIdx || loadLvl === bestIdx)
              || (attachedVideo && attachedVideo.videoHeight > 0 && Math.abs(attachedVideo.videoHeight - targetH) <= 60);
            if (alreadyAtTarget) {
              if ('nextLevel' in hls) hls.nextLevel = bestIdx;
              if ('loadLevel' in hls) hls.loadLevel = bestIdx;
            } else {
              // Genuine quality switch (e.g. 480p -> 1080p): flush old buffer immediately!
              hls.currentLevel = bestIdx;
              if ('nextLevel' in hls) hls.nextLevel = bestIdx;
              if ('loadLevel' in hls) hls.loadLevel = bestIdx;
            }
            appliedDirect = true;
          }
        }
      }
    } catch (e) {}

    if (appliedDirect) {
      setTimeout(function() { if (attachedVideo) postTelemetry(attachedVideo); }, 800);
      setTimeout(function() {
        if (attachedVideo) postTelemetry(attachedVideo);
        if (targetH > 0 && attempt < 2 && attachedVideo && attachedVideo.videoHeight > 0
            && Math.abs(attachedVideo.videoHeight - targetH) > 140) {
          applyProviderQuality(targetH, attempt + 1);
        }
      }, 2400);
      return;
    }

    // 3. JWPlayer / Video.js live API
    try {
      if (typeof window.jwplayer === 'function') {
        var jp = window.jwplayer();
        if (jp && typeof jp.getQualityLevels === 'function' && typeof jp.setCurrentQuality === 'function') {
          var qls = jp.getQualityLevels() || [];
          if (qls.length > 1) {
            if (targetH <= 0) {
              jp.setCurrentQuality(0);
            } else {
              var jBest = 0;
              var jDiff = 999999;
              for (var ji = 0; ji < qls.length; ji++) {
                var jh = Number(qls[ji].height) || parseInt(String(qls[ji].label || ''), 10) || 0;
                if (jh > 0 && Math.abs(jh - targetH) < jDiff) { jDiff = Math.abs(jh - targetH); jBest = ji; }
              }
              jp.setCurrentQuality(jBest);
            }
            setTimeout(function() { if (attachedVideo) postTelemetry(attachedVideo); }, 900);
            return;
          }
        }
      }
      if (typeof window.videojs === 'function' && window.videojs.getAllPlayers) {
        var vjsList = window.videojs.getAllPlayers() || [];
        for (var vi = 0; vi < vjsList.length; vi++) {
          var vp = vjsList[vi];
          if (vp && typeof vp.qualityLevels === 'function') {
            var vql = vp.qualityLevels();
            if (vql && vql.length > 1) {
              var bestVj = -1;
              var bestVjDiff = 999999;
              for (var li2 = 0; li2 < vql.length; li2++) {
                var vh2 = Number(vql[li2].height) || 0;
                if (targetH > 0 && vh2 > 0 && Math.abs(vh2 - targetH) < bestVjDiff) {
                  bestVjDiff = Math.abs(vh2 - targetH);
                  bestVj = li2;
                }
              }
              for (var li3 = 0; li3 < vql.length; li3++) {
                vql[li3].enabled = (targetH <= 0) ? true : (li3 === bestVj);
              }
              setTimeout(function() { if (attachedVideo) postTelemetry(attachedVideo); }, 900);
              return;
            }
          }
        }
      }
    } catch (e) {}

    // 4. Fallback: VidFast MUI Settings -> Quality -> option menu clicker
    var vfSet = document.querySelector('.vf-settings-button');
    if (vfSet) {
      qualityApplyBusy = true;
      var wantStr = targetH > 0 ? (targetH + 'p') : 'auto';
      var pickQualityRow = function() {
        var nodes = document.querySelectorAll('div, li, button');
        for (var i = 0; i < nodes.length; i++) {
          var el = nodes[i];
          if (!el || el.children.length > 3) continue;
          var txt = (el.textContent || '').trim();
          if (/^quality/i.test(txt) && txt.length < 28) return el;
        }
        return null;
      };
      var pickQualityOption = function() {
        var nodes = document.querySelectorAll('div, li, button');
        var opts = [];
        for (var i = 0; i < nodes.length; i++) {
          var el = nodes[i];
          if (!el || el.children.length > 2) continue;
          var txt = (el.textContent || '').trim().toLowerCase();
          if (/^(auto|\d{3,4}p)$/.test(txt)) {
            opts.push({ el: el, txt: txt, h: txt === 'auto' ? 0 : parseInt(txt, 10) });
          }
        }
        if (!opts.length) return null;
        for (var j = 0; j < opts.length; j++) {
          if (opts[j].txt === wantStr) return opts[j].el;
        }
        var goal = targetH > 0 ? targetH : 1080;
        var best = opts[0];
        var bestDiff = 999999;
        for (var m = 0; m < opts.length; m++) {
          if (opts[m].h > 0 && Math.abs(opts[m].h - goal) < bestDiff) {
            bestDiff = Math.abs(opts[m].h - goal);
            best = opts[m];
          }
        }
        return best ? best.el : null;
      };

      vfSet.click();
      setTimeout(function() {
        var qRow = pickQualityRow();
        if (qRow) {
          qRow.click();
          setTimeout(function() {
            var opt = pickQualityOption();
            if (opt) {
              opt.click();
              if (opt.parentElement && opt.parentElement !== document.body) {
                try { opt.parentElement.click(); } catch (e) {}
              }
            }
            setTimeout(function() {
              try { vfSet.click(); } catch (e) {}
              qualityApplyBusy = false;
              setTimeout(function() { if (attachedVideo) postTelemetry(attachedVideo); }, 900);
            }, 180);
          }, 260);
        } else {
          try { vfSet.click(); } catch (e) {}
          qualityApplyBusy = false;
        }
      }, 240);
      return;
    }

    // 5. Fallback: Label-based Vidstack Quality submenu (zero hardcoded #media-menu-button-4!)
    var vlGear = document.querySelector('media-menu-button[aria-label*="Setting" i], button[aria-label*="Setting" i], #media-menu-button-3');
    if (vlGear) {
      qualityApplyBusy = true;
      var wantVl = targetH > 0 ? (targetH + 'p') : 'auto';
      vlGear.click();
      setTimeout(function() {
        var menuBtns = document.querySelectorAll('media-menu-button, [role="menuitem"], button');
        var qSub = null;
        for (var qi2 = 0; qi2 < menuBtns.length; qi2++) {
          var qtxt = (menuBtns[qi2].textContent || '').trim();
          if (/quality/i.test(qtxt) && qtxt.length < 36) { qSub = menuBtns[qi2]; break; }
        }
        if (qSub) {
          qSub.click();
          setTimeout(function() {
            var radios = document.querySelectorAll('[role="menuitemradio"]');
            var exact = null;
            var best = null;
            var bestDiff = 999999;
            for (var i = 0; i < radios.length; i++) {
              var tx = (radios[i].textContent || '').trim().toLowerCase();
              if (tx === wantVl || (targetH <= 0 && tx.indexOf('auto') !== -1)) { exact = radios[i]; break; }
              var hm = tx.match(/(\d{3,4})p/);
              if (hm) {
                var hVal = parseInt(hm[1], 10);
                var goal = targetH > 0 ? targetH : 1080;
                if (Math.abs(hVal - goal) < bestDiff) { bestDiff = Math.abs(hVal - goal); best = radios[i]; }
              }
            }
            var hit = exact || best;
            if (hit) hit.click();
            setTimeout(function() {
              try { vlGear.click(); } catch (e) {}
              qualityApplyBusy = false;
              setTimeout(function() { if (attachedVideo) postTelemetry(attachedVideo); }, 900);
            }, 160);
          }, 220);
        } else {
          try { vlGear.click(); } catch (e) {}
          qualityApplyBusy = false;
        }
      }, 180);
    }
  }

  function clickVidLinkSubtitleByLabel(targetLabel) {
    try {
      var capBtn = document.getElementById('media-menu-button-1') || document.getElementById('media-menu-button-5');
      if (!capBtn) return false;
      var want = String(targetLabel || 'Off').trim().toLowerCase();
      capBtn.click();
      setTimeout(function() {
        var radios = document.querySelectorAll('[role="menuitemradio"]');
        var hit = null;
        for (var i = 0; i < radios.length; i++) {
          var txt = (radios[i].textContent || '').trim().toLowerCase();
          if (!txt) continue;
          if (txt === want || (want === 'indonesian' && txt.indexOf('indones') !== -1)) {
            hit = radios[i];
            break;
          }
        }
        if (hit) hit.click();
        setTimeout(function() {
          try { capBtn.click(); } catch (e) {}
          setTimeout(function() {
            activeSubOverride = null;
            if (attachedVideo) postTelemetry(attachedVideo);
          }, 220);
        }, 120);
      }, 150);
      return true;
    } catch (e) {
      return false;
    }
  }

  function clickNxshaSubtitleByLabel(targetLabel) {
    try {
      var pills = document.querySelectorAll('button.cinematic-pill');
      var subPill = null;
      for (var i = 0; i < pills.length; i++) {
        var t = ((pills[i].textContent || '') + ' ' + (pills[i].getAttribute('aria-label') || '') + ' ' + (pills[i].title || '')).toLowerCase();
        if (t.indexOf('subtitle') !== -1) { subPill = pills[i]; break; }
      }
      if (!subPill) return false;
      var want = String(targetLabel || 'Off').trim().toLowerCase();
      subPill.click();
      setTimeout(function() {
        var btns = document.querySelectorAll('button, [role="menuitem"], [role="option"]');
        var hit = null;
        for (var j = 0; j < btns.length; j++) {
          var cls = String(btns[j].className || '');
          if (cls.indexOf('cinematic-pill') !== -1) continue;
          var txt = (btns[j].textContent || '').trim().toLowerCase();
          if (!txt || txt.length > 42) continue;
          if (txt === want || (want === 'indonesian' && txt.indexOf('indones') !== -1)) {
            hit = btns[j];
            break;
          }
        }
        if (hit) hit.click();
        setTimeout(function() {
          try { subPill.click(); } catch (e) {}
          setTimeout(function() {
            activeSubOverride = null;
            if (attachedVideo) postTelemetry(attachedVideo);
          }, 250);
        }, 130);
      }, 180);
      return true;
    } catch (e) {
      return false;
    }
  }

  function selectSubtitleTrack(v, idx, labelHint) {
    if (!v) return;
    var tt = v.textTracks || [];
    var label = labelHint || '';
    if (!label && idx >= 0 && idx < tt.length) {
      label = tt[idx].label || tt[idx].language || '';
    }
    if (idx < 0) label = 'Off';
    activeSubOverride = { index: idx, label: label };

    // 0. When turning native subs OFF (`idx < 0`), ALWAYS disable HTML5 textTracks immediately
    //    even if a provider React menu clicker handles its own overlay state (zero ::cue bleed!).
    if (idx < 0) {
      try {
        for (var offI = 0; offI < tt.length; offI++) {
          tt[offI].mode = 'disabled';
        }
      } catch (e) {}
    }

    // 1. Provider-specific React subtitle menu bridges (actually fetches & renders VTT!)
    var handled = clickVidFastSubtitleByLabel(label)
      || clickVidLinkSubtitleByLabel(label)
      || clickNxshaSubtitleByLabel(label);

    // 2. Standard HTML5 <video>.textTracks fallback for VidCore / VidSrc / 2Embed
    if (!handled) {
      try {
        for (var ti = 0; ti < tt.length; ti++) {
          tt[ti].mode = (ti === idx) ? 'showing' : 'disabled';
        }
      } catch (e) {}
      setTimeout(function() {
        activeSubOverride = null;
        postTelemetry(v);
      }, 150);
    } else if (idx < 0) {
      setTimeout(function() {
        try {
          var tt2 = v.textTracks || [];
          for (var j = 0; j < tt2.length; j++) {
            tt2[j].mode = 'disabled';
          }
        } catch (e) {}
      }, 420);
    }
  }

  // =========================================================================
  // UNIVERSAL AUDIO / DUB & INTERNAL SERVER DISCOVERY + SWITCHER
  // Supports:
  // 1) EmbedWave / Nxsha Multi-Lang ("Original Audio : 1080p FHD", "Hindi dub", etc.)
  // 2) VidFast internal servers ("vRapid", "vBlaze", "Cobra", "Bravo", "Delta")
  // 3) VidCore internal servers ("Supreme", "Prime", "Super", "Class")
  // 4) VidLink Vidstack Audio menu + HTML5 <video>.audioTracks / Video.js audioTracks
  // =========================================================================
  function guessAudioLang(label) {
    var l = String(label || '').toLowerCase();
    if (l.indexOf('original') !== -1) return 'orig';
    if (l.indexOf('korean') !== -1 || l.indexOf('kor') !== -1) return 'ko';
    if (l.indexOf('japanese') !== -1 || l.indexOf('jpn') !== -1) return 'ja';
    if (l.indexOf('indones') !== -1) return 'id';
    if (l.indexOf('english') !== -1 || l === 'eng') return 'en';
    if (l.indexOf('hindi') !== -1) return 'hi';
    if (l.indexOf('tamil') !== -1) return 'ta';
    if (l.indexOf('telugu') !== -1) return 'te';
    if (l.indexOf('arabic') !== -1) return 'ar';
    if (l.indexOf('french') !== -1) return 'fr';
    if (l.indexOf('spanish') !== -1) return 'es';
    if (l.indexOf('tagalog') !== -1 || l.indexOf('filipino') !== -1) return 'tl';
    return '';
  }

  function findNxshaSourcePill() {
    var pills = document.querySelectorAll('button.cinematic-pill');
    for (var i = 0; i < pills.length; i++) {
      var txt = (pills[i].textContent || '').trim().toLowerCase();
      if (!txt) continue;
      if (txt.indexOf('original') !== -1 || txt.indexOf('dub') !== -1 || txt.indexOf('audio') !== -1 || txt.indexOf('sub') !== -1) {
        if (txt.indexOf('subtitle') === -1 && txt.indexOf('auto') === -1) return pills[i];
      }
    }
    return pills.length >= 2 ? pills[0] : null;
  }

  function scanProviderAudioSources(v) {
    if (audioScanBusy) return;
    audioScanBusy = true;
    try {
      // A. EmbedWave / Nxsha Multi-Lang Source Pill
      var nxPill = findNxshaSourcePill();
      if (nxPill) {
        var curPillText = (nxPill.textContent || '').trim().replace(/\.\.\.$/, '').toLowerCase();
        nxPill.click();
        setTimeout(function() {
          try {
            var btns = document.querySelectorAll('button, [role="menuitem"], [role="option"]');
            var found = [];
            var seen = {};
            for (var i = 0; i < btns.length; i++) {
              var b = btns[i];
              var cls = String(b.className || '');
              if (cls.indexOf('cinematic-pill') !== -1 || cls.indexOf('vjs-') !== -1) continue;
              var t = (b.textContent || '').trim().replace(/\s+/g, ' ').replace(/(\d+p)(FHD|HD|UHD|4K)\b/g, '$1 $2');
              if (!t || t.length < 4 || t.length > 56) continue;
              var tl = t.toLowerCase();
              if (tl === 'audio track' || tl === 'audio' || tl === 'subtitles' || tl === 'captions') continue;
              if (t.indexOf(':') === -1 && tl.indexOf('dub') === -1 && tl.indexOf('original audio') === -1) continue;
              if (seen[tl]) continue;
              seen[tl] = 1;
              var isAct = activeAudioId
                ? (activeAudioId === ('nx:' + found.length))
                : (curPillText.length >= 4 && tl.indexOf(curPillText.slice(0, 8)) === 0);
              found.push({
                id: 'nx:' + found.length,
                label: t,
                lang: guessAudioLang(t),
                active: isAct,
                kind: 'source'
              });
            }
            try { nxPill.click(); } catch (e) {}
            if (found.length > 0) {
              if (!found.some(function(x) { return x.active; })) found[0].active = true;
              discoveredAudioTracks = found;
              audioScanDone = true;
              if (attachedVideo) postTelemetry(attachedVideo);
            }
          } catch (e) {}
          audioScanBusy = false;
        }, 380);
        return;
      }

      // B. VidFast Server Picker (vRapid, vBlaze, Cobra, Bravo, Delta)
      var vfSrv = document.querySelector('.vf-server-button');
      if (vfSrv) {
        var wasOpen = vfSrv.getAttribute('aria-expanded') === 'true';
        if (!wasOpen) vfSrv.click();
        setTimeout(function() {
          try {
            var menu = document.querySelector('.vf-picker-popup [data-vf-menu], .vf-picker-popup .vf-menu');
            var found = [];
            if (menu && menu.children) {
              for (var i = 0; i < menu.children.length; i++) {
                var row = menu.children[i];
                var divs = row.querySelectorAll('div');
                var parts = [];
                for (var d = 0; d < divs.length; d++) {
                  if (divs[d].children.length === 0) {
                    var tx = (divs[d].textContent || '').trim();
                    if (tx) parts.push(tx);
                  }
                }
                var name = parts[0] || (row.textContent || '').trim().replace(/\s+/g, ' ').slice(0, 28);
                var desc = parts[1] || '';
                if (!name) continue;
                var label = desc ? (name + ' · ' + desc.replace(/\?$/, '')) : name;
                var id = 'vfsrv:' + i;
                found.push({
                  id: id,
                  label: label,
                  lang: guessAudioLang(label),
                  active: activeAudioId ? (activeAudioId === id) : (i === 0),
                  kind: 'server'
                });
              }
            }
            if (!wasOpen) {
              try { vfSrv.click(); } catch (e) {}
            }
            if (found.length > 0) {
              discoveredAudioTracks = found;
              audioScanDone = true;
              if (attachedVideo) postTelemetry(attachedVideo);
            }
          } catch (e) {}
          audioScanBusy = false;
        }, 260);
        return;
      }

      // C. VidCore Server Picker (Supreme, Prime, Super, Class)
      var vcSrv = document.querySelector('.ui-recovery-servers, [aria-label="Servers"]');
      if (vcSrv) {
        vcSrv.click();
        setTimeout(function() {
          try {
            var btns = document.querySelectorAll('button');
            var found = [];
            for (var i = 0; i < btns.length; i++) {
              var tx = (btns[i].textContent || '').trim().replace(/\s+/g, ' ');
              if (!tx || tx.length > 52) continue;
              if (tx.toLowerCase().indexOf('original audio') !== -1 || tx.toLowerCase().indexOf('dub') !== -1) {
                var id = 'vcsrv:' + found.length;
                found.push({
                  id: id,
                  label: tx,
                  lang: guessAudioLang(tx),
                  active: activeAudioId ? (activeAudioId === id) : (found.length === 0),
                  kind: 'server'
                });
              }
            }
            if (found.length > 0) {
              discoveredAudioTracks = found;
              audioScanDone = true;
              if (attachedVideo) postTelemetry(attachedVideo);
            }
          } catch (e) {}
          audioScanBusy = false;
        }, 260);
        return;
      }

      // D. HTML5 <video>.audioTracks / Video.js audioTracks fallback
      var tracksOut = [];
      if (v && v.audioTracks && v.audioTracks.length > 1) {
        for (var a = 0; a < v.audioTracks.length; a++) {
          var at = v.audioTracks[a];
          tracksOut.push({
            id: 'html5:' + a,
            label: at.label || at.language || ('Audio ' + (a + 1)),
            lang: at.language || guessAudioLang(at.label),
            active: !!at.enabled,
            kind: 'audio'
          });
        }
      }
      if (tracksOut.length > 0) {
        discoveredAudioTracks = tracksOut;
        audioScanDone = true;
      }
    } catch (e) {}
    audioScanBusy = false;
  }

  function selectProviderAudioSource(v, payload) {
    if (!payload) return;
    var targetId = String(payload.id || '');
    var targetLabel = String(payload.label || '').trim().toLowerCase();
    activeAudioId = targetId;
    for (var i = 0; i < discoveredAudioTracks.length; i++) {
      discoveredAudioTracks[i].active = (discoveredAudioTracks[i].id === targetId);
    }
    lastAudioSig = '';

    // 1. EmbedWave / Nxsha Multi-Lang source click
    if (targetId.indexOf('nx:') === 0) {
      var nxPill = findNxshaSourcePill();
      if (nxPill) {
        nxPill.click();
        setTimeout(function() {
          var btns = document.querySelectorAll('button, [role="menuitem"], [role="option"]');
          var hit = null;
          for (var j = 0; j < btns.length; j++) {
            var cls = String(btns[j].className || '');
            if (cls.indexOf('cinematic-pill') !== -1) continue;
            var tx = (btns[j].textContent || '').trim().replace(/\s+/g, ' ').replace(/(\d+p)(FHD|HD|UHD|4K)\b/g, '$1 $2').toLowerCase();
            if (tx && tx === targetLabel) { hit = btns[j]; break; }
          }
          if (hit) hit.click();
          else try { nxPill.click(); } catch (e) {}
          setTimeout(function() { if (attachedVideo) postTelemetry(attachedVideo); }, 350);
        }, 220);
      }
      return;
    }

    // 2. VidFast internal server switch
    if (targetId.indexOf('vfsrv:') === 0) {
      var srvIdx = parseInt(targetId.slice(6), 10);
      var vfBtn = document.querySelector('.vf-server-button');
      if (vfBtn && isFinite(srvIdx)) {
        if (vfBtn.getAttribute('aria-expanded') !== 'true') vfBtn.click();
        setTimeout(function() {
          var menu = document.querySelector('.vf-picker-popup [data-vf-menu], .vf-picker-popup .vf-menu');
          var row = menu && menu.children && menu.children[srvIdx];
          if (row) row.click();
          else if (vfBtn.getAttribute('aria-expanded') === 'true') vfBtn.click();
          seenHlsUrls = {};
          seenSubUrls = {};
          lastCapturedHlsPayload = null;
          lastCapturedSubPayload = null;
          setTimeout(function() { if (attachedVideo) postTelemetry(attachedVideo); }, 500);
        }, 240);
      }
      return;
    }

    // 3. VidCore internal server switch
    if (targetId.indexOf('vcsrv:') === 0) {
      var vcBtn = document.querySelector('.ui-recovery-servers, [aria-label="Servers"]');
      if (vcBtn) vcBtn.click();
      setTimeout(function() {
        var btns = document.querySelectorAll('button');
        for (var k = 0; k < btns.length; k++) {
          var tx = (btns[k].textContent || '').trim().replace(/\s+/g, ' ').toLowerCase();
          if (tx && tx === targetLabel) { btns[k].click(); break; }
        }
        setTimeout(function() { if (attachedVideo) postTelemetry(attachedVideo); }, 500);
      }, 240);
      return;
    }

    // 4. HTML5 <video>.audioTracks
    if (targetId.indexOf('html5:') === 0 && v && v.audioTracks) {
      var aIdx = parseInt(targetId.slice(6), 10);
      for (var a = 0; a < v.audioTracks.length; a++) {
        v.audioTracks[a].enabled = (a === aIdx);
      }
    }
  }

  function maybeAutoSelectIndonesian(v) {
    if (autoSubSucceeded || externalSubActive || !v || autoSubTries >= 5) return;
    var now = Date.now();
    if (now - autoSubLastMs < 1400) return;
    var tt = v.textTracks || [];
    if (!tt || tt.length === 0) return;
    var indoIdx = -1;
    var alreadyIndoActive = false;
    for (var i = 0; i < tt.length; i++) {
      var lbl = (tt[i].label || '').toLowerCase();
      var lng = (tt[i].language || '').toLowerCase();
      if (lng === 'id' || lng === 'ind' || lbl.indexOf('indones') !== -1) {
        if (indoIdx < 0) indoIdx = i;
        if (tt[i].mode === 'showing' || tt[i].mode === 'hidden') {
          alreadyIndoActive = true;
        }
      }
    }
    autoSubLastMs = now;
    if (alreadyIndoActive) {
      autoSubSucceeded = true;
      return;
    }
    if (indoIdx >= 0) {
      autoSubTries++;
      selectSubtitleTrack(v, indoIdx, tt[indoIdx].label || 'Indonesian');
    }
  }

  function captureAudioAnchorClip(v, seq, durationMs) {
    if (!v) {
      window.top.postMessage({ __saveroBridge: true, audioClipError: { seq: seq, reason: 'no_video' } }, '*');
      return;
    }
    if (v.paused || v.readyState < 2) {
      window.top.postMessage({ __saveroBridge: true, audioClipError: { seq: seq, reason: 'paused' } }, '*');
      return;
    }
    if (v.muted || v.volume < 0.01) {
      window.top.postMessage({ __saveroBridge: true, audioClipError: { seq: seq, reason: 'muted' } }, '*');
      return;
    }
    if (activeRecorder) {
      try { activeRecorder.stop(); } catch (e) {}
      activeRecorder = null;
    }
    try {
      var attachedGraph = (audioGraphMap && v) ? audioGraphMap.get(v) : null;
      var rawStream = (attachedGraph && attachedGraph.captureDest && attachedGraph.captureDest.stream)
        ? attachedGraph.captureDest.stream
        : (v.captureStream ? v.captureStream() : (v.mozCaptureStream ? v.mozCaptureStream() : null));
      var tracks = rawStream && rawStream.getAudioTracks ? rawStream.getAudioTracks() : [];
      if (!tracks.length || typeof MediaRecorder === 'undefined') {
        window.top.postMessage({ __saveroBridge: true, audioClipError: { seq: seq, reason: 'no_audio_track' } }, '*');
        return;
      }
      var audioOnly = new MediaStream(tracks);
      var mime = MediaRecorder.isTypeSupported('audio/webm;codecs=opus')
        ? 'audio/webm;codecs=opus'
        : (MediaRecorder.isTypeSupported('audio/webm') ? 'audio/webm' : '');
      var opts = mime ? { mimeType: mime, audioBitsPerSecond: 24000 } : { audioBitsPerSecond: 24000 };
      var rec = new MediaRecorder(audioOnly, opts);
      activeRecorder = rec;
      var chunks = [];
      var startSec = v.currentTime;
      var startedAtMs = Date.now();
      var startRate = v.playbackRate || 1.0;
      var userSeeked = false;
      var onSeek = function() { userSeeked = true; };
      v.addEventListener('seeking', onSeek);

      rec.onstart = function() {
        startSec = v.currentTime;
        startedAtMs = Date.now();
        startRate = v.playbackRate || 1.0;
      };
      rec.ondataavailable = function(ev) {
        if (ev.data && ev.data.size > 0) chunks.push(ev.data);
      };
      rec.onstop = function() {
        v.removeEventListener('seeking', onSeek);
        if (activeRecorder === rec) activeRecorder = null;
        if (!chunks.length) {
          window.top.postMessage({ __saveroBridge: true, audioClipError: { seq: seq, reason: 'empty_audio' } }, '*');
          return;
        }
        var elapsedSec = (Date.now() - startedAtMs) / 1000.0;
        var videoDelta = (v.currentTime || 0) - startSec;
        var expectedDelta = elapsedSec * startRate;
        if (v.paused || userSeeked || videoDelta < 2.0 || Math.abs(videoDelta - expectedDelta) > 3.8) {
          window.top.postMessage({ __saveroBridge: true, audioClipError: { seq: seq, reason: 'seeked_or_paused' } }, '*');
          return;
        }
        var blob = new Blob(chunks, { type: mime || 'audio/webm' });
        var reader = new FileReader();
        reader.onloadend = function() {
          try {
            var dataUrl = String(reader.result || '');
            var comma = dataUrl.indexOf(',');
            var b64 = comma >= 0 ? dataUrl.slice(comma + 1) : dataUrl;
            window.top.postMessage({
              __saveroBridge: true,
              audioClip: {
                seq: seq,
                base64: b64,
                mime: mime || 'audio/webm',
                clipStartSec: Number(startSec.toFixed(3)),
                clipDurationSec: Number(Math.max(elapsedSec, videoDelta).toFixed(2))
              }
            }, '*');
          } catch (e) {
            window.top.postMessage({ __saveroBridge: true, audioClipError: { seq: seq, reason: 'encode_err' } }, '*');
          }
        };
        reader.readAsDataURL(blob);
      };
      rec.start(1000);
      setTimeout(function() {
        try {
          if (rec.state === 'recording') rec.stop();
        } catch (e) {}
      }, Math.max(6000, Math.min(14000, Number(durationMs) || 10500)));
    } catch (e) {
      window.top.postMessage({ __saveroBridge: true, audioClipError: { seq: seq, reason: String(e) } }, '*');
    }
  }

  function hasProviderErrorOverlay() {
    try {
      if (document.querySelector('iframe[src*="challenges.cloudflare.com"]')) return true;
      var err = document.querySelector('.ui-server-error, .vc-wait.ui-server-error');
      if (err) {
        var cs = getComputedStyle(err);
        if (cs.display !== 'none' && cs.visibility !== 'hidden' && Number(cs.opacity) > 0.1) return true;
      }
    } catch (e) {}
    return false;
  }

  function postTelemetry(v) {
    if (!v) return;
    // CRITICAL UNIVERSAL PROVIDER FIX (ZERO "3-PLAYER" FLICKER!):
    // 1. Latch `bridgeEverReady = true` once playable media loads (`readyState >= 2` + `duration > 15s`
    //    or active playback) so temporary seeking/buffering (`readyState` dipping to 1) NEVER un-hides
    //    provider chrome or switches back to a fallback player!
    // 2. Yield ONLY if an actual provider error overlay or Cloudflare challenge appears (`blocked = true`).
    var blocked = hasProviderErrorOverlay();
    var hasDecodedVideo = (v.videoWidth || 0) > 0 && (v.videoHeight || 0) > 0;
    var hasPlayableMedia = (v.readyState >= 2 && hasDecodedVideo && isFinite(v.duration) && v.duration > 15)
      || (!v.paused && v.currentTime > 0.15 && v.readyState >= 2 && hasDecodedVideo);
    if (hasPlayableMedia && !blocked) {
      bridgeEverReady = true;
    }
    var ready = (hasPlayableMedia || bridgeEverReady) && !blocked;
    var preloadReady = ready && (v.readyState >= 3 || readBuffered(v) >= 0.8);

    // Preload background slot: stay strictly muted & paused at t=0 once first frames buffer!
    if (preloadHoldMode) {
      if (!v.muted) v.muted = true;
      if (preloadReady && !v.paused) {
        try { v.pause(); } catch (e) {}
        if (v.currentTime > 0.35) {
          try { v.currentTime = 0; } catch (e) {}
        }
      }
    } else {
      if (!userAudioLocked && Date.now() < audioEnforceUntilMs) {
        enforceInitialAudio(v);
      }
      if (hasPlayableMedia && !blocked && v.paused && v.currentTime < 0.25 && !autoPlayAttempted) {
        // Auto-kickstart paused-at-0 ready streams (e.g. VidLink loads readyState=4 paused at 0s!)
        // Always ensure unmuted 100% volume BEFORE calling play() since WebView2 has autoplay policy unlocked!
        autoPlayAttempted = true;
        window.__saveroReadyPausedSince = Date.now();
        enforceInitialAudio(v);
        try {
          var pr = v.play();
          if (pr && typeof pr.catch === 'function') {
            pr.catch(function(err) {
              if (err && err.name === 'NotAllowedError') {
                window.__saveroAutoPlayRejected = true;
              }
            });
          }
        } catch (e) {}
      }
    }
    if (!preloadHoldMode && (!v.paused || v.currentTime >= 0.25)) {
      window.__saveroAutoPlayRejected = false;
      window.__saveroReadyPausedSince = 0;
    }
    // HLS Buffer-Boundary & Pre-Init MSE Deadlock Recovery:
    // 1) NEVER fire during an active seek (`v.seeking`) or within 12s after any seek command!
    //    Otherwise a 2.6s CDN fetch for Skip Intro (`145s -> 233s`) sees the OLD buffer `[120..165]`
    //    with `ctNow (233) >= bEnd0 (165)` and YANKS the video straight back into the intro (`163s`)!
    // 2) Only nudge when `ctNow` genuinely sits right ON a buffered range's trailing edge
    //    (`ctNow >= bStart && ctNow >= bEnd - 0.45 && ctNow <= bEnd + 0.65`).
    var recentSeekGrace = (Date.now() - (window.__saveroLastSeekMs || 0)) < 12000;
    if (!preloadHoldMode && !blocked && !v.paused && !v.seeking && !recentSeekGrace && v.readyState <= 1 && v.currentTime > 0.5) {
      var nowSt = Date.now();
      var ctNow = v.currentTime;
      if (v.buffered && v.buffered.length > 0) {
        var edgeRange = null;
        for (var bi = 0; bi < v.buffered.length; bi++) {
          var bs = v.buffered.start(bi);
          var be = v.buffered.end(bi);
          if ((be - bs >= 1.5) && (ctNow >= bs) && (ctNow >= be - 0.45) && (ctNow <= be + 0.65)) {
            edgeRange = { s: bs, e: be };
            break;
          }
        }
        if (edgeRange) {
          if (typeof window.__saveroStallCt !== 'number' || Math.abs(window.__saveroStallCt - ctNow) > 0.08) {
            window.__saveroStallCt = ctNow;
            window.__saveroStallSince = nowSt;
            window.__saveroStallNudges = 0;
          } else if (nowSt - (window.__saveroStallSince || nowSt) > 3200 && (window.__saveroStallNudges || 0) < 2) {
            window.__saveroStallNudges = (window.__saveroStallNudges || 0) + 1;
            window.__saveroStallSince = nowSt;
            try {
              v.currentTime = Math.max(edgeRange.s, edgeRange.e - 1.4);
              var pNudge = v.play();
              if (pNudge && typeof pNudge.catch === 'function') pNudge.catch(function() {});
            } catch (e) {}
          }
        }
      } else if (v.readyState === 0 && ctNow > 1.0 && !window.__saveroInitRescueDone) {
        if (!window.__saveroInitDeadlockSince) {
          window.__saveroInitDeadlockSince = nowSt;
        } else if (nowSt - window.__saveroInitDeadlockSince > 4500) {
          window.__saveroInitRescueDone = true;
          try {
            v.currentTime = 0;
            var pInit = v.play();
            if (pInit && typeof pInit.catch === 'function') pInit.catch(function() {});
          } catch (e) {}
        }
      }
    } else if (v.readyState >= 2) {
      window.__saveroStallSince = 0;
      window.__saveroStallNudges = 0;
      window.__saveroInitDeadlockSince = 0;
    }

    if (!blocked && !nativeChromeForced) {
      ensureStyle();
      var firstAttach = !document.documentElement.classList.contains('savero-pro-hud');
      document.documentElement.classList.add('savero-pro-hud');
      ensureVideoPathVisible(v);
      v.controls = false;
      tagProviderChrome(firstAttach);
      if (externalSubActive) {
        enforceExternalSubSuppression(v);
      }
      if (ready && !readyInitDone) {
        readyInitDone = true;
        tuneLiveHlsInstances(v);
        setTimeout(function() { maybeAutoSelectIndonesian(v); }, 650);
        setTimeout(function() { maybeAutoSelectIndonesian(v); }, 2400);
        setTimeout(function() { if (!audioScanDone) scanProviderAudioSources(v); }, 950);
        setTimeout(function() { if (!audioScanDone) scanProviderAudioSources(v); }, 2800);
        setTimeout(scanExistingSubResources, 600);
        setTimeout(scanExistingSubResources, 1800);
        setTimeout(scanExistingSubResources, 4500);
        if (desiredQualityHeight > 0) {
          setTimeout(function() { applyProviderQuality(desiredQualityHeight, 0, true); }, 750);
          setTimeout(function() {
            if (attachedVideo && attachedVideo.videoHeight > 0
                && Math.abs(attachedVideo.videoHeight - desiredQualityHeight) > 140) {
              applyProviderQuality(desiredQualityHeight, 1, true);
            }
          }, 2600);
        }
      }
      if (ready) {
        tuneLiveHlsInstances(v);
      }
      if (ready && !autoSubSucceeded && !externalSubActive && (v.textTracks && v.textTracks.length > 0)) {
        maybeAutoSelectIndonesian(v);
      }
      if (ready && !Object.keys(seenSubUrls).length) {
        extractActiveTrackCues(v);
      }
    } else if (blocked) {
      document.documentElement.classList.remove('savero-pro-hud');
    }
    var frameReady = hasDecodedVideo && (
      (!v.paused && v.readyState >= 3 && v.currentTime >= 0.08)
      || (bridgeEverReady && v.readyState >= 2 && v.currentTime >= 0.2)
    );
    var pausedWaitMs = window.__saveroReadyPausedSince ? (Date.now() - window.__saveroReadyPausedSince) : 0;
    var needsUserPlay = ready
      && v.paused
      && v.currentTime < 0.25
      && (!!window.__saveroAutoPlayRejected || (v.readyState >= 3 && pausedWaitMs > 4200));

    var payload = {
      __saveroBridge: true,
      ready: ready,
      extSubEnforced: !!externalSubActive,
      frameReady: frameReady && !blocked,
      preloadReady: preloadReady && !blocked,
      needsUserPlay: needsUserPlay && !blocked,
      providerBlocked: blocked,
      t: isFinite(v.currentTime) ? v.currentTime : 0,
      d: isFinite(v.duration) ? v.duration : 0,
      buffered: readBuffered(v),
      paused: !!v.paused,
      buffering: isBuffering || (ready && !v.paused && v.readyState < 3),
      volume: isFinite(v.volume) ? v.volume : 1,
      muted: !!v.muted,
      rate: isFinite(v.playbackRate) ? v.playbackRate : 1,
      fit: currentFit,
      vw: v.videoWidth || 0,
      vh: v.videoHeight || 0,
      audioDspSupported: audioDspSupported
    };
    try {
      var qList = scanLiveQualityHeights(v);
      var qSig = qList.join(',');
      if (qSig && qSig !== lastQualitiesSig) {
        lastQualitiesSig = qSig;
        payload.qualities = qList;
      }
    } catch (e) {}
    try {
      var subs = readNativeSubs(v);
      var sig = subs.length + ':' + subs.map(function(s) { return s.showing ? s.index : ''; }).join(',');
      if (sig !== lastSubsSig) {
        lastSubsSig = sig;
        payload.nativeSubs = subs;
      }
    } catch (e) {}
    try {
      var asig = discoveredAudioTracks.map(function(a) { return a.id + ':' + (a.active ? '1' : '0'); }).join('|');
      if (asig !== lastAudioSig) {
        lastAudioSig = asig;
        payload.audioTracks = discoveredAudioTracks;
      }
    } catch (e) {}
    var ambSample = sampleAmbientEdgeColors(v);
    if (ambSample) {
      payload.ambient = ambSample;
    }
    try {
      window.top.postMessage(payload, '*');
    } catch (e) {}
  }

  var lastTimePostMs = 0;
  var lastScanPaused = null;
  var lastMutScanMs = 0;
  var preloadHoldMode = false;
  var extSubNativeOffSent = false;
  var lastExtSubDomSweepMs = 0;

  function enforceExternalSubSuppression(v) {
    ensureStyle();
    document.documentElement.classList.add('savero-ext-sub-active');
    autoSubSucceeded = true;
    try {
      var tt = (v && v.textTracks) ? v.textTracks : [];
      for (var i = 0; i < tt.length; i++) {
        // CRITICAL: Disable BOTH 'showing' AND 'hidden' tracks! React players (VidFast/VidCore/VidLink)
        // set track.mode='hidden' and render cues into custom DOM overlays via cuechange!
        if (tt[i].mode !== 'disabled') {
          tt[i].mode = 'disabled';
        }
      }
      if (!extSubNativeOffSent && v && tt.length > 0) {
        extSubNativeOffSent = true;
        selectSubtitleTrack(v, -1, 'Off');
      }
    } catch (e) {}

    // Safety sweep for obfuscated / Tailwind-classed React caption overlays (e.g. VidCore / 2Embed)
    // that omit 'caption'/'subtitle' class names. Strictly skips any ancestor of <video> or <iframe>!
    var now = Date.now();
    if (now - lastExtSubDomSweepMs >= 650) {
      lastExtSubDomSweepMs = now;
      try {
        var vh = window.innerHeight || 600;
        var vw = window.innerWidth || 960;
        var nodes = document.querySelectorAll('div, p, span');
        for (var j = 0; j < nodes.length; j++) {
          var el = nodes[j];
          if (!el || el.hasAttribute('data-savero-hidden-sub')) continue;
          if (el.childElementCount > 4) continue;
          var txt = (el.textContent || '').trim();
          if (txt.length < 2 || txt.length > 260) continue;
          if (el.querySelector && el.querySelector('video, iframe, button, input')) continue;
          var r = el.getBoundingClientRect();
          if (r.width < 12 || r.height < 10 || r.height > vh * 0.34) continue;
          if (r.bottom < vh * 0.56 || r.top > vh) continue;
          var cx = r.left + r.width * 0.5;
          if (Math.abs(cx - vw * 0.5) > vw * 0.28) continue;
          var cs = getComputedStyle(el);
          if (cs.visibility === 'hidden' || cs.display === 'none' || parseFloat(cs.opacity) < 0.05) continue;
          if (cs.pointerEvents === 'none' || cs.position === 'absolute' || cs.position === 'fixed') {
            el.setAttribute('data-savero-hidden-sub', '1');
          }
        }
      } catch (e) {}
    }
  }

  function clearExternalSubDomTags() {
    try {
      var tagged = document.querySelectorAll('[data-savero-hidden-sub="1"]');
      for (var i = 0; i < tagged.length; i++) {
        tagged[i].removeAttribute('data-savero-hidden-sub');
      }
    } catch (e) {}
  }

  try {
    if ((window.name || '').indexOf('savero-preload') !== -1) {
      preloadHoldMode = true;
    }
  } catch (e) {}

  // Immediate 0ms handshake with parent so `externalSubActive` + Netflix style arrive BEFORE video loads!
  try {
    window.top.postMessage({ __saveroBridgeHello: true }, '*');
  } catch (e) {}
  document.addEventListener('DOMContentLoaded', function() {
    try { window.top.postMessage({ __saveroBridgeHello: true }, '*'); } catch (e) {}
  });

  // Apply clean provider chrome shield IMMEDIATELY on known embed hosts so "FETCHING, ONE MOMENT..."
  // and provider internal server popups never flash before <video> finishes loading!
  (function applyEarlyShield() {
    try {
      var host = (location.hostname || '').toLowerCase();
      // Prevent VidCore & VidFast's own stale localStorage watch-progress from fighting Savero's
      // Supabase Continue Watching or seeking to t>0 before HLS.js loads its init segment (rs=0 deadlock!).
      if (host.indexOf('vidcore') !== -1 || host.indexOf('vidfast') !== -1) {
        try {
          var staleKeys = [];
          for (var li = 0; li < localStorage.length; li++) {
            var lk = localStorage.key(li);
            if (!lk) continue;
            var lowK = lk.toLowerCase();
            if (lowK.indexOf('progress') !== -1 || lowK.indexOf('watch') !== -1
                || lowK.indexOf('resume') !== -1 || lowK.indexOf('history') !== -1
                || lowK.indexOf('mediadata') !== -1 || lowK.indexOf('timestamp') !== -1) {
              staleKeys.push(lk);
            }
          }
          for (var di = 0; di < staleKeys.length; di++) localStorage.removeItem(staleKeys[di]);
        } catch (e) {}
      }
      // Clear persisted muted state on VidLink (Vidstack), VidCore, and VidFast so fresh playback
      // NEVER inherits a stale muted flag from provider localStorage!
      if (host.indexOf('vidlink') !== -1 || host.indexOf('vidcore') !== -1 || host.indexOf('vidfast') !== -1) {
        try {
          for (var mi2 = 0; mi2 < localStorage.length; mi2++) {
            var mk = localStorage.key(mi2);
            if (!mk) continue;
            var ml = mk.toLowerCase();
            if (ml.indexOf('muted') !== -1 || ml.indexOf('vds-player') !== -1 || ml === 'volume') {
              var mv = localStorage.getItem(mk);
              if (ml.indexOf('muted') !== -1) {
                localStorage.setItem(mk, 'false');
              } else if (ml === 'volume') {
                localStorage.setItem(mk, '1');
              } else if (mv && mv.indexOf('"muted":true') !== -1) {
                localStorage.setItem(mk, mv.replace(/"muted"\s*:\s*true/g, '"muted":false').replace(/"volume"\s*:\s*0(?:\.0+)?(?=[,}])/g, '"volume":1'));
              }
            }
          }
        } catch (e) {}
      }
      if (host.indexOf('vidfast') !== -1 || host.indexOf('vidcore') !== -1 || host.indexOf('vidlink') !== -1
          || host.indexOf('vidsrc') !== -1 || host.indexOf('embedwave') !== -1 || host.indexOf('multiembed') !== -1
          || host.indexOf('streamingnow') !== -1 || host.indexOf('2embed') !== -1
          || host.indexOf('stellarconductornexus') !== -1 || host.indexOf('cloudnestra') !== -1
          || host.indexOf('vipstream') !== -1 || host.indexOf('megacloud') !== -1
          || host.indexOf('rabbitstream') !== -1 || host.indexOf('dokicloud') !== -1
          || host.indexOf('cinesrc') !== -1 || host.indexOf('nxsha') !== -1) {
        if (!hasProviderErrorOverlay() && !nativeChromeForced) {
          ensureStyle();
          document.documentElement.classList.add('savero-pro-hud');
        }
      }
    } catch (e) {}
  })();

  function bindVideo(v) {
    if (!v || attachedVideo === v) return;
    attachedVideo = v;
    ensureVideoPathVisible(v);
    try { v.preload = 'auto'; } catch (e) {}
    if (!preloadHoldMode && !userAudioLocked) {
      audioEnforceUntilMs = Date.now() + 7500;
      enforceInitialAudio(v);
    }
    if (currentPictureAudio && (currentPictureAudio.scale > 1.005 || currentPictureAudio.filter !== 'none' || currentPictureAudio.soundPreset !== 'normal' || currentPictureAudio.volumeBoostPct > 100)) {
      applyPictureAudio(v, currentPictureAudio);
    }
    v.addEventListener('timeupdate', function() {
      if (document.hidden) return;
      var now = Date.now();
      if (now - lastTimePostMs >= 210) {
        lastTimePostMs = now;
        postTelemetry(v);
      }
    });
    v.addEventListener('waiting', function() { isBuffering = true; postTelemetry(v); });
    v.addEventListener('stalled', function() { isBuffering = true; postTelemetry(v); });
    v.addEventListener('playing', function() {
      isBuffering = false;
      lastScanPaused = false;
      if (preloadHoldMode) {
        v.muted = true;
        if (v.readyState >= 3) {
          try { v.pause(); } catch (e) {}
          if (v.currentTime > 0.35) { try { v.currentTime = 0; } catch (e) {} }
        }
      } else if (!userAudioLocked && Date.now() < audioEnforceUntilMs) {
        enforceInitialAudio(v);
      }
      postTelemetry(v);
    });
    v.addEventListener('canplay', function() {
      isBuffering = false;
      if (preloadHoldMode) {
        v.muted = true;
        try { v.pause(); } catch (e) {}
      } else if (!userAudioLocked && Date.now() < audioEnforceUntilMs) {
        enforceInitialAudio(v);
      }
      postTelemetry(v);
    });
    v.addEventListener('pause', function() {
      isBuffering = false;
      lastScanPaused = true;
      document.documentElement.classList.add('savero-hud-up');
      postTelemetry(v);
    });
    v.addEventListener('play', function() {
      lastScanPaused = false;
      if (preloadHoldMode) {
        v.muted = true;
        if (v.readyState >= 3) { try { v.pause(); } catch (e) {} }
      } else if (!userAudioLocked && Date.now() < audioEnforceUntilMs) {
        enforceInitialAudio(v);
      }
      postTelemetry(v);
    });
    v.addEventListener('loadedmetadata', function() {
      if (!preloadHoldMode && !userAudioLocked) {
        audioEnforceUntilMs = Math.max(audioEnforceUntilMs, Date.now() + 5500);
        enforceInitialAudio(v);
      }
      postTelemetry(v);
    });
    v.addEventListener('resize', function() { postTelemetry(v); });
    v.addEventListener('volumechange', function() {
      if (!preloadHoldMode && !userAudioLocked && Date.now() < audioEnforceUntilMs) {
        if (!targetInitMuted && (v.muted || Math.abs((v.volume || 0) - targetInitVol) > 0.02)) {
          enforceInitialAudio(v);
        }
      }
      postTelemetry(v);
    });
    v.addEventListener('ratechange', function() { postTelemetry(v); });
    v.addEventListener('seeked', function() { lastTimePostMs = Date.now(); postTelemetry(v); });
    try {
      if (v.textTracks && v.textTracks.addEventListener) {
        v.textTracks.addEventListener('addtrack', function() {
          if (externalSubActive) {
            enforceExternalSubSuppression(v);
          } else if (!autoSubSucceeded) {
            setTimeout(function() { maybeAutoSelectIndonesian(v); }, 350);
          }
          postTelemetry(v);
        });
      }
    } catch (e) {}
    postTelemetry(v);
  }

  function applyFit(v, mode) {
    currentFit = mode === 'cover' ? 'cover' : 'contain';
    if (!v) return;
    v.style.setProperty('object-fit', currentFit, 'important');
    v.style.setProperty('width', '100%', 'important');
    v.style.setProperty('height', '100%', 'important');
  }

  var currentPictureAudio = { scale: 1.0, filter: 'none', soundPreset: 'normal', volumeBoostPct: 100 };
  var audioGraphMap = (typeof WeakMap !== 'undefined') ? new WeakMap() : null;
  var audioDspSupported = true;

  function applyAudioDsp(v, preset, boostPct) {
    if (!v || !audioGraphMap) return;
    var p = String(preset || 'normal');
    var boost = Math.max(100, Math.min(200, Number(boostPct) || 100));
    var needsDsp = (p !== 'normal') || (boost > 100);
    var graph = audioGraphMap.get(v);
    if (!needsDsp && !graph) {
      return; // Zero-attach at default Normal 100%: preserves raw stream & avoids CORS tainting!
    }
    if (!graph) {
      var src = String(v.currentSrc || v.src || '');
      var eligible = !src
        || src.indexOf('blob:') === 0
        || src.indexOf('data:') === 0
        || v.crossOrigin === 'anonymous'
        || (location && location.origin && src.indexOf(location.origin) === 0);
      var AudioCtx = window.AudioContext || window.webkitAudioContext;
      if (!eligible || !AudioCtx) {
        audioDspSupported = false;
        return;
      }
      try {
        var ctx = new AudioCtx();
        var source = ctx.createMediaElementSource(v);
        var lowCut = ctx.createBiquadFilter();
        lowCut.type = 'highpass';
        lowCut.frequency.value = 20;
        var vocalPeak = ctx.createBiquadFilter();
        vocalPeak.type = 'peaking';
        vocalPeak.frequency.value = 2400;
        vocalPeak.Q.value = 1.1;
        vocalPeak.gain.value = 0;
        var comp = ctx.createDynamicsCompressor();
        comp.threshold.value = -12;
        comp.knee.value = 24;
        comp.ratio.value = 1.0;
        comp.attack.value = 0.01;
        comp.release.value = 0.25;
        var gainNode = ctx.createGain();
        gainNode.gain.value = 1.0;
        var captureDest = ctx.createMediaStreamDestination ? ctx.createMediaStreamDestination() : null;

        source.connect(lowCut);
        lowCut.connect(vocalPeak);
        vocalPeak.connect(comp);
        comp.connect(gainNode);
        gainNode.connect(ctx.destination);
        if (captureDest) {
          source.connect(captureDest);
        }
        graph = { ctx: ctx, lowCut: lowCut, vocalPeak: vocalPeak, comp: comp, gainNode: gainNode, captureDest: captureDest };
        audioGraphMap.set(v, graph);
        audioDspSupported = true;
      } catch (e) {
        audioDspSupported = false;
        return;
      }
    }
    try {
      var now = graph.ctx.currentTime || 0;
      if (graph.ctx.state === 'suspended') {
        graph.ctx.resume().catch(function(){});
      }
      var mult = boost / 100.0;
      if (p === 'dialogue_boost') {
        graph.lowCut.frequency.setTargetAtTime(120, now, 0.04);
        graph.vocalPeak.gain.setTargetAtTime(5.5, now, 0.04);
        graph.comp.threshold.setTargetAtTime(-18, now, 0.04);
        graph.comp.ratio.setTargetAtTime(2.4, now, 0.04);
        graph.gainNode.gain.setTargetAtTime(Math.min(2.6, mult * 1.18), now, 0.04);
      } else if (p === 'night_mode') {
        graph.lowCut.frequency.setTargetAtTime(95, now, 0.04);
        graph.vocalPeak.gain.setTargetAtTime(3.0, now, 0.04);
        graph.comp.threshold.setTargetAtTime(-28, now, 0.04);
        graph.comp.ratio.setTargetAtTime(6.5, now, 0.04);
        graph.gainNode.gain.setTargetAtTime(Math.min(2.6, mult * 1.26), now, 0.04);
      } else {
        graph.lowCut.frequency.setTargetAtTime(20, now, 0.04);
        graph.vocalPeak.gain.setTargetAtTime(0, now, 0.04);
        graph.comp.threshold.setTargetAtTime(-12, now, 0.04);
        graph.comp.ratio.setTargetAtTime(1.0, now, 0.04);
        graph.gainNode.gain.setTargetAtTime(Math.min(2.4, mult), now, 0.04);
      }
    } catch (e) {}
  }

  function applyPictureAudio(v, cfg) {
    if (cfg && typeof cfg === 'object') {
      currentPictureAudio = {
        scale: Math.max(1.0, Math.min(1.6, Number(cfg.scale) || 1.0)),
        filter: (typeof cfg.filter === 'string' && cfg.filter.trim() && cfg.filter.trim() !== 'none') ? cfg.filter.trim() : 'none',
        soundPreset: String(cfg.soundPreset || 'normal'),
        volumeBoostPct: Math.max(100, Math.min(200, Number(cfg.volumeBoostPct) || 100))
      };
    }
    ensureStyle();
    // Strictly set `--savero-video-filter: none` when neutral so Windows DirectComposition MPO stays zero-copy!
    document.documentElement.style.setProperty('--savero-video-filter', currentPictureAudio.filter);
    if (!v) return;
    if (currentPictureAudio.scale > 1.005) {
      v.style.setProperty('transform', 'scale(' + currentPictureAudio.scale.toFixed(3) + ')', 'important');
    } else {
      v.style.removeProperty('transform');
    }
    applyAudioDsp(v, currentPictureAudio.soundPreset, currentPictureAudio.volumeBoostPct);
  }

  window.addEventListener('message', function(ev) {
    var d = ev.data;
    if (!d || typeof d !== 'object' || !d.__savero_ctrl) return;
    // Relay to nested child iframes automatically
    try {
      var subFrames = document.querySelectorAll('iframe');
      for (var i = 0; i < subFrames.length; i++) {
        if (subFrames[i].contentWindow) {
          subFrames[i].contentWindow.postMessage(d, '*');
        }
      }
    } catch (e) {}

    if (d.action === 'hudVisible') {
      document.documentElement.classList.toggle('savero-hud-up', !!d.value);
      return;
    }
    if (d.action === 'toggleNativeChrome') {
      nativeChromeForced = !!d.value;
      document.documentElement.classList.toggle('savero-pro-hud', !nativeChromeForced && !!attachedVideo);
      document.documentElement.classList.toggle('savero-wrapper-quiet', !nativeChromeForced && !attachedVideo && !!document.querySelector('.emb-btn'));
      return;
    }
    if (d.action === 'subtitleStyle') {
      ensureStyle();
      var sc = d.value || {};
      var rootStyle = document.documentElement.style;
      if (sc.bg) rootStyle.setProperty('--savero-sub-bg', String(sc.bg));
      if (sc.font) rootStyle.setProperty('--savero-sub-font', String(sc.font));
      if (sc.size) rootStyle.setProperty('--savero-sub-size', String(sc.size));
      if (sc.color) rootStyle.setProperty('--savero-sub-color', String(sc.color));
      if (sc.shadow) rootStyle.setProperty('--savero-sub-shadow', String(sc.shadow));
      if (sc.stroke) rootStyle.setProperty('--savero-sub-stroke', String(sc.stroke));
      if (sc.bottom) rootStyle.setProperty('--savero-sub-bottom', String(sc.bottom));
      if (sc.pad) rootStyle.setProperty('--savero-sub-pad', String(sc.pad));
      if (sc.radius) rootStyle.setProperty('--savero-sub-radius', String(sc.radius));
      return;
    }
    if (d.action === 'pictureAudio') {
      var vPa = attachedVideo || findVideo(document);
      applyPictureAudio(vPa, d.value || {});
      if (vPa) postTelemetry(vPa);
      return;
    }
    if (d.action === 'autoSyncMode') {
      ensureStyle();
      var cfg = d.value || {};
      externalSubActive = !!cfg.externalSub;
      document.documentElement.classList.toggle('savero-ext-sub-active', externalSubActive);
      if (externalSubActive) {
        var vExt = attachedVideo || findVideo(document);
        enforceExternalSubSuppression(vExt);
      } else {
        extSubNativeOffSent = false;
        clearExternalSubDomTags();
      }
      return;
    }
    if (d.action === 'captureAudioClip') {
      var acfg = d.value || {};
      var vCap = attachedVideo || findVideo(document);
      captureAudioAnchorClip(vCap, Number(acfg.seq) || 1, Number(acfg.durationMs) || 10500);
      return;
    }

    if (d.action === 'initAudio') {
      var ia = d.value || {};
      if (ia.localPort && Number(ia.localPort) > 0) {
        saveroLocalPort = Number(ia.localPort);
        if (activeMediaSession && !activeMediaSession.registerSent && !preloadHoldMode) {
          registerSessionWithRustProxy(activeMediaSession);
        }
      }
      if (typeof ia.theaterMode === 'boolean') {
        theaterAmbientMode = ia.theaterMode;
      }
      if (typeof ia.volume === 'number' && isFinite(ia.volume)) {
        targetInitVol = Math.max(0, Math.min(1, ia.volume));
      } else {
        targetInitVol = 1.0;
      }
      targetInitMuted = !!ia.muted;
      userAudioLocked = false;
      audioEnforceUntilMs = Date.now() + 7500;
      var vIa = attachedVideo || findVideo(document);
      if (vIa) {
        enforceInitialAudio(vIa);
        postTelemetry(vIa);
      }
      return;
    }
    if (d.action === 'prewarmTime') {
      var pwCfg = d.value || {};
      prewarmTargetTimestamp(pwCfg.targetSec);
      return;
    }
    if (d.action === 'theaterMode') {
      theaterAmbientMode = !!d.value;
      if (theaterAmbientMode) {
        lastAmbientSampleMs = 0;
        var vTh = attachedVideo || findVideo(document);
        if (vTh) postTelemetry(vTh);
      }
      return;
    }
    if (d.action === 'preloadHold') {
      preloadHoldMode = true;
      var vp = attachedVideo || findVideo(document);
      if (vp) {
        vp.muted = true;
        try { vp.pause(); } catch (e) {}
        tuneLiveHlsInstances(vp);
      }
      return;
    }
    if (d.action === 'activatePreloaded') {
      preloadHoldMode = false;
      var cfgA = d.value || {};
      var va = attachedVideo || findVideo(document);
      targetInitVol = (typeof cfgA.volume === 'number' && isFinite(cfgA.volume))
        ? Math.max(0, Math.min(1, cfgA.volume)) : 1.0;
      targetInitMuted = !!cfgA.muted;
      audioEnforceUntilMs = Date.now() + 5500;
      if (activeMediaSession) {
        registerSessionWithRustProxy(activeMediaSession);
      }
      if (va) {
        bindVideo(va);
        tuneLiveHlsInstances(va);
        va.muted = targetInitMuted;
        va.volume = targetInitVol;
        enforceInitialAudio(va);
        if (va.currentTime > 0.35) {
          try { va.currentTime = 0; } catch (e) {}
        }
        applyPictureAudio(va, currentPictureAudio);
        if (cfgA.quality) {
          var qA = parseInt(String(cfgA.quality), 10) || 0;
          if (qA > 0) applyProviderQuality(qA, 0, true);
        }
        va.play().catch(function(){});
        postTelemetry(va);
      }
      if (lastCapturedHlsPayload) {
        try {
          window.top.postMessage({ __saveroBridge: true, capturedHls: lastCapturedHlsPayload }, '*');
        } catch (e) {}
      }
      if (lastCapturedSubPayload) {
        try {
          window.top.postMessage({ __saveroBridge: true, capturedSub: lastCapturedSubPayload }, '*');
        } catch (e) {}
      } else if (va) {
        extractActiveTrackCues(va);
      }
      return;
    }

    var v = attachedVideo || findVideo(document);
    if (d.action === 'triggerPlay') {
      tryClickWrapperSplash(true);
      if (v) {
        bindVideo(v);
        v.play().catch(function(){});
        postTelemetry(v);
      }
      return;
    }
    if (!v) return;
    bindVideo(v);

    switch (d.action) {
      case 'play':
        v.play().catch(function(){});
        break;
      case 'pause':
        v.pause();
        break;
      case 'toggle':
        if (v.paused) v.play().catch(function(){}); else v.pause();
        break;
      case 'seek':
        var s = Math.max(0, Number(d.value) || 0);
        if (isFinite(v.duration) && v.duration > 0) s = Math.min(v.duration, s);
        // Prevent HLS.js segment fetch cancellation: if <video> is ALREADY at `s` buffering that
        // segment (`|currentTime - s| <= 2.0`), never re-assign `currentTime` and abort the download!
        if (Math.abs((v.currentTime || 0) - s) > 2.0) {
          var wasPlayingSeek = !v.paused;
          window.__saveroLastSeekMs = Date.now();
          window.__saveroStallSince = 0;
          window.__saveroStallNudges = 0;
          v.currentTime = s;
          if (wasPlayingSeek && !preloadHoldMode) {
            v.play().catch(function(){});
          }
        }
        break;
      case 'seekDelta':
        var next = (v.currentTime || 0) + (Number(d.value) || 0);
        next = Math.max(0, next);
        if (isFinite(v.duration) && v.duration > 0) next = Math.min(v.duration, next);
        window.__saveroLastSeekMs = Date.now();
        window.__saveroStallSince = 0;
        window.__saveroStallNudges = 0;
        v.currentTime = next;
        break;
      case 'volume':
        userAudioLocked = true;
        var vol = Math.max(0, Math.min(1, Number(d.value)));
        if (isFinite(vol)) {
          targetInitVol = vol;
          v.volume = vol;
          if (vol > 0) { v.muted = false; targetInitMuted = false; }
          try {
            var mpV = document.querySelector('media-player');
            if (mpV) { mpV.volume = vol; if (vol > 0) mpV.muted = false; }
          } catch (e) {}
        }
        break;
      case 'muted':
        userAudioLocked = true;
        targetInitMuted = !!d.value;
        v.muted = targetInitMuted;
        try {
          var mpM = document.querySelector('media-player');
          if (mpM) mpM.muted = targetInitMuted;
        } catch (e) {}
        break;
      case 'rate':
        var rt = Math.max(0.25, Math.min(3.0, Number(d.value) || 1));
        v.playbackRate = rt;
        break;
      case 'fit':
        applyFit(v, d.value);
        break;
      case 'setNativeSub':
        try {
          var subVal = d.value;
          var idx = (subVal && typeof subVal === 'object') ? Number(subVal.index) : Number(subVal);
          var lbl = (subVal && typeof subVal === 'object') ? String(subVal.label || '') : '';
          autoSubSucceeded = true;
          if (isFinite(idx) && idx >= 0) {
            externalSubActive = false;
            extSubNativeOffSent = false;
            document.documentElement.classList.remove('savero-ext-sub-active');
            clearExternalSubDomTags();
          }
          selectSubtitleTrack(v, isFinite(idx) ? idx : -1, lbl);
        } catch (e) {}
        break;
      case 'setAudioTrack':
        try {
          selectProviderAudioSource(v, d.value);
        } catch (e) {}
        break;
      case 'setQuality':
        try {
          applyProviderQuality(Number(d.value) || 0);
        } catch (e) {}
        break;
    }
    postTelemetry(v);
  });

  // Hide floating outer-wrapper server bar on EmbedWave (`embedwave.cc`) when child iframe is playing
  var wrapperAutoPlayTried = false;
  function tryClickWrapperSplash(force) {
    if ((!force && wrapperAutoPlayTried) || (attachedVideo && !attachedVideo.paused)) return;
    // Auto-advance safe single-click splash gates on VidSrc.sh / VidSrc.mov / 2Embed / MultiEmbed
    // ONLY when there is no Turnstile/CAPTCHA visible!
    if (document.querySelector('iframe[src*="challenges.cloudflare.com"]')) return;
    var splash = document.querySelector('#bigPlay.jw-bigplay, .playbtnx, .play-button, .vjs-big-play-button, .cinematic-play-button, .vf-overlay-play');
    if (splash) {
      wrapperAutoPlayTried = true;
      setTimeout(function() {
        try { splash.click(); } catch (e) {}
      }, force ? 40 : 420);
    }
  }

  function scan() {
    if (document.hidden) {
      setTimeout(scan, 1800);
      return;
    }
    var v = attachedVideo && document.contains(attachedVideo) ? attachedVideo : findVideo(document);
    if (v) {
      bindVideo(v);
      var isReadyNow = (v.readyState >= 2 && isFinite(v.duration) && v.duration > 15)
        || (!v.paused && v.currentTime > 0.15 && v.readyState >= 2);
      if (!isReadyNow || !v.paused || lastScanPaused !== true) {
        lastScanPaused = !!v.paused;
        postTelemetry(v);
      }
      setTimeout(scan, isReadyNow ? (v.paused ? 1500 : 1000) : 340);
    } else {
      // Surface Cloudflare Turnstile / server error pages immediately so our Rust curtain lifts
      // cleanly instead of holding a silent black screen!
      if (hasProviderErrorOverlay()) {
        document.documentElement.classList.remove('savero-pro-hud');
        document.documentElement.classList.remove('savero-wrapper-quiet');
        try {
          window.top.postMessage({ __saveroBridge: true, ready: false, frameReady: false, providerBlocked: true }, '*');
        } catch (e) {}
        setTimeout(scan, 1000);
        return;
      }
      // Quietly hide outer-wrapper chrome across ALL wrapper providers:
      // EmbedWave (`.emb-btn`), MultiEmbed (`streamingnow.mov` purple `.sources-toggle-3` & `.main-loader`),
      // VidSrc.sh (`#vs-title`), VidSrc.mov & 2Embed (invisible fullscreen `<a id="lk*">` click-hijackers)!
      if (!nativeChromeForced) {
        var hasWrapperUi = document.querySelector('.emb-btn, .sources-toggle-header-container, .sources-toggle-3, #vs-title, a[id^="lk"]');
        var hasChildIframe = !!document.querySelector('iframe');
        if (hasWrapperUi && (hasChildIframe || location.hostname.indexOf('streamingnow') !== -1 || location.hostname.indexOf('vidsrc') !== -1)) {
          ensureStyle();
          document.documentElement.classList.add('savero-wrapper-quiet');
          var hideSel = '.emb-btn, [class*="emb-"], .sources-toggle-header-container, .sources-toggle, .sources-toggle-2, .sources-toggle-3, .js-sourcelist-toggle-3, .sources-list, .main-loader, #vs-title, a[id^="lk"], [class*="vast" i], [class*="skip-ad" i], [class*="skip_ad" i]';
          var eb = document.querySelectorAll(hideSel);
          for (var k = 0; k < eb.length; k++) {
            if (!eb[k].querySelector('iframe, video')) eb[k].setAttribute('data-savero-hidden-ui', '1');
          }
          tagProviderChrome(false);
        }
      }
      tryClickWrapperSplash();
      setTimeout(scan, 340);
    }
  }

  setTimeout(scan, 260);
  try {
    new MutationObserver(function() {
      if (document.hidden) return;
      var now = Date.now();
      if (now - lastMutScanMs < 240) return;
      lastMutScanMs = now;
      if (!attachedVideo || !document.contains(attachedVideo)) {
        var v = findVideo(document);
        if (v) bindVideo(v);
      }
      if (!nativeChromeForced && document.documentElement.classList.contains('savero-pro-hud')) {
        scheduleTagChrome();
      }
    }).observe(document.documentElement, { childList: true, subtree: true });
  } catch (e) {}
})();
"#;

/// Clean YouTube Trailer Subframe Cleaner injected via WebView2 `ICoreWebView2Frame2::ExecuteScript`.
/// 1) Fixes `.html5-video-container` `height: 0px` collapse by locking BOTH container and `<video>` to `100vw×100vh` `object-fit: cover`.
/// 2) Strips 100% of YouTube overlays (desktop AND 2026 compact/touch embed UI: title, HBO Max channel badge,
///    |< || >| controls, More videos drawer, YouTube watermark, pause overlay, endscreen, spinner) via universal sibling hide.
/// 3) Notifies parent ONLY when `<video>` is genuinely playing (`readyState >= 3 && currentTime >= 0.14`) so poster fades out cleanly!
#[cfg(target_os = "windows")]
const SAVERO_YT_TRAILER_CLEANER_JS: &str = r#"
(function() {
  if (window.__saveroYtCleanerInstalled) return;
  try {
    var h = (location.hostname || '').toLowerCase();
    var p = (location.pathname || '').toLowerCase();
    if ((h.indexOf('youtube.com') === -1 && h.indexOf('youtube-nocookie.com') === -1) || p.indexOf('/embed/') !== 0) {
      return;
    }
  } catch (e) { return; }
  window.__saveroYtCleanerInstalled = true;

  function injectCleanCss() {
    var st = document.getElementById('savero-yt-clean-css');
    if (!st) {
      st = document.createElement('style');
      st.id = 'savero-yt-clean-css';
      st.textContent = [
        'html, body, #player, #player-container, .html5-video-player, .html5-video-container {',
        '  position: fixed !important; inset: 0 !important; width: 100vw !important; height: 100vh !important;',
        '  margin: 0 !important; padding: 0 !important; overflow: hidden !important; background: #000 !important;',
        '}',
        'body:has(video) *:not(video):not(:has(video)) {',
        '  display: none !important; opacity: 0 !important; visibility: hidden !important; pointer-events: none !important;',
        '}',
        'video, video.html5-main-video {',
        '  position: fixed !important; inset: 0 !important; width: 100vw !important; height: 100vh !important;',
        '  object-fit: cover !important; left: 0 !important; top: 0 !important; z-index: 2147483647 !important;',
        '  opacity: 1 !important; visibility: visible !important; display: block !important;',
        '}',
        '.html5-video-player > :not(.html5-video-container),',
        '.ytp-chrome-top, .ytp-chrome-bottom, .ytp-gradient-top, .ytp-gradient-bottom,',
        '.ytp-watermark, .ytp-youtube-button, .ytp-pause-overlay, .ytp-pause-overlay-container,',
        '.ytp-ce-element, .ytp-endscreen-content, .ytp-spinner, .ytp-bezel, .ytp-bezel-text-wrapper,',
        '.ytp-title, .ytp-title-channel, .ytp-show-cards-title, .ytp-cued-thumbnail-overlay,',
        '.ytp-large-play-button, .iv-branding, .annotation, .ytp-impression-link,',
        '.ytp-cards-teaser, .ytp-paid-content-overlay, .ytp-suggested-action, .ytp-watch-later-button,',
        '.ytp-share-button, .ytp-overflow-button, .ytp-copylink-button, .ytp-contextmenu,',
        '.ytp-fullscreen-grid, .ytp-unmute, .ytp-player-content, [class*="ytm-" i], [class*="player-controls" i] {',
        '  display: none !important; opacity: 0 !important; visibility: hidden !important; pointer-events: none !important;',
        '}'
      ].join('\n');
      (document.head || document.documentElement).appendChild(st);
    }
  }
  injectCleanCss();
  try {
    new MutationObserver(function() { injectCleanCss(); }).observe(document.documentElement, { childList: true, subtree: true });
  } catch (e) {}

  var reported = false;
  var tries = 0;

  function checkPlaying() {
    injectCleanCss();
    var v = document.querySelector('video');
    if (v) {
      if (v.paused && tries < 22) {
        try { v.play().catch(function(){}); } catch (e) {}
      }
      if (!reported && v.readyState >= 3 && !v.paused && v.currentTime >= 0.14) {
        reported = true;
        try { window.parent.postMessage({ __saveroYtPlaying: true, t: v.currentTime }, '*'); } catch (e) {}
        return;
      }
    }
    tries++;
    if (!reported && tries < 75) {
      setTimeout(checkPlaying, 110);
    }
  }
  setTimeout(checkPlaying, 90);

  window.addEventListener('message', function(ev) {
    var d = ev.data;
    if (!d || typeof d !== 'object' || !d.__saveroYtCmd) return;
    var v = document.querySelector('video');
    if (!v) return;
    if (d.__saveroYtCmd === 'mute') {
      v.muted = true;
    } else if (d.__saveroYtCmd === 'unMute') {
      v.muted = false;
      if (v.volume < 0.2) v.volume = 0.85;
    } else if (d.__saveroYtCmd === 'pauseVideo') {
      v.pause();
    } else if (d.__saveroYtCmd === 'playVideo') {
      v.play().catch(function(){});
    }
  });
})();
"#;

/// Recursively attaches our subframe video bridge & YouTube trailer cleaner to a WebView2 iframe
/// and any nested child iframes (on creation, DOMContentLoaded, AND NavigationCompleted!).
#[cfg(target_os = "windows")]
fn subframe_video_bridge_hstring() -> &'static windows_core::HSTRING {
    static SCRIPT: OnceLock<windows_core::HSTRING> = OnceLock::new();
    SCRIPT.get_or_init(|| {
        let port = BOOT_CTX.get().map(|b| b.local_port).unwrap_or(0);
        let full = format!("window.__saveroLocalPort = {port};\n{SAVERO_SUBFRAME_VIDEO_BRIDGE_JS}");
        windows_core::HSTRING::from(full)
    })
}

#[cfg(target_os = "windows")]
#[allow(unsafe_code)]
unsafe fn attach_subframe_video_bridge(
    frame: &webview2_com::Microsoft::Web::WebView2::Win32::ICoreWebView2Frame,
) {
    use webview2_com::Microsoft::Web::WebView2::Win32::{ICoreWebView2Frame2, ICoreWebView2Frame7};
    use webview2_com::{
        FrameChildFrameCreatedEventHandler, FrameDOMContentLoadedEventHandler,
        FrameNavigationCompletedEventHandler,
    };
    use windows_core::{HSTRING, Interface};

    if let Ok(frame2) = frame.cast::<ICoreWebView2Frame2>() {
        let mut dom_tok: i64 = 0;
        let dom_handler = FrameDOMContentLoadedEventHandler::create(Box::new(move |sender, _| {
            if let Some(f) = sender
                && let Ok(f2) = f.cast::<ICoreWebView2Frame2>()
            {
                let js = subframe_video_bridge_hstring();
                let yt_js = HSTRING::from(SAVERO_YT_TRAILER_CLEANER_JS);
                // SAFETY: `f2` is a live WebView2 subframe on the UI thread.
                unsafe {
                    let _ = f2.ExecuteScript(js, None);
                    let _ = f2.ExecuteScript(&yt_js, None);
                }
            }
            Ok(())
        }));
        let mut nav_tok: i64 = 0;
        let nav_handler =
            FrameNavigationCompletedEventHandler::create(Box::new(move |sender, _| {
                if let Some(f) = sender
                    && let Ok(f2) = f.cast::<ICoreWebView2Frame2>()
                {
                    let js = subframe_video_bridge_hstring();
                    let yt_js = HSTRING::from(SAVERO_YT_TRAILER_CLEANER_JS);
                    // SAFETY: `f2` is a live WebView2 subframe on the UI thread.
                    unsafe {
                        let _ = f2.ExecuteScript(js, None);
                        let _ = f2.ExecuteScript(&yt_js, None);
                    }
                }
                Ok(())
            }));
        // SAFETY: `frame2` is a live WebView2 subframe on the UI thread.
        unsafe {
            let _ = frame2.add_DOMContentLoaded(&dom_handler, &mut dom_tok);
            let _ = frame2.add_NavigationCompleted(&nav_handler, &mut nav_tok);
            let js = subframe_video_bridge_hstring();
            let yt_js = HSTRING::from(SAVERO_YT_TRAILER_CLEANER_JS);
            let _ = frame2.ExecuteScript(js, None);
            let _ = frame2.ExecuteScript(&yt_js, None);
        }
    }

    if let Ok(frame7) = frame.cast::<ICoreWebView2Frame7>() {
        let mut child_tok: i64 = 0;
        let child_handler = FrameChildFrameCreatedEventHandler::create(Box::new(move |_, args| {
            if let Some(a) = args
                && let Ok(child) = unsafe { a.Frame() }
            {
                // SAFETY: `child` is a valid newly created nested WebView2 subframe.
                unsafe {
                    attach_subframe_video_bridge(&child);
                }
            }
            Ok(())
        }));
        // SAFETY: `frame7` is a live WebView2 subframe supporting nested child frame events.
        unsafe {
            let _ = frame7.add_FrameCreated(&child_handler, &mut child_tok);
        }
    }
}

/// Trims physical RAM working sets of our Pure Rust host AND every child WebView2 process
/// via native `K32EmptyWorkingSet` (kernel32.dll) when the window is minimized.
#[cfg(target_os = "windows")]
#[allow(unsafe_code)]
unsafe fn trim_process_working_sets(
    env: &webview2_com::Microsoft::Web::WebView2::Win32::ICoreWebView2Environment,
) {
    use webview2_com::Microsoft::Web::WebView2::Win32::ICoreWebView2Environment8;
    use windows_core::Interface;
    use windows_sys::Win32::Foundation::CloseHandle;
    use windows_sys::Win32::System::ProcessStatus::K32EmptyWorkingSet;
    use windows_sys::Win32::System::Threading::{
        GetCurrentProcess, OpenProcess, PROCESS_QUERY_INFORMATION, PROCESS_SET_QUOTA,
    };

    // SAFETY: `GetCurrentProcess()` returns the valid pseudo-handle for our own process.
    unsafe {
        let _ = K32EmptyWorkingSet(GetCurrentProcess());
    }

    // SAFETY: `env` is a live WebView2 environment; we query its child process PIDs and
    // request an OS working-set trim on each handle before closing it immediately.
    unsafe {
        if let Ok(env8) = env.cast::<ICoreWebView2Environment8>()
            && let Ok(infos) = env8.GetProcessInfos()
        {
            let mut count: u32 = 0;
            if infos.Count(&mut count).is_ok() {
                for idx in 0..count {
                    if let Ok(info) = infos.GetValueAtIndex(idx) {
                        let mut pid: i32 = 0;
                        if info.ProcessId(&mut pid).is_ok() && pid > 0 {
                            let h = OpenProcess(
                                PROCESS_QUERY_INFORMATION | PROCESS_SET_QUOTA,
                                0,
                                pid as u32,
                            );
                            if !h.is_null() {
                                let _ = K32EmptyWorkingSet(h);
                                let _ = CloseHandle(h);
                            }
                        }
                    }
                }
            }
        }
    }
}

#[cfg(target_os = "windows")]
static KEEP_AUDIO_ALIVE: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

/// Hybrid WebView2 background lifecycle manager (strictly follows Microsoft WebView2 rules
/// without ever mixing `TrySuspend` and `MemoryUsageTargetLevel` on the same cycle):
/// - Minimized + idle (no music/call/active video) -> `SetIsVisible(false)` + `TrySuspend` + `K32EmptyWorkingSet`
/// - Minimized + audio/call active -> `MemoryUsageTargetLevel::LOW` + `K32EmptyWorkingSet` (zero audio interruption)
/// - Restored -> instant `Resume()` / `SetIsVisible(true)` or `MemoryUsageTargetLevel::NORMAL`
#[cfg(target_os = "windows")]
#[allow(unsafe_code)]
fn apply_webview2_background_mode(
    win: &dioxus_desktop::DesktopContext,
    minimized: bool,
    keep_audio_alive: bool,
) {
    use dioxus_desktop::wry::WebViewExtWindows;
    use std::sync::atomic::{AtomicU8, Ordering};
    use webview2_com::Microsoft::Web::WebView2::Win32::{
        COREWEBVIEW2_MEMORY_USAGE_TARGET_LEVEL_LOW, COREWEBVIEW2_MEMORY_USAGE_TARGET_LEVEL_NORMAL,
        ICoreWebView2_3, ICoreWebView2_19,
    };
    use webview2_com::TrySuspendCompletedHandler;
    use windows_core::{HSTRING, Interface};

    // 0 = Foreground, 1 = MinimizedLowMem, 2 = MinimizedDeepFreeze
    static BG_STATE: AtomicU8 = AtomicU8::new(0);
    let desired: u8 = if !minimized {
        0
    } else if keep_audio_alive {
        1
    } else {
        2
    };

    let prev = BG_STATE.swap(desired, Ordering::AcqRel);
    if prev == desired {
        return;
    }

    let webview = win.webview.webview();
    let controller = win.webview.controller();
    let env = win.webview.environment();

    // SAFETY: `webview`, `controller`, and `env` are valid COM interfaces owned by the live Wry
    // WebView2 host on the UI thread.
    unsafe {
        match desired {
            0 => {
                // Restoring to foreground
                let _ = controller.SetIsVisible(true);
                if prev == 2 {
                    if let Ok(wv3) = webview.cast::<ICoreWebView2_3>() {
                        let _ = wv3.Resume();
                    }
                } else if prev == 1
                    && let Ok(wv19) = webview.cast::<ICoreWebView2_19>()
                {
                    let _ = wv19
                        .SetMemoryUsageTargetLevel(COREWEBVIEW2_MEMORY_USAGE_TARGET_LEVEL_NORMAL);
                }
                let js = HSTRING::from(
                    "window.__saveroSetAppHidden && window.__saveroSetAppHidden(false);",
                );
                let _ = webview.ExecuteScript(&js, None);
            }
            1 => {
                // Minimized while music / call / active playback is running -> LOW memory without suspend
                let js = HSTRING::from(
                    "window.__saveroSetAppHidden && window.__saveroSetAppHidden(true);",
                );
                let _ = webview.ExecuteScript(&js, None);
                if let Ok(wv19) = webview.cast::<ICoreWebView2_19>() {
                    let _ =
                        wv19.SetMemoryUsageTargetLevel(COREWEBVIEW2_MEMORY_USAGE_TARGET_LEVEL_LOW);
                }
                trim_process_working_sets(&env);
            }
            2 => {
                // Minimized & idle -> Deep-Freeze WebView2 (0% CPU + massive physical RAM reclamation)
                let js = HSTRING::from(
                    "window.__saveroSetAppHidden && window.__saveroSetAppHidden(true);",
                );
                let _ = webview.ExecuteScript(&js, None);
                let _ = controller.SetIsVisible(false);
                if let Ok(wv3) = webview.cast::<ICoreWebView2_3>() {
                    let env_cb = env.clone();
                    let handler = TrySuspendCompletedHandler::create(Box::new(move |_, _| {
                        // Trim physical working sets ONLY if the window is still minimized
                        if BG_STATE.load(Ordering::Acquire) == 2 {
                            trim_process_working_sets(&env_cb);
                        }
                        Ok(())
                    }));
                    if wv3.TrySuspend(&handler).is_err() {
                        trim_process_working_sets(&env);
                    }
                } else {
                    trim_process_working_sets(&env);
                }
            }
            _ => {}
        }
    }
}

/// Installs native Windows WebView2 engine hooks:
/// 1. Disables unneeded browser chrome/autofill overhead via `ICoreWebView2Settings*`.
/// 2. `ICoreWebView2_22` `SCRIPT`-only Ad-Shield neutralizing popunder/click-hijack ad scripts.
/// 3. `ICoreWebView2::add_ContainsFullScreenElementChanged` syncing HTML5 fullscreen to True OS
///    Borderless Fullscreen covering the Windows taskbar.
/// 4. `ICoreWebView2_4::add_FrameCreated` injecting our Pro Subframe Video Bridge into provider iframes.
#[cfg(target_os = "windows")]
#[allow(unsafe_code)]
fn install_webview2_native_hooks() {
    use dioxus_desktop::wry::WebViewExtWindows;
    use std::sync::atomic::{AtomicBool, Ordering};
    #[cfg(not(debug_assertions))]
    use webview2_com::Microsoft::Web::WebView2::Win32::ICoreWebView2Settings3;
    use webview2_com::Microsoft::Web::WebView2::Win32::{
        COREWEBVIEW2_WEB_RESOURCE_CONTEXT_DOCUMENT, COREWEBVIEW2_WEB_RESOURCE_CONTEXT_FETCH,
        COREWEBVIEW2_WEB_RESOURCE_CONTEXT_SCRIPT,
        COREWEBVIEW2_WEB_RESOURCE_CONTEXT_XML_HTTP_REQUEST,
        COREWEBVIEW2_WEB_RESOURCE_REQUEST_SOURCE_KINDS_ALL, ICoreWebView2_4, ICoreWebView2_22,
        ICoreWebView2Settings4, ICoreWebView2Settings6,
    };
    use webview2_com::{
        ContainsFullScreenElementChangedEventHandler, FrameCreatedEventHandler,
        WebResourceRequestedEventHandler, take_pwstr,
    };
    use windows_core::{BOOL, HSTRING, Interface, PWSTR};

    static INSTALLED: AtomicBool = AtomicBool::new(false);
    if INSTALLED.swap(true, Ordering::SeqCst) {
        return;
    }

    let win = dioxus_desktop::window();
    let tao_win = std::sync::Arc::clone(&win.window);
    let webview = win.webview.webview();
    let env = win.webview.environment();

    // SAFETY: `webview` and `env` are valid COM interfaces owned by the live Wry WebView2
    // controller on the UI thread; callbacks execute synchronously on the UI thread.
    unsafe {
        // 0. Trim unneeded WebView2 browser features (zero overhead desktop shell)
        if let Ok(settings) = webview.Settings() {
            let _ = settings.SetIsStatusBarEnabled(false);
            let _ = settings.SetIsBuiltInErrorPageEnabled(false);
            if let Ok(s4) = settings.cast::<ICoreWebView2Settings4>() {
                let _ = s4.SetIsGeneralAutofillEnabled(false);
                let _ = s4.SetIsPasswordAutosaveEnabled(false);
            }
            if let Ok(s6) = settings.cast::<ICoreWebView2Settings6>() {
                let _ = s6.SetIsSwipeNavigationEnabled(false);
            }
            #[cfg(not(debug_assertions))]
            if let Ok(s3) = settings.cast::<ICoreWebView2Settings3>() {
                let _ = s3.SetAreBrowserAcceleratorKeysEnabled(false);
            }
        }

        // 1. Cross-origin SCRIPT + XHR/Fetch/Sub-Document Ad & VAST Shield
        let all_uri = HSTRING::from("*");
        for res_ctx in [
            COREWEBVIEW2_WEB_RESOURCE_CONTEXT_SCRIPT,
            COREWEBVIEW2_WEB_RESOURCE_CONTEXT_XML_HTTP_REQUEST,
            COREWEBVIEW2_WEB_RESOURCE_CONTEXT_FETCH,
            COREWEBVIEW2_WEB_RESOURCE_CONTEXT_DOCUMENT,
        ] {
            if let Ok(wv22) = webview.cast::<ICoreWebView2_22>() {
                let _ = wv22.AddWebResourceRequestedFilterWithRequestSourceKinds(
                    &all_uri,
                    res_ctx,
                    COREWEBVIEW2_WEB_RESOURCE_REQUEST_SOURCE_KINDS_ALL,
                );
            } else {
                let _ = webview.AddWebResourceRequestedFilter(&all_uri, res_ctx);
            }
        }

        let mut req_token: i64 = 0;
        let req_handler = WebResourceRequestedEventHandler::create(Box::new(move |_, args| {
            let Some(args) = args else {
                return Ok(());
            };
            let mut ctx = COREWEBVIEW2_WEB_RESOURCE_CONTEXT_SCRIPT;
            let _ = args.ResourceContext(&mut ctx);

            let req = args.Request()?;
            let mut uri_raw = PWSTR::null();
            req.Uri(&mut uri_raw)?;
            let uri = take_pwstr(uri_raw);

            let (blocked, content_type) = if ctx == COREWEBVIEW2_WEB_RESOURCE_CONTEXT_SCRIPT {
                (
                    should_block_player_script(&uri),
                    "application/javascript; charset=utf-8",
                )
            } else if ctx == COREWEBVIEW2_WEB_RESOURCE_CONTEXT_DOCUMENT {
                (
                    should_block_ad_network_request(&uri),
                    "text/html; charset=utf-8",
                )
            } else {
                (
                    should_block_ad_network_request(&uri),
                    "application/json; charset=utf-8",
                )
            };

            if blocked {
                let status = HSTRING::from("OK");
                let headers = HSTRING::from(format!(
                    "Content-Type: {content_type}\r\nAccess-Control-Allow-Origin: *"
                ));
                if let Ok(resp) = env.CreateWebResourceResponse(None, 200, &status, &headers) {
                    let _ = args.SetResponse(&resp);
                }
            }
            Ok(())
        }));
        let _ = webview.add_WebResourceRequested(&req_handler, &mut req_token);

        // 2. True OS Fullscreen sync covering the Windows Taskbar.
        // CRITICAL: WebView2 COM callbacks fire outside Dioxus's RuntimeGuard, so we MUST use
        // our cloned `Arc<tao::window::Window>` and NEVER call `dioxus_desktop::window()` here!
        let mut fs_token: i64 = 0;
        let fs_tao_win = std::sync::Arc::clone(&tao_win);
        let fs_handler = ContainsFullScreenElementChangedEventHandler::create(Box::new(
            move |sender, _| {
                if let Some(wv) = sender {
                    let mut is_fs = BOOL(0);
                    if wv.ContainsFullScreenElement(&mut is_fs).is_ok() {
                        let fs = is_fs.as_bool();
                        apply_os_fullscreen_on_window(&fs_tao_win, fs);
                        let sync_js = HSTRING::from(format!(
                            "window.__saveroOsFullscreenSync && window.__saveroOsFullscreenSync({});",
                            if fs { "true" } else { "false" }
                        ));
                        let _ = wv.ExecuteScript(&sync_js, None);
                    }
                }
                Ok(())
            },
        ));
        let _ = webview.add_ContainsFullScreenElementChanged(&fs_handler, &mut fs_token);

        // 3. Cross-Origin Subframe Video Bridge injection (VidFast / VidLink / VidCore / VidSrc)
        if let Ok(wv4) = webview.cast::<ICoreWebView2_4>() {
            let mut frame_token: i64 = 0;
            let frame_handler = FrameCreatedEventHandler::create(Box::new(move |_, args| {
                if let Some(a) = args
                    && let Ok(frame) = a.Frame()
                {
                    attach_subframe_video_bridge(&frame);
                }
                Ok(())
            }));
            let _ = wv4.add_FrameCreated(&frame_handler, &mut frame_token);
        }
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

    // Hybrid Smart Deep-Freeze when minimized: TrySuspend + EmptyWorkingSet if idle,
    // or MemoryUsageTargetLevel::LOW if music/call/video is actively playing.
    // Uses a lock-free AtomicBool + captured DesktopContext so hot Win32 events NEVER borrow
    // Dioxus signals or call `dioxus_desktop::window()` re-entrantly!
    #[cfg(target_os = "windows")]
    {
        use std::sync::atomic::Ordering;

        use_effect(move || {
            let active = (state.is_playing)()
                || (state.active_call)().is_some()
                || ((state.active_playback)().is_some() && !(state.cinema_is_paused)());
            KEEP_AUDIO_ALIVE.store(active, Ordering::Relaxed);
        });

        let win_ctx = dioxus_desktop::window();
        dioxus_desktop::use_wry_event_handler(move |event, _| {
            use dioxus_desktop::tao::event::{Event, WindowEvent};
            if let Event::WindowEvent { event, .. } = event {
                match event {
                    WindowEvent::Resized(size) => {
                        if is_os_fullscreen_active(&win_ctx.window) {
                            apply_webview2_background_mode(&win_ctx, false, true);
                            return;
                        }
                        let minimized =
                            (size.width == 0 && size.height == 0) || win_ctx.is_minimized();
                        let keep_audio = KEEP_AUDIO_ALIVE.load(Ordering::Relaxed);
                        apply_webview2_background_mode(&win_ctx, minimized, keep_audio);
                    }
                    WindowEvent::Focused(true) if !win_ctx.is_minimized() => {
                        let keep_audio = KEEP_AUDIO_ALIVE.load(Ordering::Relaxed);
                        apply_webview2_background_mode(&win_ctx, false, keep_audio);
                    }
                    _ => {}
                }
            }
        });
    }

    // Cold-launch restore DPAPI-encrypted session automatically (or debug preview fixture)
    use_effect(move || {
        #[cfg(target_os = "windows")]
        install_webview2_native_hooks();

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
    let boot_stage = (state.boot_stage_label)();
    let boot_pct = (state.boot_progress_pct)();
    let is_ready = (state.session)().is_some()
        && (state.profile)().is_some()
        && !(state.needs_profile_claim)();

    // Smooth crossfade exit for the Launch Splash so Cinema/Auth appears underneath with zero flash!
    let mut splash_mounted = use_signal(|| true);
    let mut splash_exiting = use_signal(|| false);
    let mut intro_visible = use_signal(|| false);
    let mut intro_exiting = use_signal(|| false);
    let mut intro_auto_played = use_signal(|| false);
    let mut intro_gen = use_signal(|| 0u64);
    let mut last_replay_tok = use_signal(|| 0u64);

    use_effect(move || {
        if !(state.bootstrapping)() && *splash_mounted.peek() && !*splash_exiting.peek() {
            splash_exiting.set(true);
            spawn(async move {
                tokio::time::sleep(std::time::Duration::from_millis(300)).await;
                splash_mounted.set(false);
            });
        }
    });

    // Optional Cinematic Light-Ribbon Startup Intro (~1.45s, skippable via Esc/Click, toggleable in Settings!)
    // Skipped automatically in SAVERO_UI_PREVIEW mode unless SAVERO_UI_PREVIEW=cinema-intro.
    use_effect(move || {
        let ready = !(state.bootstrapping)()
            && (state.session)().is_some()
            && (state.profile)().is_some()
            && !(state.needs_profile_claim)();
        let replay_tok = (state.startup_intro_replay_tok)();
        let manual_replay = replay_tok > *last_replay_tok.peek();
        let preview_env = std::env::var("SAVERO_UI_PREVIEW").ok().unwrap_or_default();
        let allow_auto = preview_env.trim().is_empty()
            && ready
            && state.prefs.peek().startup_intro_enabled
            && !*intro_auto_played.peek();

        if allow_auto || manual_replay {
            if manual_replay {
                last_replay_tok.set(replay_tok);
            }
            if allow_auto {
                intro_auto_played.set(true);
            }
            let next_g = intro_gen.peek().wrapping_add(1);
            intro_gen.set(next_g);
            intro_exiting.set(false);
            intro_visible.set(true);
            let play_intro_chime = state.prefs.peek().startup_intro_sound_enabled;
            let _ = document::eval(&format!(
                "(function(){{\
                  var el=document.getElementById('savero-cinematic-intro');\
                  if(el){{try{{el.focus({{preventScroll:true}});}}catch(_){{}}}}\
                  if(window.__saveroIntroEsc){{window.removeEventListener('keydown',window.__saveroIntroEsc,true);}}\
                  window.__saveroIntroEsc=function(e){{\
                    var ov=document.getElementById('savero-cinematic-intro');\
                    if(!ov){{window.removeEventListener('keydown',window.__saveroIntroEsc,true);return;}}\
                    if(e.key==='Escape'||e.key==='Enter'||e.key===' '){{\
                      e.preventDefault();e.stopPropagation();ov.click();\
                    }}\
                  }};\
                  window.addEventListener('keydown',window.__saveroIntroEsc,true);\
                  if({play_intro_chime}){{\
                    try{{\
                      var Ctx=window.AudioContext||window.webkitAudioContext;\
                      if(Ctx){{\
                        var ac=new Ctx();\
                        var now=ac.currentTime;\
                        var master=ac.createGain();\
                        master.gain.setValueAtTime(0.0001,now);\
                        master.gain.exponentialRampToValueAtTime(0.07,now+0.22);\
                        master.gain.exponentialRampToValueAtTime(0.0001,now+1.35);\
                        master.connect(ac.destination);\
                        [196.0,293.66,392.0,493.88].forEach(function(freq,idx){{\
                          var osc=ac.createOscillator();\
                          osc.type=idx%2===0?'sine':'triangle';\
                          osc.frequency.setValueAtTime(freq,now);\
                          var g=ac.createGain();\
                          g.gain.value=idx===0?0.45:0.22;\
                          osc.connect(g);g.connect(master);\
                          osc.start(now+idx*0.035);osc.stop(now+1.4);\
                        }});\
                        setTimeout(function(){{try{{ac.close();}}catch(_){{}}}},1600);\
                      }}\
                    }}catch(_){{}}\
                  }}\
                }})();"
            ));
            let hold_ms = if preview_env.trim().eq_ignore_ascii_case("cinema-intro") {
                4500
            } else {
                1450
            };
            spawn(async move {
                tokio::time::sleep(std::time::Duration::from_millis(hold_ms)).await;
                if *intro_gen.peek() != next_g || !*intro_visible.peek() {
                    return;
                }
                intro_exiting.set(true);
                tokio::time::sleep(std::time::Duration::from_millis(340)).await;
                if *intro_gen.peek() == next_g {
                    intro_visible.set(false);
                    intro_exiting.set(false);
                }
            });
        }
    });

    let mut dismiss_intro = move || {
        if !*intro_visible.peek() || *intro_exiting.peek() {
            return;
        }
        let g = intro_gen.peek().wrapping_add(1);
        intro_gen.set(g);
        intro_exiting.set(true);
        spawn(async move {
            tokio::time::sleep(std::time::Duration::from_millis(220)).await;
            if *intro_gen.peek() == g {
                intro_visible.set(false);
                intro_exiting.set(false);
            }
        });
    };

    rsx! {
        div { class: "app-root", style: "{theme_style}",
            if !is_bootstrapping {
                if is_ready {
                    DesktopShell {}
                } else {
                    AuthView {}
                }
            }

            if intro_visible() {
                div {
                    id: "savero-cinematic-intro",
                    class: if intro_exiting() {
                        "savero-cinematic-intro is-exiting"
                    } else {
                        "savero-cinematic-intro"
                    },
                    tabindex: "0",
                    onclick: move |_| dismiss_intro(),
                    onkeydown: move |ev| {
                        if ev.key() == Key::Escape || ev.key() == Key::Enter || ev.key() == Key::Character(" ".to_owned()) {
                            ev.prevent_default();
                            dismiss_intro();
                        }
                    },
                    div { class: "sci-radial-halo" }
                    div { class: "sci-ribbons", "aria-hidden": "true",
                        for r_idx in 0..19usize {
                            span {
                                key: "sci-rib-{r_idx}",
                                class: "sci-ribbon",
                                style: "--ri:{r_idx};",
                            }
                        }
                    }
                    div { class: "sci-wordmark-wrap",
                        span { class: "sci-kicker", "Cinema   Musik   Kita" }
                        h1 { class: "sci-wordmark",
                            span { "SAVERO" }
                            span { class: "sci-amp", "&" }
                            span { "SOFFIE" }
                        }
                    }
                    span { class: "sci-skip-hint", "Tekan Esc atau klik untuk lewati" }
                }
            }

            if splash_mounted() {
                div {
                    class: if splash_exiting() { "boot-splash is-exiting" } else { "boot-splash" },
                    div { class: "boot-splash-glow" }
                    div { class: "boot-splash-center",
                        div { class: "boot-splash-emblem-wrap",
                            div { class: "boot-splash-emblem",
                                img {
                                    src: "{state.asset_url(\"logo-couple-3d.png\")}",
                                    alt: "Savero & Soffie",
                                }
                            }
                        }
                        div { class: "boot-splash-copy",
                            h1 { class: "boot-splash-title", "Savero & Soffie" }
                            span { class: "boot-splash-sub", "Ruang berdua untuk Cinema, Musik & Pesan" }
                        }
                        div { class: "boot-splash-progress-wrap",
                            div { class: "boot-splash-track",
                                div {
                                    class: "boot-splash-fill",
                                    style: "width:{boot_pct}%;",
                                }
                            }
                            div { class: "boot-splash-meta tnum",
                                span { "{boot_stage}" }
                                span { class: "boot-splash-pct", "{boot_pct}%" }
                            }
                        }
                    }
                }
            }
        }
    }
}
