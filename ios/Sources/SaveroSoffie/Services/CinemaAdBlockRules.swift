import Foundation

// MARK: - Layer 3 (WKContentRuleListStore) & Layer 4 (All-Frames Anti-Blackscreen Video + Popup Shield Bridge v4)

enum CinemaAdBlockRules {
    static let ruleListIdentifier = "savero-cinema-shield-v4"

    /// Blocked pop-under, interstitial, betting overlay, VAST ad, and tracker networks.
    /// Deliberately NEVER blocks video streams, the 8 embed hosts, or player CDNs so playback never stalls.
    private static let blockedAdDomains: [String] = [
        "popads.net", "popcash.net", "exoclick.com", "exosrv.com",
        "adsterra.com", "highperformanceformat.com", "profitablegatecpm.com",
        "hilltopads.com", "doubleclick.net", "googlesyndication.com",
        "googleadservices.com", "histats.com", "acscdn.com", "onclickalgo.com",
        "trafficjunky.net", "juicyads.com", "propellerads.com", "monetag.com",
        "adtng.com", "tsyndicate.com", "realsrv.com", "chaturbate.com",
        "stripchat.com", "bet365.com", "1xbet.com", "magsrv.com",
        "wpadmngr.com", "pushub.net", "bidgear.com", "clickadu.com",
        "galaksion.com", "evadav.com", "richpush.co", "mgid.com",
        "taboola.com", "outbrain.com", "adskeeper.com", "adcash.com",
        "popunderjs.com", "onclkds.com", "go2cloud.org", "offerimage.com",
        "tagivi.com", "createlouisville.org", "dtscout.com", "dtscdn.com",
        "dtssrv.com", "dtsedge.com", "mrktmtrcs.net", "crwdcntrl.net",
        "tynt.com", "onaudience.com", "digitalaudience.io", "rqtrk.eu",
        "adsrvr.org", "alwingulla.com", "pushame.com", "notifpush.com",
        "inpagepush.com", "zpush.biz", "a-ads.com", "adsco.re",
        // Audited across all 8 streaming providers:
        "llvpn.com", "yamaexchange.com", "intellipopup.com", "wallabooks.com",
        "unfortunatelyejectinflected.com", "portalfluently.com", "workdeadlinededicate.com",
        "mc.yandex.ru", "clarity.ms"
    ]

    /// Valid Apple WebKit Content Blocker JSON compiled once into WebKit's native C++ engine.
    static let contentRuleListJSON: String = {
        var rules: [String] = [
            """
            {"trigger":{"url-filter":".*","resource-type":["popup"]},"action":{"type":"block"}}
            """
        ]
        for domain in blockedAdDomains {
            let escaped = domain.replacingOccurrences(of: ".", with: "\\\\.")
            let pattern = "^https?://[a-z0-9.-]*\(escaped)"
            rules.append(
                """
                {"trigger":{"url-filter":"\(pattern)","load-type":["third-party"],"resource-type":["script","document","popup","raw","image"]},"action":{"type":"block"}}
                """
            )
        }
        return "[\(rules.joined(separator: ","))]"
    }()

    /// Layer 4 all-frames `.atDocumentStart` bridge (`forMainFrameOnly: false`):
    /// Fixes ALL 6 root causes of post-"Fetching" silent/blackscreen playback on iOS WKWebView:
    /// 1. Strictly filters out VidFast's hidden scrubbing-thumbnail `<video aria-hidden="true" tabindex="-1">` so it NEVER hijacks `activeVideo`!
    /// 2. Requires REAL decoded video (`videoWidth > 0 && readyState >= 2`, or `!paused && currentTime > 0.12`) before declaring `videoReady: true` or isolating UI.
    /// 3. Continuously kickstarts paused-at-0 streams (unmuted-first, with silent muted-retry + instant unmute fallback) even when fetching takes 6–15s on mobile!
    /// 4. Non-destructive surgical chrome shield with `:has(video)` / `:has(iframe)` anti-blackscreen immunity (never wipes React/MUI/Vidstack/ManagedMediaSource containers).
    /// 5. Live `hls.js` zero-flush quality switching (`nextLoadLevel`) before native HLS fallback — NEVER breaks iOS 17+ `ManagedMediaSource` blob `<source>`!
    /// 6. Captures HLS `.m3u8` URL + manifest for native iOS Groq Whisper AI Audio Subtitle Sync, and exposes Picture/Audio DSP controls.
    static let bridgeUserScriptSource: String = """
    (function() {
      if (window.__saveroCinemaShieldLoaded) { return; }
      window.__saveroCinemaShieldLoaded = true;

      try { window.open = function() { return null; }; } catch (e) {}

      // Clear stale provider localStorage resume timestamps & muted flags so fresh loads never deadlock at rs=0 or start muted!
      try {
        var host = (location.hostname || '').toLowerCase();
        if (host.indexOf('vidcore') !== -1 || host.indexOf('vidfast') !== -1) {
          var staleKeys = [];
          for (var li = 0; li < localStorage.length; li++) {
            var lk = localStorage.key(li);
            if (!lk) { continue; }
            var lowK = lk.toLowerCase();
            if (lowK.indexOf('progress') !== -1 || lowK.indexOf('watch') !== -1 || lowK.indexOf('resume') !== -1 || lowK.indexOf('history') !== -1 || lowK.indexOf('mediadata') !== -1 || lowK.indexOf('timestamp') !== -1) {
              staleKeys.push(lk);
            }
          }
          for (var di = 0; di < staleKeys.length; di++) { localStorage.removeItem(staleKeys[di]); }
        }
        if (host.indexOf('vidlink') !== -1 || host.indexOf('vidcore') !== -1 || host.indexOf('vidfast') !== -1) {
          for (var mi = 0; mi < localStorage.length; mi++) {
            var mk = localStorage.key(mi);
            if (!mk) { continue; }
            var ml = mk.toLowerCase();
            if (ml.indexOf('muted') !== -1) {
              localStorage.setItem(mk, 'false');
            } else if (ml === 'volume') {
              localStorage.setItem(mk, '1');
            } else if (ml.indexOf('vds-player') !== -1) {
              var mv = localStorage.getItem(mk);
              if (mv && mv.indexOf('"muted":true') !== -1) {
                localStorage.setItem(mk, mv.replace(/"muted"\\s*:\\s*true/g, '"muted":false'));
              }
            }
          }
        }
      } catch (e) {}

      var lastTimeUpdateMs = 0;
      var lastPlayerEventMs = 0;
      var lastPlayerEventHadDuration = false;
      var lastVideoTimeUpdateMs = 0;
      var lastParentPingMs = 0;
      var sentVideoDuration = false;
      var activeVideo = null;
      var bridgeEverReady = false;
      var userRequestedPause = false;
      var autoPlayAttempts = 0;
      var lastAutoPlayMs = 0;
      var readyPausedSinceMs = 0;
      var isolatedChildIframe = null;
      var hideChromeWanted = true;
      var aspectMode = 'contain';
      var selectedSubIndex = -2;
      var lastEmittedCue = '';
      var lastTrackSig = '';
      var lastQualitySig = '';
      var cuePollTimer = null;
      var healthPollTimer = null;
      var preferredSubLang = 'id';
      var externalSubActive = false;
      var hlsMasterUrl = null;
      var hlsVariants = [];
      var activeQualityHeight = 0;
      var probedManifestSrc = '';
      var reportedHlsUrl = '';
      var currentPicCfg = { scale: 1.0, filter: 'none', soundPreset: 'normal', volumeBoostPct: 100 };
      var audioGraphMap = (typeof WeakMap !== 'undefined') ? new WeakMap() : null;

      function postNative(payload) {
        try {
          if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.cinemaPlayer) {
            window.webkit.messageHandlers.cinemaPlayer.postMessage(payload);
          }
        } catch (e) {}
      }

      function num(v) {
        if (typeof v === 'number' && isFinite(v)) { return v; }
        if (typeof v === 'string' && v.trim().length > 0) {
          var parsed = Number(v);
          if (isFinite(parsed)) { return parsed; }
        }
        return null;
      }

      function intNum(v) {
        var n = typeof v === 'string' ? parseInt(v, 10) : v;
        return (typeof n === 'number' && isFinite(n)) ? Math.floor(n) : null;
      }

      function normalizeEventName(raw) {
        if (!raw || typeof raw !== 'string') { return null; }
        var s = raw.toLowerCase();
        if (s === 'playing') { return 'play'; }
        if (s === 'paused') { return 'pause'; }
        if (s === 'completed') { return 'ended'; }
        return s;
      }

      function cleanCueHtml(raw) {
        if (!raw || typeof raw !== 'string') { return ''; }
        return raw.replace(/<[^>]+>/g, '').replace(/&nbsp;/gi, ' ').replace(/&amp;/gi, '&').replace(/&lt;/gi, '<').replace(/&gt;/gi, '>').trim();
      }

      // CRITICAL FIX #1: Strictly reject hidden scrubbing-thumbnail / preview <video> elements
      // (VidFast's chunk 600 spawns `<video aria-hidden="true" tabindex="-1" muted>` with full duration!)
      function isHelperPreviewVideo(v) {
        if (!v || !v.tagName || v.tagName.toUpperCase() !== 'VIDEO') { return true; }
        if (v.getAttribute('aria-hidden') === 'true') { return true; }
        if (v.getAttribute('tabindex') === '-1' && v.muted && v.paused && (v.currentTime || 0) < 0.25) { return true; }
        try {
          var r = v.getBoundingClientRect();
          if (r.width > 0 && r.height > 0 && (r.width < 120 || r.height < 68)) { return true; }
          var p = v.parentElement;
          for (var up = 0; up < 4 && p && p !== document.body; up++) {
            if (p.getAttribute('aria-hidden') === 'true') { return true; }
            var cls = (typeof p.className === 'string' ? p.className : '').toLowerCase();
            if (cls.indexOf('thumb') !== -1 || cls.indexOf('preview') !== -1 || cls.indexOf('storyboard') !== -1 || cls.indexOf('scrub') !== -1) {
              return true;
            }
            p = p.parentElement;
          }
        } catch (e) {}
        return false;
      }

      function collectAllVideos(root, out) {
        if (!root) { return; }
        try {
          var vids = root.querySelectorAll ? root.querySelectorAll('video') : [];
          for (var i = 0; i < vids.length; i++) { out.push(vids[i]); }
          var all = root.querySelectorAll ? root.querySelectorAll('*') : [];
          for (var j = 0; j < all.length; j++) {
            if (all[j].shadowRoot) { collectAllVideos(all[j].shadowRoot, out); }
          }
        } catch (e) {}
      }

      function scoreVideoCandidate(v) {
        if (isHelperPreviewVideo(v)) { return -1; }
        var score = 0;
        var hasSrc = !!(v.currentSrc || v.src || (v.querySelector && v.querySelector('source[src]')));
        if (hasSrc) { score += 10; }
        if (isFinite(v.duration) && v.duration >= 60) { score += 30; }
        else if (isFinite(v.duration) && v.duration >= 15) { score += 12; }
        if ((v.videoWidth || 0) > 0 && (v.videoHeight || 0) > 0) { score += 45; }
        if (!v.paused && !v.ended) { score += 40; }
        if (v.readyState >= 2) { score += 20; }
        if (!v.muted) { score += 10; }
        try {
          var r = v.getBoundingClientRect();
          if (r.width >= 200 && r.height >= 100) { score += 25; }
        } catch (e) {}
        return score;
      }

      function findFeatureVideo() {
        if (activeVideo && document.contains(activeVideo) && !isHelperPreviewVideo(activeVideo)) {
          if ((activeVideo.videoWidth || 0) > 0 || !activeVideo.paused) {
            return activeVideo;
          }
        }
        var vids = [];
        collectAllVideos(document, vids);
        var best = null;
        var bestScore = 0;
        for (var i = 0; i < vids.length; i++) {
          var sc = scoreVideoCandidate(vids[i]);
          if (sc > bestScore) {
            bestScore = sc;
            best = vids[i];
          }
        }
        if (best && bestScore >= 30) { activeVideo = best; }
        return best;
      }

      function hasProviderErrorOverlay() {
        try {
          var partyBtn = document.getElementById('vidfast-party-join');
          if (partyBtn) { return true; }
          var bodyTxt = (document.body ? (document.body.innerText || '') : '').slice(0, 600).toLowerCase();
          if (bodyTxt.indexOf('select play inside the vidfast') !== -1 || bodyTxt.indexOf('media not found') !== -1 || bodyTxt.indexOf('video unavailable') !== -1 || bodyTxt.indexOf('this media is unavailable') !== -1 || bodyTxt.indexOf('verify you are human') !== -1 || bodyTxt.indexOf('cloudflare') !== -1) {
            return true;
          }
        } catch (e) {}
        return false;
      }

      function ensureResponsiveViewportMeta() {
        try {
          var head = document.head || document.documentElement;
          if (!head) { return; }
          var meta = document.querySelector('meta[name="viewport"]');
          var desired = 'width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no, viewport-fit=cover';
          if (!meta) {
            meta = document.createElement('meta');
            meta.setAttribute('name', 'viewport');
            meta.setAttribute('content', desired);
            head.appendChild(meta);
          } else if (meta.getAttribute('content') !== desired) {
            meta.setAttribute('content', desired);
          }
        } catch (e) {}
      }

      function ensureSurgicalChromeCSS() {
        var existing = document.getElementById('__savero_hide_chrome');
        if (!hideChromeWanted) {
          if (existing && existing.parentNode) { existing.parentNode.removeChild(existing); }
          document.documentElement.classList.remove('savero-pro-hud');
          return;
        }
        if (!existing) {
          existing = document.createElement('style');
          existing.id = '__savero_hide_chrome';
          (document.head || document.documentElement).appendChild(existing);
        }
        var scaleVal = (currentPicCfg && currentPicCfg.scale > 1.005) ? ('scale(' + currentPicCfg.scale.toFixed(3) + ')') : 'none';
        var filterVal = (currentPicCfg && currentPicCfg.filter && currentPicCfg.filter !== 'none') ? currentPicCfg.filter : 'none';

        // ANTI-BLACKSCREEN SURGICAL CHROME SHIELD:
        // Never blinds `body *` globally! Preserves every React/MUI/Vidstack/ManagedMediaSource ancestor of <video> / <iframe>,
        // hides only provider control bars / loaders / popups / ad dimmers / native captions cleanly!
        existing.textContent = [
          'html.savero-pro-hud, html.savero-pro-hud body { width: 100% !important; height: 100% !important; overflow: hidden !important; background: #000 !important; margin: 0 !important; padding: 0 !important; }',
          'html.savero-pro-hud :has(> video), html.savero-pro-hud :has(video), html.savero-pro-hud :has(iframe) { opacity: 1 !important; visibility: visible !important; }',
          'html.savero-pro-hud video:not([aria-hidden="true"]) { opacity: 1 !important; visibility: visible !important; object-fit: ' + aspectMode + ' !important; filter: ' + filterVal + ' !important; transform: ' + scaleVal + ' !important; transform-origin: center center !important; background: #000 !important; }',
          'html.savero-pro-hud video[aria-hidden="true"] { opacity: 0 !important; pointer-events: none !important; z-index: -1 !important; }',
          'html.savero-pro-hud video::-webkit-media-controls, html.savero-pro-hud video::-webkit-media-controls-enclosure, html.savero-pro-hud video::-webkit-media-text-track-container, html.savero-pro-hud video::cue { display: none !important; opacity: 0 !important; color: transparent !important; visibility: hidden !important; }',
          'html.savero-pro-hud .vf-controls:not(:has(video)), html.savero-pro-hud .vf-controls-container:not(:has(video)),',
          'html.savero-pro-hud .vf-bottom-controls, html.savero-pro-hud .vf-top-controls, html.savero-pro-hud .vf-header, html.savero-pro-hud .vf-title,',
          'html.savero-pro-hud .vf-server-button, html.savero-pro-hud .vf-server-selector, html.savero-pro-hud .vf-server-menu, html.savero-pro-hud .vf-server-list,',
          'html.savero-pro-hud .vf-play-button, html.savero-pro-hud .vf-progress-bar, html.savero-pro-hud .vf-overlay-play, html.savero-pro-hud .vf-settings-button,',
          'html.savero-pro-hud .vf-subtitles-button, html.savero-pro-hud .vf-button, html.savero-pro-hud .vf-loading, html.savero-pro-hud .vf-loader,',
          'html.savero-pro-hud .vf-watermark, html.savero-pro-hud .vf-logo, html.savero-pro-hud .vf-subtitles, html.savero-pro-hud .vf-subtitles *,',
          'html.savero-pro-hud .vc-bottom, html.savero-pro-hud .vc-controls, html.savero-pro-hud .vc-bar, html.savero-pro-hud .vc-top, html.savero-pro-hud .vc-header,',
          'html.savero-pro-hud .vc-seek-pair, html.savero-pro-hud .vc-clock, html.savero-pro-hud .vc-utilities, html.savero-pro-hud .vc-scrim, html.savero-pro-hud .vc-servers,',
          'html.savero-pro-hud .vc-progress, html.savero-pro-hud .vc-title, html.savero-pro-hud .vc-spinner, html.savero-pro-hud .vc-captions, html.savero-pro-hud .vc-cue,',
          'html.savero-pro-hud [class*="video-layout_controls"]:not(:has(video)), html.savero-pro-hud [class*="vds-controls"]:not(:has(video)), html.savero-pro-hud .vds-buffering-indicator, html.savero-pro-hud .vds-captions, html.savero-pro-hud media-controls:not(:has(video)), html.savero-pro-hud media-captions,',
          'html.savero-pro-hud .sources-toggle-header-container, html.savero-pro-hud .sources-toggle, html.savero-pro-hud .sources-list, html.savero-pro-hud .main-loader, html.savero-pro-hud .loader-holder,',
          'html.savero-pro-hud .jw-controls:not(:has(video)), html.savero-pro-hud .jw-controls-backdrop:not(:has(video)), html.savero-pro-hud .jw-display:not(:has(video)), html.savero-pro-hud .jw-captions, html.savero-pro-hud .jw-title, html.savero-pro-hud .jw-logo,',
          'html.savero-pro-hud .vjs-control-bar, html.savero-pro-hud .vjs-big-play-button, html.savero-pro-hud .vjs-loading-spinner, html.savero-pro-hud .vjs-text-track-display,',
          'html.savero-pro-hud .art-bottom, html.savero-pro-hud .art-controls, html.savero-pro-hud .art-mask, html.savero-pro-hud .art-layer-top, html.savero-pro-hud .art-subtitle,',
          'html.savero-pro-hud .plyr__controls, html.savero-pro-hud .plyr__control--overlaid, html.savero-pro-hud .plyr__captions,',
          'html.savero-pro-hud #dontfoid, html.savero-pro-hud #vs-title, html.savero-pro-hud #bigplay, html.savero-pro-hud #bigback, html.savero-pro-hud #bigfwd, html.savero-pro-hud a[id^="lk"],',
          'html.savero-pro-hud [class*="skip-intro" i]:not(:has(video)), html.savero-pro-hud [class*="skip-ad" i]:not(:has(video)), html.savero-pro-hud [class*="ad-overlay" i]:not(:has(video)):not(:has(iframe)),',
          'html.savero-pro-hud [data-savero-hidden-ui="1"]:not(:has(video)):not(:has(iframe)) {',
          '  opacity: 0 !important; visibility: hidden !important; pointer-events: none !important;',
          '}'
        ].join('\\n');
      }

      function pingParentToIsolate(force) {
        if (!hideChromeWanted) { return; }
        var now = Date.now();
        if (!force && (now - lastParentPingMs) < 1800) { return; }
        lastParentPingMs = now;
        try {
          if (window.parent && window.parent !== window) {
            window.parent.postMessage({ __savero_isolate_frame: true }, '*');
          }
        } catch (e) {}
      }

      function applyVideoIsolationCSS() {
        var v = findFeatureVideo();
        if (!hideChromeWanted) {
          ensureSurgicalChromeCSS();
          if (v) { v.style.objectFit = aspectMode; }
          return;
        }
        ensureResponsiveViewportMeta();
        if (v && (bridgeEverReady || (v.videoWidth || 0) > 0)) {
          v.controls = false;
          v.setAttribute('playsinline', '');
          v.setAttribute('webkit-playsinline', '');
          ensureSurgicalChromeCSS();
          document.documentElement.classList.add('savero-pro-hud');
          pingParentToIsolate(false);
          try { window.scrollTo(0, 0); } catch (e) {}
        } else if (isolatedChildIframe && document.contains(isolatedChildIframe)) {
          ensureSurgicalChromeCSS();
          document.documentElement.classList.add('savero-pro-hud');
          try {
            isolatedChildIframe.style.setProperty('position', 'fixed', 'important');
            isolatedChildIframe.style.setProperty('inset', '0', 'important');
            isolatedChildIframe.style.setProperty('width', '100%', 'important');
            isolatedChildIframe.style.setProperty('height', '100%', 'important');
            isolatedChildIframe.style.setProperty('border', '0', 'important');
            isolatedChildIframe.style.setProperty('z-index', '2147483646', 'important');
          } catch (e) {}
          pingParentToIsolate(false);
        }
      }

      function neutralizePrePlayTraps() {
        if (!hideChromeWanted || !document.body) { return; }
        try {
          var trap = document.getElementById('dontfoid');
          if (trap && !trap.querySelector('video, iframe')) { trap.setAttribute('data-savero-hidden-ui', '1'); }
          var links = document.querySelectorAll('a[id^="lk"]');
          for (var i = 0; i < links.length; i++) {
            if (!links[i].querySelector('video, iframe')) { links[i].setAttribute('data-savero-hidden-ui', '1'); }
          }
        } catch (e) {}
      }

      // MARK: - Live HLS.js Instance Discovery (Zero-Flush Quality Switching on ManagedMediaSource & MSE!)

      function isHlsLikeInstance(obj) {
        return !!(obj && typeof obj === 'object' && Array.isArray(obj.levels) && obj.levels.length > 1 && ('currentLevel' in obj));
      }

      function findLiveHlsInstances(v) {
        var found = [];
        var seen = (typeof WeakSet !== 'undefined') ? new WeakSet() : null;
        var addIfHls = function(cand) {
          if (!isHlsLikeInstance(cand)) { return; }
          if (seen) { if (seen.has(cand)) { return; } seen.add(cand); }
          else if (found.indexOf(cand) !== -1) { return; }
          found.push(cand);
        };
        var inspectObj = function(obj, depth) {
          if (!obj || typeof obj !== 'object' || depth > 2) { return; }
          if (isHlsLikeInstance(obj)) { addIfHls(obj); return; }
          if (obj.hls && isHlsLikeInstance(obj.hls)) { addIfHls(obj.hls); return; }
          if (obj._hls && isHlsLikeInstance(obj._hls)) { addIfHls(obj._hls); return; }
          if (obj.current && isHlsLikeInstance(obj.current)) { addIfHls(obj.current); return; }
          if (obj.instance && isHlsLikeInstance(obj.instance)) { addIfHls(obj.instance); return; }
          if (obj.provider && obj.provider.instance && isHlsLikeInstance(obj.provider.instance)) { addIfHls(obj.provider.instance); return; }
          if (depth < 2) {
            var ks = ['hls', '_hls', 'player', 'provider', 'instance', 'current'];
            for (var i = 0; i < ks.length; i++) {
              try { if (obj[ks[i]] && typeof obj[ks[i]] === 'object') { inspectObj(obj[ks[i]], depth + 1); } } catch (e) {}
            }
          }
        };
        try {
          var mps = document.querySelectorAll('media-player');
          for (var m = 0; m < mps.length; m++) { inspectObj(mps[m], 0); }
        } catch (e) {}
        try {
          var curEl = v || activeVideo || findFeatureVideo();
          for (var up = 0; up < 8 && curEl; up++) {
            inspectObj(curEl, 0);
            var pks = Object.keys(curEl);
            for (var pk = 0; pk < pks.length; pk++) {
              var k = pks[pk];
              if (k.indexOf('__reactFiber') === 0 || k.indexOf('__reactInternalInstance') === 0) {
                var fib = curEl[k];
                for (var fd = 0; fd < 24 && fib; fd++) {
                  try {
                    if (fib.memoizedProps) { inspectObj(fib.memoizedProps, 0); }
                    if (fib.stateNode && fib.stateNode !== curEl) { inspectObj(fib.stateNode, 0); }
                    var ms = fib.memoizedState;
                    for (var hs = 0; hs < 24 && ms; hs++) {
                      if (ms.memoizedState && typeof ms.memoizedState === 'object') { inspectObj(ms.memoizedState, 0); }
                      ms = ms.next;
                    }
                  } catch (e) {}
                  fib = fib.return;
                }
              }
            }
            curEl = curEl.parentElement;
          }
        } catch (e) {}
        try {
          var wks = Object.keys(window);
          for (var wi = 0; wi < wks.length; wi++) {
            if (isHlsLikeInstance(window[wks[wi]])) { addIfHls(window[wks[wi]]); }
          }
        } catch (e) {}
        return found;
      }

      function formatQualityLabel(h) {
        if (!h || h <= 0) { return 'Auto'; }
        if (h >= 2000) { return '4K'; }
        if (h >= 1350) { return '1440p'; }
        if (h >= 1000) { return '1080p'; }
        if (h >= 680) { return '720p'; }
        if (h >= 440) { return '480p'; }
        return h + 'p';
      }

      function emitQualitiesToNative(v) {
        var list = [{ height: 0, label: 'Auto', bandwidth: 0 }];
        var seen = { 0: true };
        var liveHls = findLiveHlsInstances(v);
        for (var hi = 0; hi < liveHls.length; hi++) {
          var lvls = liveHls[hi].levels || [];
          for (var li = 0; li < lvls.length; li++) {
            var lh = intNum(lvls[li].height) || 0;
            if (lh >= 240 && !seen[lh]) {
              seen[lh] = true;
              list.push({ height: lh, label: formatQualityLabel(lh), bandwidth: intNum(lvls[li].bitrate) || 0 });
            }
          }
        }
        for (var i = 0; i < hlsVariants.length; i++) {
          var q = hlsVariants[i];
          if (!q || !q.height || seen[q.height]) { continue; }
          seen[q.height] = true;
          list.push({ height: q.height, label: q.label || formatQualityLabel(q.height), bandwidth: q.bandwidth || 0 });
        }
        list.sort(function(a, b) {
          if (a.height === 0) { return -1; }
          if (b.height === 0) { return 1; }
          return b.height - a.height;
        });
        var vh = (v && v.videoHeight && v.videoHeight >= 144) ? v.videoHeight : 0;
        var sig = list.map(function(x) { return x.height; }).join(',') + ':' + activeQualityHeight + ':' + vh;
        if (sig === lastQualitySig) { return; }
        lastQualitySig = sig;
        postNative({
          event: 'qualities_update',
          qualities: list.length > 1 ? list : null,
          activeQualityHeight: activeQualityHeight,
          videoHeight: vh > 0 ? vh : null
        });
      }

      function reportCapturedHls(url, manifestText) {
        if (!url || typeof url !== 'string') { return; }
        if (url === reportedHlsUrl && !manifestText) { return; }
        reportedHlsUrl = url;
        postNative({
          event: 'captured_hls',
          capturedHlsUrl: url,
          capturedHlsManifest: (typeof manifestText === 'string' && manifestText.length > 20) ? manifestText.slice(0, 65000) : null,
          capturedHlsReferer: location.href || ''
        });
      }

      function parseMasterM3u8(manifestText, baseUrl) {
        if (!manifestText || manifestText.indexOf('#EXTM3U') === -1) { return; }
        reportCapturedHls(baseUrl, manifestText);
        if (manifestText.indexOf('#EXT-X-STREAM-INF') === -1) { return; }
        try {
          var lines = manifestText.replace(/\\r\\n/g, '\\n').split('\\n');
          var parsed = [];
          var byHeight = {};
          for (var i = 0; i < lines.length; i++) {
            var line = lines[i].trim();
            if (line.indexOf('#EXT-X-STREAM-INF:') !== 0) { continue; }
            var nextUrl = '';
            for (var k = i + 1; k < lines.length; k++) {
              var cand = lines[k].trim();
              if (!cand || cand.charAt(0) === '#') { continue; }
              nextUrl = cand;
              break;
            }
            if (!nextUrl) { continue; }
            var absUrl = nextUrl;
            try { absUrl = new URL(nextUrl, baseUrl).href; } catch (eu) {}
            var resMatch = line.match(/RESOLUTION=(\\d+)x(\\d+)/i);
            var bwMatch = line.match(/BANDWIDTH=(\\d+)/i);
            var h = resMatch ? parseInt(resMatch[2], 10) : 0;
            var bw = bwMatch ? parseInt(bwMatch[1], 10) : 0;
            if (!h || h < 180) { continue; }
            if (!byHeight[h] || bw > byHeight[h].bandwidth) {
              byHeight[h] = { height: h, bandwidth: bw, label: formatQualityLabel(h), url: absUrl };
            }
          }
          var heights = Object.keys(byHeight).map(function(x) { return parseInt(x, 10); }).sort(function(a, b) { return b - a; });
          for (var m = 0; m < heights.length; m++) { parsed.push(byHeight[heights[m]]); }
          if (parsed.length > 0) {
            hlsMasterUrl = baseUrl;
            hlsVariants = parsed;
            emitQualitiesToNative(findFeatureVideo());
          }
        } catch (e) {}
      }

      function applyQualitySelection(v, targetHeight) {
        var reqH = intNum(targetHeight);
        if (reqH === null || reqH < 0) { reqH = 0; }
        activeQualityHeight = reqH;

        // 1. Live HLS.js zero-flush level switch (SAFE for iOS 17+ ManagedMediaSource & MSE!)
        var liveHls = findLiveHlsInstances(v);
        if (liveHls.length > 0) {
          for (var hi = 0; hi < liveHls.length; hi++) {
            var hls = liveHls[hi];
            try {
              if (reqH === 0) {
                hls.currentLevel = -1;
                hls.nextLevel = -1;
                hls.loadLevel = -1;
              } else {
                var lvls = hls.levels || [];
                var bestIdx = -1, bestDiff = 99999;
                for (var li = 0; li < lvls.length; li++) {
                  var lh = intNum(lvls[li].height) || 0;
                  if (lh > 0 && Math.abs(lh - reqH) < bestDiff) { bestDiff = Math.abs(lh - reqH); bestIdx = li; }
                }
                if (bestIdx >= 0) {
                  hls.nextLevel = bestIdx;
                  hls.loadLevel = bestIdx;
                }
              }
            } catch (e) {}
          }
          emitQualitiesToNative(v);
          return;
        }

        // 2. JWPlayer native API if present
        try {
          if (typeof window.jwplayer === 'function') {
            var jp = window.jwplayer();
            if (jp && typeof jp.getQualityLevels === 'function' && typeof jp.setCurrentQuality === 'function') {
              var jlvls = jp.getQualityLevels() || [];
              if (reqH === 0) { jp.setCurrentQuality(0); emitQualitiesToNative(v); return; }
              var jBest = -1, jDiff = 99999;
              for (var ji = 0; ji < jlvls.length; ji++) {
                var jh = intNum(jlvls[ji].height) || intNum(String(jlvls[ji].label || '').replace(/[^0-9]/g, ''));
                if (jh && Math.abs(jh - reqH) < jDiff) { jDiff = Math.abs(jh - reqH); jBest = ji; }
              }
              if (jBest >= 0) { jp.setCurrentQuality(jBest); emitQualitiesToNative(v); return; }
            }
          }
        } catch (e) {}

        // 3. Native iOS HLS ONLY when <video> is NOT using a blob:/ManagedMediaSource stream!
        var curSrc = (v && (v.currentSrc || v.src)) || '';
        var hasBlobSource = curSrc.indexOf('blob:') === 0 || !!(v && v.querySelector && v.querySelector('source[src^="blob:"]'));
        if (v && !hasBlobSource && hlsMasterUrl && hlsVariants.length > 0) {
          var targetUrl = hlsMasterUrl;
          if (reqH > 0) {
            var pick = hlsVariants[0];
            var minDiff = Math.abs(pick.height - reqH);
            for (var k = 1; k < hlsVariants.length; k++) {
              var d = Math.abs(hlsVariants[k].height - reqH);
              if (d < minDiff) { minDiff = d; pick = hlsVariants[k]; }
            }
            if (pick && pick.url) { targetUrl = pick.url; }
          }
          if (targetUrl && curSrc !== targetUrl) {
            var resumeTime = (isFinite(v.currentTime) && v.currentTime > 0) ? v.currentTime : 0;
            var wasPlaying = !v.paused && !v.ended;
            var prevRate = v.playbackRate || 1.0;
            try {
              v.src = targetUrl;
              v.load();
              v.addEventListener('loadedmetadata', function() {
                try {
                  if (resumeTime > 0.5) { v.currentTime = resumeTime; }
                  v.playbackRate = prevRate;
                  if (wasPlaying) { var pr = v.play(); if (pr && pr.catch) { pr.catch(function() {}); } }
                } catch (e3) {}
              }, { once: true });
            } catch (e2) {}
          }
        }
        emitQualitiesToNative(v);
      }

      // Passive fetch & XHR interceptors to capture HLS master/media playlists for quality & AI Audio Sync
      try {
        var origFetch = window.fetch;
        if (typeof origFetch === 'function') {
          window.fetch = function() {
            var prom = origFetch.apply(this, arguments);
            var reqArg = arguments[0];
            var reqUrl = (typeof reqArg === 'string') ? reqArg : (reqArg && reqArg.url ? reqArg.url : '');
            if (reqUrl && (reqUrl.indexOf('.m3u8') !== -1 || reqUrl.indexOf('master') !== -1 || reqUrl.indexOf('playlist') !== -1)) {
              prom.then(function(resp) {
                try {
                  if (resp && resp.ok && resp.clone) {
                    resp.clone().text().then(function(txt) {
                      if (txt && txt.trim().indexOf('#EXTM3U') === 0) {
                        parseMasterM3u8(txt, resp.url || reqUrl);
                      }
                    }).catch(function() {});
                  }
                } catch (e) {}
              }).catch(function() {});
            }
            return prom;
          };
        }
      } catch (e) {}

      try {
        var origOpen = XMLHttpRequest.prototype.open;
        var origSend = XMLHttpRequest.prototype.send;
        XMLHttpRequest.prototype.open = function(m, u) {
          this.__saveroUrl = typeof u === 'string' ? u : '';
          return origOpen.apply(this, arguments);
        };
        XMLHttpRequest.prototype.send = function() {
          var xhr = this;
          var u = xhr.__saveroUrl || '';
          if (u && (u.indexOf('.m3u8') !== -1 || u.indexOf('master') !== -1 || u.indexOf('playlist') !== -1)) {
            xhr.addEventListener('load', function() {
              try {
                if (xhr.status >= 200 && xhr.status < 300 && (!xhr.responseType || xhr.responseType === 'text')) {
                  var txt = xhr.responseText || '';
                  if (txt.trim().indexOf('#EXTM3U') === 0) {
                    parseMasterM3u8(txt, xhr.responseURL || u);
                  }
                }
              } catch (e) {}
            });
          }
          return origSend.apply(this, arguments);
        };
      } catch (e) {}

      function applyPictureAudio(v, cfg) {
        if (cfg && typeof cfg === 'object') {
          currentPicCfg = {
            scale: Math.max(1.0, Math.min(1.6, Number(cfg.scale) || 1.0)),
            filter: (typeof cfg.filter === 'string' && cfg.filter.trim()) ? cfg.filter.trim() : 'none',
            soundPreset: String(cfg.soundPreset || 'normal'),
            volumeBoostPct: Math.max(100, Math.min(200, Number(cfg.volumeBoostPct) || 100))
          };
        }
        if (hideChromeWanted) { ensureSurgicalChromeCSS(); }
        if (!v || !audioGraphMap) { return; }
        var p = currentPicCfg.soundPreset;
        var boost = currentPicCfg.volumeBoostPct;
        var needsDsp = (p !== 'normal') || (boost > 100);
        var graph = audioGraphMap.get(v);
        if (!needsDsp && !graph) { return; }
        if (!graph) {
          var src = String(v.currentSrc || v.src || '');
          var eligible = !src || src.indexOf('blob:') === 0 || v.crossOrigin === 'anonymous' || (location.origin && src.indexOf(location.origin) === 0);
          var AudioCtx = window.AudioContext || window.webkitAudioContext;
          if (!eligible || !AudioCtx) { return; }
          try {
            var ctx = new AudioCtx();
            var source = ctx.createMediaElementSource(v);
            var lowCut = ctx.createBiquadFilter(); lowCut.type = 'highpass'; lowCut.frequency.value = 20;
            var vocal = ctx.createBiquadFilter(); vocal.type = 'peaking'; vocal.frequency.value = 2400; vocal.Q.value = 1.1; vocal.gain.value = 0;
            var comp = ctx.createDynamicsCompressor(); comp.threshold.value = -12; comp.knee.value = 24; comp.ratio.value = 1.0;
            var gainNode = ctx.createGain(); gainNode.gain.value = 1.0;
            source.connect(lowCut); lowCut.connect(vocal); vocal.connect(comp); comp.connect(gainNode); gainNode.connect(ctx.destination);
            graph = { ctx: ctx, lowCut: lowCut, vocal: vocal, comp: comp, gainNode: gainNode };
            audioGraphMap.set(v, graph);
          } catch (e) { return; }
        }
        try {
          var now = graph.ctx.currentTime || 0;
          if (graph.ctx.state === 'suspended') { graph.ctx.resume().catch(function() {}); }
          var mult = boost / 100.0;
          if (p === 'dialogue_boost') {
            graph.lowCut.frequency.setTargetAtTime(120, now, 0.04);
            graph.vocal.gain.setTargetAtTime(5.5, now, 0.04);
            graph.comp.threshold.setTargetAtTime(-18, now, 0.04);
            graph.comp.ratio.setTargetAtTime(2.4, now, 0.04);
            graph.gainNode.gain.setTargetAtTime(Math.min(2.6, mult * 1.18), now, 0.04);
          } else if (p === 'night_mode') {
            graph.lowCut.frequency.setTargetAtTime(95, now, 0.04);
            graph.vocal.gain.setTargetAtTime(3.0, now, 0.04);
            graph.comp.threshold.setTargetAtTime(-28, now, 0.04);
            graph.comp.ratio.setTargetAtTime(6.5, now, 0.04);
            graph.gainNode.gain.setTargetAtTime(Math.min(2.6, mult * 1.26), now, 0.04);
          } else {
            graph.lowCut.frequency.setTargetAtTime(20, now, 0.04);
            graph.vocal.gain.setTargetAtTime(0, now, 0.04);
            graph.comp.threshold.setTargetAtTime(-12, now, 0.04);
            graph.comp.ratio.setTargetAtTime(1.0, now, 0.04);
            graph.gainNode.gain.setTargetAtTime(Math.min(2.4, mult), now, 0.04);
          }
        } catch (e) {}
      }

      function emitActiveCue(v) {
        if (!v || externalSubActive) { return; }
        var text = '';
        if (v.textTracks && selectedSubIndex >= 0 && selectedSubIndex < v.textTracks.length) {
          var tr = v.textTracks[selectedSubIndex];
          if (tr && tr.mode === 'disabled') { try { tr.mode = 'hidden'; } catch (e) {} }
          if (tr && tr.activeCues && tr.activeCues.length > 0) {
            var lines = [];
            for (var i = 0; i < tr.activeCues.length; i++) {
              var t = cleanCueHtml(tr.activeCues[i].text || '');
              if (t) { lines.push(t); }
            }
            text = lines.join('\\n');
          }
        }
        if (text !== lastEmittedCue) {
          lastEmittedCue = text;
          postNative({ event: 'subtitle_cue', subtitleCue: text });
        }
      }

      function ensureCuePoller() {
        if (cuePollTimer) { return; }
        cuePollTimer = setInterval(function() {
          if (externalSubActive || selectedSubIndex === -1) { return; }
          var v = findFeatureVideo();
          if (!v || v.paused || v.ended) { return; }
          emitActiveCue(v);
        }, 380);
      }

      function applySubtitleSelection(v, idx) {
        if (!v || !v.textTracks) { return; }
        selectedSubIndex = idx;
        for (var i = 0; i < v.textTracks.length; i++) {
          var tr = v.textTracks[i];
          if (i === idx) {
            tr.mode = 'hidden';
            if (!tr.__saveroCueBound) {
              tr.__saveroCueBound = true;
              tr.addEventListener('cuechange', function() { emitActiveCue(v); });
            }
          } else {
            tr.mode = 'disabled';
          }
        }
        ensureCuePoller();
        emitActiveCue(v);
      }

      function syncTracksToNative(v) {
        if (!v) { return; }
        var subs = [];
        if (v.textTracks) {
          for (var i = 0; i < v.textTracks.length; i++) {
            var t = v.textTracks[i];
            if (t.kind && t.kind !== 'subtitles' && t.kind !== 'captions') { continue; }
            subs.push({
              index: i,
              label: (t.label || t.language || ('Track ' + (i + 1))).trim(),
              language: (t.language || '').trim()
            });
          }
        }
        var audios = [];
        var activeAudio = 0;
        if (v.audioTracks && v.audioTracks.length > 0) {
          for (var j = 0; j < v.audioTracks.length; j++) {
            var a = v.audioTracks[j];
            if (a.enabled) { activeAudio = j; }
            audios.push({
              index: j,
              label: (a.label || a.language || ('Audio ' + (j + 1))).trim(),
              language: (a.language || '').trim()
            });
          }
        }
        if (!externalSubActive && selectedSubIndex === -2 && subs.length > 0) {
          var prefMatch = -1, idMatch = -1, enMatch = -1;
          var pref = (preferredSubLang || 'id').toLowerCase();
          for (var k = 0; k < subs.length; k++) {
            var probe = (subs[k].label + ' ' + subs[k].language).toLowerCase();
            if (prefMatch < 0 && (probe === pref || probe.indexOf(pref + '-') === 0 || (pref === 'id' && probe.indexOf('indo') !== -1) || (pref === 'en' && probe.indexOf('eng') !== -1))) {
              prefMatch = subs[k].index;
            }
            if (idMatch < 0 && (probe.indexOf('indo') !== -1 || probe === 'id')) { idMatch = subs[k].index; }
            if (enMatch < 0 && (probe.indexOf('eng') !== -1 || probe === 'en')) { enMatch = subs[k].index; }
          }
          var pick = prefMatch >= 0 ? prefMatch : (idMatch >= 0 ? idMatch : enMatch);
          if (pick >= 0) { applySubtitleSelection(v, pick); } else { selectedSubIndex = -1; }
        }
        var sig = subs.length + ':' + audios.length + ':' + selectedSubIndex + ':' + activeAudio;
        if (sig === lastTrackSig) { return; }
        lastTrackSig = sig;
        postNative({
          event: 'tracks_update',
          subtitles: subs,
          audioTracks: audios,
          selectedSubtitle: selectedSubIndex >= 0 ? selectedSubIndex : -1,
          selectedAudio: activeAudio
        });
      }

      // CRITICAL FIX #2: Auto-kickstart paused-at-0 streams reliably AFTER Fetching finishes (even 5-15s later!)
      function tryKickstartVideo(v) {
        if (!v || userRequestedPause || !v.paused || v.ended) { return; }
        if (isHelperPreviewVideo(v)) { return; }
        var now = Date.now();
        if (autoPlayAttempts >= 6 || (now - lastAutoPlayMs) < 900) { return; }
        lastAutoPlayMs = now;
        autoPlayAttempts += 1;
        try {
          v.playsInline = true;
          v.setAttribute('playsinline', '');
          v.setAttribute('webkit-playsinline', '');
          v.muted = false;
          v.volume = 1.0;
          var pr = v.play();
          if (pr && typeof pr.catch === 'function') {
            pr.catch(function() {
              // If WebKit demands muted start, kickstart muted then immediately unmute once frames decode!
              try {
                v.muted = true;
                var pr2 = v.play();
                if (pr2 && typeof pr2.then === 'function') {
                  pr2.then(function() {
                    setTimeout(function() { try { v.muted = false; v.volume = 1.0; } catch (e) {} }, 350);
                  }).catch(function() {});
                }
              } catch (e2) {}
            });
          }
        } catch (e) {}
      }

      function clickPrePlayButtonsIfNoVideo() {
        var v = findFeatureVideo();
        if (v && ((v.videoWidth || 0) > 0 || !v.paused)) { return; }
        neutralizePrePlayTraps();
        try {
          var selectors = '#pl_but, .vjs-big-play-button, .plyr__control--overlaid, .jw-display-icon-container, .vf-center-play, .vf-overlay-play, [data-testid="play-button"], .play-button, .play-btn, button[aria-label="Play"]';
          var btn = document.querySelector(selectors);
          if (btn && typeof btn.click === 'function' && !btn.__saveroAutoClicked) {
            btn.__saveroAutoClicked = true;
            btn.click();
          }
        } catch (e) {}
      }

      function emitVideoTelemetry(v, evName) {
        if (!v || isHelperPreviewVideo(v)) { return; }
        var dur = (typeof v.duration === 'number' && isFinite(v.duration) && v.duration >= 15) ? v.duration : 0;
        var hasDecoded = (v.videoWidth || 0) > 0 && (v.videoHeight || 0) > 0;
        var blocked = hasProviderErrorOverlay();
        var hasPlayable = (v.readyState >= 2 && hasDecoded && dur >= 15) || (!v.paused && (v.currentTime || 0) > 0.12 && hasDecoded);

        if (hasPlayable && !blocked) {
          bridgeEverReady = true;
          readyPausedSinceMs = 0;
        }
        if (!blocked && v.paused && !userRequestedPause && (v.readyState >= 1 || dur >= 15)) {
          if (!readyPausedSinceMs) { readyPausedSinceMs = Date.now(); }
          tryKickstartVideo(v);
        }

        if (bridgeEverReady && !blocked && hideChromeWanted) {
          applyVideoIsolationCSS();
        } else if (blocked) {
          document.documentElement.classList.remove('savero-pro-hud');
        }

        if (!v.__saveroTracksBound && dur >= 15) {
          v.__saveroTracksBound = true;
          if (v.textTracks && v.textTracks.addEventListener) {
            v.textTracks.addEventListener('addtrack', function() { syncTracksToNative(v); });
            v.textTracks.addEventListener('change', function() { syncTracksToNative(v); emitActiveCue(v); });
          }
          if (v.audioTracks && v.audioTracks.addEventListener) {
            v.audioTracks.addEventListener('addtrack', function() { syncTracksToNative(v); });
          }
          ensureCuePoller();
          if (v.currentSrc && v.currentSrc.indexOf('.m3u8') !== -1 && v.currentSrc.indexOf('blob:') !== 0) {
            reportCapturedHls(v.currentSrc, '');
          }
          setTimeout(function() { syncTracksToNative(v); emitQualitiesToNative(v); }, 1500);
          setTimeout(function() { syncTracksToNative(v); emitQualitiesToNative(v); }, 4200);
        }

        if (dur >= 15) {
          syncTracksToNative(v);
          if (v.videoHeight >= 144) { emitQualitiesToNative(v); }
        }

        if (!bridgeEverReady && !blocked) { return; }

        var ct = (typeof v.currentTime === 'number' && isFinite(v.currentTime) && v.currentTime >= 0) ? v.currentTime : 0;
        var isPlaying = !v.paused && !v.ended;
        var isBuf = evName === 'waiting' || evName === 'stalled' || (isPlaying && v.readyState < 3);
        var needsTap = !blocked && v.paused && !userRequestedPause && readyPausedSinceMs > 0 && (Date.now() - readyPausedSinceMs) > 4500;

        postNative({
          event: evName || 'timeupdate',
          videoReady: bridgeEverReady && !blocked,
          providerBlocked: blocked,
          needsUserPlay: needsTap,
          buffering: isBuf,
          currentTime: ct,
          duration: dur > 0 ? dur : null,
          playing: isPlaying,
          rate: v.playbackRate || 1.0,
          videoHeight: v.videoHeight > 0 ? v.videoHeight : null
        });
      }

      function executeLocalVideoControl(action, value) {
        var v = findFeatureVideo();
        if (action === 'setHideChrome') {
          hideChromeWanted = !!value;
          applyVideoIsolationCSS();
          return;
        }
        if (action === 'setPreferredSubLang') {
          if (typeof value === 'string' && value.length > 0) {
            preferredSubLang = value.toLowerCase();
            if (v && !externalSubActive && selectedSubIndex !== -1) {
              selectedSubIndex = -2;
              lastTrackSig = '';
              syncTracksToNative(v);
            }
          }
          return;
        }
        if (action === 'setExternalSubActive') {
          externalSubActive = !!value;
          if (externalSubActive && v && v.textTracks) {
            selectedSubIndex = -1;
            for (var di = 0; di < v.textTracks.length; di++) { v.textTracks[di].mode = 'disabled'; }
            lastEmittedCue = '';
          }
          return;
        }
        if (action === 'setAspect') {
          aspectMode = (value === 'cover') ? 'cover' : 'contain';
          applyVideoIsolationCSS();
          if (v) { v.style.objectFit = aspectMode; }
          return;
        }
        if (action === 'setPictureAudio') {
          applyPictureAudio(v, value);
          return;
        }
        if (action === 'triggerPlay') {
          userRequestedPause = false;
          autoPlayAttempts = 0;
          clickPrePlayButtonsIfNoVideo();
          if (v) { tryKickstartVideo(v); }
          return;
        }
        if (!v) { return; }
        try {
          if (action === 'play') {
            userRequestedPause = false;
            v.muted = false;
            if (v.volume === 0) { v.volume = 1.0; }
            v.play().catch(function() {});
          } else if (action === 'pause') {
            userRequestedPause = true;
            v.pause();
          } else if (action === 'seek') {
            var t = num(value);
            if (t !== null) { v.currentTime = Math.max(0, t); emitActiveCue(v); }
          } else if (action === 'seekDelta') {
            var d = num(value);
            if (d !== null) {
              var maxD = (isFinite(v.duration) && v.duration > 0) ? v.duration : 1e9;
              v.currentTime = Math.max(0, Math.min(maxD, (v.currentTime || 0) + d));
              emitActiveCue(v);
            }
          } else if (action === 'setRate') {
            var r = num(value);
            if (r !== null && r >= 0.25 && r <= 4.0) { v.playbackRate = r; }
          } else if (action === 'setSubtitle') {
            var si = intNum(value);
            applySubtitleSelection(v, si === null ? -1 : si);
            lastTrackSig = '';
            syncTracksToNative(v);
          } else if (action === 'setAudio') {
            var ai = intNum(value);
            if (ai !== null && v.audioTracks && ai >= 0 && ai < v.audioTracks.length) {
              for (var k = 0; k < v.audioTracks.length; k++) { v.audioTracks[k].enabled = (k === ai); }
              lastTrackSig = '';
              syncTracksToNative(v);
            }
          } else if (action === 'setQuality') {
            applyQualitySelection(v, value);
          } else if (action === 'pip') {
            if (typeof v.webkitSetPresentationMode === 'function') {
              v.webkitSetPresentationMode(v.webkitPresentationMode === 'picture-in-picture' ? 'inline' : 'picture-in-picture');
            }
          }
        } catch (e) {}
      }

      window.addEventListener('message', function(ev) {
        try {
          var msg = ev && ev.data;
          if (msg && typeof msg === 'object' && msg.__savero_viewport_sync === true) {
            applyVideoIsolationCSS();
            try { window.dispatchEvent(new Event('resize')); } catch (er) {}
            var cFrames = document.querySelectorAll('iframe');
            for (var cf = 0; cf < cFrames.length; cf++) {
              try { if (cFrames[cf].contentWindow) { cFrames[cf].contentWindow.postMessage(msg, '*'); } } catch (e3) {}
            }
            return;
          }
          if (msg && typeof msg === 'object' && msg.__savero_isolate_frame === true) {
            var frames = document.querySelectorAll('iframe');
            for (var i = 0; i < frames.length; i++) {
              try { if (frames[i].contentWindow === ev.source) { isolatedChildIframe = frames[i]; break; } } catch (e) {}
            }
            if (isolatedChildIframe && hideChromeWanted) { applyVideoIsolationCSS(); }
            return;
          }
          if (msg && typeof msg === 'object' && msg.__savero_ctrl === true) {
            executeLocalVideoControl(msg.action, msg.value);
            var childFrames = document.querySelectorAll('iframe');
            for (var fi = 0; fi < childFrames.length; fi++) {
              try { if (childFrames[fi].contentWindow) { childFrames[fi].contentWindow.postMessage(msg, '*'); } } catch (e2) {}
            }
            return;
          }
          if (typeof msg === 'string' && msg.charAt(0) === '{') { msg = JSON.parse(msg); }
          if (!msg || typeof msg !== 'object') { return; }
          if (msg.type === 'NEXT_EPISODE_AVAILABLE') {
            var nd = msg.data || msg;
            postNative({ event: 'next_episode_available', nextSeason: intNum(nd.season), nextEpisode: intNum(nd.episode) });
            return;
          }
          if (msg.type === 'PLAYER_EVENT') {
            var d = msg.data || {};
            var evName = normalizeEventName(d.event || d.player_status);
            if (!evName) { return; }
            var now = Date.now();
            lastPlayerEventMs = now;
            if (evName === 'timeupdate' && (now - lastTimeUpdateMs) < 900) { return; }
            if (evName === 'timeupdate') { lastTimeUpdateMs = now; }
            var ct = num(d.currentTime); if (ct === null) { ct = num(d.player_progress); }
            var dur2 = num(d.duration); if (dur2 === null) { dur2 = num(d.player_duration); }
            if (dur2 !== null && dur2 >= 60) { lastPlayerEventHadDuration = true; }
            var playing = (typeof d.playing === 'boolean') ? d.playing : (evName === 'play' ? true : (evName === 'pause' || evName === 'ended' ? false : null));
            postNative({
              event: evName, currentTime: ct, duration: dur2, playing: playing,
              season: intNum(d.season), episode: intNum(d.episode)
            });
          }
        } catch (e) {}
      }, false);

      function handleVideoEvent(ev) {
        try {
          var el = ev && ev.target;
          if (!el || !el.tagName || el.tagName.toUpperCase() !== 'VIDEO') { return; }
          if (isHelperPreviewVideo(el)) { return; }
          var evType = ev.type;
          if (evType === 'timeupdate') {
            emitActiveCue(el);
            var now = Date.now();
            if ((now - lastVideoTimeUpdateMs) < 750) { return; }
            lastVideoTimeUpdateMs = now;
          }
          if (evType === 'loadedmetadata' || evType === 'loadeddata' || evType === 'canplay') {
            tryKickstartVideo(el);
          }
          if (evType === 'playing' || evType === 'play') {
            activeVideo = el;
            sentVideoDuration = true;
          }
          emitVideoTelemetry(el, normalizeEventName(evType) || evType);
        } catch (e) {}
      }

      // Intercept web fullscreen calls so native SwiftUI landscape handles fullscreen cleanly
      try {
        var reqFs = function() { postNative({ event: 'request_fullscreen' }); return Promise.resolve(); };
        if (typeof Element !== 'undefined') {
          if (Element.prototype.requestFullscreen) { Element.prototype.requestFullscreen = reqFs; }
          if (Element.prototype.webkitRequestFullscreen) { Element.prototype.webkitRequestFullscreen = reqFs; }
        }
        if (typeof HTMLVideoElement !== 'undefined' && HTMLVideoElement.prototype.webkitEnterFullscreen) {
          HTMLVideoElement.prototype.webkitEnterFullscreen = function() { postNative({ event: 'request_fullscreen' }); };
        }
      } catch (e) {}

      try {
        var videoEvents = ['loadedmetadata', 'loadeddata', 'canplay', 'playing', 'play', 'pause', 'seeked', 'ended', 'timeupdate', 'waiting', 'stalled', 'ratechange'];
        for (var vi = 0; vi < videoEvents.length; vi++) {
          document.addEventListener(videoEvents[vi], handleVideoEvent, true);
        }
        // Persistent lightweight watchdog (runs through the entire Fetching -> Playback transition!)
        healthPollTimer = setInterval(function() {
          var v = findFeatureVideo();
          if (v) {
            if (v.paused && !userRequestedPause && (v.readyState >= 1 || (isFinite(v.duration) && v.duration >= 15))) {
              tryKickstartVideo(v);
            }
            emitVideoTelemetry(v, v.paused ? 'pause' : 'timeupdate');
          } else {
            clickPrePlayButtonsIfNoVideo();
          }
        }, 850);
      } catch (e) {}

      window.__saveroForceViewportSync = function() {
        applyVideoIsolationCSS();
        try { window.dispatchEvent(new Event('resize')); } catch (e) {}
        var packet = { __savero_viewport_sync: true };
        try {
          var frames = document.querySelectorAll('iframe');
          for (var i = 0; i < frames.length; i++) {
            try { if (frames[i].contentWindow) { frames[i].contentWindow.postMessage(packet, '*'); } } catch (err) {}
          }
        } catch (e) {}
      };

      window.addEventListener('resize', function() { if (hideChromeWanted) { applyVideoIsolationCSS(); } }, true);
      window.addEventListener('orientationchange', function() {
        setTimeout(function() { if (hideChromeWanted) { applyVideoIsolationCSS(); } }, 120);
      }, true);

      window.__saveroVideoControl = function(action, value) {
        var packet = { __savero_ctrl: true, action: action, value: value };
        executeLocalVideoControl(action, value);
        try {
          var frames = document.querySelectorAll('iframe');
          for (var i = 0; i < frames.length; i++) {
            try { if (frames[i].contentWindow) { frames[i].contentWindow.postMessage(packet, '*'); } } catch (err) {}
          }
        } catch (e) {}
      };

      window.__saveroDispatchCommand = function(cmd) {
        try {
          window.postMessage(cmd, '*');
          var frames = document.querySelectorAll('iframe');
          for (var i = 0; i < frames.length; i++) {
            try { if (frames[i].contentWindow) { frames[i].contentWindow.postMessage(cmd, '*'); } } catch (err) {}
          }
        } catch (e) {}
      };
    })();
    """
}
