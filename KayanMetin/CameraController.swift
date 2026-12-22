import AVFoundation
import UIKit

protocol CameraControllerDelegate: AnyObject {
    func cameraDidStartRecording()
    func cameraDidFinishRecording(url: URL?, error: Error?)
    func cameraDidFail(message: String)
}

final class CameraController: NSObject {
    let session = AVCaptureSession()
    weak var delegate: CameraControllerDelegate?

    private let sessionQueue = DispatchQueue(label: "kayanmetin.camera.session")
    private let movieOutput = AVCaptureMovieFileOutput()
    private var videoInput: AVCaptureDeviceInput?
    private var audioInput: AVCaptureDeviceInput?
    private weak var previewLayer: AVCaptureVideoPreviewLayer?
    private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
    private var previewRotationObservation: NSKeyValueObservation?
    /// Sadece oturum kuyruğunda okunur ve yazılır.
    private var appliedMicrophone: MicrophoneChoice?

    /// Bluetooth kulaklık mikrofonuna (HFP) izin veren seçenek. Xcode 16'da adı `allowBluetooth`,
    /// Xcode 26'da `allowBluetoothHFP`; ikisinin değeri de 0x4. Değer doğrudan yazıldı ki iki sürümde de derlensin.
    private static let allowBluetoothHFPOption = AVAudioSession.CategoryOptions(rawValue: 0x4)

    var isRecording: Bool {
        return movieOutput.isRecording
    }

    static func requestPermissions(completion: @escaping (_ video: Bool, _ audio: Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .video) { videoGranted in
            AVCaptureDevice.requestAccess(for: .audio) { audioGranted in
                DispatchQueue.main.async {
                    completion(videoGranted, audioGranted)
                }
            }
        }
    }

    static func microphoneDescription(choice: MicrophoneChoice) -> String {
        let audioSession = AVAudioSession.sharedInstance()
        guard let input = audioSession.currentRoute.inputs.first else {
            return "Mikrofon bekleniyor"
        }
        var text: String
        switch input.portType {
        case .builtInMic:
            text = "iPhone mikrofonu"
            if choice == .airpods {
                text += " (AirPods bağlı değil)"
            }
        case .bluetoothHFP:
            text = "\(input.portName) (Bluetooth)"
        case .headsetMic:
            text = "\(input.portName) (kablolu)"
        case .usbAudio, .lineIn:
            text = "\(input.portName) (harici)"
        default:
            text = input.portName
        }
        let rate = audioSession.sampleRate
        if rate > 0 {
            let khz = ((rate / 1000) * 10).rounded() / 10
            if khz == khz.rounded() {
                text += " · \(Int(khz)) kHz"
            } else {
                text += " · \(khz) kHz"
            }
        }
        return text
    }

    /// Şu an ses bir Bluetooth kulaklığın (ör. AirPods) mikrofonundan mı geliyor?
    static func isBluetoothInputActive() -> Bool {
        return AVAudioSession.sharedInstance().currentRoute.inputs.first?.portType == .bluetoothHFP
    }

    /// AirPods seçiliyken bağlı bir Bluetooth kulaklık varsa onun mikrofonunu seçer.
    /// Yoksa seçimi iOS'a bırakır (iPhone mikrofonu ya da takılı kablolu mikrofon).
    /// Kayıt sırasında çağrılmaz.
    static func selectPreferredMicrophone(_ choice: MicrophoneChoice) {
        guard choice == .airpods else { return }
        let audioSession = AVAudioSession.sharedInstance()
        guard audioSession.category == .playAndRecord else { return }
        if let bluetooth = audioSession.availableInputs?.first(where: { $0.portType == .bluetoothHFP }) {
            if audioSession.currentRoute.inputs.first?.uid != bluetooth.uid {
                try? audioSession.setPreferredInput(bluetooth)
            }
        } else if audioSession.preferredInput != nil {
            try? audioSession.setPreferredInput(nil)
        }
    }

    // MARK: Ana iş parçacığında çağrılır

    func attachPreview(_ layer: AVCaptureVideoPreviewLayer) {
        previewLayer = layer
        layer.videoGravity = .resizeAspectFill
        layer.session = session
    }

    func configure(frontCamera: Bool, quality: VideoQuality, microphone: MicrophoneChoice, completion: @escaping (_ appliedQuality: String) -> Void) {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            let label = self.configureSession(frontCamera: frontCamera, quality: quality, microphone: microphone)
            DispatchQueue.main.async {
                self.updateRotationCoordinator()
                completion(label)
            }
        }
    }

    func startRunning() {
        sessionQueue.async { [weak self] in
            guard let self = self, !self.session.isRunning else { return }
            if self.appliedMicrophone == .airpods {
                try? AVAudioSession.sharedInstance().setActive(true)
                CameraController.selectPreferredMicrophone(.airpods)
            }
            self.session.startRunning()
        }
    }

    func startRecording(mirrorFrontCamera: Bool) {
        let captureAngle = rotationCoordinator?.videoRotationAngleForHorizonLevelCapture
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            guard !self.movieOutput.isRecording else { return }
            guard let connection = self.movieOutput.connection(with: .video) else {
                self.report("Kamera henüz hazır değil, birkaç saniye sonra tekrar dene.")
                DispatchQueue.main.async {
                    self.delegate?.cameraDidFinishRecording(url: nil, error: nil)
                }
                return
            }
            if let angle = captureAngle, connection.isVideoRotationAngleSupported(angle) {
                connection.videoRotationAngle = angle
            }
            if connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                let isFront = self.videoInput?.device.position == .front
                connection.isVideoMirrored = isFront && mirrorFrontCamera
            }
            let fileURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("kayit-\(UUID().uuidString)")
                .appendingPathExtension("mov")
            self.movieOutput.startRecording(to: fileURL, recordingDelegate: self)
        }
    }

    func stopRecording() {
        sessionQueue.async { [weak self] in
            guard let self = self, self.movieOutput.isRecording else { return }
            self.movieOutput.stopRecording()
        }
    }

    func currentAudioLevel() -> Float? {
        guard let connection = movieOutput.connection(with: .audio),
              let channel = connection.audioChannels.first else {
            return nil
        }
        return channel.averagePowerLevel
    }

    func updateRotationCoordinator() {
        guard let device = videoInput?.device, let layer = previewLayer else { return }
        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: layer)
        rotationCoordinator = coordinator
        applyPreviewRotation(coordinator.videoRotationAngleForHorizonLevelPreview)
        previewRotationObservation = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.new]) { [weak self] _, change in
            guard let angle = change.newValue else { return }
            DispatchQueue.main.async {
                self?.applyPreviewRotation(angle)
            }
        }
    }

    private func applyPreviewRotation(_ angle: CGFloat) {
        guard let connection = previewLayer?.connection else { return }
        if connection.isVideoRotationAngleSupported(angle) {
            connection.videoRotationAngle = angle
        }
    }

    // MARK: Oturum kuyruğunda çalışır

    /// AirPods seçiliyken ses oturumunu uygulama kendisi kurar ve Bluetooth (HFP) mikrofonu açar.
    /// Kamera oturumu kendi başına Bluetooth mikrofon kullanmaz, bu yüzden bu ayar gerekir.
    /// iPhone mikrofonu seçiliyken ses oturumunu kamera oturumu kurar (Kamera uygulamasına en yakın ayar).
    private func applyAudioSessionSettings(for microphone: MicrophoneChoice) {
        let audioSession = AVAudioSession.sharedInstance()
        session.usesApplicationAudioSession = true
        switch microphone {
        case .airpods:
            session.automaticallyConfiguresApplicationAudioSession = false
            do {
                try audioSession.setCategory(.playAndRecord, mode: .default, options: [CameraController.allowBluetoothHFPOption, .defaultToSpeaker])
                try audioSession.setActive(true)
            } catch {
                report("Ses ayarlanamadı: \(error.localizedDescription)")
            }
            CameraController.selectPreferredMicrophone(.airpods)
        case .iphone:
            try? audioSession.setPreferredInput(nil)
            try? audioSession.setCategory(.playAndRecord, mode: .videoRecording, options: [.defaultToSpeaker])
            session.automaticallyConfiguresApplicationAudioSession = true
        }
    }

    private func configureSession(frontCamera: Bool, quality: VideoQuality, microphone: MicrophoneChoice) -> String {
        if appliedMicrophone != microphone {
            // Mikrofon türü değişince oturum durdurulur ve ses girişi yeniden eklenir.
            if session.isRunning {
                session.stopRunning()
            }
            if let oldAudioInput = audioInput {
                session.beginConfiguration()
                session.removeInput(oldAudioInput)
                session.commitConfiguration()
                audioInput = nil
            }
            applyAudioSessionSettings(for: microphone)
            appliedMicrophone = microphone
        }

        session.beginConfiguration()
        defer { session.commitConfiguration() }

        if session.canSetSessionPreset(.inputPriority) {
            session.sessionPreset = .inputPriority
        }

        let position: AVCaptureDevice.Position = frontCamera ? .front : .back
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position) else {
            report("Kamera bulunamadı.")
            return ""
        }

        if videoInput?.device != device {
            do {
                let newInput = try AVCaptureDeviceInput(device: device)
                let oldInput = videoInput
                if let oldInput = oldInput {
                    session.removeInput(oldInput)
                }
                if session.canAddInput(newInput) {
                    session.addInput(newInput)
                    videoInput = newInput
                } else {
                    if let oldInput = oldInput, session.canAddInput(oldInput) {
                        session.addInput(oldInput)
                    }
                    report("Kamera açılamadı.")
                    return ""
                }
            } catch {
                report("Kamera açılamadı: \(error.localizedDescription)")
                return ""
            }
        }

        let label = applyFormat(device: device, quality: quality)

        if audioInput == nil, let microphone = AVCaptureDevice.default(for: .audio) {
            if let input = try? AVCaptureDeviceInput(device: microphone), session.canAddInput(input) {
                session.addInput(input)
                audioInput = input
            }
        }

        if !session.outputs.contains(movieOutput) {
            if session.canAddOutput(movieOutput) {
                session.addOutput(movieOutput)
            } else {
                report("Kayıt hazırlanamadı.")
                return label
            }
        }

        if let connection = movieOutput.connection(with: .video) {
            if connection.isVideoStabilizationSupported {
                connection.preferredVideoStabilizationMode = .auto
            }
            if movieOutput.availableVideoCodecTypes.contains(.hevc) {
                movieOutput.setOutputSettings([AVVideoCodecKey: AVVideoCodecType.hevc], for: connection)
            }
        }
        return label
    }

    private func applyFormat(device: AVCaptureDevice, quality: VideoQuality) -> String {
        var order: [VideoQuality] = [quality]
        for candidate in VideoQuality.allCases where candidate != quality {
            order.append(candidate)
        }
        for candidate in order {
            guard let format = bestFormat(for: device, quality: candidate) else { continue }
            do {
                try device.lockForConfiguration()
                device.activeFormat = format
                let frameDuration = CMTime(value: 1, timescale: CMTimeScale(candidate.fps))
                device.activeVideoMinFrameDuration = frameDuration
                device.activeVideoMaxFrameDuration = frameDuration
                if device.isFocusModeSupported(.continuousAutoFocus) {
                    device.focusMode = .continuousAutoFocus
                }
                if device.isExposureModeSupported(.continuousAutoExposure) {
                    device.exposureMode = .continuousAutoExposure
                }
                device.unlockForConfiguration()
                return candidate.shortTitle
            } catch {
                continue
            }
        }
        return ""
    }

    private func bestFormat(for device: AVCaptureDevice, quality: VideoQuality) -> AVCaptureDevice.Format? {
        let matches = device.formats.filter { format in
            let dimensions = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
            guard dimensions.width == quality.width && dimensions.height == quality.height else {
                return false
            }
            return format.videoSupportedFrameRateRanges.contains { range in
                range.minFrameRate <= quality.fps && range.maxFrameRate >= quality.fps
            }
        }
        return matches.max { first, second in
            formatScore(first) < formatScore(second)
        }
    }

    private func formatScore(_ format: AVCaptureDevice.Format) -> Int {
        var score = 0
        let subtype = CMFormatDescriptionGetMediaSubType(format.formatDescription)
        if subtype == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange {
            score += 2
        }
        if !format.isVideoBinned {
            score += 1
        }
        return score
    }

    private func report(_ message: String) {
        DispatchQueue.main.async { [weak self] in
            self?.delegate?.cameraDidFail(message: message)
        }
    }
}

extension CameraController: AVCaptureFileOutputRecordingDelegate {
    func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, from connections: [AVCaptureConnection]) {
        DispatchQueue.main.async { [weak self] in
            self?.delegate?.cameraDidStartRecording()
        }
    }

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        var finishedSuccessfully = true
        if let nsError = error as NSError? {
            finishedSuccessfully = (nsError.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool) ?? false
        }
        let fileExists = FileManager.default.fileExists(atPath: outputFileURL.path)
        let resultURL: URL? = (finishedSuccessfully && fileExists) ? outputFileURL : nil
        let resultError: Error? = finishedSuccessfully ? nil : error
        DispatchQueue.main.async { [weak self] in
            self?.delegate?.cameraDidFinishRecording(url: resultURL, error: resultError)
        }
    }
}
