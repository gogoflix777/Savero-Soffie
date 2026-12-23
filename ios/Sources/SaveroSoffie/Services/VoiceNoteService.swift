import AVFoundation
import Foundation
import Observation

// MARK: - Native Voice Note Recorder & Inline Audio Player (M4A AAC, Live Waveform Metering)

@MainActor
@Observable
final class VoiceNoteService: NSObject, AVAudioPlayerDelegate {
    static let shared = VoiceNoteService()

    var isRecording = false
    var recordingDuration: TimeInterval = 0
    var waveformSamples: [CGFloat] = Array(repeating: 0.16, count: 24)

    var playingMessageId: String?
    var playbackProgress: Double = 0

    private var recorder: AVAudioRecorder?
    private var recordingURL: URL?
    private var recordTimer: Task<Void, Never>?

    private var player: AVAudioPlayer?
    private var playTimer: Task<Void, Never>?

    func startRecording() async -> Bool {
        stopPlayback()
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothA2DP])
            try session.setActive(true)
        } catch {
            return false
        }

        let granted: Bool = await withCheckedContinuation { cont in
            AVAudioApplication.requestRecordPermission { ok in
                cont.resume(returning: ok)
            }
        }
        guard granted else { return false }

        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("vn-\(UUID().uuidString.lowercased()).m4a")
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 24000,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue
        ]

        do {
            let rec = try AVAudioRecorder(url: tempURL, settings: settings)
            rec.isMeteringEnabled = true
            rec.prepareToRecord()
            rec.record()
            recorder = rec
            recordingURL = tempURL
            isRecording = true
            recordingDuration = 0
            waveformSamples = Array(repeating: 0.14, count: 24)
            Haptics.medium()

            recordTimer?.cancel()
            recordTimer = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(75))
                    guard let self, let r = self.recorder, r.isRecording else { break }
                    r.updateMeters()
                    self.recordingDuration = r.currentTime
                    let db = r.averagePower(forChannel: 0)
                    let norm = max(0.12, min(1.0, CGFloat((db + 48.0) / 44.0)))
                    self.waveformSamples.removeFirst()
                    self.waveformSamples.append(norm)
                }
            }
            return true
        } catch {
            return false
        }
    }

    func cancelRecording() {
        recordTimer?.cancel()
        recordTimer = nil
        recorder?.stop()
        recorder = nil
        if let url = recordingURL {
            try? FileManager.default.removeItem(at: url)
        }
        recordingURL = nil
        isRecording = false
        recordingDuration = 0
        Haptics.tap()
    }

    func finishRecording() -> (data: Data, duration: TimeInterval)? {
        recordTimer?.cancel()
        recordTimer = nil
        let dur = max(0.6, recorder?.currentTime ?? recordingDuration)
        recorder?.stop()
        recorder = nil
        isRecording = false
        recordingDuration = 0
        guard let url = recordingURL, let data = try? Data(contentsOf: url), !data.isEmpty else {
            return nil
        }
        try? FileManager.default.removeItem(at: url)
        recordingURL = nil
        Haptics.success()
        return (data, dur)
    }

    func togglePlayback(messageId: String, remoteURL: URL) {
        if playingMessageId == messageId {
            stopPlayback()
            return
        }
        stopPlayback()
        playingMessageId = messageId
        playbackProgress = 0
        Haptics.tap()

        Task { [weak self] in
            do {
                let (data, _) = try await URLSession.shared.data(from: remoteURL)
                guard let self, self.playingMessageId == messageId else { return }
                let session = AVAudioSession.sharedInstance()
                try? session.setCategory(.playback, mode: .default)
                try? session.setActive(true)
                let p = try AVAudioPlayer(data: data)
                p.delegate = self
                p.prepareToPlay()
                p.play()
                self.player = p

                self.playTimer?.cancel()
                self.playTimer = Task { [weak self] in
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .milliseconds(60))
                        guard let self, let pl = self.player else { break }
                        if pl.duration > 0 {
                            self.playbackProgress = min(1.0, pl.currentTime / pl.duration)
                        }
                        if !pl.isPlaying { break }
                    }
                }
            } catch {
                if self?.playingMessageId == messageId {
                    self?.stopPlayback()
                }
            }
        }
    }

    func stopPlayback() {
        playTimer?.cancel()
        playTimer = nil
        player?.stop()
        player = nil
        playingMessageId = nil
        playbackProgress = 0
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            self.stopPlayback()
        }
    }
}
