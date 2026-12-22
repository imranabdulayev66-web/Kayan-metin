import UIKit
import AVFoundation
import Combine
import SwiftUI

final class RecorderViewController: UIViewController {
    private let settings = AppSettings.shared
    private let camera = CameraController()

    private let previewView = CameraPreviewView()
    private let teleprompter = TeleprompterView()
    private let recordButton = RecordButton()
    private let scriptButton = UIButton(type: .system)
    private let settingsButton = UIButton(type: .system)
    private let flipButton = UIButton(type: .system)
    private let timerLabel = UILabel()
    private let recordingDot = UIView()
    private let infoLabel = UILabel()
    private let levelMeter = LevelMeterView()
    private let countdownLabel = UILabel()
    private let toastLabel = PaddingLabel()
    private let messageLabel = UILabel()
    private let processingIndicator = UIActivityIndicatorView(style: .large)

    private var cancellables = Set<AnyCancellable>()
    private var cameraAllowed = false
    private var appliedQuality: VideoQuality?
    private var appliedFrontCamera: Bool?
    private var appliedMicrophone: MicrophoneChoice?
    private var recordingUsesBluetooth = false
    private var isProcessing = false
    private var qualityText = ""
    private var isRecording = false
    private var isStartingRecording = false
    private var recordingStartDate: Date?
    private var uiTimer: Timer?
    private var countdownTimer: Timer?
    private var countdownRemaining = 0
    private var tickCount = 0
    private var toastWork: DispatchWorkItem?
    private var panelArea = CGRect.zero
    private var panelGestureStartFrame = CGRect.zero
    private var isAdjustingPanel = false
    private var pinchStartFontSize: Double = 27

    private let idleDotColor = UIColor(white: 0.55, alpha: 1)
    private let recordingDotColor = UIColor(red: 0.89, green: 0.29, blue: 0.29, alpha: 1)

    override var prefersStatusBarHidden: Bool {
        return true
    }

    override var prefersHomeIndicatorAutoHidden: Bool {
        return true
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        camera.delegate = self
        setupViews()
        applySettings()

        settings.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.applySettings()
            }
            .store(in: &cancellables)

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(audioRouteChanged), name: AVAudioSession.routeChangeNotification, object: nil)
        center.addObserver(self, selector: #selector(appDidEnterBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
        center.addObserver(self, selector: #selector(appDidBecomeActive), name: UIApplication.didBecomeActiveNotification, object: nil)

        CameraController.requestPermissions { [weak self] videoGranted, audioGranted in
            guard let self = self else { return }
            guard videoGranted else {
                self.showMessage("Kameraya izin verilmedi.\nAyarlar > Kayan Metin bölümünden Kamera iznini aç.")
                return
            }
            if !audioGranted {
                self.showToast("Mikrofona izin verilmedi, video sessiz kaydedilecek.")
            }
            self.cameraAllowed = true
            self.camera.attachPreview(self.previewView.previewLayer)
            self.reconfigureCameraIfNeeded(force: true)
        }

        uiTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        UIApplication.shared.isIdleTimerDisabled = true
    }

    // MARK: Görünüm

    private func setupViews() {
        view.addSubview(previewView)
        view.addSubview(teleprompter)

        teleprompter.onMove = { [weak self] state, translation in
            self?.handlePanelMove(state, translation)
        }
        teleprompter.onResize = { [weak self] state, translation in
            self?.handlePanelResize(state, translation)
        }
        teleprompter.onPinch = { [weak self] state, scale in
            self?.handlePinch(state, scale)
        }
        teleprompter.onDoubleTap = { [weak self] in
            self?.openSettings()
        }
        teleprompter.onSpeedStep = { [weak self] delta in
            self?.changeSpeed(by: delta)
        }

        recordingDot.backgroundColor = idleDotColor
        recordingDot.layer.cornerRadius = 4
        view.addSubview(recordingDot)

        timerLabel.text = "00:00"
        timerLabel.textColor = .white
        timerLabel.font = .monospacedDigitSystemFont(ofSize: 15, weight: .semibold)
        addShadow(to: timerLabel)
        view.addSubview(timerLabel)

        infoLabel.textColor = .white
        infoLabel.font = .systemFont(ofSize: 12, weight: .medium)
        infoLabel.textAlignment = .center
        infoLabel.adjustsFontSizeToFitWidth = true
        infoLabel.minimumScaleFactor = 0.7
        addShadow(to: infoLabel)
        view.addSubview(infoLabel)

        view.addSubview(levelMeter)

        configureRoundButton(scriptButton, symbol: "text.alignleft", label: "Metni düzenle")
        configureRoundButton(settingsButton, symbol: "gearshape", label: "Ayarlar")
        configureRoundButton(flipButton, symbol: "arrow.triangle.2.circlepath.camera", label: "Kamerayı çevir")
        scriptButton.addTarget(self, action: #selector(openSettings), for: .touchUpInside)
        settingsButton.addTarget(self, action: #selector(openSettings), for: .touchUpInside)
        flipButton.addTarget(self, action: #selector(flipCamera), for: .touchUpInside)
        view.addSubview(scriptButton)
        view.addSubview(settingsButton)
        view.addSubview(flipButton)

        recordButton.addTarget(self, action: #selector(recordTapped), for: .touchUpInside)
        view.addSubview(recordButton)

        countdownLabel.font = .systemFont(ofSize: 120, weight: .bold)
        countdownLabel.textColor = .white
        countdownLabel.textAlignment = .center
        countdownLabel.isHidden = true
        addShadow(to: countdownLabel)
        view.addSubview(countdownLabel)

        toastLabel.font = .systemFont(ofSize: 14, weight: .medium)
        toastLabel.textColor = .white
        toastLabel.backgroundColor = UIColor.black.withAlphaComponent(0.75)
        toastLabel.textAlignment = .center
        toastLabel.numberOfLines = 2
        toastLabel.layer.cornerRadius = 12
        toastLabel.clipsToBounds = true
        toastLabel.isHidden = true
        view.addSubview(toastLabel)

        messageLabel.font = .systemFont(ofSize: 17, weight: .medium)
        messageLabel.textColor = .white
        messageLabel.textAlignment = .center
        messageLabel.numberOfLines = 0
        messageLabel.isHidden = true
        view.addSubview(messageLabel)

        processingIndicator.color = .white
        processingIndicator.hidesWhenStopped = true
        view.addSubview(processingIndicator)
    }

    private func configureRoundButton(_ button: UIButton, symbol: String, label: String) {
        var config = UIButton.Configuration.plain()
        config.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 19, weight: .semibold))
        config.baseForegroundColor = .white
        config.background.backgroundColor = UIColor.black.withAlphaComponent(0.4)
        config.background.cornerRadius = 24
        button.configuration = config
        button.accessibilityLabel = label
    }

    private func addShadow(to label: UILabel) {
        label.layer.shadowColor = UIColor.black.cgColor
        label.layer.shadowOpacity = 0.6
        label.layer.shadowRadius = 3
        label.layer.shadowOffset = CGSize(width: 0, height: 1)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let bounds = view.bounds
        let safe = view.safeAreaInsets
        let isLandscape = bounds.width > bounds.height

        previewView.frame = bounds

        let recordSize: CGFloat = 74
        let bottomMargin = max(safe.bottom, 16)
        let controlsCenterY = bounds.height - bottomMargin - recordSize / 2 - 6
        recordButton.frame = CGRect(x: bounds.midX - recordSize / 2,
                                    y: controlsCenterY - recordSize / 2,
                                    width: recordSize,
                                    height: recordSize)

        let small: CGFloat = 48
        scriptButton.frame = CGRect(x: bounds.midX - 156 - small / 2, y: controlsCenterY - small / 2, width: small, height: small)
        settingsButton.frame = CGRect(x: bounds.midX - 98 - small / 2, y: controlsCenterY - small / 2, width: small, height: small)
        flipButton.frame = CGRect(x: bounds.midX + 98 - small / 2, y: controlsCenterY - small / 2, width: small, height: small)

        let topY = max(safe.top, 10) + 2
        let rightEdge = bounds.width - max(safe.right, 12)
        recordingDot.frame = CGRect(x: bounds.midX - 36, y: topY + 7, width: 8, height: 8)
        timerLabel.frame = CGRect(x: bounds.midX - 22, y: topY, width: 70, height: 22)
        let meterX = bounds.midX + 60
        levelMeter.frame = CGRect(x: meterX, y: topY + 7, width: max(30, min(110, rightEdge - meterX)), height: 8)

        let infoY = recordButton.frame.minY - 28
        infoLabel.frame = CGRect(x: 16, y: infoY, width: bounds.width - 32, height: 20)

        let sideLeft = max(safe.left, 8)
        let sideRight = max(safe.right, 8)
        let availableWidth = max(200, bounds.width - sideLeft - sideRight)
        let minPanelY = topY + 30
        let maxPanelBottom = max(minPanelY + 110, infoY - 8)
        panelArea = CGRect(x: sideLeft, y: minPanelY, width: availableWidth, height: maxPanelBottom - minPanelY)
        if !isAdjustingPanel {
            teleprompter.frame = currentPanelFrame(bounds: bounds, isLandscape: isLandscape)
        }

        countdownLabel.frame = CGRect(x: bounds.midX - 100, y: bounds.midY - 80, width: 200, height: 160)

        let toastWidth = min(bounds.width - 40, 520)
        toastLabel.frame = CGRect(x: bounds.midX - toastWidth / 2, y: infoY - 64, width: toastWidth, height: 56)

        messageLabel.frame = bounds.insetBy(dx: 32, dy: bounds.height * 0.3)
        processingIndicator.center = CGPoint(x: bounds.midX, y: bounds.midY)
    }

    // MARK: Ayarlar

    private func applySettings() {
        let trimmed = settings.script.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = trimmed.isEmpty ? "Metin yok. Panele iki kez dokun ve metnini yapıştır." : settings.script
        teleprompter.apply(text: text,
                           fontSize: CGFloat(settings.fontSize),
                           color: settings.textColor.color,
                           backgroundAlpha: CGFloat(settings.backgroundOpacityPercent / 100))
        teleprompter.speed = CGFloat(settings.speed) * 10
        teleprompter.speedLevel = Int(settings.speed)
        view.setNeedsLayout()
        reconfigureCameraIfNeeded()
    }

    private func reconfigureCameraIfNeeded(force: Bool = false) {
        guard cameraAllowed, !isRecording, !isStartingRecording else { return }
        let quality = settings.quality
        let front = settings.useFrontCamera
        let microphone = settings.microphone
        if !force && quality == appliedQuality && front == appliedFrontCamera && microphone == appliedMicrophone {
            return
        }
        appliedQuality = quality
        appliedFrontCamera = front
        appliedMicrophone = microphone
        camera.configure(frontCamera: front, quality: quality, microphone: microphone) { [weak self] label in
            guard let self = self else { return }
            self.qualityText = label
            self.camera.startRunning()
            self.updateInfoLabel()
        }
    }

    @objc private func openSettings() {
        guard !isRecording, !isStartingRecording, !isProcessing, countdownTimer == nil else { return }
        let settingsView = SettingsView(
            settings: settings,
            microphoneText: {
                CameraController.microphoneDescription(choice: AppSettings.shared.microphone)
            },
            onResetScroll: { [weak self] in
                self?.teleprompter.resetToStart()
            },
            onDone: { [weak self] in
                self?.dismiss(animated: true)
            }
        )
        let host = UIHostingController(rootView: settingsView)
        host.modalPresentationStyle = .pageSheet
        if let sheet = host.sheetPresentationController {
            sheet.detents = [.large()]
            sheet.prefersGrabberVisible = true
        }
        present(host, animated: true)
    }

    @objc private func flipCamera() {
        guard !isRecording, !isStartingRecording, !isProcessing, countdownTimer == nil else { return }
        settings.useFrontCamera.toggle()
    }

    // MARK: Panelin yeri ve boyutu

    private func defaultPanelFrame(bounds: CGRect, isLandscape: Bool) -> CGRect {
        let area = panelArea
        let panelWidth = isLandscape ? min(area.width - 24, 760) : area.width
        let panelX = area.minX + (area.width - panelWidth) / 2
        let panelHeight = (bounds.height * CGFloat(settings.panelHeightPercent / 100)).rounded()
        let panelY: CGFloat
        switch settings.panelPosition {
        case .top:
            panelY = area.minY
        case .middle:
            panelY = (bounds.height - panelHeight) / 2
        case .bottom:
            panelY = area.maxY - panelHeight
        }
        return CGRect(x: panelX, y: panelY, width: panelWidth, height: panelHeight)
    }

    private func currentPanelFrame(bounds: CGRect, isLandscape: Bool) -> CGRect {
        var frame = defaultPanelFrame(bounds: bounds, isLandscape: isLandscape)
        if let saved = settings.panelFrame(landscape: isLandscape) {
            frame = CGRect(x: saved.minX * bounds.width,
                           y: saved.minY * bounds.height,
                           width: saved.width * bounds.width,
                           height: saved.height * bounds.height)
        }
        return clampPanelFrame(frame, in: panelArea)
    }

    /// Paneli izin verilen alanın içinde ve en küçük boyuttan büyük tutar.
    private func clampPanelFrame(_ frame: CGRect, in area: CGRect) -> CGRect {
        let minWidth = min(area.width, 180)
        let minHeight = min(area.height, 110)
        var result = frame
        result.size.width = min(max(result.width, minWidth), area.width)
        result.size.height = min(max(result.height, minHeight), area.height)
        result.origin.x = min(max(result.minX, area.minX), area.maxX - result.width)
        result.origin.y = min(max(result.minY, area.minY), area.maxY - result.height)
        return CGRect(x: result.minX.rounded(), y: result.minY.rounded(),
                      width: result.width.rounded(), height: result.height.rounded())
    }

    private func handlePanelMove(_ state: UIGestureRecognizer.State, _ translation: CGPoint) {
        switch state {
        case .began:
            isAdjustingPanel = true
            panelGestureStartFrame = teleprompter.frame
        case .changed:
            let moved = panelGestureStartFrame.offsetBy(dx: translation.x, dy: translation.y)
            teleprompter.frame = clampPanelFrame(moved, in: panelArea)
        default:
            isAdjustingPanel = false
            savePanelFrame()
        }
    }

    private func handlePanelResize(_ state: UIGestureRecognizer.State, _ translation: CGPoint) {
        switch state {
        case .began:
            isAdjustingPanel = true
            panelGestureStartFrame = teleprompter.frame
        case .changed:
            let area = panelArea
            let start = panelGestureStartFrame
            let maxWidth = area.maxX - start.minX
            let maxHeight = area.maxY - start.minY
            let width = min(max(start.width + translation.x, min(180, maxWidth)), maxWidth)
            let height = min(max(start.height + translation.y, min(110, maxHeight)), maxHeight)
            teleprompter.frame = CGRect(x: start.minX, y: start.minY, width: width.rounded(), height: height.rounded())
        default:
            isAdjustingPanel = false
            savePanelFrame()
        }
    }

    private func savePanelFrame() {
        let bounds = view.bounds
        guard bounds.width > 0, bounds.height > 0 else { return }
        let frame = teleprompter.frame
        let fraction = CGRect(x: frame.minX / bounds.width,
                              y: frame.minY / bounds.height,
                              width: frame.width / bounds.width,
                              height: frame.height / bounds.height)
        settings.setPanelFrame(fraction, landscape: bounds.width > bounds.height)
    }

    private func handlePinch(_ state: UIGestureRecognizer.State, _ scale: CGFloat) {
        switch state {
        case .began:
            pinchStartFontSize = settings.fontSize
        case .changed:
            let newSize = min(max((pinchStartFontSize * Double(scale)).rounded(), 18), 60)
            if newSize != settings.fontSize {
                settings.fontSize = newSize
            }
        default:
            break
        }
    }

    private func changeSpeed(by delta: Int) {
        let newValue = min(max(settings.speed + Double(delta), 1), 10)
        if newValue != settings.speed {
            settings.speed = newValue
        }
    }

    // MARK: Kayıt

    @objc private func recordTapped() {
        if isRecording {
            camera.stopRecording()
            return
        }
        if countdownTimer != nil {
            cancelCountdown()
            return
        }
        guard cameraAllowed, !isStartingRecording, !isProcessing else { return }
        if settings.microphone == .airpods && !CameraController.isBluetoothInputActive() {
            showToast("AirPods bağlı değil, ses telefondaki mikrofondan alınacak.")
        }
        setControlsHidden(true)
        let seconds = settings.countdownSeconds
        if seconds > 0 {
            startCountdown(seconds)
        } else {
            beginRecording()
        }
    }

    private func startCountdown(_ seconds: Int) {
        countdownRemaining = seconds
        countdownLabel.text = "\(seconds)"
        countdownLabel.isHidden = false
        countdownTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] timer in
            guard let self = self else {
                timer.invalidate()
                return
            }
            self.countdownRemaining -= 1
            if self.countdownRemaining <= 0 {
                timer.invalidate()
                self.countdownTimer = nil
                self.countdownLabel.isHidden = true
                self.beginRecording()
            } else {
                self.countdownLabel.text = "\(self.countdownRemaining)"
            }
        }
    }

    private func cancelCountdown() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        countdownLabel.isHidden = true
        setControlsHidden(false)
    }

    private func beginRecording() {
        isStartingRecording = true
        if settings.resetOnRecord {
            teleprompter.resetToStart()
        }
        teleprompter.isPlaying = false
        lockOrientation(true)
        camera.startRecording(mirrorFrontCamera: settings.mirrorFrontVideo)
    }

    private func setControlsHidden(_ hidden: Bool) {
        let buttons = [scriptButton, settingsButton, flipButton]
        for button in buttons {
            button.isEnabled = !hidden
        }
        UIView.animate(withDuration: 0.2) {
            for button in buttons {
                button.alpha = hidden ? 0 : 1
            }
        }
    }

    private func lockOrientation(_ lock: Bool) {
        guard let scene = view.window?.windowScene else { return }
        if lock {
            switch scene.interfaceOrientation {
            case .landscapeLeft:
                AppDelegate.orientationLock = .landscapeLeft
            case .landscapeRight:
                AppDelegate.orientationLock = .landscapeRight
            default:
                AppDelegate.orientationLock = .portrait
            }
        } else {
            AppDelegate.orientationLock = .allButUpsideDown
        }
        for window in scene.windows {
            window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        }
    }

    // MARK: Zamanlayıcı ve bilgiler

    private func tick() {
        if let start = recordingStartDate {
            let seconds = Int(Date().timeIntervalSince(start))
            timerLabel.text = String(format: "%02d:%02d", seconds / 60, seconds % 60)
        }
        if let decibels = camera.currentAudioLevel() {
            let normalized = max(0, min(1, (decibels + 60) / 60))
            levelMeter.level = CGFloat(normalized)
        } else {
            levelMeter.level = 0
        }
        tickCount += 1
        if tickCount % 10 == 0 {
            updateInfoLabel()
        }
    }

    private func updateInfoLabel() {
        let parts = [qualityText, CameraController.microphoneDescription(choice: settings.microphone)].filter { !$0.isEmpty }
        infoLabel.text = parts.joined(separator: " · ")
    }

    @objc private func audioRouteChanged() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if !self.isRecording, !self.isStartingRecording, self.appliedMicrophone == .airpods {
                CameraController.selectPreferredMicrophone(.airpods)
            }
            self.updateInfoLabel()
        }
    }

    @objc private func appDidEnterBackground() {
        if countdownTimer != nil {
            cancelCountdown()
        }
        if isRecording {
            camera.stopRecording()
        }
    }

    @objc private func appDidBecomeActive() {
        if cameraAllowed {
            camera.startRunning()
        }
        updateInfoLabel()
    }

    // MARK: Mesajlar

    private func showToast(_ text: String) {
        toastLabel.text = text
        toastLabel.isHidden = false
        toastLabel.alpha = 0
        view.bringSubviewToFront(toastLabel)
        UIView.animate(withDuration: 0.2) {
            self.toastLabel.alpha = 1
        }
        toastWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            UIView.animate(withDuration: 0.3, animations: {
                self.toastLabel.alpha = 0
            }, completion: { _ in
                self.toastLabel.isHidden = true
            })
        }
        toastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5, execute: work)
    }

    private func showMessage(_ text: String) {
        messageLabel.text = text
        messageLabel.isHidden = false
        view.bringSubviewToFront(messageLabel)
        view.setNeedsLayout()
    }

    // MARK: Kayıt sonrası

    private func setProcessing(_ processing: Bool) {
        isProcessing = processing
        recordButton.isEnabled = !processing
        if processing {
            view.bringSubviewToFront(processingIndicator)
            processingIndicator.startAnimating()
        } else {
            processingIndicator.stopAnimating()
        }
    }

    private func presentPreview(_ url: URL, note: String? = nil) {
        let preview = PreviewViewController(videoURL: url)
        preview.onFinish = { [weak self] message in
            if let note = note {
                self?.showToast("\(message). \(note)")
            } else {
                self?.showToast(message)
            }
        }
        present(preview, animated: true)
    }
}

extension RecorderViewController: CameraControllerDelegate {
    func cameraDidStartRecording() {
        isStartingRecording = false
        isRecording = true
        recordButton.isRecording = true
        recordingStartDate = Date()
        recordingUsesBluetooth = CameraController.isBluetoothInputActive()
        timerLabel.text = "00:00"
        recordingDot.backgroundColor = recordingDotColor
        if settings.autoScrollOnRecord {
            teleprompter.isPlaying = true
        }
    }

    func cameraDidFinishRecording(url: URL?, error: Error?) {
        let usedBluetooth = recordingUsesBluetooth
        recordingUsesBluetooth = false
        isStartingRecording = false
        isRecording = false
        recordButton.isRecording = false
        recordingStartDate = nil
        timerLabel.text = "00:00"
        recordingDot.backgroundColor = idleDotColor
        teleprompter.isPlaying = false
        lockOrientation(false)
        setControlsHidden(false)
        if let url = url {
            let delay = settings.bluetoothAudioDelayMs
            if usedBluetooth && delay != 0 {
                setProcessing(true)
                showToast("Ses görüntüyle eşleştiriliyor...")
                AudioSyncFixer.shiftAudio(in: url, byMilliseconds: delay) { [weak self] fixedURL in
                    guard let self = self else { return }
                    self.setProcessing(false)
                    if let fixedURL = fixedURL {
                        try? FileManager.default.removeItem(at: url)
                        self.presentPreview(fixedURL)
                    } else {
                        self.presentPreview(url, note: "Ses gecikmesi düzeltilemedi")
                    }
                }
            } else {
                presentPreview(url)
            }
        } else if let error = error {
            showToast("Kayıt tamamlanamadı: \(error.localizedDescription)")
        }
        reconfigureCameraIfNeeded()
    }

    func cameraDidFail(message: String) {
        showToast(message)
    }
}
