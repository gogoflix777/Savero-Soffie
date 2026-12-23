import AVFoundation
import Foundation
import Speech

// MARK: - Phase 3B Real-Time Voice Mimo Engine (Direct Call Mimo & 3-Way "+ Undang Mimo ikut Call")

enum MimoVoicePhase: Equatable, Sendable {
    case idle
    case listening
    case thinking
    case speaking
}

@MainActor
@Observable
final class MimoVoiceCallEngine: NSObject {
    var phase: MimoVoicePhase = .idle
    var liveTranscript: String = ""
    var replyText: String = ""
    var audioLevel: Double = 0.0
    var statusError: String? = nil
    var continuousLoop: Bool = false
    var preferIndonesian: Bool = true

    var onSpokenReply: ((String) -> Void)?

    private var speechRecognizer: SFSpeechRecognizer?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var audioEngine: AVAudioEngine?
    private let synthesizer = AVSpeechSynthesizer()
    private var silenceTimer: Task<Void, Never>?
    private var activeRequestTask: Task<Void, Never>?
    private var isActiveSession = false

    private var activeProfile: CoupleProfile = .savero
    private var partnerDisplayName: String = "Soffie"
    private var isThreeWayCall: Bool = false

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func configure(
        profile: CoupleProfile,
        partnerDisplayName: String,
        continuousLoop: Bool,
        isThreeWayCall: Bool
    ) {
        self.activeProfile = profile
        self.partnerDisplayName = partnerDisplayName
        self.continuousLoop = continuousLoop
        self.isThreeWayCall = isThreeWayCall
        self.isActiveSession = true
        self.statusError = nil
        refreshRecognizerLocale()
    }

    func toggleVoiceLanguage() {
        preferIndonesian.toggle()
        refreshRecognizerLocale()
        Haptics.selection()
    }

    private func refreshRecognizerLocale() {
        let localeId = preferIndonesian ? "id-ID" : "en-US"
        self.speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: localeId)) ?? SFSpeechRecognizer()
    }

    func greetIfDirectCall() {
        guard isActiveSession, !isThreeWayCall else { return }
        let greeting = preferIndonesian
            ? "Halo \(activeProfile.rawValue), Mimo di sini. Ada yang mau kita obrolin?"
            : "Hey \(activeProfile.rawValue), Mimo here. What's on your mind?"
        replyText = greeting
        speak(greeting, resumeListeningAfter: true)
    }

    func startListening() async {
        guard isActiveSession else { return }
        statusError = nil

        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        stopRecognitionOnly()

        let speechAllowed = await requestSpeechAuthorization()
        guard speechAllowed else {
            statusError = AppStrings.t(
                "Aktifkan izin Pengenalan Suara di Pengaturan iOS agar bisa ngobrol dengan Mimo.",
                en: "Enable Speech Recognition in iOS Settings to talk with Mimo."
            )
            phase = .idle
            return
        }

        let micAllowed = await requestMicAuthorization()
        guard micAllowed else {
            statusError = AppStrings.t(
                "Aktifkan izin Mikrofon di Pengaturan iOS.",
                en: "Enable Microphone permission in iOS Settings."
            )
            phase = .idle
            return
        }

        guard let recognizer = speechRecognizer, recognizer.isAvailable else {
            statusError = AppStrings.t("Pengenalan suara sedang tidak tersedia.", en: "Speech recognition unavailable.")
            phase = .idle
            return
        }

        do {
            let session = AVAudioSession.sharedInstance()
            let opts: AVAudioSession.CategoryOptions = isThreeWayCall
                ? [.allowBluetoothHFP, .allowBluetoothA2DP, .defaultToSpeaker, .mixWithOthers]
                : [.allowBluetoothHFP, .allowBluetoothA2DP, .defaultToSpeaker]
            try session.setCategory(.playAndRecord, mode: .measurement, options: opts)
            try session.setActive(true, options: [])

            let engine = AVAudioEngine()
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true

            let inputNode = engine.inputNode
            let recordingFormat = inputNode.outputFormat(forBus: 0)
            inputNode.removeTap(onBus: 0)
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { [weak request, weak self] buffer, _ in
                request?.append(buffer)
                let rms = Self.computeNormalizedRMS(buffer: buffer)
                Task { @MainActor [weak self] in
                    guard let self, self.phase == .listening else { return }
                    self.audioLevel = self.audioLevel * 0.65 + rms * 0.35
                }
            }

            engine.prepare()
            try engine.start()

            self.audioEngine = engine
            self.recognitionRequest = request
            self.liveTranscript = ""
            self.phase = .listening
            Haptics.tap()

            self.recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
                let transcript = result?.bestTranscription.formattedString
                let isFinal = result?.isFinal ?? false
                let hasError = (error != nil)
                Task { @MainActor [weak self] in
                    guard let self, self.phase == .listening else { return }
                    if let transcript, !transcript.isEmpty {
                        self.liveTranscript = transcript
                        self.resetSilenceCommitTimer()
                    }
                    if isFinal {
                        self.triggerCommitCurrentTranscript()
                    } else if hasError, !self.liveTranscript.isEmpty {
                        self.triggerCommitCurrentTranscript()
                    }
                }
            }
        } catch {
            statusError = error.localizedDescription
            phase = .idle
            stopRecognitionOnly()
        }
    }

    func finishListeningNow() async {
        guard phase == .listening else { return }
        triggerCommitCurrentTranscript()
    }

    func stopAll() {
        isActiveSession = false
        continuousLoop = false
        silenceTimer?.cancel()
        silenceTimer = nil
        activeRequestTask?.cancel()
        activeRequestTask = nil
        stopRecognitionOnly()
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        phase = .idle
        audioLevel = 0
        liveTranscript = ""
    }

    // MARK: - Internal Speech Pipeline

    private func resetSilenceCommitTimer() {
        silenceTimer?.cancel()
        silenceTimer = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(1550))
            guard !Task.isCancelled, let self, self.phase == .listening else { return }
            self.silenceTimer = nil
            self.triggerCommitCurrentTranscript()
        }
    }

    private func triggerCommitCurrentTranscript() {
        guard phase == .listening else { return }
        silenceTimer?.cancel()
        silenceTimer = nil

        let spoken = liveTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !spoken.isEmpty else {
            stopRecognitionOnly()
            phase = .idle
            return
        }

        // Transition to .thinking BEFORE stopping recognition so any trailing SFSpeech callback is ignored
        phase = .thinking
        audioLevel = 0.25
        stopRecognitionOnly()

        activeRequestTask?.cancel()
        activeRequestTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.sendSpokenTurnToMimo(spoken: spoken)
        }
    }

    private func sendSpokenTurnToMimo(spoken: String) async {
        let voiceHint = preferIndonesian
            ? "[MODE PANGGILAN SUARA\(isThreeWayCall ? " BER-3 BERSAMA \(activeProfile.rawValue) DAN \(partnerDisplayName)" : "") — Jawab singkat, hangat, natural dalam Bahasa Indonesia seperti mengobrol lewat telepon dalam 1-2 kalimat pendek tanpa markdown/simbol bintang/bullet]: "
            : "[LIVE VOICE CALL MODE\(isThreeWayCall ? " 3-WAY WITH \(activeProfile.rawValue) AND \(partnerDisplayName)" : "") — Reply warmly and concisely in English like speaking on a phone call in 1-2 short natural sentences with zero markdown or bullet lists]: "

        do {
            let res = try await MimoService.shared.askMimo(
                threadId: ChatThreadKind.mimo.dbThreadId(for: activeProfile),
                senderProfile: activeProfile,
                partnerDisplayName: partnerDisplayName,
                prompt: voiceHint + spoken,
                skipPersist: true,
                voiceCall: true
            )
            guard !Task.isCancelled, isActiveSession else { return }
            let rawReply = res.reply ?? res.message?.body ?? ""
            let cleanReply = Self.cleanForSpeech(rawReply)
            guard !cleanReply.isEmpty else {
                phase = .idle
                return
            }
            replyText = cleanReply
            onSpokenReply?(cleanReply)
            speak(cleanReply, resumeListeningAfter: continuousLoop)
        } catch is CancellationError {
            // Cleanly cancelled by user hanging up or starting a new turn
            if isActiveSession && phase == .thinking {
                phase = .idle
            }
        } catch {
            guard !Task.isCancelled, isActiveSession else { return }
            let detail = error.localizedDescription.prefix(110)
            statusError = preferIndonesian
                ? "Koneksi Mimo terganggu: \(detail)"
                : "Mimo hiccup: \(detail)"
            phase = .idle
        }
    }

    private func speak(_ text: String, resumeListeningAfter: Bool) {
        guard isActiveSession, !text.isEmpty else {
            phase = .idle
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            let opts: AVAudioSession.CategoryOptions = isThreeWayCall
                ? [.allowBluetoothHFP, .allowBluetoothA2DP, .defaultToSpeaker, .mixWithOthers]
                : [.allowBluetoothHFP, .allowBluetoothA2DP, .defaultToSpeaker]
            try session.setCategory(.playAndRecord, mode: .voiceChat, options: opts)
            try session.setActive(true, options: [])
            try session.overrideOutputAudioPort(.speaker)
        } catch {}

        let utterance = AVSpeechUtterance(string: text)
        let lang = preferIndonesian ? "id-ID" : "en-US"
        let preferredVoice = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.lowercased().hasPrefix(lang.prefix(2).lowercased()) }
            .sorted { $0.quality.rawValue > $1.quality.rawValue }
            .first
        utterance.voice = preferredVoice ?? AVSpeechSynthesisVoice(language: lang)
        utterance.rate = 0.51
        utterance.pitchMultiplier = 1.04
        utterance.volume = 1.0

        phase = .speaking
        audioLevel = 0.65
        synthesizer.speak(utterance)
        _ = resumeListeningAfter
    }

    private func stopRecognitionOnly() {
        audioEngine?.stop()
        audioEngine?.inputNode.removeTap(onBus: 0)
        audioEngine = nil
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        audioLevel = 0
    }

    private func requestSpeechAuthorization() async -> Bool {
        let current = SFSpeechRecognizer.authorizationStatus()
        if current == .authorized { return true }
        if current == .denied || current == .restricted { return false }
        return await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { status in
                cont.resume(returning: status == .authorized)
            }
        }
    }

    private func requestMicAuthorization() async -> Bool {
        switch AVAudioApplication.shared.recordPermission {
        case .granted:
            return true
        case .denied:
            return false
        case .undetermined:
            return await AVAudioApplication.requestRecordPermission()
        @unknown default:
            return false
        }
    }

    private nonisolated static func computeNormalizedRMS(buffer: AVAudioPCMBuffer) -> Double {
        guard let data = buffer.floatChannelData?[0] else { return 0 }
        let count = Int(buffer.frameLength)
        guard count > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<count {
            let s = data[i]
            sum += s * s
        }
        let rms = sqrt(sum / Float(count))
        return min(1.0, max(0.0, Double(rms) * 8.5))
    }

    private static func cleanForSpeech(_ raw: String) -> String {
        var s = raw
        s = s.replacingOccurrences(of: "**", with: "")
        s = s.replacingOccurrences(of: "__", with: "")
        s = s.replacingOccurrences(of: "`", with: "")
        s = s.replacingOccurrences(of: "•", with: ", ")
        s = s.replacingOccurrences(of: "\n", with: " ")
        while s.contains("  ") {
            s = s.replacingOccurrences(of: "  ", with: " ")
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

extension MimoVoiceCallEngine: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self, self.isActiveSession else { return }
            self.audioLevel = 0
            if self.continuousLoop {
                try? await Task.sleep(for: .milliseconds(350))
                if self.isActiveSession && self.continuousLoop {
                    await self.startListening()
                }
            } else {
                self.phase = .idle
            }
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            if self.phase == .speaking {
                self.phase = .idle
                self.audioLevel = 0
            }
        }
    }
}
