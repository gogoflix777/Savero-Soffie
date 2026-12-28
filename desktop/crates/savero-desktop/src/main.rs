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
<style>{THEME_CSS}</style>
<script>
(function() {{
  // Layer 4 Popup Shield: suppress stray window.open popups without breaking embed players
  try {{ window.open = function() {{ return null; }}; }} catch (e) {{}}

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

  // Full-Duplex Cinema Telemetry + Subframe Video Bridge Relay (VidFast / VidLink / VidCore / VidSrc)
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
    volume: 1,
    muted: false,
    rate: 1,
    fit: 'contain',
    nativeChrome: false,
    nativeSubs: [],
    audioTracks: [],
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
  }};

  window.__saveroResetCinemaPos = function(startAt) {{
    window.__saveroCinemaPos = {{
      t: Number(startAt) || 0,
      d: 0,
      buffered: Number(startAt) || 0,
      playing: true,
      paused: false,
      pausedSinceMs: 0,
      buffering: false,
      providerHasSub: false,
      bridgeReady: false,
      frameReady: false,
      needsUserPlay: false,
      providerBlocked: false,
      volume: 1,
      muted: false,
      rate: 1,
      fit: 'contain',
      nativeChrome: false,
      nativeSubs: [],
      audioTracks: [],
      capturedSub: null,
      capturedHls: null,
      audioClip: null,
      audioClipError: null,
      osFullscreen: null,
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
      broadcastToCinemaFrames([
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
        if (v > 0) st.muted = false;
        broadcastToCinemaFrames([{{ __savero_ctrl: true, action: 'volume', value: v }}]);
      }}
    }} else if (action === 'muted') {{
      st.muted = !!value;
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
      broadcastToCinemaFrames([{{ __savero_ctrl: true, action: 'autoSyncMode', value: value }}]);
    }} else if (action === 'captureAudioClip') {{
      st.audioClip = null;
      st.audioClipError = null;
      broadcastToCinemaFrames([{{ __savero_ctrl: true, action: 'captureAudioClip', value: value }}]);
    }} else if (action === 'subtitleStyle') {{
      broadcastToCinemaFrames([{{ __savero_ctrl: true, action: 'subtitleStyle', value: value }}]);
    }} else if (action === 'toggleNativeChrome') {{
      st.nativeChrome = !!value;
      broadcastToCinemaFrames([{{ __savero_ctrl: true, action: 'toggleNativeChrome', value: !!value }}]);
    }} else if (action === 'setQuality') {{
      var qStr = String(value || 'auto');
      var height = parseInt(qStr, 10) || 0;
      broadcastToCinemaFrames([
        {{ __savero_ctrl: true, action: 'setQuality', value: height }},
        {{ command: 'quality', quality: qStr, height: height }},
        {{ type: 'command', command: 'setQuality', value: height }}
      ]);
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

      // Priority 1: Direct Native Subframe Video Bridge telemetry
      if (data.__saveroBridge) {{
        if (typeof data.ready === 'boolean') st.bridgeReady = data.ready;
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
          st.capturedHls = data.capturedHls;
        }}
        if (data.audioClip && typeof data.audioClip.base64 === 'string') {{
          st.audioClip = data.audioClip;
        }}
        if (data.audioClipError) {{
          st.audioClipError = data.audioClipError;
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
      vol: typeof p.volume === 'number' ? p.volume : 1,
      muted: !!p.muted,
      rate: typeof p.rate === 'number' ? p.rate : 1,
      fit: p.fit === 'cover',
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

  // Horizontal wheel scroll helper for cinematic 16:9 shelves
  window.__saveroScrollRail = function(elId, dir) {{
    var el = document.getElementById(elId);
    if (!el) return;
    el.scrollBy({{ left: dir * Math.max(320, el.clientWidth * 0.78), behavior: 'smooth' }});
  }};

  // Global Scroll & Pointer Velocity Tracker (feeds Hover Scroll-Guard + Real Physics Snow Engine)
  window.__saveroScrollVel = {{ vx: 0, vy: 0, lastMs: 0, railEl: null, mouseX: -999, mouseY: -999, mouseVx: 0, mouseVy: 0, lastMouseMs: 0 }};
  var lastMainScrollTop = 0;
  var lastMainScrollMs = 0;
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
      var bar = document.querySelector('.atv-topbar.overlay-mode');
      if (bar) bar.classList.toggle('topbar-scrolled', curTop > 36);
      if (window.__saveroSeasonalEngine && window.__saveroSeasonalEngine.onScrollImpulse) {{
        window.__saveroSeasonalEngine.onScrollImpulse(0, dy);
      }}
    }} else if (t.classList.contains('atv-rail')) {{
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

  // Card Rect Reader + Scroll-Guard check for 2-Step Netflix Hover Portal
  window.__saveroCanHoverExpand = function(elId) {{
    var sv = window.__saveroScrollVel;
    var scrolling = sv && (Date.now() - (sv.lastMs || 0)) < 175;
    var el = elId ? document.getElementById(elId) : null;
    if (!el) return JSON.stringify({{ ok: false, scrolling: scrolling }});
    var r = el.getBoundingClientRect();
    return JSON.stringify({{
      ok: !scrolling && r.width > 40 && r.height > 24 && r.bottom > 40 && r.top < window.innerHeight - 20,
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
      dpr = Math.min(window.devicePixelRatio || 1, 2);
      cw = window.innerWidth || 1280;
      ch = window.innerHeight || 720;
      canvas.width = Math.floor(cw * dpr);
      canvas.height = Math.floor(ch * dpr);
      canvas.style.width = cw + 'px';
      canvas.style.height = ch + 'px';
      if (ctx) ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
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
      var count = mode === 'snow' ? 76 : (mode === 'lanterns' ? 24 : 52);
      for (var i = 0; i < count; i++) particles.push(spawnParticle(true));
    }}

    function spawnSplashParticle(x, y, vx, vy, kind, size, maxLife) {{
      if (splashes.length >= 160) splashes.shift();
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
      var dt = lastTs ? Math.min(0.036, (ts - lastTs) / 1000.0) : 0.016;
      lastTs = ts;
      if (!ensureCanvas()) {{ raf = requestAnimationFrame(step); return; }}

      ctx.clearRect(0, 0, cw, ch);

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
            }} else if (nd.querySelector) {{
              sweepCompleteImgs(nd);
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

/// True OS Fullscreen helper operating directly on a `tao::window::Window` so it is 100% safe
/// to call from both Dioxus UI handlers AND native WebView2 COM callbacks (outside Dioxus runtime).
/// Un-maximizes first on Windows so `WS_MAXIMIZE` never clamps the window above the taskbar!
pub fn apply_os_fullscreen_on_window(win: &dioxus_desktop::tao::window::Window, enable: bool) {
    use dioxus_desktop::tao::window::Fullscreen;
    use std::sync::atomic::{AtomicBool, Ordering};
    static PRE_FS_MAXIMIZED: AtomicBool = AtomicBool::new(false);

    if win.fullscreen().is_some() == enable {
        return;
    }

    if enable {
        // Record maximized state WITHOUT calling `set_maximized(false)` first — un-maximizing on
        // Windows causes a visible 2-frame shrink-to-1280x800 DWM flash before borderless fullscreen!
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
  var autoSubAttempted = false;
  var autoPlayAttempted = false;
  var activeSubOverride = null; // { index, label } while provider async switches
  var externalSubActive = false;
  var seenSubUrls = {};
  var seenHlsUrls = {};
  var activeRecorder = null;
  // Auto quality cap: on <=1080p screens, avoid stalled 4K (2160p) variants over offshore proxies when 1080p/720p exists
  var preferredMaxHeight = (Math.max(window.screen ? window.screen.width : 1920, window.screen ? window.screen.height : 1080) <= 1920) ? 1080 : 0;

  function optimizeMasterM3u8(txt, maxH) {
    try {
      if (!maxH || maxH <= 0 || !txt || txt.indexOf('#EXT-X-STREAM-INF') === -1) return null;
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
      var within = variants.filter(function(v) { return v.h > 0 && v.h <= maxH; });
      if (!within.length || within.length === variants.length) return null;
      // Order fast-start friendly: highest allowed <= maxH alongside lower adaptive fallback
      within.sort(function(a, b) { return a.bw - b.bw; });
      var out = header.slice();
      for (var k = 0; k < within.length; k++) {
        out.push(within[k].inf);
        out.push(within[k].uri);
      }
      return out.join('\n');
    } catch (e) {
      return null;
    }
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
      window.top.postMessage({
        __saveroBridge: true,
        capturedHls: {
          url: absUrl.slice(0, 600),
          origin: location.origin || '',
          referer: location.href || '',
          body: txt ? txt.slice(0, 260000) : ''
        }
      }, '*');
    } catch (e) {}
  }

  function looksLikeHlsUrl(url) {
    var u = String(url || '').toLowerCase();
    if (!u || u.indexOf('thumb') !== -1 || u.indexOf('sprite') !== -1) return false;
    return u.indexOf('.m3u8') !== -1 || u.indexOf('master.txt') !== -1 || u.indexOf('playlist.m3u') !== -1;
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
      window.top.postMessage({
        __saveroBridge: true,
        capturedSub: { url: u.slice(0, 260), text: text.slice(0, 650000) }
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
      window.fetch = function(input, init) {
        var reqUrl = typeof input === 'string' ? input : (input && input.url ? input.url : '');
        var p = origFetch.apply(this, arguments);
        if (looksLikeSubUrl(reqUrl) || looksLikeHlsUrl(reqUrl)) {
          return p.then(function(res) {
            try {
              if (!res || !res.ok) return res;
              var isHls = looksLikeHlsUrl(reqUrl);
              if (isHls && preferredMaxHeight > 0) {
                return res.clone().text().then(function(txt) {
                  if (txt && txt.trim().indexOf('#EXTM3U') === 0) {
                    maybeReportCapturedHls(reqUrl, txt);
                    var opt = optimizeMasterM3u8(txt, preferredMaxHeight);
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
                if (isHls || (txt && txt.trim().indexOf('#EXTM3U') === 0)) {
                  maybeReportCapturedHls(reqUrl, txt);
                } else {
                  maybeReportCapturedSubtitle(reqUrl, txt);
                }
              }).catch(function(){});
            } catch (e) {}
            return res;
          });
        }
        return p;
      };
    }
    if (window.XMLHttpRequest && !window.__saveroXhrHooked) {
      window.__saveroXhrHooked = true;
      var origOpen = XMLHttpRequest.prototype.open;
      var origSend = XMLHttpRequest.prototype.send;
      XMLHttpRequest.prototype.open = function(m, u) {
        this.__saveroUrl = String(u || '');
        return origOpen.apply(this, arguments);
      };
      XMLHttpRequest.prototype.send = function() {
        var xhr = this;
        if (looksLikeSubUrl(xhr.__saveroUrl) || looksLikeHlsUrl(xhr.__saveroUrl)) {
          xhr.addEventListener('load', function() {
            try {
              if (xhr.status >= 200 && xhr.status < 300 && typeof xhr.responseText === 'string') {
                if (looksLikeHlsUrl(xhr.__saveroUrl) || xhr.responseText.trim().indexOf('#EXTM3U') === 0) {
                  maybeReportCapturedHls(xhr.__saveroUrl, xhr.responseText);
                } else {
                  maybeReportCapturedSubtitle(xhr.__saveroUrl, xhr.responseText);
                }
              }
            } catch (e) {}
          });
        }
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
      'html.savero-early-black, html.savero-early-black body { background: #000 !important; }',
      'html.savero-early-black body > *:not(iframe):not(:has(iframe)) { opacity: 0 !important; visibility: hidden !important; pointer-events: none !important; }',
      'html.savero-pro-hud video::-webkit-media-controls, html.savero-pro-hud video::-webkit-media-controls-enclosure { display: none !important; opacity: 0 !important; }',
      // CRITICAL: VidFast nests `.vf-subtitles` INSIDE `.vf-controls`!
      // Use `visibility: hidden` (NEVER `opacity: 0`) on container wrappers so descendant `.vf-subtitles`
      // overrides cleanly with `visibility: visible !important` while all VidFast chrome stays 100% invisible!
      'html.savero-pro-hud .vf-controls, html.savero-pro-hud .vf-controls-container {',
      '  visibility: hidden !important; pointer-events: none !important; background: transparent !important;',
      '}',
      'html.savero-pro-hud .vf-bottom-controls, html.savero-pro-hud .vf-top-controls, html.savero-pro-hud .vf-header, html.savero-pro-hud .vf-title,',
      'html.savero-pro-hud .vf-server-button, html.savero-pro-hud .vf-server-selector, html.savero-pro-hud .vf-server-menu, html.savero-pro-hud .vf-server-list, html.savero-pro-hud .vf-play-button,',
      'html.savero-pro-hud .vf-progress-bar, html.savero-pro-hud .vf-overlay-play, html.savero-pro-hud .vf-settings-button,',
      'html.savero-pro-hud .vf-subtitles-button, html.savero-pro-hud .vf-button, html.savero-pro-hud .vf-loading, html.savero-pro-hud .vf-loader, html.savero-pro-hud .vf-watermark, html.savero-pro-hud .vf-logo,',
      'html.savero-pro-hud [class*="MuiPopover"], html.savero-pro-hud [class*="MuiMenu"], html.savero-pro-hud [class*="server-list" i], html.savero-pro-hud [class*="server-menu" i], html.savero-pro-hud [class*="ServerSelector" i], html.savero-pro-hud [role="menu"], html.savero-pro-hud [role="listbox"],',
      'html.savero-pro-hud .art-bottom, html.savero-pro-hud .art-controls, html.savero-pro-hud .art-mask, html.savero-pro-hud .art-layer-top, html.savero-pro-hud .art-loading, html.savero-pro-hud .art-state,',
      'html.savero-pro-hud .jw-controls, html.savero-pro-hud .jw-controls-backdrop, html.savero-pro-hud .jw-display, html.savero-pro-hud .jw-title, html.savero-pro-hud .jw-logo,',
      'html.savero-pro-hud .vjs-control-bar, html.savero-pro-hud .vjs-big-play-button, html.savero-pro-hud .vjs-loading-spinner, html.savero-pro-hud .vjs-title-bar,',
      'html.savero-pro-hud .plyr__controls, html.savero-pro-hud .plyr__control--overlaid,',
      'html.savero-pro-hud .cinematic-pill, html.savero-pro-hud .cinematic-play-button, html.savero-pro-hud .wrapper-theme-control,',
      'html.savero-pro-hud .emb-btn, html.savero-pro-hud [class*="vds-controls"], html.savero-pro-hud [class*="vds-buffering"], html.savero-pro-hud media-controls,',
      'html.savero-pro-hud [data-savero-hidden-ui="1"] {',
      '  opacity: 0 !important; visibility: hidden !important; pointer-events: none !important;',
      '}',
      'html.savero-wrapper-quiet header, html.savero-wrapper-quiet .emb-btn, html.savero-wrapper-quiet [class*="emb-"], html.savero-wrapper-quiet [data-savero-hidden-ui="1"] {',
      '  opacity: 0 !important; visibility: hidden !important; pointer-events: none !important;',
      '}',
      // Authentic Netflix Indonesian/Web Default Subtitle Styling on provider native subtitles:
      // Proportional clean Sans-Serif (Netflix Sans / Helvetica Neue / Arial Bold), pure white text,
      // 0% transparent window, crisp directional down-right Drop Shadow + paint-order stroke fill,
      // relative 16:9 frame sizing & balanced max-42ch lines!
      'html.savero-pro-hud:not(.savero-ext-sub-active) .vf-subtitles,',
      'html.savero-pro-hud:not(.savero-ext-sub-active) .vf-subtitles *,',
      'html.savero-pro-hud:not(.savero-ext-sub-active) .jw-captions,',
      'html.savero-pro-hud:not(.savero-ext-sub-active) .jw-captions *,',
      'html.savero-pro-hud:not(.savero-ext-sub-active) .vjs-text-track-display,',
      'html.savero-pro-hud:not(.savero-ext-sub-active) .art-subtitle,',
      'html.savero-pro-hud:not(.savero-ext-sub-active) [class*="subtitle" i]:not(button):not([role="button"]):not([class*="button" i]):not([class*="menu" i]):not([class*="panel" i]),',
      'html.savero-pro-hud:not(.savero-ext-sub-active) [class*="caption" i]:not(button):not([role="button"]):not([class*="button" i]):not([class*="menu" i]):not([class*="panel" i]) {',
      '  opacity: 1 !important; visibility: visible !important;',
      '  font-family: var(--savero-sub-font, "Netflix Sans", "Helvetica Neue", Helvetica, Arial, "Noto Sans", sans-serif) !important;',
      '  font-size: var(--savero-sub-size, clamp(16px, 2.65vw, 50px)) !important;',
      '  font-weight: 700 !important; letter-spacing: 0.008em !important; line-height: 1.28 !important;',
      '  color: var(--savero-sub-color, #FFFFFF) !important;',
      '  text-shadow: var(--savero-sub-shadow, 2px 2px 2px rgba(0,0,0,0.96), 1px 1px 1px rgba(0,0,0,0.98), 0 1px 3px rgba(0,0,0,0.90), 0 0 3px rgba(0,0,0,0.82)) !important;',
      '  -webkit-text-stroke: var(--savero-sub-stroke, 0.028em rgba(0,0,0,0.72)) !important;',
      '  paint-order: stroke fill !important;',
      '  box-shadow: none !important; text-wrap: balance !important;',
      '  transition: transform 280ms cubic-bezier(0.22, 1, 0.36, 1) !important;',
      '}',
      'html.savero-pro-hud:not(.savero-ext-sub-active) .vf-subtitles,',
      'html.savero-pro-hud:not(.savero-ext-sub-active) .jw-captions,',
      'html.savero-pro-hud:not(.savero-ext-sub-active) .art-subtitle {',
      '  background: var(--savero-sub-bg, transparent) !important;',
      '  background-color: var(--savero-sub-bg, transparent) !important;',
      '  padding: var(--savero-sub-pad, 0) !important; border-radius: var(--savero-sub-radius, 0) !important;',
      '  max-width: min(76%, 44ch) !important; margin-left: auto !important; margin-right: auto !important;',
      '  bottom: 7.5% !important;',
      '}',
      'html.savero-pro-hud:not(.savero-ext-sub-active) .vf-subtitles *,',
      'html.savero-pro-hud:not(.savero-ext-sub-active) .jw-captions * {',
      '  background: transparent !important; background-color: transparent !important; padding: 0 !important;',
      '}',
      'html.savero-pro-hud:not(.savero-ext-sub-active) .vf-subtitles i,',
      'html.savero-pro-hud:not(.savero-ext-sub-active) .vf-subtitles em {',
      '  font-style: italic !important;',
      '}',
      'html.savero-pro-hud.savero-hud-up:not(.savero-ext-sub-active) .vf-subtitles,',
      'html.savero-pro-hud.savero-hud-up:not(.savero-ext-sub-active) .jw-captions,',
      'html.savero-pro-hud.savero-hud-up:not(.savero-ext-sub-active) .vjs-text-track-display,',
      'html.savero-pro-hud.savero-hud-up:not(.savero-ext-sub-active) .art-subtitle,',
      'html.savero-pro-hud.savero-hud-up:not(.savero-ext-sub-active) [class*="subtitle" i]:not(button):not([role="button"]):not([class*="button" i]):not([class*="menu" i]):not([class*="panel" i]),',
      'html.savero-pro-hud.savero-hud-up:not(.savero-ext-sub-active) [class*="caption" i]:not(button):not([role="button"]):not([class*="button" i]):not([class*="menu" i]):not([class*="panel" i]) {',
      '  transform: translateY(-56px) !important;',
      '}',
      // When our OpenSubtitles external overlay is active, hide native subtitle visually (0 double subs)
      // while STILL reading its hidden DOM cue timestamps as a 99%-accurate Tier 1 timing reference!
      'html.savero-pro-hud.savero-ext-sub-active .vf-subtitles,',
      'html.savero-pro-hud.savero-ext-sub-active .vf-subtitles *,',
      'html.savero-pro-hud.savero-ext-sub-active .jw-captions,',
      'html.savero-pro-hud.savero-ext-sub-active .vjs-text-track-display,',
      'html.savero-pro-hud.savero-ext-sub-active .art-subtitle {',
      '  opacity: 0 !important; visibility: hidden !important; pointer-events: none !important;',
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
      // Hide provider loading splashes ("FETCHING, ONE MOMENT...", "LOADING, ONE MOMENT...")
      // and internal server popups ("vRapid", "vBlaze", "Select Server") even when rendered with generic Tailwind divs
      var genericNodes = document.querySelectorAll('div:not([data-savero-hidden-ui]), span:not([data-savero-hidden-ui]), p:not([data-savero-hidden-ui])');
      for (var g = 0; g < genericNodes.length; g++) {
        var gn = genericNodes[g];
        if (!gn || isSubNode(gn) || gn.querySelector('video, .vf-subtitles, .jw-captions, .art-subtitle')) continue;
        if (gn.closest && (gn.closest('.vf-subtitles') || gn.closest('.jw-captions') || gn.closest('.art-subtitle'))) continue;
        var rawTxt = (gn.textContent || '').trim();
        if (rawTxt.length >= 4 && rawTxt.length <= 72 && /^(fetching|loading|one moment|please wait|initializing|resolving|vrapid|vblaze|vfast|vcloud|autoembed|select server|switch server)/i.test(rawTxt)) {
          gn.setAttribute('data-savero-hidden-ui', '1');
        }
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
      var findItem = function() {
        var nodes = document.querySelectorAll('div, li, button, [role="menuitem"]');
        var exact = null;
        var partial = null;
        for (var i = 0; i < nodes.length; i++) {
          var el = nodes[i];
          if (!el || el.children.length > 3) continue;
          var txt = (el.innerText || el.textContent || '').trim().toLowerCase();
          if (!txt || txt.length > 48) continue;
          if (txt === want) {
            if (el.querySelector && el.querySelector('svg')) { exact = el; break; }
            if (!exact) exact = el;
          } else if (want === 'indonesian' && txt.indexOf('indones') !== -1 && !partial) {
            partial = el;
          }
        }
        return exact || partial;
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
          }, 220);
        }, 140);
      }, 160);
      return true;
    } catch (e) {
      return false;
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
    if (autoSubAttempted || !v) return;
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
    autoSubAttempted = true;
    if (indoIdx >= 0 && !alreadyIndoActive) {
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
      var rawStream = v.captureStream ? v.captureStream() : (v.mozCaptureStream ? v.mozCaptureStream() : null);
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
    var hasPlayableMedia = (v.readyState >= 2 && isFinite(v.duration) && v.duration > 15)
      || (!v.paused && v.currentTime > 0.15 && v.readyState >= 2);
    if (hasPlayableMedia && !blocked) {
      bridgeEverReady = true;
    }
    var ready = (hasPlayableMedia || bridgeEverReady) && !blocked;

    // Auto-kickstart paused-at-0 ready streams (e.g. VidLink loads readyState=4 paused at 0s!)
    if (hasPlayableMedia && !blocked && v.paused && v.currentTime < 0.25 && !autoPlayAttempted) {
      autoPlayAttempted = true;
      try { v.play().catch(function(){}); } catch (e) {}
    }

    if (!blocked && !nativeChromeForced) {
      ensureStyle();
      var firstAttach = !document.documentElement.classList.contains('savero-pro-hud');
      document.documentElement.classList.add('savero-pro-hud');
      if ((v.readyState >= 2 && (v.videoWidth || 0) > 0) || bridgeEverReady) {
        document.documentElement.classList.remove('savero-early-black');
      }
      v.controls = false;
      tagProviderChrome(firstAttach);
      if (ready && !readyInitDone) {
        readyInitDone = true;
        setTimeout(function() { maybeAutoSelectIndonesian(v); }, 650);
        setTimeout(function() { if (!audioScanDone) scanProviderAudioSources(v); }, 950);
        setTimeout(function() { if (!audioScanDone) scanProviderAudioSources(v); }, 2800);
        setTimeout(scanExistingSubResources, 600);
        setTimeout(scanExistingSubResources, 1800);
        setTimeout(scanExistingSubResources, 4500);
      }
      if (ready && !Object.keys(seenSubUrls).length) {
        extractActiveTrackCues(v);
      }
    } else if (blocked) {
      document.documentElement.classList.remove('savero-pro-hud');
      document.documentElement.classList.remove('savero-early-black');
    }
    var frameReady = (!v.paused && v.readyState >= 3 && v.currentTime >= 0.08)
      || (bridgeEverReady && v.readyState >= 2 && v.currentTime >= 0.2);
    var needsUserPlay = ready && v.paused && v.currentTime < 0.25 && autoPlayAttempted;

    var payload = {
      __saveroBridge: true,
      ready: ready,
      frameReady: frameReady && !blocked,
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
      fit: currentFit
    };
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
    try {
      window.top.postMessage(payload, '*');
    } catch (e) {}
  }

  var lastTimePostMs = 0;
  var lastScanPaused = null;
  var lastMutScanMs = 0;

  // Apply clean provider chrome shield IMMEDIATELY on known embed hosts so "FETCHING, ONE MOMENT..."
  // and provider internal server popups never flash before <video> finishes loading!
  (function applyEarlyShield() {
    try {
      var host = (location.hostname || '').toLowerCase();
      if (host.indexOf('vidfast') !== -1 || host.indexOf('vidcore') !== -1 || host.indexOf('vidlink') !== -1
          || host.indexOf('vidsrc') !== -1 || host.indexOf('embedwave') !== -1 || host.indexOf('multiembed') !== -1
          || host.indexOf('2embed') !== -1) {
        if (!hasProviderErrorOverlay() && !nativeChromeForced) {
          ensureStyle();
          document.documentElement.classList.add('savero-pro-hud');
          document.documentElement.classList.add('savero-early-black');
          // Failsafe: never leave a non-video error/challenge page blacked out indefinitely
          setTimeout(function() {
            if (!attachedVideo || hasProviderErrorOverlay()) {
              document.documentElement.classList.remove('savero-early-black');
            }
          }, 12000);
        }
      }
    } catch (e) {}
  })();

  function bindVideo(v) {
    if (!v || attachedVideo === v) return;
    attachedVideo = v;
    try { v.preload = 'auto'; } catch (e) {}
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
    v.addEventListener('playing', function() { isBuffering = false; lastScanPaused = false; postTelemetry(v); });
    v.addEventListener('canplay', function() { isBuffering = false; postTelemetry(v); });
    v.addEventListener('pause', function() {
      isBuffering = false;
      lastScanPaused = true;
      document.documentElement.classList.add('savero-hud-up');
      postTelemetry(v);
    });
    v.addEventListener('play', function() { lastScanPaused = false; postTelemetry(v); });
    v.addEventListener('loadedmetadata', function() { postTelemetry(v); });
    v.addEventListener('volumechange', function() { postTelemetry(v); });
    v.addEventListener('ratechange', function() { postTelemetry(v); });
    v.addEventListener('seeked', function() { lastTimePostMs = Date.now(); postTelemetry(v); });
    postTelemetry(v);
  }

  function applyFit(v, mode) {
    currentFit = mode === 'cover' ? 'cover' : 'contain';
    if (!v) return;
    v.style.setProperty('object-fit', currentFit, 'important');
    v.style.setProperty('width', '100%', 'important');
    v.style.setProperty('height', '100%', 'important');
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
      if (nativeChromeForced) {
        document.documentElement.classList.remove('savero-early-black');
      }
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
      if (sc.pad) rootStyle.setProperty('--savero-sub-pad', String(sc.pad));
      if (sc.radius) rootStyle.setProperty('--savero-sub-radius', String(sc.radius));
      return;
    }
    if (d.action === 'autoSyncMode') {
      ensureStyle();
      var cfg = d.value || {};
      externalSubActive = !!cfg.externalSub;
      document.documentElement.classList.toggle('savero-ext-sub-active', externalSubActive);
      return;
    }
    if (d.action === 'captureAudioClip') {
      var acfg = d.value || {};
      var vCap = attachedVideo || findVideo(document);
      captureAudioAnchorClip(vCap, Number(acfg.seq) || 1, Number(acfg.durationMs) || 10500);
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
        v.currentTime = s;
        break;
      case 'seekDelta':
        var next = (v.currentTime || 0) + (Number(d.value) || 0);
        next = Math.max(0, next);
        if (isFinite(v.duration) && v.duration > 0) next = Math.min(v.duration, next);
        v.currentTime = next;
        break;
      case 'volume':
        var vol = Math.max(0, Math.min(1, Number(d.value)));
        if (isFinite(vol)) {
          v.volume = vol;
          if (vol > 0) v.muted = false;
        }
        break;
      case 'muted':
        v.muted = !!d.value;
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
          autoSubAttempted = true;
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
          var qh = Number(d.value) || 0;
          if (qh > 0) {
            preferredMaxHeight = qh;
          } else {
            var sw = Math.max(window.screen ? window.screen.width : 1920, window.screen ? window.screen.height : 1080);
            preferredMaxHeight = sw <= 1920 ? 1080 : 0;
          }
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
      // Quietly hide EmbedWave's outer wrapper chrome ("SERVER Multi HD" / "EmbedWave" badge)
      // once its child player iframe is mounted so our Pro HUD has 100% clean cinema borders!
      if (!nativeChromeForced && document.querySelector('.emb-btn') && document.querySelector('iframe[src*="nxsha"], iframe[src*="cinesrc"], iframe[src*="videasy"]')) {
        ensureStyle();
        document.documentElement.classList.add('savero-wrapper-quiet');
        var eb = document.querySelectorAll('.emb-btn, [class*="emb-"], a, span');
        for (var k = 0; k < eb.length; k++) {
          if (!eb[k].querySelector('iframe')) eb[k].setAttribute('data-savero-hidden-ui', '1');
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
        '  margin: 0 !important; padding: 0 !important; overflow: hidden !important; background: transparent !important;',
        '}',
        '.html5-video-player > :not(.html5-video-container) {',
        '  display: none !important; opacity: 0 !important; visibility: hidden !important; pointer-events: none !important;',
        '}',
        'video.html5-main-video {',
        '  position: fixed !important; inset: 0 !important; width: 100vw !important; height: 100vh !important;',
        '  object-fit: cover !important; left: 0 !important; top: 0 !important; opacity: 1 !important; visibility: visible !important;',
        '}',
        '.ytp-chrome-top, .ytp-chrome-bottom, .ytp-gradient-top, .ytp-gradient-bottom,',
        '.ytp-watermark, .ytp-youtube-button, .ytp-pause-overlay, .ytp-pause-overlay-container,',
        '.ytp-ce-element, .ytp-endscreen-content, .ytp-spinner, .ytp-bezel, .ytp-bezel-text-wrapper,',
        '.ytp-title, .ytp-title-channel, .ytp-show-cards-title, .ytp-cued-thumbnail-overlay,',
        '.ytp-large-play-button, .iv-branding, .annotation, .ytp-impression-link,',
        '.ytp-cards-teaser, .ytp-paid-content-overlay, .ytp-suggested-action, .ytp-watch-later-button,',
        '.ytp-share-button, .ytp-overflow-button, .ytp-copylink-button, .ytp-contextmenu,',
        '.ytp-fullscreen-grid, .ytp-unmute, .ytp-player-content {',
        '  display: none !important; opacity: 0 !important; visibility: hidden !important; pointer-events: none !important;',
        '}'
      ].join('\n');
      (document.head || document.documentElement).appendChild(st);
    }
  }
  injectCleanCss();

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
                let js = HSTRING::from(SAVERO_SUBFRAME_VIDEO_BRIDGE_JS);
                let yt_js = HSTRING::from(SAVERO_YT_TRAILER_CLEANER_JS);
                // SAFETY: `f2` is a live WebView2 subframe on the UI thread.
                unsafe {
                    let _ = f2.ExecuteScript(&js, None);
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
                    let js = HSTRING::from(SAVERO_SUBFRAME_VIDEO_BRIDGE_JS);
                    let yt_js = HSTRING::from(SAVERO_YT_TRAILER_CLEANER_JS);
                    // SAFETY: `f2` is a live WebView2 subframe on the UI thread.
                    unsafe {
                        let _ = f2.ExecuteScript(&js, None);
                        let _ = f2.ExecuteScript(&yt_js, None);
                    }
                }
                Ok(())
            }));
        // SAFETY: `frame2` is a live WebView2 subframe on the UI thread.
        unsafe {
            let _ = frame2.add_DOMContentLoaded(&dom_handler, &mut dom_tok);
            let _ = frame2.add_NavigationCompleted(&nav_handler, &mut nav_tok);
            let js = HSTRING::from(SAVERO_SUBFRAME_VIDEO_BRIDGE_JS);
            let yt_js = HSTRING::from(SAVERO_YT_TRAILER_CLEANER_JS);
            let _ = frame2.ExecuteScript(&js, None);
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
        COREWEBVIEW2_WEB_RESOURCE_CONTEXT_SCRIPT,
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

        // 1. Cross-origin SCRIPT-only Ad-Shield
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

        let mut req_token: i64 = 0;
        let req_handler = WebResourceRequestedEventHandler::create(Box::new(move |_, args| {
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
                        if win_ctx.window.fullscreen().is_some() {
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
