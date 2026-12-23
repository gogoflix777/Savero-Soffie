@preconcurrency import AVFoundation
import SwiftUI
import UIKit

// MARK: - WhatsApp-Style Unified 3-Mode Camera (VIDEO | PHOTO | VIDEO NOTE)
// Architecture:
// - ONE single persistent AVCaptureVideoPreviewLayer (never destroyed on mode switch!)
// - Dedicated serial sessionQueue for all AVCaptureSession mutations (zero Main-Thread deadlocks!)
// - Explicit AVAudioSession(.playAndRecord, .videoRecording) + automaticallyConfiguresApplicationAudioSession = false
// - Real H.264 .mp4 fast-start transcode via AVAssetExportSession before preview & send!

enum WhatsAppCameraMode: Int, CaseIterable, Identifiable {
    case video = 0
    case photo = 1
    case videoNote = 2

    var id: Int { rawValue }
    var title: String {
        switch self {
        case .video: return "VIDEO"
        case .photo: return AppStrings.t("FOTO", en: "PHOTO")
        case .videoNote: return "VIDEO NOTE"
        }
    }
}

struct WhatsAppUnifiedCameraView: View {
    @Environment(\.dismiss) private var dismiss

    let initialMode: WhatsAppCameraMode
    let recipientName: String
    let onOpenLibrary: () -> Void
    let onCapturedPhoto: (UIImage) -> Void
    let onCapturedVideo: (URL, TimeInterval) -> Void
    let onSendVideoNote: (Data, TimeInterval) -> Void

    @StateObject private var cam = UnifiedCameraController()
    @State private var mode: WhatsAppCameraMode
    @State private var previewQueuePlayer: AVQueuePlayer?
    @State private var previewLooper: AVPlayerLooper?
    @State private var isPreviewPlaying = false

    private var theme: ThemeEngine { ThemeEngine.shared }
    private let maxVideoNoteDuration: Double = 60.0

    init(
        initialMode: WhatsAppCameraMode = .photo,
        recipientName: String,
        onOpenLibrary: @escaping () -> Void,
        onCapturedPhoto: @escaping (UIImage) -> Void,
        onCapturedVideo: @escaping (URL, TimeInterval) -> Void,
        onSendVideoNote: @escaping (Data, TimeInterval) -> Void
    ) {
        self.initialMode = initialMode
        self.recipientName = recipientName
        self.onOpenLibrary = onOpenLibrary
        self.onCapturedPhoto = onCapturedPhoto
        self.onCapturedVideo = onCapturedVideo
        self.onSendVideoNote = onSendVideoNote
        _mode = State(initialValue: initialMode)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let noteURL = cam.recordedVideoNoteURL {
                videoNotePreviewScreen(url: noteURL)
                    .transition(.opacity)
            } else {
                liveCameraScreen
                    .transition(.opacity)
            }

            if cam.isProcessingRecording {
                ZStack {
                    Color.black.opacity(0.55).ignoresSafeArea()
                    VStack(spacing: 12) {
                        ProgressView()
                            .scaleEffect(1.15)
                            .tint(.white)
                        Text(AppStrings.t("Menyiapkan video...", en: "Preparing video..."))
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.9))
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 18)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                .transition(.opacity)
            }
        }
        .animation(GraviMotion.alpha, value: cam.recordedVideoNoteURL != nil)
        .animation(GraviMotion.alpha, value: cam.isProcessingRecording)
        .onAppear {
            cam.configureAndStart(initialPosition: mode == .videoNote ? .front : .back)
        }
        .onDisappear {
            teardownPreviewPlayer()
            cam.stopSession()
        }
        .onChange(of: cam.capturedPhoto) { _, img in
            guard let img else { return }
            cam.stopSession()
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) {
                onCapturedPhoto(img)
            }
        }
        .onChange(of: cam.capturedVideoURL) { _, url in
            guard let url else { return }
            let dur = cam.capturedVideoDuration
            cam.stopSession()
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) {
                onCapturedVideo(url, dur)
            }
        }
    }

    // MARK: - Live 3-Mode Camera Screen (ONE Persistent Preview Layer!)

    private var liveCameraScreen: some View {
        GeometryReader { geo in
            let isCircle = (mode == .videoNote)
            let circleSide = min(geo.size.width - 52, 304)
            let previewW: CGFloat = isCircle ? circleSide : geo.size.width
            let previewH: CGFloat = isCircle ? circleSide : max(260, geo.size.height - 148)
            let cornerR: CGFloat = isCircle ? (circleSide * 0.5) : 24

            ZStack {
                // SINGLE persistent AVCaptureVideoPreviewLayer — morphs smoothly between Full Frame & Circle!
                ZStack {
                    UnifiedCameraPreviewLayer(session: cam.session)
                        .frame(width: previewW, height: previewH)
                        .clipShape(RoundedRectangle(cornerRadius: cornerR, style: .continuous))

                    if !cam.isSessionReady && cam.errorMessage == nil {
                        ProgressView()
                            .tint(.white)
                            .scaleEffect(1.1)
                    }

                    if isCircle {
                        Circle()
                            .stroke(.white.opacity(0.22), lineWidth: 4.5)
                            .frame(width: circleSide + 12, height: circleSide + 12)

                        if cam.isRecording {
                            Circle()
                                .trim(from: 0, to: min(1.0, max(0.01, cam.elapsed / maxVideoNoteDuration)))
                                .stroke(SemanticPalette.success, style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                                .frame(width: circleSide + 12, height: circleSide + 12)
                                .animation(.linear(duration: 0.1), value: cam.elapsed)
                        }
                    }
                }
                .position(
                    x: geo.size.width * 0.5,
                    y: isCircle ? (geo.size.height * 0.44) : (previewH * 0.5)
                )
                .animation(GraviMotion.geo, value: isCircle)

                // Top & Bottom Camera Controls
                VStack {
                    HStack {
                        Button {
                            cam.stopSession()
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 38, height: 38)
                                .background(.black.opacity(0.45), in: Circle())
                        }

                        Spacer()

                        if mode == .video || mode == .videoNote {
                            Text(formatTimer(cam.elapsed))
                                .font(.system(size: 14, weight: .semibold).monospacedDigit())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5)
                                .background(cam.isRecording ? Color.red : Color.black.opacity(0.45), in: Capsule())
                        }

                        Spacer()

                        Button {
                            Haptics.tap()
                            cam.toggleFlash()
                        } label: {
                            Image(systemName: cam.flashEnabled ? "bolt.fill" : "bolt.slash")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(cam.flashEnabled ? SemanticPalette.warningBright : .white)
                                .frame(width: 38, height: 38)
                                .background(.black.opacity(0.45), in: Circle())
                        }
                        .disabled(cam.isFrontCamera)
                        .opacity(cam.isFrontCamera ? 0.35 : 1)
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 14)

                    if let err = cam.errorMessage {
                        Text(err)
                            .font(.subheadline)
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(Color.red.opacity(0.75), in: RoundedRectangle(cornerRadius: 12))
                            .padding(.horizontal, 20)
                            .padding(.top, 10)
                    }

                    Spacer()

                    VStack(spacing: 16) {
                        HStack(spacing: 0) {
                            Button {
                                Haptics.tap()
                                cam.stopSession()
                                dismiss()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) {
                                    onOpenLibrary()
                                }
                            } label: {
                                Image(systemName: "photo.on.rectangle")
                                    .font(.system(size: 19, weight: .medium))
                                    .foregroundStyle(.white)
                                    .frame(width: 46, height: 46)
                                    .background(.white.opacity(0.16), in: Circle())
                            }
                            .opacity(cam.isRecording ? 0 : 1)
                            .disabled(cam.isRecording)

                            Spacer()

                            Button {
                                handleShutterTap()
                            } label: {
                                ZStack {
                                    Circle()
                                        .strokeBorder(.white, lineWidth: 4)
                                        .frame(width: 76, height: 76)

                                    if mode == .photo {
                                        Circle()
                                            .fill(.white)
                                            .frame(width: 62, height: 62)
                                    } else if cam.isRecording {
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(Color.red)
                                            .frame(width: 28, height: 28)
                                    } else {
                                        Circle()
                                            .fill(Color.red)
                                            .frame(width: 62, height: 62)
                                    }
                                }
                                .animation(GraviMotion.btn, value: cam.isRecording)
                                .animation(GraviMotion.ui, value: mode)
                            }
                            .buttonStyle(GelatinousPressStyle(scale: 0.90))
                            .disabled(!cam.isSessionReady)

                            Spacer()

                            Button {
                                Haptics.tap()
                                cam.flipCamera()
                            } label: {
                                Image(systemName: "arrow.triangle.2.circlepath")
                                    .font(.system(size: 19, weight: .medium))
                                    .foregroundStyle(.white)
                                    .frame(width: 46, height: 46)
                                    .background(.white.opacity(0.16), in: Circle())
                            }
                            .disabled(cam.isRecording)
                            .opacity(cam.isRecording ? 0.35 : 1)
                        }
                        .padding(.horizontal, 28)

                        if !cam.isRecording {
                            HStack(spacing: 24) {
                                ForEach(WhatsAppCameraMode.allCases) { item in
                                    let active = item == mode
                                    Button {
                                        switchMode(to: item)
                                    } label: {
                                        Text(item.title)
                                            .font(.system(size: 12.5, weight: active ? .bold : .semibold))
                                            .tracking(0.5)
                                            .foregroundStyle(active ? SemanticPalette.warningBright : .white.opacity(0.62))
                                            .padding(.vertical, 6)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.bottom, 10)
                        } else {
                            Spacer().frame(height: 36)
                        }
                    }
                    .padding(.bottom, 14)
                }
            }
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 36)
                .onEnded { val in
                    guard !cam.isRecording, abs(val.translation.width) > abs(val.translation.height) * 1.5 else { return }
                    let cur = mode.rawValue
                    let nextIdx = val.translation.width < 0 ? min(2, cur + 1) : max(0, cur - 1)
                    if let next = WhatsAppCameraMode(rawValue: nextIdx), next != mode {
                        switchMode(to: next)
                    }
                }
        )
    }

    private func switchMode(to next: WhatsAppCameraMode) {
        guard next != mode else { return }
        Haptics.selection()
        withAnimation(GraviMotion.ui) {
            mode = next
        }
        if next == .videoNote && !cam.isFrontCamera {
            cam.flipCamera()
        }
    }

    // MARK: - Circular Video Note Post-Record Preview Screen

    private func videoNotePreviewScreen(url: URL) -> some View {
        VStack {
            HStack {
                Button {
                    Haptics.tap()
                    teardownPreviewPlayer()
                    cam.discardVideoNote()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(.white.opacity(0.16), in: Circle())
                }
                Spacer()
                Text(formatTimer(cam.recordedVideoNoteDuration))
                    .font(.system(size: 14, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(.white.opacity(0.14), in: Capsule())
                Spacer()
                Color.clear.frame(width: 38, height: 38)
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)

            Spacer()

            ZStack {
                if let p = previewQueuePlayer {
                    VideoNoteFillPlayer(player: p)
                        .frame(width: 300, height: 300)
                        .clipShape(Circle())
                } else {
                    Circle().fill(Color(white: 0.14)).frame(width: 300, height: 300)
                }

                if !isPreviewPlaying {
                    Image(systemName: "play.fill")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 68, height: 68)
                        .background(.black.opacity(0.48), in: Circle())
                }
            }
            .onTapGesture {
                Haptics.tap()
                if isPreviewPlaying {
                    previewQueuePlayer?.pause()
                    isPreviewPlaying = false
                } else {
                    try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
                    try? AVAudioSession.sharedInstance().setActive(true)
                    previewQueuePlayer?.play()
                    isPreviewPlaying = true
                }
            }
            .onAppear {
                setupPreviewPlayer(url: url)
            }

            Spacer()

            HStack {
                Text(recipientName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.white.opacity(0.16), in: Capsule())

                Spacer()

                Button {
                    Haptics.success()
                    teardownPreviewPlayer()
                    let dur = cam.recordedVideoNoteDuration
                    let data = try? Data(contentsOf: url)
                    cam.stopSession()
                    if let data, !data.isEmpty {
                        onSendVideoNote(data, dur)
                    }
                    dismiss()
                } label: {
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(theme.accentInk)
                        .frame(width: 52, height: 52)
                        .background(theme.accent, in: Circle())
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.90))
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 22)
        }
    }

    private func setupPreviewPlayer(url: URL) {
        teardownPreviewPlayer()
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        let item = AVPlayerItem(url: url)
        let qp = AVQueuePlayer(playerItem: item)
        let looper = AVPlayerLooper(player: qp, templateItem: item)
        previewQueuePlayer = qp
        previewLooper = looper
        qp.play()
        isPreviewPlaying = true
    }

    private func teardownPreviewPlayer() {
        previewQueuePlayer?.pause()
        previewLooper?.disableLooping()
        previewLooper = nil
        previewQueuePlayer = nil
        isPreviewPlaying = false
    }

    private func handleShutterTap() {
        switch mode {
        case .photo:
            Haptics.medium()
            cam.capturePhoto()
        case .video:
            Haptics.medium()
            if cam.isRecording {
                cam.stopVideoRecording()
            } else {
                cam.startVideoRecording(isVideoNote: false)
            }
        case .videoNote:
            Haptics.medium()
            if cam.isRecording {
                cam.stopVideoRecording()
            } else {
                cam.startVideoRecording(isVideoNote: true)
            }
        }
    }

    private func formatTimer(_ seconds: Double) -> String {
        let s = max(0, Int(round(seconds)))
        return String(format: "%02d:%02d", s / 60, s % 60)
    }
}

// MARK: - Dedicated Serial-Queue AVFoundation Camera Controller (Zero Deadlocks, True H.264 .mp4 Transcode!)

@MainActor
final class UnifiedCameraController: NSObject, ObservableObject, AVCapturePhotoCaptureDelegate, AVCaptureFileOutputRecordingDelegate {
    let session = AVCaptureSession()

    @Published var isSessionReady = false
    @Published var isRecording = false
    @Published var isProcessingRecording = false
    @Published var elapsed: Double = 0
    @Published var flashEnabled = false
    @Published var isFrontCamera = false
    @Published var errorMessage: String?

    @Published var capturedPhoto: UIImage?
    @Published var capturedVideoURL: URL?
    @Published var capturedVideoDuration: Double = 0

    @Published var recordedVideoNoteURL: URL?
    @Published var recordedVideoNoteDuration: Double = 0

    private let sessionQueue = DispatchQueue(label: "com.saverosoffie.camera.session")
    private let photoOutput = AVCapturePhotoOutput()
    private let movieOutput = AVCaptureMovieFileOutput()
    private var currentPosition: AVCaptureDevice.Position = .back
    private var recordingIsVideoNote = false
    private var timer: Timer?

    func configureAndStart(initialPosition: AVCaptureDevice.Position) {
        currentPosition = initialPosition
        isFrontCamera = (initialPosition == .front)
        errorMessage = nil

        Task {
            let vOk = await AVCaptureDevice.requestAccess(for: .video)
            let aOk = await AVCaptureDevice.requestAccess(for: .audio)
            guard vOk && aOk else {
                errorMessage = AppStrings.t("Aktifkan izin Kamera & Mikrofon di Pengaturan", en: "Enable Camera & Microphone in Settings")
                return
            }
            let pos = currentPosition
            let sess = session
            let pOut = photoOutput
            let mOut = movieOutput
            sessionQueue.async {
                Self.configureAudioSessionForRecording()
                sess.automaticallyConfiguresApplicationAudioSession = false
                sess.beginConfiguration()
                if sess.canSetSessionPreset(.hd1280x720) {
                    sess.sessionPreset = .hd1280x720
                } else {
                    sess.sessionPreset = .high
                }
                for input in sess.inputs { sess.removeInput(input) }

                if let cam = Self.bestCameraDevice(for: pos),
                   let vInput = try? AVCaptureDeviceInput(device: cam),
                   sess.canAddInput(vInput) {
                    sess.addInput(vInput)
                }
                if let mic = AVCaptureDevice.default(for: .audio),
                   let aInput = try? AVCaptureDeviceInput(device: mic),
                   sess.canAddInput(aInput) {
                    sess.addInput(aInput)
                }
                if !sess.outputs.contains(pOut), sess.canAddOutput(pOut) {
                    sess.addOutput(pOut)
                }
                if !sess.outputs.contains(mOut), sess.canAddOutput(mOut) {
                    mOut.maxRecordedDuration = CMTime(seconds: 60, preferredTimescale: 600)
                    mOut.movieFragmentInterval = .invalid
                    sess.addOutput(mOut)
                }
                sess.commitConfiguration()
                if !sess.isRunning { sess.startRunning() }
                Task { @MainActor in
                    self.isSessionReady = true
                }
            }
        }
    }

    func flipCamera() {
        guard !isRecording else { return }
        let nextPos: AVCaptureDevice.Position = (currentPosition == .front) ? .back : .front
        currentPosition = nextPos
        isFrontCamera = (nextPos == .front)
        if isFrontCamera { flashEnabled = false }

        let sess = session
        sessionQueue.async {
            sess.beginConfiguration()
            for input in sess.inputs {
                if let devIn = input as? AVCaptureDeviceInput, devIn.device.hasMediaType(.video) {
                    sess.removeInput(devIn)
                }
            }
            if let cam = Self.bestCameraDevice(for: nextPos),
               let vInput = try? AVCaptureDeviceInput(device: cam),
               sess.canAddInput(vInput) {
                sess.addInput(vInput)
            }
            sess.commitConfiguration()
        }
    }

    func toggleFlash() {
        guard !isFrontCamera else { return }
        flashEnabled.toggle()
    }

    func capturePhoto() {
        let wantFlash = !isFrontCamera && flashEnabled
        let pOut = photoOutput
        sessionQueue.async {
            let settings = AVCapturePhotoSettings()
            if wantFlash && pOut.supportedFlashModes.contains(.on) {
                settings.flashMode = .on
            }
            if let conn = pOut.connection(with: .video), conn.isVideoRotationAngleSupported(90) {
                conn.videoRotationAngle = 90
            }
            pOut.capturePhoto(with: settings, delegate: self)
        }
    }

    func startVideoRecording(isVideoNote: Bool) {
        guard !isRecording else { return }
        errorMessage = nil
        recordingIsVideoNote = isVideoNote
        let pos = currentPosition
        let wantTorch = !isFrontCamera && flashEnabled
        let mOut = movieOutput
        let sess = session

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("raw_\(UUID().uuidString.lowercased()).mov")
        try? FileManager.default.removeItem(at: url)

        elapsed = 0
        isRecording = true

        sessionQueue.async {
            Self.configureAudioSessionForRecording()
            if !sess.isRunning { sess.startRunning() }

            if wantTorch,
               let dev = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
               dev.hasTorch {
                try? dev.lockForConfiguration()
                dev.torchMode = .on
                dev.unlockForConfiguration()
            }

            if let conn = mOut.connection(with: .video) {
                if conn.isVideoRotationAngleSupported(90) {
                    conn.videoRotationAngle = 90
                }
                if conn.isVideoMirroringSupported {
                    conn.automaticallyAdjustsVideoMirroring = false
                    conn.isVideoMirrored = (pos == .front)
                }
            }

            guard !mOut.isRecording else { return }
            mOut.startRecording(to: url, recordingDelegate: self)
        }

        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isRecording else { return }
                self.elapsed += 0.1
                if self.elapsed >= 60.0 {
                    self.stopVideoRecording()
                }
            }
        }
    }

    func stopVideoRecording() {
        let recordedSoFar = elapsed
        timer?.invalidate()
        timer = nil
        isRecording = false
        let mOut = movieOutput
        let stopWork: @Sendable () -> Void = {
            Self.turnOffTorch()
            if mOut.isRecording {
                mOut.stopRecording()
            }
        }
        // Ensure at least ~0.55s of video frames are flushed so AVFoundation never produces an empty 0-frame file
        if recordedSoFar < 0.55 {
            sessionQueue.asyncAfter(deadline: .now() + (0.55 - recordedSoFar), execute: stopWork)
        } else {
            sessionQueue.async(execute: stopWork)
        }
    }

    func discardVideoNote() {
        recordedVideoNoteURL = nil
        recordedVideoNoteDuration = 0
        elapsed = 0
        errorMessage = nil
        let sess = session
        sessionQueue.async {
            Self.configureAudioSessionForRecording()
            if !sess.isRunning { sess.startRunning() }
        }
    }

    func stopSession() {
        timer?.invalidate()
        timer = nil
        isRecording = false
        let sess = session
        let mOut = movieOutput
        sessionQueue.async {
            Self.turnOffTorch()
            if mOut.isRecording { mOut.stopRecording() }
            if sess.isRunning { sess.stopRunning() }
        }
    }

    private nonisolated static func bestCameraDevice(for position: AVCaptureDevice.Position) -> AVCaptureDevice? {
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .builtInTrueDepthCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInTripleCamera],
            mediaType: .video,
            position: position
        )
        return discovery.devices.first
            ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position)
            ?? AVCaptureDevice.default(for: .video)
    }

    private nonisolated static func configureAudioSessionForRecording() {
        let audio = AVAudioSession.sharedInstance()
        do {
            try audio.setCategory(.playAndRecord, mode: .videoRecording, options: [.defaultToSpeaker])
            try audio.setActive(true)
        } catch {
            try? audio.setCategory(.playAndRecord, options: [.defaultToSpeaker])
            try? audio.setActive(true)
        }
    }

    private nonisolated static func turnOffTorch() {
        if let dev = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
           dev.hasTorch, dev.torchMode != .off {
            try? dev.lockForConfiguration()
            dev.torchMode = .off
            dev.unlockForConfiguration()
        }
    }

    nonisolated func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        guard let data = photo.fileDataRepresentation(), let img = UIImage(data: data) else { return }
        Task { @MainActor in
            self.capturedPhoto = img
        }
    }

    nonisolated func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        Task { @MainActor in
            self.isRecording = false
            self.timer?.invalidate()
            self.timer = nil

            let nsErr = error as NSError?
            // Ignore benign max-duration-reached error code if file exists!
            let recordedSuccessfully = (error == nil) || (nsErr?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool == true)
            guard recordedSuccessfully else {
                self.errorMessage = AppStrings.t(
                    "Gagal merekam: \(error?.localizedDescription ?? "coba lagi")",
                    en: "Recording failed: \(error?.localizedDescription ?? "try again")"
                )
                return
            }

            self.isProcessingRecording = true
            defer { self.isProcessingRecording = false }

            let asset = AVURLAsset(url: outputFileURL)
            let cm = (try? await asset.load(.duration)) ?? .zero
            let dur = CMTimeGetSeconds(cm)
            let safeDur = dur.isFinite ? max(1.0, dur) : max(1.0, self.elapsed)

            if self.recordingIsVideoNote {
                // Hardware VideoToolbox 480x480 H.264 High Profile @ 950kbps + AAC 64kbps mono + fast-start moov!
                let mp4URL = FileManager.default.temporaryDirectory
                    .appendingPathComponent("vnote_\(UUID().uuidString.lowercased()).mp4")
                try? FileManager.default.removeItem(at: mp4URL)
                if let compressed = await MediaCompressionEngine.compressVideo(
                    at: outputFileURL,
                    quality: .videoNote480
                ) {
                    try? compressed.mp4Data.write(to: mp4URL, options: [.atomic])
                    self.recordedVideoNoteURL = mp4URL
                    self.recordedVideoNoteDuration = compressed.duration
                } else {
                    let finalURL = await Self.exportAssetToMP4(asset: asset, preset: AVAssetExportPreset640x480, outputURL: mp4URL) ?? outputFileURL
                    self.recordedVideoNoteURL = finalURL
                    self.recordedVideoNoteDuration = safeDur
                }
            } else {
                // Pass directly to VideoPreSendEditorView for single-pass SD/HD hardware compression (zero double-encode!)
                self.capturedVideoURL = outputFileURL
                self.capturedVideoDuration = safeDur
            }
        }
    }

    private static func exportAssetToMP4(asset: AVAsset, preset: String, outputURL: URL) async -> URL? {
        guard let exporter = AVAssetExportSession(asset: asset, presetName: preset)
            ?? AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetMediumQuality) else {
            return nil
        }
        exporter.shouldOptimizeForNetworkUse = true
        if #available(iOS 18.0, *) {
            do {
                try await exporter.export(to: outputURL, as: .mp4)
                return outputURL
            } catch {
                return nil
            }
        } else {
            exporter.outputURL = outputURL
            exporter.outputFileType = .mp4
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                exporter.exportAsynchronously {
                    cont.resume()
                }
            }
            return exporter.status == .completed ? outputURL : nil
        }
    }
}

private struct UnifiedCameraPreviewLayer: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewView {
        let v = PreviewView()
        v.previewLayer.session = session
        v.previewLayer.videoGravity = .resizeAspectFill
        return v
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {
        if uiView.previewLayer.session !== session {
            uiView.previewLayer.session = session
        }
    }

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}
