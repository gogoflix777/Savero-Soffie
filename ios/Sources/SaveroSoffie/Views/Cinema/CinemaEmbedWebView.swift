import AVFoundation
import Foundation
import Observation
import OSLog
import SwiftUI
import UIKit
import WebKit

private let cinemaShieldLogger = Logger(subsystem: "com.saverosoffie.app", category: "CinemaShield")

// MARK: - Normalized Player Telemetry & Track Event

struct CinemaPlayerBridgeEvent: Equatable, Sendable {
    let event: String
    let currentTime: Double?
    let duration: Double?
    let isPlaying: Bool?
    let playbackRate: Double?
    let isBuffering: Bool?
    let videoReady: Bool?
    let providerBlocked: Bool?
    let needsUserPlay: Bool?
    let season: Int?
    let episode: Int?
    let nextSeason: Int?
    let nextEpisode: Int?
    let subtitles: [CinemaMediaTrackOption]?
    let audioTracks: [CinemaMediaTrackOption]?
    let selectedSubtitle: Int?
    let selectedAudio: Int?
    let subtitleCue: String?
    let qualities: [CinemaVideoQualityOption]?
    let activeQualityHeight: Int?
    let videoHeight: Int?
    let capturedHlsUrl: String?
    let capturedHlsManifest: String?
    let capturedHlsReferer: String?
}

// MARK: - Imperative Cinema WKWebView Controller (Universal All-Frames Native Control + Teardown)

@MainActor
@Observable
final class CinemaWebViewController {
    var isLoading: Bool = false
    var lastErrorMessage: String? = nil
    var blockedPopupCount: Int = 0
    private(set) var activeProvider: EmbedProviderID = .vidfast
    private(set) var currentURL: URL? = nil

    var onBridgeEvent: ((CinemaPlayerBridgeEvent) -> Void)?
    var onBlockedPopup: ((Int) -> Void)?
    var onLoadFinished: (() -> Void)?
    var onLoadFailed: ((String) -> Void)?

    fileprivate weak var webView: WKWebView?
    fileprivate var isRuleListReady: Bool = false
    private var pendingLoad: (url: URL, provider: EmbedProviderID)?

    func reload(url: URL, provider: EmbedProviderID) {
        activeProvider = provider
        currentURL = url
        isLoading = true
        lastErrorMessage = nil
        guard let webView, isRuleListReady else {
            pendingLoad = (url, provider)
            return
        }
        loadRequest(url: url, on: webView)
    }

    // MARK: - Universal Native Playback Controls (Direct All-Frames <video> + Provider postMessage)

    func sendPlay() {
        dispatchVideoControl(action: "play", value: true)
        switch activeProvider {
        case .vidcore, .vidfast: dispatchCommand(["command": "play"])
        case .vidsrcSh: dispatchCommand(["player": true, "action": "play"])
        default: break
        }
    }

    func sendPause() {
        dispatchVideoControl(action: "pause", value: true)
        switch activeProvider {
        case .vidcore, .vidfast: dispatchCommand(["command": "pause"])
        case .vidsrcSh: dispatchCommand(["player": true, "action": "pause"])
        default: break
        }
    }

    func sendSeek(seconds: Double) {
        let clamped = max(0, seconds)
        dispatchVideoControl(action: "seek", value: clamped)
        switch activeProvider {
        case .vidcore, .vidfast: dispatchCommand(["command": "seek", "time": clamped])
        case .vidsrcSh: dispatchCommand(["player": true, "action": "seek\(Int(clamped.rounded()))"])
        default: break
        }
    }

    func sendSeekDelta(_ deltaSeconds: Double) {
        dispatchVideoControl(action: "seekDelta", value: deltaSeconds)
    }

    func sendPlaybackRate(_ rate: Double) {
        let clamped = max(0.25, min(4.0, rate))
        dispatchVideoControl(action: "setRate", value: clamped)
        if activeProvider == .vidsrcSh {
            dispatchCommand(["player": true, "action": "rate", "value": clamped])
        }
    }

    func sendAspectFill(_ fill: Bool) {
        dispatchVideoControl(action: "setAspect", value: fill ? "cover" : "contain")
    }

    func selectSubtitleTrack(_ index: Int) {
        dispatchVideoControl(action: "setSubtitle", value: index)
    }

    func setPreferredSubtitleLang(_ code: String) {
        dispatchVideoControl(action: "setPreferredSubLang", value: code)
    }

    func setExternalSubtitleActive(_ active: Bool) {
        dispatchVideoControl(action: "setExternalSubActive", value: active)
    }

    func selectAudioTrack(_ index: Int) {
        dispatchVideoControl(action: "setAudio", value: index)
    }

    func selectQuality(height: Int) {
        dispatchVideoControl(action: "setQuality", value: max(0, height))
    }

    func sendTriggerPlay() {
        dispatchVideoControl(action: "triggerPlay", value: true)
    }

    func sendPictureAudio(scale: Double, filter: String, soundPreset: String, volumeBoostPct: Int) {
        dispatchVideoControl(action: "setPictureAudio", value: [
            "scale": scale,
            "filter": filter,
            "soundPreset": soundPreset,
            "volumeBoostPct": volumeBoostPct
        ])
    }

    func forceViewportSync() {
        webView?.evaluateJavaScript("window.__saveroForceViewportSync && window.__saveroForceViewportSync();", completionHandler: nil)
    }

    func setProviderChromeHidden(_ hidden: Bool) {
        dispatchVideoControl(action: "setHideChrome", value: hidden)
    }

    func triggerPictureInPicture() {
        dispatchVideoControl(action: "pip", value: true)
    }

    func requestStatus() {
        if activeProvider == .vidcore || activeProvider == .vidfast {
            dispatchCommand(["command": "getStatus"])
        }
    }

    func teardown() {
        pendingLoad = nil
        isLoading = false
        blockedPopupCount = 0
        if let webView { Self.cleanupWebView(webView) }
        webView = nil
        currentURL = nil
    }

    fileprivate func attach(webView: WKWebView) {
        self.webView = webView
        self.isRuleListReady = false
    }

    fileprivate func detach(webView: WKWebView) {
        if self.webView === webView { self.webView = nil }
        isLoading = false
        pendingLoad = nil
    }

    fileprivate func markRuleListReady() {
        isRuleListReady = true
        if let pending = pendingLoad, let webView {
            pendingLoad = nil
            activeProvider = pending.provider
            currentURL = pending.url
            loadRequest(url: pending.url, on: webView)
        }
    }

    fileprivate func recordBlockedPopup() {
        blockedPopupCount += 1
        onBlockedPopup?(blockedPopupCount)
    }

    fileprivate func handleBridgeDictionary(_ dict: [String: Any]) {
        guard let rawEvent = dict["event"] as? String, !rawEvent.isEmpty else { return }
        onBridgeEvent?(CinemaPlayerBridgeEvent(
            event: rawEvent,
            currentTime: Self.doubleValue(dict["currentTime"]),
            duration: Self.doubleValue(dict["duration"]),
            isPlaying: dict["playing"] as? Bool,
            playbackRate: Self.doubleValue(dict["rate"]),
            isBuffering: dict["buffering"] as? Bool,
            videoReady: dict["videoReady"] as? Bool,
            providerBlocked: dict["providerBlocked"] as? Bool,
            needsUserPlay: dict["needsUserPlay"] as? Bool,
            season: Self.intValue(dict["season"]),
            episode: Self.intValue(dict["episode"]),
            nextSeason: Self.intValue(dict["nextSeason"]),
            nextEpisode: Self.intValue(dict["nextEpisode"]),
            subtitles: Self.parseTrackList(dict["subtitles"]),
            audioTracks: Self.parseTrackList(dict["audioTracks"]),
            selectedSubtitle: Self.intValue(dict["selectedSubtitle"]),
            selectedAudio: Self.intValue(dict["selectedAudio"]),
            subtitleCue: dict["subtitleCue"] as? String,
            qualities: Self.parseQualityList(dict["qualities"]),
            activeQualityHeight: Self.intValue(dict["activeQualityHeight"]),
            videoHeight: Self.intValue(dict["videoHeight"]),
            capturedHlsUrl: dict["capturedHlsUrl"] as? String,
            capturedHlsManifest: dict["capturedHlsManifest"] as? String,
            capturedHlsReferer: dict["capturedHlsReferer"] as? String
        ))
    }

    fileprivate func handleLoadStarted() { isLoading = true; lastErrorMessage = nil }
    fileprivate func handleLoadFinished() { isLoading = false; onLoadFinished?() }
    fileprivate func handleLoadFailed(_ message: String) { isLoading = false; lastErrorMessage = message; onLoadFailed?(message) }

    private func loadRequest(url: URL, on webView: WKWebView) {
        // Reuse WebKit HTTP cache for player JS/CSS bundles across episodes (huge startup speedup on iPhone XR!)
        var request = URLRequest(url: url, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 25)
        if activeProvider == .embedwave { request.setValue("", forHTTPHeaderField: "Referer") }
        webView.load(request)
    }

    private func dispatchVideoControl(action: String, value: Any) {
        guard let webView,
              let data = try? JSONSerialization.data(withJSONObject: ["a": action, "v": value]),
              let json = String(data: data, encoding: .utf8) else { return }
        let js = "(function(p){if(window.__saveroVideoControl){window.__saveroVideoControl(p.a,p.v);}})(\(json));"
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    private func dispatchCommand(_ payload: [String: Any]) {
        guard let webView,
              let data = try? JSONSerialization.data(withJSONObject: payload),
              let json = String(data: data, encoding: .utf8) else { return }
        webView.evaluateJavaScript("window.__saveroDispatchCommand && window.__saveroDispatchCommand(\(json));", completionHandler: nil)
    }

    private static func parseTrackList(_ raw: Any?) -> [CinemaMediaTrackOption]? {
        guard let arr = raw as? [[String: Any]] else { return nil }
        return arr.compactMap { row in
            guard let idx = intValue(row["index"]) else { return nil }
            let label = (row["label"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Track \(idx + 1)"
            let lang = (row["language"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return CinemaMediaTrackOption(index: idx, label: label, language: lang)
        }
    }

    private static func parseQualityList(_ raw: Any?) -> [CinemaVideoQualityOption]? {
        guard let arr = raw as? [[String: Any]], !arr.isEmpty else { return nil }
        var seen = Set<Int>()
        var result: [CinemaVideoQualityOption] = []
        for row in arr {
            guard let h = intValue(row["height"]), h >= 0, seen.insert(h).inserted else { continue }
            let label = (row["label"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let bw = intValue(row["bandwidth"]) ?? 0
            result.append(CinemaVideoQualityOption(
                height: h,
                label: (label?.isEmpty == false ? label! : CinemaVideoQualityOption.labelForHeight(h)),
                bandwidth: bw
            ))
        }
        return result.isEmpty ? nil : result
    }

    private static func doubleValue(_ value: Any?) -> Double? {
        if let d = value as? Double, d.isFinite { return d }
        if let n = value as? NSNumber { return n.doubleValue.isFinite ? n.doubleValue : nil }
        return nil
    }

    private static func intValue(_ value: Any?) -> Int? {
        (value as? Int) ?? (value as? NSNumber)?.intValue
    }

    fileprivate static func cleanupWebView(_ webView: WKWebView) {
        webView.stopLoading()
        webView.loadHTMLString("", baseURL: nil)
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "cinemaPlayer")
        webView.configuration.userContentController.removeAllUserScripts()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
    }
}

// MARK: - Weak Script Message Handler Proxy (Prevents WKUserContentController Retain Cycle)

private final class WeakCinemaScriptHandler: NSObject, WKScriptMessageHandler {
    weak var coordinator: CinemaEmbedCoordinator?
    init(coordinator: CinemaEmbedCoordinator) { self.coordinator = coordinator }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else { return }
        coordinator?.receive(body)
    }
}

// MARK: - 4-Layer Native Shield Coordinator (WKUIDelegate + WKNavigationDelegate)

@MainActor
final class CinemaEmbedCoordinator: NSObject, WKUIDelegate, WKNavigationDelegate {
    weak var controller: CinemaWebViewController?
    init(controller: CinemaWebViewController) { self.controller = controller }

    func receive(_ dict: [String: Any]) { controller?.handleBridgeDictionary(dict) }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        controller?.recordBlockedPopup()
        return nil
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor () -> Void) {
        completionHandler()
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor (Bool) -> Void) {
        completionHandler(false)
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor (String?) -> Void) {
        completionHandler(nil)
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else { decisionHandler(.cancel); return }
        guard let targetFrame = navigationAction.targetFrame else {
            controller?.recordBlockedPopup()
            decisionHandler(.cancel)
            return
        }
        let scheme = (url.scheme ?? "").lowercased()
        if scheme == "about" || (!targetFrame.isMainFrame && (scheme == "blob" || scheme == "data")) {
            decisionHandler(.allow)
            return
        }
        guard scheme == "https" || scheme == "http" else {
            controller?.recordBlockedPopup()
            decisionHandler(.cancel)
            return
        }
        if targetFrame.isMainFrame && !EmbedProviderRegistry.isAllowedMainFrameHost(url.host) {
            controller?.recordBlockedPopup()
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation?) {
        controller?.handleLoadStarted()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation?) {
        controller?.handleLoadFinished()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation?, withError error: any Error) {
        handleNavigationError(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation?, withError error: any Error) {
        handleNavigationError(error)
    }

    private func handleNavigationError(_ error: any Error) {
        let nsError = error as NSError
        if nsError.code == NSURLErrorCancelled || (nsError.domain == "WebKitErrorDomain" && nsError.code == 102) { return }
        controller?.handleLoadFailed(nsError.localizedDescription)
    }
}

// MARK: - Responsive Host UIView (Guarantees WKWebView Fills 100% Edge-to-Edge Across Portrait, Landscape & Mini-Player!)

final class CinemaWebHostView: UIView {
    let webView: WKWebView
    private var lastSyncedSize: CGSize = .zero
    private var delayedSyncTask: Task<Void, Never>?

    init(webView: WKWebView) {
        self.webView = webView
        super.init(frame: .zero)
        backgroundColor = .black
        clipsToBounds = true
        webView.translatesAutoresizingMaskIntoConstraints = true
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(webView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 10, bounds.height > 10 else { return }
        if webView.frame != bounds {
            webView.frame = bounds
        }
        let changed = abs(bounds.width - lastSyncedSize.width) > 1.0 || abs(bounds.height - lastSyncedSize.height) > 1.0
        if changed {
            lastSyncedSize = bounds.size
            webView.scrollView.minimumZoomScale = 1.0
            webView.scrollView.maximumZoomScale = 1.0
            if abs(webView.scrollView.zoomScale - 1.0) > 0.01 {
                webView.scrollView.setZoomScale(1.0, animated: false)
            }
            webView.scrollView.setContentOffset(.zero, animated: false)
            webView.setNeedsLayout()
            webView.layoutIfNeeded()
            triggerWebViewportSync()
            delayedSyncTask?.cancel()
            delayedSyncTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(200))
                guard let self, !Task.isCancelled else { return }
                self.webView.frame = self.bounds
                self.webView.scrollView.setZoomScale(1.0, animated: false)
                self.webView.scrollView.setContentOffset(.zero, animated: false)
                self.triggerWebViewportSync()
            }
        }
    }

    private func triggerWebViewportSync() {
        webView.evaluateJavaScript("window.__saveroForceViewportSync && window.__saveroForceViewportSync();", completionHandler: nil)
    }

    func cancelTasks() {
        delayedSyncTask?.cancel()
        delayedSyncTask = nil
    }
}

// MARK: - SwiftUI Top-Level WKWebView Wrapper (Zero HTML Sandbox, 4-Layer Native Shield)

struct CinemaEmbedWebView: UIViewRepresentable {
    let url: URL
    let provider: EmbedProviderID
    let controller: CinemaWebViewController
    var onBridgeEvent: ((CinemaPlayerBridgeEvent) -> Void)? = nil
    var onBlockedPopup: ((Int) -> Void)? = nil

    func makeCoordinator() -> CinemaEmbedCoordinator { CinemaEmbedCoordinator(controller: controller) }

    func makeUIView(context: Context) -> CinemaWebHostView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.allowsPictureInPictureMediaPlayback = true
        config.allowsAirPlayForMediaPlayback = true
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.defaultWebpagePreferences.preferredContentMode = .mobile
        config.preferences.javaScriptCanOpenWindowsAutomatically = false

        // Activate iOS movie playback audio session so video plays audibly even with hardware mute switch on
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, options: [.allowAirPlay, .allowBluetoothA2DP])
        try? AVAudioSession.sharedInstance().setActive(true)

        let ucc = WKUserContentController()
        ucc.addUserScript(WKUserScript(
            source: CinemaAdBlockRules.bridgeUserScriptSource,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        ))
        ucc.add(WeakCinemaScriptHandler(coordinator: context.coordinator), name: "cinemaPlayer")
        config.userContentController = ucc

        let webView = WKWebView(frame: .zero, configuration: config)
        // Authentic Mobile Safari UA so VidFast/HLS.js Safari version & ManagedMediaSource detection never misclassifies bare WKWebView!
        webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_3 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Mobile/15E148 Safari/604.1"
        webView.uiDelegate = context.coordinator
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = true
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        webView.scrollView.minimumZoomScale = 1.0
        webView.scrollView.maximumZoomScale = 1.0
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.allowsBackForwardNavigationGestures = false

        if let onBridgeEvent { controller.onBridgeEvent = onBridgeEvent }
        if let onBlockedPopup { controller.onBlockedPopup = onBlockedPopup }

        controller.attach(webView: webView)

        // Fast Path: If pre-compiled WKContentRuleList is already warm in memory, attach synchronously & start loading at 0ms!
        if let cached = Self.cachedRuleList {
            ucc.add(cached)
            controller.markRuleListReady()
            controller.reload(url: url, provider: provider)
        } else {
            controller.reload(url: url, provider: provider)
            Self.attachContentRuleList(to: ucc) { [weak controller] in
                controller?.markRuleListReady()
            }
        }
        return CinemaWebHostView(webView: webView)
    }

    func updateUIView(_ hostView: CinemaWebHostView, context: Context) {
        if let onBridgeEvent { controller.onBridgeEvent = onBridgeEvent }
        if let onBlockedPopup { controller.onBlockedPopup = onBlockedPopup }
        if controller.currentURL != url || controller.activeProvider != provider {
            controller.reload(url: url, provider: provider)
        }
    }

    static func dismantleUIView(_ hostView: CinemaWebHostView, coordinator: CinemaEmbedCoordinator) {
        hostView.cancelTasks()
        CinemaWebViewController.cleanupWebView(hostView.webView)
        coordinator.controller?.detach(webView: hostView.webView)
    }

    @MainActor
    private static var cachedRuleList: WKContentRuleList?

    /// Pre-compiles & caches the WebKit C++ Content Blocker once when Cinema opens -> 0ms cold-start delay on Play!
    @MainActor
    static func prewarmContentRuleList() {
        guard cachedRuleList == nil, let store = WKContentRuleListStore.default() else { return }
        let identifier = CinemaAdBlockRules.ruleListIdentifier
        store.lookUpContentRuleList(forIdentifier: identifier) { existingList, _ in
            if let existingList {
                Self.cachedRuleList = existingList
                return
            }
            store.compileContentRuleList(
                forIdentifier: identifier,
                encodedContentRuleList: CinemaAdBlockRules.contentRuleListJSON
            ) { compiledList, error in
                if let compiledList {
                    Self.cachedRuleList = compiledList
                } else if let error {
                    cinemaShieldLogger.error("WKContentRuleList prewarm failed: \(error.localizedDescription, privacy: .public)")
                }
            }
        }
    }

    @MainActor
    private static func attachContentRuleList(
        to userContentController: WKUserContentController,
        completion: @escaping @MainActor () -> Void
    ) {
        if let cached = cachedRuleList {
            userContentController.add(cached)
            completion()
            return
        }
        let store: WKContentRuleListStore? = WKContentRuleListStore.default()
        guard let store else { completion(); return }
        let identifier = CinemaAdBlockRules.ruleListIdentifier
        store.lookUpContentRuleList(forIdentifier: identifier) { existingList, _ in
            if let existingList {
                Self.cachedRuleList = existingList
                userContentController.add(existingList)
                completion()
                return
            }
            store.compileContentRuleList(
                forIdentifier: identifier,
                encodedContentRuleList: CinemaAdBlockRules.contentRuleListJSON
            ) { compiledList, error in
                if let compiledList {
                    Self.cachedRuleList = compiledList
                    userContentController.add(compiledList)
                } else if let error {
                    cinemaShieldLogger.error("WKContentRuleList compile failed: \(error.localizedDescription, privacy: .public)")
                }
                completion()
            }
        }
    }
}
