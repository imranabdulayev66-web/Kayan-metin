import Foundation
import Combine
import UIKit

enum PanelPosition: String, CaseIterable, Identifiable {
    case top
    case middle
    case bottom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .top: return "Üst"
        case .middle: return "Orta"
        case .bottom: return "Alt"
        }
    }
}

enum TextColorOption: String, CaseIterable, Identifiable {
    case white
    case yellow

    var id: String { rawValue }

    var title: String {
        switch self {
        case .white: return "Beyaz"
        case .yellow: return "Sarı"
        }
    }

    var color: UIColor {
        switch self {
        case .white: return .white
        case .yellow: return UIColor(red: 0.98, green: 0.78, blue: 0.46, alpha: 1)
        }
    }
}

enum MicrophoneChoice: String, CaseIterable, Identifiable {
    case airpods
    case iphone

    var id: String { rawValue }

    var title: String {
        switch self {
        case .airpods: return "AirPods"
        case .iphone: return "iPhone mikrofonu"
        }
    }
}

enum VideoQuality: String, CaseIterable, Identifiable {
    case uhd60
    case uhd30
    case hd60
    case hd30

    var id: String { rawValue }

    var title: String {
        switch self {
        case .uhd60: return "4K, saniyede 60 kare"
        case .uhd30: return "4K, saniyede 30 kare"
        case .hd60: return "1080p, saniyede 60 kare"
        case .hd30: return "1080p, saniyede 30 kare"
        }
    }

    var shortTitle: String {
        switch self {
        case .uhd60: return "4K 60"
        case .uhd30: return "4K 30"
        case .hd60: return "1080p 60"
        case .hd30: return "1080p 30"
        }
    }

    var width: Int32 {
        switch self {
        case .uhd60, .uhd30: return 3840
        case .hd60, .hd30: return 1920
        }
    }

    var height: Int32 {
        switch self {
        case .uhd60, .uhd30: return 2160
        case .hd60, .hd30: return 1080
        }
    }

    var fps: Double {
        switch self {
        case .uhd60, .hd60: return 60
        case .uhd30, .hd30: return 30
        }
    }
}

final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    static let sampleScript = "Merhaba arkadaşlar, bugün altında çok önemli bir seviyeyi konuşacağız. Önce grafiğe birlikte bakalım. Fiyat bu bölgeye her geldiğinde sert bir tepki verdi. Peki bu sefer ne olabilir? Bunu anlamak için üç şeye dikkat edeceğiz. Birincisi hacim, ikincisi mum yapısı, üçüncüsü de zaman dilimi. Hadi başlayalım."

    private enum Keys {
        static let script = "script"
        static let fontSize = "fontSize"
        static let speed = "speed"
        static let panelHeight = "panelHeightPercent"
        static let backgroundOpacity = "backgroundOpacityPercent"
        static let panelPosition = "panelPosition"
        static let textColor = "textColor"
        static let quality = "quality"
        static let countdown = "countdownSeconds"
        static let autoScroll = "autoScrollOnRecord"
        static let resetOnRecord = "resetOnRecord"
        static let mirror = "mirrorFrontVideo"
        static let frontCamera = "useFrontCamera"
        static let panelFramePortrait = "panelFramePortrait"
        static let panelFrameLandscape = "panelFrameLandscape"
        static let microphone = "microphoneChoice"
        static let bluetoothDelay = "bluetoothAudioDelayMs"
    }

    @Published var script: String
    @Published var fontSize: Double
    @Published var speed: Double
    @Published var panelHeightPercent: Double
    @Published var backgroundOpacityPercent: Double
    @Published var panelPosition: PanelPosition
    @Published var textColor: TextColorOption
    @Published var quality: VideoQuality
    @Published var countdownSeconds: Int
    @Published var autoScrollOnRecord: Bool
    @Published var resetOnRecord: Bool
    @Published var mirrorFrontVideo: Bool
    @Published var useFrontCamera: Bool
    @Published var microphone: MicrophoneChoice
    /// Bluetooth mikrofonla çekilen videoda ses bu kadar milisaniye öne alınır (eksi değer: geriye).
    @Published var bluetoothAudioDelayMs: Int

    private let defaults = UserDefaults.standard
    private var saveCancellable: AnyCancellable?

    private init() {
        let d = UserDefaults.standard
        d.register(defaults: [
            Keys.script: AppSettings.sampleScript,
            Keys.fontSize: 27.0,
            Keys.speed: 4.0,
            Keys.panelHeight: 35.0,
            Keys.backgroundOpacity: 55.0,
            Keys.panelPosition: PanelPosition.top.rawValue,
            Keys.textColor: TextColorOption.white.rawValue,
            Keys.quality: VideoQuality.uhd60.rawValue,
            Keys.countdown: 3,
            Keys.autoScroll: true,
            Keys.resetOnRecord: true,
            Keys.mirror: false,
            Keys.frontCamera: true,
            Keys.microphone: MicrophoneChoice.airpods.rawValue,
            Keys.bluetoothDelay: 0
        ])

        script = d.string(forKey: Keys.script) ?? AppSettings.sampleScript
        fontSize = d.double(forKey: Keys.fontSize)
        speed = d.double(forKey: Keys.speed)
        panelHeightPercent = d.double(forKey: Keys.panelHeight)
        backgroundOpacityPercent = d.double(forKey: Keys.backgroundOpacity)
        panelPosition = PanelPosition(rawValue: d.string(forKey: Keys.panelPosition) ?? "") ?? .top
        textColor = TextColorOption(rawValue: d.string(forKey: Keys.textColor) ?? "") ?? .white
        quality = VideoQuality(rawValue: d.string(forKey: Keys.quality) ?? "") ?? .uhd60
        countdownSeconds = d.integer(forKey: Keys.countdown)
        autoScrollOnRecord = d.bool(forKey: Keys.autoScroll)
        resetOnRecord = d.bool(forKey: Keys.resetOnRecord)
        mirrorFrontVideo = d.bool(forKey: Keys.mirror)
        useFrontCamera = d.bool(forKey: Keys.frontCamera)
        microphone = MicrophoneChoice(rawValue: d.string(forKey: Keys.microphone) ?? "") ?? .airpods
        bluetoothAudioDelayMs = d.integer(forKey: Keys.bluetoothDelay)

        saveCancellable = objectWillChange
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                self?.save()
            }
    }

    private func save() {
        let d = defaults
        d.set(script, forKey: Keys.script)
        d.set(fontSize, forKey: Keys.fontSize)
        d.set(speed, forKey: Keys.speed)
        d.set(panelHeightPercent, forKey: Keys.panelHeight)
        d.set(backgroundOpacityPercent, forKey: Keys.backgroundOpacity)
        d.set(panelPosition.rawValue, forKey: Keys.panelPosition)
        d.set(textColor.rawValue, forKey: Keys.textColor)
        d.set(quality.rawValue, forKey: Keys.quality)
        d.set(countdownSeconds, forKey: Keys.countdown)
        d.set(autoScrollOnRecord, forKey: Keys.autoScroll)
        d.set(resetOnRecord, forKey: Keys.resetOnRecord)
        d.set(mirrorFrontVideo, forKey: Keys.mirror)
        d.set(useFrontCamera, forKey: Keys.frontCamera)
        d.set(microphone.rawValue, forKey: Keys.microphone)
        d.set(bluetoothAudioDelayMs, forKey: Keys.bluetoothDelay)
    }

    // MARK: Panelin yeri ve boyutu

    /// Panelin kaydedilmiş yeri ve boyutu, ekranın oranı olarak (0...1). Dikey ve yatay için ayrı tutulur.
    func panelFrame(landscape: Bool) -> CGRect? {
        let key = landscape ? Keys.panelFrameLandscape : Keys.panelFramePortrait
        guard let values = defaults.array(forKey: key) as? [Double], values.count == 4 else {
            return nil
        }
        return CGRect(x: values[0], y: values[1], width: values[2], height: values[3])
    }

    func setPanelFrame(_ rect: CGRect?, landscape: Bool) {
        let key = landscape ? Keys.panelFrameLandscape : Keys.panelFramePortrait
        if let rect = rect {
            let values = [Double(rect.minX), Double(rect.minY), Double(rect.width), Double(rect.height)]
            defaults.set(values, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }

    /// Paneli ilk yerine ve boyutuna döndürür.
    func resetPanelFrames() {
        setPanelFrame(nil, landscape: false)
        setPanelFrame(nil, landscape: true)
        objectWillChange.send()
    }
}
