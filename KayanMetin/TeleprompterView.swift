import UIKit

final class TeleprompterView: UIView, UIGestureRecognizerDelegate {
    var isPlaying: Bool = false {
        didSet {
            pausedBadge.isHidden = isPlaying
        }
    }

    /// Saniyede kaç punto kayacağı.
    var speed: CGFloat = 40

    /// Kenardaki göstergede görünen hız seviyesi (1-10).
    var speedLevel: Int = 4 {
        didSet {
            speedLabel.text = "\(speedLevel)"
        }
    }

    /// Taşıma tutamacı sürüklenirken çağrılır. İkinci değer toplam kaydırma miktarıdır.
    var onMove: ((UIGestureRecognizer.State, CGPoint) -> Void)?
    /// Boyut tutamacı sürüklenirken çağrılır. İkinci değer toplam kaydırma miktarıdır.
    var onResize: ((UIGestureRecognizer.State, CGPoint) -> Void)?
    /// İki parmakla yazı büyütülüp küçültülürken çağrılır. İkinci değer ölçektir.
    var onPinch: ((UIGestureRecognizer.State, CGFloat) -> Void)?
    /// Panele iki kez dokununca çağrılır.
    var onDoubleTap: (() -> Void)?
    /// Hız düğmelerine basılınca +1 ya da -1 ile çağrılır.
    var onSpeedStep: ((Int) -> Void)?

    private let textLabel = UILabel()
    private let marker = ReadingMarkerView()
    private let pausedBadge = UILabel()
    private let handleStrip = UIView()
    private let moveHandle = UIImageView()
    private let resizeHandle = UIImageView()
    private let fasterButton = UIButton(type: .system)
    private let slowerButton = UIButton(type: .system)
    private let speedLabel = UILabel()

    private var displayLink: CADisplayLink?
    private var lastTimestamp: CFTimeInterval = 0
    private var offset: CGFloat = 0
    private var dragStartOffset: CGFloat = 0
    private var isDragging = false
    private var isTouching = false
    private var textHeight: CGFloat = 0
    private var firstLineHalfHeight: CGFloat = 0

    private let readingLineRatio: CGFloat = 0.22
    private let leftInset: CGFloat = 20
    private let stripWidth: CGFloat = 38
    private let handleSize: CGFloat = 40
    private let stepSize: CGFloat = 34

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        layer.cornerRadius = 12
        backgroundColor = UIColor.black.withAlphaComponent(0.55)

        textLabel.numberOfLines = 0
        textLabel.lineBreakMode = .byWordWrapping
        addSubview(textLabel)

        marker.isUserInteractionEnabled = false
        addSubview(marker)

        pausedBadge.text = "Durdu"
        pausedBadge.font = .systemFont(ofSize: 12, weight: .semibold)
        pausedBadge.textAlignment = .center
        pausedBadge.textColor = UIColor(red: 0.39, green: 0.22, blue: 0.02, alpha: 1)
        pausedBadge.backgroundColor = UIColor(red: 0.98, green: 0.93, blue: 0.85, alpha: 1)
        pausedBadge.layer.cornerRadius = 8
        pausedBadge.clipsToBounds = true
        pausedBadge.isHidden = isPlaying
        addSubview(pausedBadge)

        setupHandleStrip()

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pan.maximumNumberOfTouches = 1
        pan.delegate = self
        addGestureRecognizer(pan)

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.delegate = self
        addGestureRecognizer(doubleTap)

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        tap.require(toFail: doubleTap)
        tap.delegate = self
        addGestureRecognizer(tap)

        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
        pinch.delegate = self
        addGestureRecognizer(pinch)

        textLabel.isAccessibilityElement = true
        textLabel.accessibilityHint = "Bir kez dokununca durur ya da devam eder. İki kez dokununca ayarlar açılır."
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) kullanılmıyor")
    }

    private func setupHandleStrip() {
        handleStrip.backgroundColor = UIColor.white.withAlphaComponent(0.12)
        addSubview(handleStrip)

        let symbolConfig = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        moveHandle.image = UIImage(systemName: "arrow.up.and.down.and.arrow.left.and.right", withConfiguration: symbolConfig)
        resizeHandle.image = UIImage(systemName: "arrow.up.left.and.arrow.down.right", withConfiguration: symbolConfig)
        for handle in [moveHandle, resizeHandle] {
            handle.tintColor = .white
            handle.contentMode = .center
            handle.isUserInteractionEnabled = true
            handle.isAccessibilityElement = true
            handleStrip.addSubview(handle)
        }
        moveHandle.accessibilityLabel = "Paneli taşı"
        resizeHandle.accessibilityLabel = "Panelin boyutunu değiştir"

        let movePan = UIPanGestureRecognizer(target: self, action: #selector(handleMovePan(_:)))
        movePan.maximumNumberOfTouches = 1
        moveHandle.addGestureRecognizer(movePan)

        let resizePan = UIPanGestureRecognizer(target: self, action: #selector(handleResizePan(_:)))
        resizePan.maximumNumberOfTouches = 1
        resizeHandle.addGestureRecognizer(resizePan)

        configureStepButton(fasterButton, symbol: "plus", label: "Hızlandır", action: #selector(fasterTapped))
        configureStepButton(slowerButton, symbol: "minus", label: "Yavaşlat", action: #selector(slowerTapped))

        speedLabel.textColor = .white
        speedLabel.font = .monospacedDigitSystemFont(ofSize: 13, weight: .bold)
        speedLabel.textAlignment = .center
        speedLabel.text = "\(speedLevel)"
        speedLabel.accessibilityLabel = "Kayma hızı"
        handleStrip.addSubview(speedLabel)
    }

    private func configureStepButton(_ button: UIButton, symbol: String, label: String, action: Selector) {
        let config = UIImage.SymbolConfiguration(pointSize: 14, weight: .bold)
        button.setImage(UIImage(systemName: symbol, withConfiguration: config), for: .normal)
        button.tintColor = .white
        button.accessibilityLabel = label
        button.addTarget(self, action: action, for: .touchUpInside)
        handleStrip.addSubview(button)
    }

    func apply(text: String, fontSize: CGFloat, color: UIColor, backgroundAlpha: CGFloat) {
        let font = UIFont.systemFont(ofSize: fontSize, weight: .semibold)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = fontSize * 0.2
        paragraph.lineBreakMode = .byWordWrapping
        textLabel.attributedText = NSAttributedString(string: text, attributes: [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraph
        ])
        firstLineHalfHeight = font.lineHeight / 2
        backgroundColor = UIColor.black.withAlphaComponent(backgroundAlpha)
        setNeedsLayout()
    }

    func resetToStart() {
        offset = 0
        positionText()
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        let stripX = bounds.width - stripWidth
        handleStrip.frame = CGRect(x: stripX, y: 0, width: stripWidth, height: bounds.height)
        moveHandle.frame = CGRect(x: 0, y: 0, width: stripWidth, height: handleSize)
        resizeHandle.frame = CGRect(x: 0, y: max(handleSize, bounds.height - handleSize), width: stripWidth, height: handleSize)

        let middleTop = handleSize
        let middleHeight = bounds.height - handleSize * 2
        let showSpeed = middleHeight >= stepSize * 3
        fasterButton.isHidden = !showSpeed
        slowerButton.isHidden = !showSpeed
        speedLabel.isHidden = !showSpeed
        if showSpeed {
            let groupY = middleTop + (middleHeight - stepSize * 3) / 2
            fasterButton.frame = CGRect(x: 0, y: groupY, width: stripWidth, height: stepSize)
            speedLabel.frame = CGRect(x: 0, y: groupY + stepSize, width: stripWidth, height: stepSize)
            slowerButton.frame = CGRect(x: 0, y: groupY + stepSize * 2, width: stripWidth, height: stepSize)
        }

        let textRightInset = stripWidth + 10
        let width = max(10, bounds.width - leftInset - textRightInset)
        let fitted = textLabel.sizeThatFits(CGSize(width: width, height: CGFloat.greatestFiniteMagnitude))
        textHeight = ceil(fitted.height)
        textLabel.frame.size = CGSize(width: width, height: textHeight)
        offset = min(max(0, offset), textHeight)
        positionText()

        let lineY = bounds.height * readingLineRatio
        marker.frame = CGRect(x: 3, y: lineY - 8, width: 12, height: 16)
        pausedBadge.frame = CGRect(x: stripX - 66, y: 8, width: 58, height: 22)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            startDisplayLink()
        } else {
            stopDisplayLink()
        }
    }

    private func positionText() {
        let lineY = bounds.height * readingLineRatio
        textLabel.frame.origin = CGPoint(x: leftInset, y: lineY - firstLineHalfHeight - offset)
    }

    private func startDisplayLink() {
        guard displayLink == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(step(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
        lastTimestamp = 0
    }

    private func stopDisplayLink() {
        displayLink?.invalidate()
        displayLink = nil
    }

    @objc private func step(_ link: CADisplayLink) {
        let now = link.timestamp
        defer { lastTimestamp = now }
        guard lastTimestamp > 0 else { return }
        guard isPlaying, !isDragging, !isTouching else { return }
        let delta = CGFloat(min(0.05, now - lastTimestamp))
        offset += speed * delta
        if offset >= textHeight {
            offset = textHeight
            isPlaying = false
        }
        positionText()
    }

    // MARK: Dokunma

    /// Parmak panelin üzerinde durduğu sürece metin bekler.
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesBegan(touches, with: event)
        isTouching = true
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesEnded(touches, with: event)
        isTouching = false
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesCancelled(touches, with: event)
        isTouching = false
    }

    /// Metin hareketleri kenardaki tutamaç şeridine gelen dokunuşları almaz.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        let point = touch.location(in: self)
        return !handleStrip.frame.contains(point)
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        switch gesture.state {
        case .began:
            isDragging = true
            dragStartOffset = offset
            gesture.setTranslation(.zero, in: self)
        case .changed:
            let translation = gesture.translation(in: self).y
            offset = min(max(0, dragStartOffset - translation), textHeight)
            positionText()
        default:
            isDragging = false
        }
    }

    @objc private func handleTap() {
        if !isPlaying && offset >= textHeight - 1 {
            offset = 0
            positionText()
        }
        isPlaying.toggle()
    }

    @objc private func handleDoubleTap() {
        onDoubleTap?()
    }

    @objc private func handlePinch(_ gesture: UIPinchGestureRecognizer) {
        onPinch?(gesture.state, gesture.scale)
    }

    @objc private func handleMovePan(_ gesture: UIPanGestureRecognizer) {
        onMove?(gesture.state, gesture.translation(in: superview))
    }

    @objc private func handleResizePan(_ gesture: UIPanGestureRecognizer) {
        onResize?(gesture.state, gesture.translation(in: superview))
    }

    @objc private func fasterTapped() {
        onSpeedStep?(1)
    }

    @objc private func slowerTapped() {
        onSpeedStep?(-1)
    }
}

final class ReadingMarkerView: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) kullanılmıyor")
    }

    override func draw(_ rect: CGRect) {
        let path = UIBezierPath()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.close()
        UIColor(red: 0.94, green: 0.62, blue: 0.15, alpha: 1).setFill()
        path.fill()
    }
}
