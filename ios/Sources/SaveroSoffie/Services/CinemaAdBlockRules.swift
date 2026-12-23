import Foundation

// MARK: - Layer 3 (WKContentRuleListStore) & Layer 4 (All-Frames Recursive Video + Popup Shield Bridge)

enum CinemaAdBlockRules {
    static let ruleListIdentifier = "savero-cinema-shield-v3"

    /// Blocked pop-under, interstitial, betting overlay, and tracker networks.
    /// Deliberately NEVER blocks video streams, the 8 embed hosts, or anti-adblock bait scripts (`adcheck.js`) so playback never stalls.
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
        // Empirically captured in-page gambling/interstitial/tracker networks on VidSrc.mov & VidSrc.sh:
        "tagivi.com", "createlouisville.org", "dtscout.com", "dtscdn.com",
        "dtssrv.com", "dtsedge.com", "mrktmtrcs.net", "crwdcntrl.net",
        "tynt.com", "onaudience.com", "digitalaudience.io", "rqtrk.eu",
        "adsrvr.org", "alwingulla.com", "pushame.com", "notifpush.com",
        "inpagepush.com", "zpush.biz", "a-ads.com", "adsco.re"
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
    /// 1. Neutralizes `window.open` popups & pre-play click-hijack traps (`#dontfoid`) without breaking player internals.
    /// 2. Normalizes outbound `postMessage` telemetry across VidFast, VidLink, VidCore & VidSrc.sh.
    /// 3. Captures real HTML5 `<video>` playback, buffering, subtitle tracks (`textTracks`),
    ///    WebKit audio tracks (`audioTracks`), and live subtitle cues across ALL 8 providers (including deeply nested iframes).
    /// 4. Recursive Upward Iframe-Chain Isolation (`__savero_isolate_frame`) + Live MutationObserver Guardian:
    ///    Once `<video>` plays in Frame N, isolates `<video>` in Frame N AND signals every ancestor frame (Frame N-1 ... Top)
    ///    to isolate ONLY the video-hosting `<iframe>`, visually suppressing 100% of mid-roll gambling/betting modals,
    ///    floating banners, `#dontfoid`, and Shadow DOM popups WITHOUT deleting DOM nodes (anti-adblock safe, 0 playback stalls!).
    /// 5. Exposes `window.__saveroVideoControl(action, value)` & `window.__saveroDispatchCommand(cmd)` relayed across all frames.
    static let bridgeUserScriptSource: String = """
    (function() {
      if (window.__saveroCinemaShieldLoaded) { return; }
      window.__saveroCinemaShieldLoaded = true;

      try { window.open = function() { return null; }; } catch (e) {}

      var lastTimeUpdateMs = 0;
      var lastPlayerEventMs = 0;
      var lastPlayerEventHadDuration = false;
      var lastVideoTimeUpdateMs = 0;
      var lastParentPingMs = 0;
      var sentVideoDuration = false;
      var activeVideo = null;
      var isolatedChildIframe = null;
      var hideChromeWanted = true;
      var aspectMode = 'contain';
      var selectedSubIndex = -2; // -2 = auto-pick Indonesian/English on first tracks load, -1 = off
      var lastEmittedCue = '';
      var lastTrackSig = '';
      var tracksBound = false;
      var overlayObserver = null;
      var suppressedNodes = [];
      var isMutatingSelf = false;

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

      function hasMediaMetrics(obj) {
        if (!obj || typeof obj !== 'object') { return false; }
        if (obj.progress && typeof obj.progress === 'object') { return true; }
        if (obj.show_progress && typeof obj.show_progress === 'object') { return true; }
        return num(obj.watched) !== null || num(obj.currentTime) !== null || num(obj.duration) !== null;
      }

      function resolveMediaDataEntry(md) {
        if (!md || typeof md !== 'object') { return null; }
        if (hasMediaMetrics(md)) { return md; }
        var keys = Object.keys(md);
        var best = null;
        var bestUpdated = -1;
        for (var i = 0; i < keys.length; i++) {
          var child = md[keys[i]];
          if (!hasMediaMetrics(child)) { continue; }
          var ts = num(child.last_updated);
          if (best === null || (ts !== null && ts >= bestUpdated)) {
            best = child;
            bestUpdated = ts !== null ? ts : bestUpdated;
          }
        }
        return best;
      }

      function extractShowProgress(entry, season, episode) {
        var sp = entry && entry.show_progress;
        if (!sp || typeof sp !== 'object') { return null; }
        if (season !== null && episode !== null) {
          var exact = sp['s' + season + 'e' + episode];
          if (exact && typeof exact === 'object') { return exact; }
        }
        var keys = Object.keys(sp);
        var latest = null;
        var latestTs = -1;
        for (var i = 0; i < keys.length; i++) {
          var epObj = sp[keys[i]];
          if (!epObj || typeof epObj !== 'object') { continue; }
          var ts = num(epObj.last_updated);
          if (latest === null || (ts !== null && ts >= latestTs)) {
            latest = epObj;
            latestTs = ts !== null ? ts : latestTs;
          }
        }
        return latest;
      }

      function cleanCueHtml(raw) {
        if (!raw || typeof raw !== 'string') { return ''; }
        return raw.replace(/<[^>]+>/g, '').replace(/&nbsp;/gi, ' ').replace(/&amp;/gi, '&').replace(/&lt;/gi, '<').replace(/&gt;/gi, '>').trim();
      }

      function findFeatureVideo() {
        if (activeVideo && document.contains(activeVideo)) { return activeVideo; }
        var vids = document.querySelectorAll('video');
        var best = null;
        for (var i = 0; i < vids.length; i++) {
          var v = vids[i];
          if (isFinite(v.duration) && v.duration >= 60) { activeVideo = v; return v; }
          if (!best && (v.readyState >= 1 || v.currentSrc)) { best = v; }
        }
        return best;
      }

      function markKeepChain(targetEl) {
        if (!targetEl) { return; }
        var old = document.querySelectorAll('[data-ss-keep="1"]');
        for (var i = 0; i < old.length; i++) { old[i].removeAttribute('data-ss-keep'); }
        var p = targetEl;
        while (p && p.nodeType === 1) {
          p.setAttribute('data-ss-keep', '1');
          p = p.parentElement;
        }
      }

      function suppressElementVisually(el) {
        if (!el || el.nodeType !== 1) { return; }
        if (el.getAttribute('data-ss-keep') === '1') { return; }
        var tag = el.tagName ? el.tagName.toUpperCase() : '';
        if (tag === 'HTML' || tag === 'HEAD' || tag === 'BODY' || tag === 'VIDEO' || tag === 'TRACK' || tag === 'SOURCE' || tag === 'STYLE' || tag === 'SCRIPT' || tag === 'LINK' || tag === 'META') { return; }
        var alreadyHidden = (el.getAttribute('data-ss-hidden') === '1' && el.style && el.style.opacity === '0' && el.style.visibility === 'hidden');
        if (alreadyHidden) { return; }
        try {
          isMutatingSelf = true;
          if (el.getAttribute('data-ss-hidden') !== '1') {
            el.setAttribute('data-ss-hidden', '1');
            suppressedNodes.push(el);
          }
          el.style.setProperty('opacity', '0', 'important');
          el.style.setProperty('visibility', 'hidden', 'important');
          el.style.setProperty('pointer-events', 'none', 'important');
          el.style.setProperty('clip-path', 'inset(50%)', 'important');
          el.style.setProperty('z-index', '-2147483647', 'important');
          if (el.shadowRoot) {
            var sKids = el.shadowRoot.children;
            for (var sk = 0; sk < sKids.length; sk++) {
              if (sKids[sk] && sKids[sk].style) {
                sKids[sk].style.setProperty('opacity', '0', 'important');
                sKids[sk].style.setProperty('visibility', 'hidden', 'important');
                sKids[sk].style.setProperty('pointer-events', 'none', 'important');
              }
            }
          }
        } catch (e) {} finally {
          isMutatingSelf = false;
        }
      }

      function restoreSuppressedElements() {
        for (var i = 0; i < suppressedNodes.length; i++) {
          var el = suppressedNodes[i];
          if (!el || !el.style) { continue; }
          try {
            el.removeAttribute('data-ss-hidden');
            el.style.removeProperty('opacity');
            el.style.removeProperty('visibility');
            el.style.removeProperty('pointer-events');
            el.style.removeProperty('clip-path');
            el.style.removeProperty('z-index');
          } catch (e) {}
        }
        suppressedNodes = [];
      }

      function sweepNonKeepOverlays() {
        if (!hideChromeWanted || !document.body) { return; }
        var nodes = document.body.querySelectorAll('*');
        for (var i = 0; i < nodes.length; i++) {
          var el = nodes[i];
          if (el.getAttribute('data-ss-keep') === '1') { continue; }
          var tag = el.tagName ? el.tagName.toUpperCase() : '';
          if (tag === 'VIDEO' || tag === 'TRACK' || tag === 'SOURCE' || tag === 'STYLE' || tag === 'SCRIPT') { continue; }
          suppressElementVisually(el);
        }
      }

      function ensureOverlayObserver() {
        if (overlayObserver || typeof MutationObserver === 'undefined') { return; }
        try {
          overlayObserver = new MutationObserver(function(mutations) {
            if (!hideChromeWanted || isMutatingSelf) { return; }
            var hasIsolatedTarget = (activeVideo && document.contains(activeVideo)) || (isolatedChildIframe && document.contains(isolatedChildIframe));
            if (!hasIsolatedTarget) {
              neutralizePrePlayTraps();
              return;
            }
            for (var i = 0; i < mutations.length; i++) {
              var m = mutations[i];
              if (m.type === 'childList') {
                for (var j = 0; j < m.addedNodes.length; j++) {
                  var n = m.addedNodes[j];
                  if (n && n.nodeType === 1) {
                    if (n.getAttribute('data-ss-keep') !== '1') {
                      suppressElementVisually(n);
                    }
                  }
                }
              } else if (m.type === 'attributes' && m.target && m.target.nodeType === 1) {
                var t = m.target;
                if (t.getAttribute('data-ss-keep') !== '1') {
                  if (!t.style || t.style.opacity !== '0' || t.style.visibility !== 'hidden') {
                    suppressElementVisually(t);
                  }
                }
              }
            }
          });
          overlayObserver.observe(document.documentElement, {
            childList: true,
            subtree: true,
            attributes: true,
            attributeFilter: ['style', 'class']
          });
        } catch (e) {}
      }

      function isLikelyProviderModalOrAd(el) {
        if (!el || el.nodeType !== 1) { return false; }
        if (el.querySelector && el.querySelector('video, iframe, #pl_but, .vjs-big-play-button, .plyr__control--overlaid, .jw-display-icon-container')) {
          return false;
        }
        var idCls = ((el.id || '') + ' ' + (typeof el.className === 'string' ? el.className : '') + ' ' + (el.getAttribute('role') || '')).toLowerCase();
        if (idCls.indexOf('dontfoid') !== -1 || idCls.indexOf('modal') !== -1 || idCls.indexOf('popup') !== -1 || idCls.indexOf('dialog') !== -1 || idCls.indexOf('advert') !== -1 || idCls.indexOf('banner') !== -1 || idCls.indexOf('overlay-ad') !== -1 || idCls.indexOf('telegram') !== -1 || idCls.indexOf('adblock') !== -1 || idCls.indexOf('server-list') !== -1 || idCls.indexOf('sources') !== -1) {
          return true;
        }
        var txt = (el.innerText || '').slice(0, 220).toLowerCase();
        if (txt.indexOf('download and withdraw') !== -1 || txt.indexOf('lucky wheel') !== -1 || txt.indexOf('betting prize') !== -1 || txt.indexOf('recharge bonus') !== -1 || txt.indexOf('chance to win') !== -1 || txt.indexOf('disable adblock') !== -1 || txt.indexOf('sandbox') !== -1) {
          return true;
        }
        var st = window.getComputedStyle(el);
        var z = parseInt(st.zIndex || '0', 10);
        if ((st.position === 'fixed' || st.position === 'absolute') && z >= 9999) {
          return true;
        }
        return false;
      }

      function neutralizePrePlayTraps() {
        if (!hideChromeWanted || !document.body) { return; }
        try {
          var trap = document.getElementById('dontfoid');
          if (trap) { suppressElementVisually(trap); }
          var kids = document.body.children;
          for (var i = 0; i < kids.length; i++) {
            var el = kids[i];
            if (!el || el.nodeType !== 1 || el.getAttribute('data-ss-keep') === '1') { continue; }
            if (el.shadowRoot || isLikelyProviderModalOrAd(el)) {
              suppressElementVisually(el);
            }
          }
          var dialogs = document.querySelectorAll('[role="dialog"], .modal, .popup, [class*="modal"], [class*="popup"], [id*="modal"], [id*="popup"]');
          for (var d = 0; d < dialogs.length; d++) {
            if (isLikelyProviderModalOrAd(dialogs[d])) {
              suppressElementVisually(dialogs[d]);
            }
          }
        } catch (e) {}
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

      function applyIsolationCSSFor(targetEl, isVideoTarget) {
        var existing = document.getElementById('__savero_hide_chrome');
        if (!targetEl || !hideChromeWanted) {
          if (existing && existing.parentNode) { existing.parentNode.removeChild(existing); }
          restoreSuppressedElements();
          if (isVideoTarget && targetEl) { targetEl.style.objectFit = aspectMode; }
          return;
        }
        try {
          if (isVideoTarget) {
            targetEl.controls = false;
            targetEl.setAttribute('playsinline', '');
            targetEl.setAttribute('webkit-playsinline', '');
          }
          markKeepChain(targetEl);
          if (!existing) {
            existing = document.createElement('style');
            existing.id = '__savero_hide_chrome';
            (document.head || document.documentElement).appendChild(existing);
          }
          var targetCss = isVideoTarget
            ? 'video[data-ss-keep="1"] { position: fixed !important; inset: 0 !important; top: 0 !important; left: 0 !important; width: 100vw !important; height: 100vh !important; max-width: none !important; max-height: none !important; z-index: 2147483647 !important; object-fit: ' + aspectMode + ' !important; background: #000 !important; opacity: 1 !important; visibility: visible !important; } '
            : 'iframe[data-ss-keep="1"] { position: fixed !important; inset: 0 !important; top: 0 !important; left: 0 !important; width: 100vw !important; height: 100vh !important; max-width: none !important; max-height: none !important; border: 0 !important; z-index: 2147483647 !important; background: #000 !important; opacity: 1 !important; visibility: visible !important; } ';

          // Non-destructive visual-only suppression + flatten ancestor stacking contexts so video/iframe
          // unconditionally renders above EVERY provider modal, server selector, or overlay!
          existing.textContent =
            'html, body { background: #000 !important; overflow: hidden !important; margin: 0 !important; padding: 0 !important; } ' +
            '[data-ss-keep="1"] { position: static !important; transform: none !important; filter: none !important; isolation: auto !important; z-index: auto !important; overflow: visible !important; opacity: 1 !important; visibility: visible !important; } ' +
            'body *:not([data-ss-keep="1"]):not(video):not(track):not(source) { opacity: 0 !important; visibility: hidden !important; pointer-events: none !important; clip-path: inset(50%) !important; z-index: -2147483647 !important; } ' +
            '[data-ss-keep="1"]::before, [data-ss-keep="1"]::after { display: none !important; opacity: 0 !important; content: none !important; } ' +
            targetCss +
            'video::-webkit-media-controls, video::-webkit-media-controls-enclosure, video::-webkit-media-text-track-container { display: none !important; opacity: 0 !important; }';

          sweepNonKeepOverlays();
          ensureOverlayObserver();
        } catch (e) {}
      }

      function applyVideoIsolationCSS() {
        var v = findFeatureVideo();
        if (v) {
          applyIsolationCSSFor(v, true);
          if (hideChromeWanted) { pingParentToIsolate(false); }
        } else if (isolatedChildIframe && document.contains(isolatedChildIframe)) {
          applyIsolationCSSFor(isolatedChildIframe, false);
          if (hideChromeWanted) { pingParentToIsolate(false); }
        } else if (!hideChromeWanted) {
          applyIsolationCSSFor(null, false);
        }
      }

      function findSourceIframe(sourceWin) {
        var frames = document.querySelectorAll('iframe');
        for (var i = 0; i < frames.length; i++) {
          try { if (frames[i].contentWindow === sourceWin) { return frames[i]; } } catch (e) {}
        }
        // Fallback: largest visible iframe in this frame (handles multi-hop proxy cases)
        var best = null, bestArea = 0;
        for (var j = 0; j < frames.length; j++) {
          var r = frames[j].getBoundingClientRect();
          var area = r.width * r.height;
          if (area > bestArea) { bestArea = area; best = frames[j]; }
        }
        return best;
      }

      function emitActiveCue(v) {
        if (!v || !v.textTracks) { return; }
        var text = '';
        if (selectedSubIndex >= 0 && selectedSubIndex < v.textTracks.length) {
          var tr = v.textTracks[selectedSubIndex];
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

        if (selectedSubIndex === -2 && subs.length > 0) {
          var idMatch = -1, enMatch = -1;
          for (var k = 0; k < subs.length; k++) {
            var probe = (subs[k].label + ' ' + subs[k].language).toLowerCase();
            if (idMatch < 0 && (probe.indexOf('indo') !== -1 || probe === 'id' || probe.indexOf(' id') !== -1)) { idMatch = subs[k].index; }
            if (enMatch < 0 && (probe.indexOf('eng') !== -1 || probe === 'en' || probe.indexOf(' en') !== -1)) { enMatch = subs[k].index; }
          }
          var pick = idMatch >= 0 ? idMatch : enMatch;
          if (pick >= 0) { applySubtitleSelection(v, pick); }
          else { selectedSubIndex = -1; }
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

      function executeLocalVideoControl(action, value) {
        var v = findFeatureVideo();
        if (action === 'setHideChrome') {
          hideChromeWanted = !!value;
          applyVideoIsolationCSS();
          return;
        }
        if (action === 'setAspect') {
          aspectMode = (value === 'cover') ? 'cover' : 'contain';
          applyVideoIsolationCSS();
          if (v) { v.style.objectFit = aspectMode; }
          return;
        }
        if (!v) { return; }
        try {
          if (action === 'play') { v.play().catch(function() {}); }
          else if (action === 'pause') { v.pause(); }
          else if (action === 'seek') {
            var t = num(value);
            if (t !== null) { v.currentTime = Math.max(0, t); emitActiveCue(v); }
          }
          else if (action === 'seekDelta') {
            var d = num(value);
            if (d !== null) {
              var maxD = (isFinite(v.duration) && v.duration > 0) ? v.duration : 1e9;
              v.currentTime = Math.max(0, Math.min(maxD, (v.currentTime || 0) + d));
              emitActiveCue(v);
            }
          }
          else if (action === 'setRate') {
            var r = num(value);
            if (r !== null && r >= 0.25 && r <= 4.0) { v.playbackRate = r; }
          }
          else if (action === 'setSubtitle') {
            var si = intNum(value);
            applySubtitleSelection(v, si === null ? -1 : si);
            lastTrackSig = '';
            syncTracksToNative(v);
          }
          else if (action === 'setAudio') {
            var ai = intNum(value);
            if (ai !== null && v.audioTracks && ai >= 0 && ai < v.audioTracks.length) {
              for (var k = 0; k < v.audioTracks.length; k++) { v.audioTracks[k].enabled = (k === ai); }
              lastTrackSig = '';
              syncTracksToNative(v);
            }
          }
          else if (action === 'pip') {
            if (typeof v.webkitSetPresentationMode === 'function') {
              v.webkitSetPresentationMode(v.webkitPresentationMode === 'picture-in-picture' ? 'inline' : 'picture-in-picture');
            }
          }
        } catch (e) {}
      }

      window.addEventListener('message', function(ev) {
        try {
          var msg = ev && ev.data;
          // Upward recursive iframe-chain isolation: child frame reports active feature <video>
          if (msg && typeof msg === 'object' && msg.__savero_isolate_frame === true) {
            var childFrame = findSourceIframe(ev.source);
            if (childFrame) {
              isolatedChildIframe = childFrame;
              if (hideChromeWanted) {
                applyIsolationCSSFor(childFrame, false);
                pingParentToIsolate(true);
              }
            }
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

          if (typeof msg === 'string') {
            if (msg.charAt(0) !== '{') { return; }
            msg = JSON.parse(msg);
          }
          if (!msg || typeof msg !== 'object') { return; }

          var type = msg.type;
          if (type === 'NEXT_EPISODE_AVAILABLE') {
            var nd = msg.data || msg;
            postNative({ event: 'next_episode_available', nextSeason: intNum(nd.season), nextEpisode: intNum(nd.episode) });
            return;
          }

          if (type === 'MEDIA_DATA') {
            var rawMd = msg.data;
            if (typeof rawMd === 'string' && rawMd.charAt(0) === '{') { rawMd = JSON.parse(rawMd); }
            var md = resolveMediaDataEntry(rawMd);
            if (!md) { return; }
            var season = intNum(md.last_season_watched !== undefined ? md.last_season_watched : md.season);
            var episode = intNum(md.last_episode_watched !== undefined ? md.last_episode_watched : md.episode);
            var prog = (md.progress && typeof md.progress === 'object') ? md.progress : {};
            var watched = num(prog.watched);
            if (watched === null) { watched = num(md.watched); }
            if (watched === null) { watched = num(md.currentTime); }
            var dur = num(prog.duration);
            if (dur === null) { dur = num(md.duration); }
            if (watched === null || dur === null) {
              var epEntry = extractShowProgress(md, season, episode);
              if (epEntry) {
                var epProg = (epEntry.progress && typeof epEntry.progress === 'object') ? epEntry.progress : epEntry;
                if (watched === null) { watched = num(epProg.watched); }
                if (dur === null) { dur = num(epProg.duration); }
                if (season === null) { season = intNum(epEntry.season); }
                if (episode === null) { episode = intNum(epEntry.episode); }
              }
            }
            if (watched === null && dur === null && season === null && episode === null) { return; }
            postNative({ event: 'media_data', currentTime: watched, duration: dur, season: season, episode: episode });
            return;
          }

          if (type === 'PLAYER_EVENT') {
            var d = msg.data || {};
            var pInfo = d.player_info || {};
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
              season: intNum(d.season !== undefined ? d.season : pInfo.season),
              episode: intNum(d.episode !== undefined ? d.episode : pInfo.episode)
            });
          }
        } catch (e) {}
      }, false);

      function handleVideoEvent(ev) {
        try {
          var el = ev && ev.target;
          if (!el || !el.tagName || el.tagName.toUpperCase() !== 'VIDEO') { return; }
          var dur = el.duration;
          if (typeof dur !== 'number' || !isFinite(dur) || dur < 60) { return; }
          activeVideo = el;
          if (!tracksBound) {
            tracksBound = true;
            if (el.textTracks && el.textTracks.addEventListener) {
              el.textTracks.addEventListener('addtrack', function() { syncTracksToNative(el); });
            }
            if (el.audioTracks && el.audioTracks.addEventListener) {
              el.audioTracks.addEventListener('addtrack', function() { syncTracksToNative(el); });
            }
          }
          if (hideChromeWanted) {
            if (!document.getElementById('__savero_hide_chrome')) {
              applyVideoIsolationCSS();
            } else {
              pingParentToIsolate(false);
            }
          }
          syncTracksToNative(el);

          var evType = ev.type;
          if (evType === 'waiting') { postNative({ event: 'buffering', buffering: true }); return; }
          if (evType === 'playing' || evType === 'canplay') {
            pingParentToIsolate(true);
            postNative({ event: 'video_ready', videoReady: true, buffering: false, currentTime: el.currentTime || 0, duration: dur, playing: !el.paused && !el.ended, rate: el.playbackRate || 1 });
          }

          var ct = (typeof el.currentTime === 'number' && isFinite(el.currentTime) && el.currentTime >= 0) ? el.currentTime : 0;
          var now = Date.now();
          if (evType === 'timeupdate') {
            emitActiveCue(el);
            var needsDurationSeed = !sentVideoDuration && !lastPlayerEventHadDuration;
            if (!needsDurationSeed && (now - lastPlayerEventMs) < 1200) { return; }
            if ((now - lastVideoTimeUpdateMs) < 850) { return; }
            lastVideoTimeUpdateMs = now;
          }
          sentVideoDuration = true;
          var isPlaying = (evType === 'play' || evType === 'playing') ? true : ((evType === 'pause' || evType === 'ended') ? false : (!el.paused && !el.ended));
          postNative({
            event: normalizeEventName(evType) || evType,
            videoReady: true,
            buffering: false,
            currentTime: ct,
            duration: dur,
            playing: isPlaying,
            rate: el.playbackRate || 1
          });
        } catch (e) {}
      }

      function attemptBackgroundAutoStart() {
        if (!hideChromeWanted || activeVideo) { return; }
        neutralizePrePlayTraps();
        try {
          var vids = document.querySelectorAll('video');
          for (var i = 0; i < vids.length; i++) {
            if (vids[i].paused) {
              var pr = vids[i].play();
              if (pr && pr.catch) { pr.catch(function() {}); }
            }
          }
          var selectors = '#pl_but, .vjs-big-play-button, .plyr__control--overlaid, .jw-display-icon-container, [data-testid="play-button"], .play-button, .play-btn, button[aria-label="Play"], [class*="play-overlay"]';
          var btn = document.querySelector(selectors);
          if (btn && typeof btn.click === 'function' && !btn.__saveroAutoClicked) {
            btn.__saveroAutoClicked = true;
            btn.click();
          }
        } catch (e) {}
      }

      // Intercept web fullscreen calls so native SwiftUI landscape handles fullscreen cleanly
      try {
        var reqFs = function() {
          postNative({ event: 'request_fullscreen' });
          return Promise.resolve();
        };
        if (typeof Element !== 'undefined') {
          if (Element.prototype.requestFullscreen) { Element.prototype.requestFullscreen = reqFs; }
          if (Element.prototype.webkitRequestFullscreen) { Element.prototype.webkitRequestFullscreen = reqFs; }
        }
        if (typeof HTMLVideoElement !== 'undefined' && HTMLVideoElement.prototype.webkitEnterFullscreen) {
          HTMLVideoElement.prototype.webkitEnterFullscreen = function() { postNative({ event: 'request_fullscreen' }); };
        }
      } catch (e) {}

      try {
        var videoEvents = ['loadedmetadata', 'canplay', 'playing', 'play', 'pause', 'seeked', 'ended', 'timeupdate', 'waiting', 'ratechange'];
        for (var vi = 0; vi < videoEvents.length; vi++) {
          document.addEventListener(videoEvents[vi], handleVideoEvent, true);
        }
        var onBoot = function() {
          neutralizePrePlayTraps();
          ensureOverlayObserver();
          setTimeout(attemptBackgroundAutoStart, 550);
          setTimeout(attemptBackgroundAutoStart, 1350);
          setTimeout(attemptBackgroundAutoStart, 2400);
          setTimeout(attemptBackgroundAutoStart, 3800);
        };
        if (document.readyState === 'loading') {
          document.addEventListener('DOMContentLoaded', onBoot, { once: true });
        } else {
          onBoot();
        }
      } catch (e) {}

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
