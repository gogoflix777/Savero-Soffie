import SwiftUI
import WebKit

// MARK: - Weak Script Handler Proxy (Prevents WKUserContentController Retain Cycle)

private final class WeakTrailerScriptHandler: NSObject, WKScriptMessageHandler {
    weak var coordinator: CinemaInlineTrailerPlayer.Coordinator?
    init(coordinator: CinemaInlineTrailerPlayer.Coordinator) { self.coordinator = coordinator }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else { return }
        coordinator?.receive(body)
    }
}

// MARK: - Netflix-Style Autoplay Inline YouTube Trailer (0% Controls, 0% YouTube Watermark, Zero Redirects)

struct CinemaInlineTrailerPlayer: UIViewRepresentable {
    let youtubeKey: String
    let isMuted: Bool
    var startSeconds: Double = 0
    var isPlaying: Bool = true
    var seekSeconds: Double? = nil
    var seekToken: Int = 0
    var onPlaybackStateChange: ((Bool) -> Void)? = nil

    func makeCoordinator() -> Coordinator { Coordinator(onPlaybackStateChange: onPlaybackStateChange) }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.allowsAirPlayForMediaPlayback = false
        cfg.allowsPictureInPictureMediaPlayback = false
        cfg.defaultWebpagePreferences.allowsContentJavaScript = true
        cfg.preferences.javaScriptCanOpenWindowsAutomatically = false

        let ucc = WKUserContentController()
        ucc.addUserScript(WKUserScript(
            source: Self.pureTrailerIsolationScript,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        ))
        ucc.add(WeakTrailerScriptHandler(coordinator: context.coordinator), name: "trailerPlayer")
        cfg.userContentController = ucc

        let webView = WKWebView(frame: .zero, configuration: cfg)
        webView.isOpaque = true
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        // Non-interactive surface: tapping the trailer never reveals YouTube chrome or opens Safari/YouTube app.
        webView.isUserInteractionEnabled = false
        webView.navigationDelegate = context.coordinator

        context.coordinator.loadedKey = youtubeKey
        context.coordinator.lastMuted = isMuted
        context.coordinator.lastPlaying = isPlaying
        context.coordinator.lastSeekToken = seekToken
        context.coordinator.onPlaybackStateChange = onPlaybackStateChange
        loadTrailer(in: webView, key: youtubeKey, muted: isMuted, startSeconds: startSeconds)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.onPlaybackStateChange = onPlaybackStateChange
        if context.coordinator.loadedKey != youtubeKey {
            context.coordinator.loadedKey = youtubeKey
            context.coordinator.lastMuted = isMuted
            context.coordinator.lastPlaying = isPlaying
            context.coordinator.lastSeekToken = seekToken
            context.coordinator.didReportPlaying = false
            loadTrailer(in: webView, key: youtubeKey, muted: isMuted, startSeconds: startSeconds)
            return
        }
        if context.coordinator.lastMuted != isMuted {
            context.coordinator.lastMuted = isMuted
            let flag = isMuted ? "true" : "false"
            let ytCmd = isMuted ? "mute" : "unMute"
            let js = """
            try{
              var f=document.getElementById('yt');
              if(f&&f.contentWindow){
                f.contentWindow.postMessage({__savero_yt_mute:\(flag)},'*');
                f.contentWindow.postMessage(JSON.stringify({event:'command',func:'\(ytCmd)',args:[]}),'*');
              }
            }catch(e){}
            """
            webView.evaluateJavaScript(js, completionHandler: nil)
        }
        if context.coordinator.lastPlaying != isPlaying {
            context.coordinator.lastPlaying = isPlaying
            let flag = isPlaying ? "true" : "false"
            let ytCmd = isPlaying ? "playVideo" : "pauseVideo"
            let js = """
            try{
              var f=document.getElementById('yt');
              if(f&&f.contentWindow){
                f.contentWindow.postMessage({__savero_yt_play:\(flag)},'*');
                f.contentWindow.postMessage(JSON.stringify({event:'command',func:'\(ytCmd)',args:[]}),'*');
              }
            }catch(e){}
            """
            webView.evaluateJavaScript(js, completionHandler: nil)
        }
        if context.coordinator.lastSeekToken != seekToken, let target = seekSeconds, target.isFinite {
            context.coordinator.lastSeekToken = seekToken
            let sec = max(0, target)
            let js = """
            try{
              var f=document.getElementById('yt');
              if(f&&f.contentWindow){
                f.contentWindow.postMessage({__savero_yt_seek:\(sec)},'*');
                f.contentWindow.postMessage(JSON.stringify({event:'command',func:'seekTo',args:[\(sec),true]}),'*');
              }
            }catch(e){}
            """
            webView.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.stopLoading()
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "trailerPlayer")
        webView.configuration.userContentController.removeAllUserScripts()
        webView.navigationDelegate = nil
        webView.loadHTMLString("", baseURL: nil)
    }

    private func loadTrailer(in webView: WKWebView, key: String, muted: Bool, startSeconds: Double) {
        let cleanKey = key.filter { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }
        guard !cleanKey.isEmpty else { return }
        let origin = "https://savero-soffie.app"
        let muteParam = muted ? "1" : "0"
        let startInt = max(0, Int(startSeconds.rounded()))
        let startQuery = startInt > 0 ? "&start=\(startInt)" : ""
        let embedURL = "https://www.youtube-nocookie.com/embed/\(cleanKey)?playsinline=1&autoplay=1&mute=\(muteParam)\(startQuery)&controls=0&rel=0&modestbranding=1&fs=0&disablekb=1&iv_load_policy=3&loop=1&playlist=\(cleanKey)&enablejsapi=1&origin=\(origin)"
        let html = """
        <!doctype html>
        <html>
        <head>
        <meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no">
        <style>html,body{margin:0;padding:0;width:100%;height:100%;background:#000;overflow:hidden}iframe{position:absolute;inset:0;width:100%;height:100%;border:0;pointer-events:none}</style>
        </head>
        <body>
        <iframe id="yt" src="\(embedURL)" allow="autoplay; encrypted-media" referrerpolicy="strict-origin-when-cross-origin"></iframe>
        </body>
        </html>
        """
        webView.loadHTMLString(html, baseURL: URL(string: origin))
    }

    // All-frames DOM isolation script: strips 100% of 2026 YouTube mobile/desktop watermarks, titles & controls,
    // leaving ONLY the pure full-bleed <video> stream with instant native SwiftUI playback notification.
    private static let pureTrailerIsolationScript: String = #"""
    (function() {
      if (window.__saveroTrailerPure) return;
      window.__saveroTrailerPure = true;
      var reportedPlaying = false;
      var desiredMuted = true;
      var desiredPlaying = true;
      var pendingSeekSec = null;
      var activeVideo = null;

      function postNative(payload) {
        try {
          if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.trailerPlayer) {
            window.webkit.messageHandlers.trailerPlayer.postMessage(payload);
          }
        } catch(e) {}
      }

      function injectPureCss() {
        if (document.getElementById('ss-yt-pure-css')) return;
        var st = document.createElement('style');
        st.id = 'ss-yt-pure-css';
        st.textContent = [
          'html,body{background:#000!important;margin:0!important;padding:0!important;overflow:hidden!important}',
          '.ytp-chrome-top,.ytp-chrome-bottom,.ytp-gradient-top,.ytp-gradient-bottom,',
          '.ytp-watermark,.ytp-youtube-button,.ytp-pause-overlay,.ytp-endscreen-content,',
          '.ytp-ce-element,.ytp-cards-teaser,.ytp-title,.ytp-show-cards-title,',
          '.ytp-large-play-button,.ytp-cued-thumbnail-overlay,.ytp-spinner,.ytp-impression-link,',
          '.ytp-bezel,.ytp-bezel-text-wrapper,.ytp-error,.ytp-paid-content-overlay,',
          '.player-controls-content,.player-controls-top,.player-controls-middle,.player-controls-bottom,',
          '.ytm-autonav-bar,.ytm-endscreen-overlay,[class*="ytPlayerControls"],[class*="ytmVideoInfo"],[class*="ytmCuedOverlay"],',
          'ytm-custom-control,ytm-player-controls{display:none!important;opacity:0!important;visibility:hidden!important;pointer-events:none!important}',
          'html.ss-yt-isolated body *:not([data-ss-yt-keep="1"]){opacity:0!important;visibility:hidden!important;pointer-events:none!important}',
          'html.ss-yt-isolated video[data-ss-yt-keep="1"]{position:fixed!important;inset:0!important;top:0!important;left:0!important;width:100vw!important;height:100vh!important;max-width:none!important;max-height:none!important;object-fit:cover!important;background:#000!important;opacity:1!important;visibility:visible!important;z-index:2147483640!important}'
        ].join('');
        (document.head || document.documentElement).appendChild(st);
      }

      function isolateVideo(v) {
        if (!v) return;
        activeVideo = v;
        v.controls = false;
        v.setAttribute('playsinline', '');
        v.setAttribute('webkit-playsinline', '');
        v.loop = true;
        var cur = v;
        while (cur && cur.nodeType === 1) {
          cur.setAttribute('data-ss-yt-keep', '1');
          cur = cur.parentElement;
        }
        document.documentElement.classList.add('ss-yt-isolated');
      }

      function markPlaying(v) {
        isolateVideo(v);
        if (!reportedPlaying) {
          reportedPlaying = true;
          postNative({ event: 'playing' });
        }
      }

      function applyDesiredPlayback(v) {
        if (!v) return;
        if (typeof pendingSeekSec === 'number' && isFinite(pendingSeekSec) && v.readyState >= 1) {
          try {
            if (Math.abs((v.currentTime || 0) - pendingSeekSec) > 0.6) {
              v.currentTime = pendingSeekSec;
            }
            pendingSeekSec = null;
          } catch(e) {}
        }
        if (desiredPlaying) {
          if (v.paused) {
            try { var pr = v.play(); if (pr && pr.catch) pr.catch(function(){}); } catch(e) {}
          }
        } else {
          if (!v.paused) {
            try { v.pause(); } catch(e) {}
          }
        }
      }

      function bindVideo(v) {
        if (!v || v.__ssYtBound) return;
        v.__ssYtBound = true;
        activeVideo = v;
        v.muted = desiredMuted;
        v.controls = false;
        v.loop = true;
        v.addEventListener('loadedmetadata', function() { applyDesiredPlayback(v); }, true);
        v.addEventListener('playing', function() { applyDesiredPlayback(v); markPlaying(v); }, true);
        v.addEventListener('timeupdate', function() {
          if (v.readyState >= 2 && v.currentTime > 0.08 && !v.paused) markPlaying(v);
        }, true);
        v.addEventListener('error', function() {
          postNative({ event: 'error' });
        }, true);
        if (v.readyState >= 2 && !v.paused && v.currentTime > 0.05) {
          applyDesiredPlayback(v);
          markPlaying(v);
        } else {
          applyDesiredPlayback(v);
        }
      }

      function scan() {
        injectPureCss();
        var vids = document.querySelectorAll('video');
        for (var i = 0; i < vids.length; i++) bindVideo(vids[i]);
      }

      window.addEventListener('message', function(ev) {
        if (!ev.data || typeof ev.data !== 'object') return;
        var v = activeVideo || document.querySelector('video');
        if (typeof ev.data.__savero_yt_mute === 'boolean') {
          desiredMuted = ev.data.__savero_yt_mute;
          if (v) {
            v.muted = desiredMuted;
            if (!desiredMuted) v.volume = 1.0;
          }
        }
        if (typeof ev.data.__savero_yt_play === 'boolean') {
          desiredPlaying = ev.data.__savero_yt_play;
          applyDesiredPlayback(v);
        }
        if (typeof ev.data.__savero_yt_seek === 'number' && isFinite(ev.data.__savero_yt_seek)) {
          pendingSeekSec = Math.max(0, ev.data.__savero_yt_seek);
          applyDesiredPlayback(v);
        }
      }, true);

      if (document.readyState === 'loading') {
        document.addEventListener('DOMContentLoaded', scan, { once: true });
      } else {
        scan();
      }
      var timer = setInterval(function() {
        scan();
        if (reportedPlaying && activeVideo && activeVideo.isConnected) {
          clearInterval(timer);
        }
      }, 280);
    })();
    """#

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        var loadedKey: String = ""
        var lastMuted: Bool = true
        var lastPlaying: Bool = true
        var lastSeekToken: Int = 0
        var didReportPlaying: Bool = false
        var onPlaybackStateChange: ((Bool) -> Void)?

        init(onPlaybackStateChange: ((Bool) -> Void)?) {
            self.onPlaybackStateChange = onPlaybackStateChange
        }

        func receive(_ dict: [String: Any]) {
            guard let ev = dict["event"] as? String else { return }
            if ev == "playing" && !didReportPlaying {
                didReportPlaying = true
                onPlaybackStateChange?(true)
            } else if ev == "error" {
                didReportPlaying = false
                onPlaybackStateChange?(false)
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
        ) {
            if navigationAction.navigationType == .linkActivated || navigationAction.targetFrame == nil {
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }
    }
}
