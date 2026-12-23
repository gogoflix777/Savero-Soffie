import AVFoundation
import SwiftUI
import UIKit
import WebKit

// MARK: - LiveKit WebRTC Bridge Controller (Offline livekit-client v2 JS + Native iOS AVAudioSession)

enum CallConnectionPhase: String, Equatable, Sendable {
    case idle
    case connecting
    case ringing
    case connected
    case reconnecting
    case failed
    case disconnected
}

@MainActor
@Observable
final class LiveKitBridgeController {
    var phase: CallConnectionPhase = .idle
    var remoteJoined: Bool = false
    var remoteVideoActive: Bool = false
    var localVideoActive: Bool = false
    var remoteSpeaking: Bool = false
    var localSpeaking: Bool = false
    var usingFrontCamera: Bool = true
    var isLocalMain: Bool = false
    var isMuted: Bool = false
    var isSpeakerOn: Bool = true
    var errorMessage: String? = nil
    var lastPeerMimoText: String? = nil

    var onRemoteEndedOrLeft: (() -> Void)?
    var onPeerDataMessage: ((String, String) -> Void)?

    fileprivate weak var webView: WKWebView?
    fileprivate var isPageReady: Bool = false
    private var pendingConnectCommand: (url: String, token: String, enableVideo: Bool, startMuted: Bool)?

    func configureAudioSession(speakerOn: Bool, isVideo: Bool) {
        isSpeakerOn = speakerOn
        let session = AVAudioSession.sharedInstance()
        do {
            let mode: AVAudioSession.Mode = isVideo ? .videoChat : .voiceChat
            var options: AVAudioSession.CategoryOptions = [.allowBluetoothHFP, .allowBluetoothA2DP, .mixWithOthers]
            if speakerOn {
                options.insert(.defaultToSpeaker)
            }
            try session.setCategory(.playAndRecord, mode: mode, options: options)
            try session.setActive(true, options: [])
            try session.overrideOutputAudioPort(speakerOn ? .speaker : .none)
        } catch {
            // Best effort; WebKit audio session remains active
        }
    }

    func deactivateAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.overrideOutputAudioPort(.none)
        if MusicPlayerEngine.shared.isPlaying || CinemaWatchStore.shared.isPlayerPresented {
            try? session.setCategory(.playback, mode: .default, options: [])
            try? session.setActive(true, options: [])
        } else {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    func connect(url: String, token: String, enableVideo: Bool, startMuted: Bool = false) {
        errorMessage = nil
        phase = .connecting
        isMuted = startMuted
        localVideoActive = enableVideo
        configureAudioSession(speakerOn: isSpeakerOn || enableVideo, isVideo: enableVideo)

        if isPageReady {
            executeConnect(url: url, token: token, enableVideo: enableVideo, startMuted: startMuted)
        } else {
            pendingConnectCommand = (url, token, enableVideo, startMuted)
        }
    }

    fileprivate func markPageReady() {
        isPageReady = true
        if let pending = pendingConnectCommand {
            pendingConnectCommand = nil
            executeConnect(
                url: pending.url,
                token: pending.token,
                enableVideo: pending.enableVideo,
                startMuted: pending.startMuted
            )
        }
    }

    private func executeConnect(url: String, token: String, enableVideo: Bool, startMuted: Bool) {
        guard let webView else { return }
        let payload: [String: Any] = [
            "url": url,
            "token": token,
            "enableVideo": enableVideo,
            "startMuted": startMuted
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let jsonStr = String(data: data, encoding: .utf8) else { return }
        webView.evaluateJavaScript("window.lkConnect(\(jsonStr));", completionHandler: nil)
    }

    func setMuted(_ muted: Bool) {
        isMuted = muted
        webView?.evaluateJavaScript("window.lkSetMuted(\(muted ? "true" : "false"));", completionHandler: nil)
    }

    func setVideoEnabled(_ enabled: Bool) {
        localVideoActive = enabled
        configureAudioSession(speakerOn: isSpeakerOn || enabled, isVideo: enabled)
        webView?.evaluateJavaScript("window.lkSetVideo(\(enabled ? "true" : "false"));", completionHandler: nil)
    }

    func flipCamera() {
        usingFrontCamera.toggle()
        let facing = usingFrontCamera ? "user" : "environment"
        webView?.evaluateJavaScript("window.lkSwitchCamera('\(facing)');", completionHandler: nil)
    }

    func toggleSwapVideos() {
        isLocalMain.toggle()
        webView?.evaluateJavaScript("window.lkSetSwapped(\(isLocalMain ? "true" : "false"));", completionHandler: nil)
    }

    func setSwapped(_ swapped: Bool) {
        isLocalMain = swapped
        webView?.evaluateJavaScript("window.lkSetSwapped(\(swapped ? "true" : "false"));", completionHandler: nil)
    }

    func setSpeaker(_ enabled: Bool) {
        configureAudioSession(speakerOn: enabled, isVideo: localVideoActive || remoteVideoActive)
    }

    func sendDataMessage(kind: String, text: String) {
        let payload: [String: String] = ["kind": kind, "text": text]
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let jsonStr = String(data: data, encoding: .utf8) else { return }
        webView?.evaluateJavaScript("window.lkSendData(\(jsonStr));", completionHandler: nil)
    }

    func disconnect() {
        pendingConnectCommand = nil
        webView?.evaluateJavaScript("window.lkDisconnect && window.lkDisconnect();", completionHandler: nil)
        phase = .disconnected
        remoteJoined = false
        remoteVideoActive = false
        localVideoActive = false
        isLocalMain = false
        remoteSpeaking = false
        localSpeaking = false
        deactivateAudioSession()
    }

    fileprivate func handleBridgeEvent(_ dict: [String: Any]) {
        guard let event = dict["event"] as? String else { return }
        switch event {
        case "ready":
            markPageReady()
        case "connected":
            phase = .connected
            errorMessage = nil
            if let count = dict["remoteCount"] as? Int, count > 0 {
                remoteJoined = true
            }
        case "reconnecting":
            phase = .reconnecting
        case "reconnected":
            phase = .connected
        case "disconnected":
            phase = .disconnected
            remoteJoined = false
            remoteVideoActive = false
        case "participant_connected":
            remoteJoined = true
            phase = .connected
            Haptics.success()
        case "participant_disconnected":
            remoteJoined = false
            remoteVideoActive = false
            remoteSpeaking = false
            onRemoteEndedOrLeft?()
        case "remote_video":
            remoteVideoActive = (dict["active"] as? Bool) ?? false
        case "local_video":
            localVideoActive = (dict["active"] as? Bool) ?? false
        case "speakers":
            remoteSpeaking = (dict["remote"] as? Bool) ?? false
            localSpeaking = (dict["local"] as? Bool) ?? false
        case "data":
            let kind = (dict["kind"] as? String) ?? ""
            let text = (dict["text"] as? String) ?? ""
            if kind == "mimo_reply", !text.isEmpty {
                lastPeerMimoText = text
            }
            onPeerDataMessage?(kind, text)
        case "error":
            let msg = (dict["message"] as? String) ?? "Gagal tersambung ke ruang panggilan."
            errorMessage = msg
            if phase != .connected {
                phase = .failed
            }
        default:
            break
        }
    }
}

// MARK: - Weak Script Message Handler Proxy (Prevents WKUserContentController Retain Cycle)

private final class WeakLKScriptHandler: NSObject, WKScriptMessageHandler {
    weak var coordinator: LiveKitBridgeCoordinator?

    init(coordinator: LiveKitBridgeCoordinator) {
        self.coordinator = coordinator
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else { return }
        coordinator?.receive(body)
    }
}

@MainActor
final class LiveKitBridgeCoordinator: NSObject, WKUIDelegate, WKNavigationDelegate {
    weak var controller: LiveKitBridgeController?

    init(controller: LiveKitBridgeController) {
        self.controller = controller
    }

    func receive(_ dict: [String: Any]) {
        controller?.handleBridgeEvent(dict)
    }

    func webView(
        _ webView: WKWebView,
        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void
    ) {
        decisionHandler(.grant)
    }
}

// MARK: - SwiftUI Wrapper Hosting LiveKit WebRTC Surface

struct LiveKitWebRTCBridgeView: UIViewRepresentable {
    let controller: LiveKitBridgeController

    func makeCoordinator() -> LiveKitBridgeCoordinator {
        LiveKitBridgeCoordinator(controller: controller)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.defaultWebpagePreferences.allowsContentJavaScript = true

        let ucc = WKUserContentController()
        if let jsUrl = Bundle.module.url(forResource: "livekit-client.umd.min", withExtension: "js"),
           let jsSource = try? String(contentsOf: jsUrl, encoding: .utf8) {
            let script = WKUserScript(source: jsSource, injectionTime: .atDocumentStart, forMainFrameOnly: true)
            ucc.addUserScript(script)
        }
        ucc.add(WeakLKScriptHandler(coordinator: context.coordinator), name: "lkBridge")
        config.userContentController = ucc

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.uiDelegate = context.coordinator
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        webView.isUserInteractionEnabled = false

        controller.webView = webView
        controller.isPageReady = false

        let secureOrigin = AppConfig.supabaseURL ?? URL(string: "https://localhost")
        webView.loadHTMLString(Self.bridgeHTML, baseURL: secureOrigin)
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        // Imperative updates flow through LiveKitBridgeController
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: LiveKitBridgeCoordinator) {
        uiView.evaluateJavaScript("window.lkDisconnect && window.lkDisconnect();", completionHandler: nil)
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "lkBridge")
        uiView.uiDelegate = nil
        uiView.navigationDelegate = nil
    }

    private static let bridgeHTML: String = """
    <!DOCTYPE html>
    <html>
    <head>
    <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no, viewport-fit=cover">
    <style>
      * { box-sizing: border-box; margin: 0; padding: 0; }
      html, body {
        width: 100%; height: 100%; overflow: hidden;
        background: transparent;
      }
      #remote-stage, #local-pip {
        position: fixed;
        overflow: hidden;
        opacity: 0;
        background: #080b12;
        transition:
          opacity 260ms ease,
          top 300ms cubic-bezier(0.22, 1, 0.36, 1),
          right 300ms cubic-bezier(0.22, 1, 0.36, 1),
          width 300ms cubic-bezier(0.22, 1, 0.36, 1),
          height 300ms cubic-bezier(0.22, 1, 0.36, 1),
          border-radius 300ms ease,
          transform 260ms ease;
      }
      .stage-main {
        top: 0;
        right: 0;
        width: 100vw;
        height: 100vh;
        border-radius: 0;
        box-shadow: none;
        border: 0 solid transparent;
        z-index: 2;
      }
      .stage-pip {
        top: calc(env(safe-area-inset-top, 48px) + 14px);
        right: 16px;
        width: 106px;
        height: 150px;
        border-radius: 22px;
        box-shadow: 0 12px 32px rgba(0, 0, 0, 0.45);
        border: 1.2px solid rgba(255, 255, 255, 0.28);
        background: #10141f;
        z-index: 10;
      }
      #remote-stage.active, #local-pip.active {
        opacity: 1;
      }
      #remote-video {
        width: 100%;
        height: 100%;
        object-fit: cover;
      }
      #local-video {
        width: 100%;
        height: 100%;
        object-fit: cover;
        transform: scaleX(-1);
      }
      #local-video.rear {
        transform: scaleX(1);
      }
      #audio-sink { display: none; }
    </style>
    </head>
    <body>
      <div id="remote-stage" class="stage-main">
        <video id="remote-video" autoplay playsinline muted="false"></video>
      </div>
      <div id="local-pip" class="stage-pip">
        <video id="local-video" autoplay playsinline muted></video>
      </div>
      <div id="audio-sink"></div>
      <script>
        (function() {
          function post(obj) {
            try {
              if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.lkBridge) {
                window.webkit.messageHandlers.lkBridge.postMessage(obj);
              }
            } catch (e) {}
          }

          var room = null;
          var facingMode = 'user';
          var swapped = false;
          var remoteStageEl = document.getElementById('remote-stage');
          var remoteVideoEl = document.getElementById('remote-video');
          var localPipEl = document.getElementById('local-pip');
          var localVideoEl = document.getElementById('local-video');
          var audioSink = document.getElementById('audio-sink');

          function applySwapLayout() {
            if (swapped) {
              localPipEl.classList.remove('stage-pip');
              localPipEl.classList.add('stage-main');
              remoteStageEl.classList.remove('stage-main');
              remoteStageEl.classList.add('stage-pip');
            } else {
              remoteStageEl.classList.remove('stage-pip');
              remoteStageEl.classList.add('stage-main');
              localPipEl.classList.remove('stage-main');
              localPipEl.classList.add('stage-pip');
            }
          }

          window.lkSetSwapped = function(nextSwapped) {
            swapped = !!nextSwapped;
            applySwapLayout();
          };

          function refreshLocalVideo() {
            if (!room || !room.localParticipant) {
              localPipEl.classList.remove('active');
              post({ event: 'local_video', active: false });
              return;
            }
            var camPub = null;
            room.localParticipant.videoTrackPublications.forEach(function(pub) {
              if (pub.track && !pub.isMuted) camPub = pub;
            });
            if (camPub && camPub.track) {
              camPub.track.attach(localVideoEl);
              localVideoEl.muted = true;
              localVideoEl.classList.toggle('rear', facingMode === 'environment');
              localPipEl.classList.add('active');
              post({ event: 'local_video', active: true });
            } else {
              localPipEl.classList.remove('active');
              post({ event: 'local_video', active: false });
            }
          }

          function refreshRemoteTracks() {
            if (!room) return;
            var hasRemoteVideo = false;
            room.remoteParticipants.forEach(function(participant) {
              participant.videoTrackPublications.forEach(function(pub) {
                if (pub.track && !pub.isMuted && pub.isSubscribed) {
                  pub.track.attach(remoteVideoEl);
                  hasRemoteVideo = true;
                }
              });
              participant.audioTrackPublications.forEach(function(pub) {
                if (pub.track && pub.isSubscribed) {
                  var existing = document.getElementById('aud-' + pub.trackSid);
                  if (!existing) {
                    var el = pub.track.attach();
                    el.id = 'aud-' + pub.trackSid;
                    el.autoplay = true;
                    el.playsInline = true;
                    audioSink.appendChild(el);
                  }
                }
              });
            });
            remoteStageEl.classList.toggle('active', hasRemoteVideo);
            post({ event: 'remote_video', active: hasRemoteVideo });
          }

          window.lkConnect = async function(cfg) {
            try {
              var LK = window.LivekitClient;
              if (!LK || !LK.Room) {
                post({ event: 'error', message: 'LiveKit SDK gagal dimuat.' });
                return;
              }
              if (room) {
                try { await room.disconnect(); } catch (e) {}
                room = null;
              }

              room = new LK.Room({
                adaptiveStream: true,
                dynacast: true,
                audioCaptureDefaults: {
                  echoCancellation: true,
                  noiseSuppression: true,
                  autoGainControl: true
                },
                videoCaptureDefaults: {
                  facingMode: facingMode,
                  resolution: LK.VideoPresets ? LK.VideoPresets.h720.resolution : { width: 1280, height: 720 }
                }
              });

              var RE = LK.RoomEvent;
              room.on(RE.Reconnecting, function() { post({ event: 'reconnecting' }); });
              room.on(RE.Reconnected, function() { post({ event: 'reconnected' }); });
              room.on(RE.Disconnected, function() {
                remoteStageEl.classList.remove('active');
                localPipEl.classList.remove('active');
                swapped = false;
                applySwapLayout();
                post({ event: 'disconnected' });
              });
              room.on(RE.ParticipantConnected, function() {
                post({ event: 'participant_connected' });
                refreshRemoteTracks();
              });
              room.on(RE.ParticipantDisconnected, function() {
                refreshRemoteTracks();
                if (room && room.remoteParticipants.size === 0) {
                  post({ event: 'participant_disconnected' });
                }
              });
              room.on(RE.TrackSubscribed, function() { refreshRemoteTracks(); });
              room.on(RE.TrackUnsubscribed, function(track, pub) {
                try { track.detach(); } catch (e) {}
                var oldAud = document.getElementById('aud-' + (pub && pub.trackSid));
                if (oldAud) oldAud.remove();
                refreshRemoteTracks();
              });
              room.on(RE.TrackMuted, function() { refreshRemoteTracks(); refreshLocalVideo(); });
              room.on(RE.TrackUnmuted, function() { refreshRemoteTracks(); refreshLocalVideo(); });
              room.on(RE.LocalTrackPublished, function() { refreshLocalVideo(); });
              room.on(RE.LocalTrackUnpublished, function() { refreshLocalVideo(); });
              room.on(RE.ActiveSpeakersChanged, function(speakers) {
                var loc = false, rem = false;
                var localId = room && room.localParticipant ? room.localParticipant.identity : '';
                (speakers || []).forEach(function(sp) {
                  if (sp.identity === localId) loc = true;
                  else rem = true;
                });
                post({ event: 'speakers', local: loc, remote: rem });
              });
              room.on(RE.DataReceived, function(payload) {
                try {
                  var str = new TextDecoder().decode(payload);
                  var parsed = JSON.parse(str);
                  post({ event: 'data', kind: parsed.kind || '', text: parsed.text || '' });
                } catch (e) {}
              });

              await room.connect(cfg.url, cfg.token);
              try { await room.startAudio(); } catch (e) {}

              await room.localParticipant.setMicrophoneEnabled(!cfg.startMuted);
              if (cfg.enableVideo) {
                await room.localParticipant.setCameraEnabled(true, { facingMode: facingMode });
              }
              refreshLocalVideo();
              refreshRemoteTracks();

              post({
                event: 'connected',
                remoteCount: room.remoteParticipants.size
              });
            } catch (err) {
              post({ event: 'error', message: (err && err.message) ? err.message : String(err) });
            }
          };

          window.lkSetMuted = async function(muted) {
            if (!room || !room.localParticipant) return;
            try { await room.localParticipant.setMicrophoneEnabled(!muted); } catch (e) {}
          };

          window.lkSetVideo = async function(enabled) {
            if (!room || !room.localParticipant) return;
            try {
              if (enabled) {
                await room.localParticipant.setCameraEnabled(true, { facingMode: facingMode });
              } else {
                await room.localParticipant.setCameraEnabled(false);
              }
              refreshLocalVideo();
            } catch (e) {
              post({ event: 'error', message: (e && e.message) ? e.message : 'Gagal mengatur kamera.' });
            }
          };

          window.lkSwitchCamera = async function(nextFacing) {
            facingMode = nextFacing === 'environment' ? 'environment' : 'user';
            if (!room || !room.localParticipant) return;
            try {
              var camPub = null;
              room.localParticipant.videoTrackPublications.forEach(function(pub) {
                if (pub.track) camPub = pub;
              });
              if (camPub && camPub.track && camPub.track.restartTrack) {
                await camPub.track.restartTrack({ facingMode: facingMode });
              } else {
                await room.localParticipant.setCameraEnabled(false);
                await room.localParticipant.setCameraEnabled(true, { facingMode: facingMode });
              }
              refreshLocalVideo();
            } catch (e) {}
          };

          window.lkSendData = async function(obj) {
            if (!room || !room.localParticipant) return;
            try {
              var bytes = new TextEncoder().encode(JSON.stringify(obj));
              await room.localParticipant.publishData(bytes, { reliable: true });
            } catch (e) {}
          };

          window.lkDisconnect = async function() {
            try {
              if (room) {
                try { await room.localParticipant.setCameraEnabled(false); } catch (e) {}
                try { await room.localParticipant.setMicrophoneEnabled(false); } catch (e) {}
                await room.disconnect();
                room = null;
              }
              audioSink.innerHTML = '';
              remoteVideoEl.srcObject = null;
              localVideoEl.srcObject = null;
              remoteStageEl.classList.remove('active');
              localPipEl.classList.remove('active');
              swapped = false;
              applySwapLayout();
            } catch (e) {}
          };

          post({ event: 'ready' });
        })();
      </script>
    </body>
    </html>
    """
}
