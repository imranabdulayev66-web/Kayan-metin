import UIKit
import AVFoundation

final class CameraPreviewView: UIView {
    override class var layerClass: AnyClass {
        return AVCaptureVideoPreviewLayer.self
    }

    var previewLayer: AVCaptureVideoPreviewLayer {
        guard let previewLayer = layer as? AVCaptureVideoPreviewLayer else {
            fatalError("Önizleme katmanı bulunamadı")
        }
        return previewLayer
    }
}

final class RecordButton: UIControl {
    private let ring = UIView()
    private let inner = UIView()

    var isRecording = false {
        didSet {
            updateAppearance(animated: true)
        }
    }

    override var isHighlighted: Bool {
        didSet {
            alpha = isHighlighted ? 0.7 : 1
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        ring.isUserInteractionEnabled = false
        inner.isUserInteractionEnabled = false
        ring.layer.borderColor = UIColor.white.cgColor
        ring.layer.borderWidth = 4
        inner.backgroundColor = UIColor(red: 0.89, green: 0.29, blue: 0.29, alpha: 1)
        addSubview(ring)
        addSubview(inner)
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = "Kaydı başlat"
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) kullanılmıyor")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        ring.frame = bounds
        ring.layer.cornerRadius = bounds.width / 2
        updateAppearance(animated: false)
    }

    private func updateAppearance(animated: Bool) {
        let size: CGFloat = isRecording ? bounds.width * 0.4 : max(0, bounds.width - 16)
        let radius: CGFloat = isRecording ? 6 : size / 2
        let changes = {
            self.inner.bounds = CGRect(x: 0, y: 0, width: size, height: size)
            self.inner.center = CGPoint(x: self.bounds.midX, y: self.bounds.midY)
            self.inner.layer.cornerRadius = radius
        }
        if animated {
            UIView.animate(withDuration: 0.2, animations: changes)
        } else {
            changes()
        }
        accessibilityLabel = isRecording ? "Kaydı durdur" : "Kaydı başlat"
    }
}

final class LevelMeterView: UIView {
    private let fill = UIView()

    var level: CGFloat = 0 {
        didSet {
            setNeedsLayout()
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor.white.withAlphaComponent(0.25)
        layer.cornerRadius = 4
        clipsToBounds = true
        addSubview(fill)
        isAccessibilityElement = true
        accessibilityLabel = "Ses seviyesi"
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) kullanılmıyor")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let clamped = max(0, min(1, level))
        fill.frame = CGRect(x: 0, y: 0, width: bounds.width * clamped, height: bounds.height)
        fill.backgroundColor = clamped > 0.92
            ? UIColor(red: 0.89, green: 0.29, blue: 0.29, alpha: 1)
            : UIColor(red: 0.39, green: 0.60, blue: 0.13, alpha: 1)
    }
}

final class PaddingLabel: UILabel {
    var insets = UIEdgeInsets(top: 8, left: 14, bottom: 8, right: 14)

    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.inset(by: insets))
    }
}
