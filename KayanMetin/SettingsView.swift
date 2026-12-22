import SwiftUI
import UIKit

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    let microphoneText: () -> String
    let onResetScroll: () -> Void
    let onDone: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $settings.script)
                        .frame(minHeight: 200)
                    Button {
                        if let text = UIPasteboard.general.string {
                            settings.script = text
                        }
                    } label: {
                        Label("Panodaki metni yapıştır", systemImage: "doc.on.clipboard")
                    }
                    Button {
                        onResetScroll()
                    } label: {
                        Label("Metni başa al", systemImage: "arrow.up.to.line")
                    }
                    Button(role: .destructive) {
                        settings.script = ""
                    } label: {
                        Label("Metni temizle", systemImage: "trash")
                    }
                } header: {
                    Text("Metin")
                }

                Section {
                    SliderRow(title: "Yazı boyutu", value: $settings.fontSize, range: 18...60, step: 1) { value in
                        "\(Int(value)) pt"
                    }
                    SliderRow(title: "Kayma hızı", value: $settings.speed, range: 1...10, step: 1) { value in
                        "\(Int(value))"
                    }
                    SliderRow(title: "Arka plan koyuluğu", value: $settings.backgroundOpacityPercent, range: 0...90, step: 5) { value in
                        "%\(Int(value))"
                    }
                    Picker("Yazı rengi", selection: $settings.textColor) {
                        ForEach(TextColorOption.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    Button {
                        settings.resetPanelFrames()
                    } label: {
                        Label("Paneli ilk yerine ve boyutuna getir", systemImage: "arrow.counterclockwise")
                    }
                } header: {
                    Text("Ekran")
                } footer: {
                    Text("Panelin sağ kenarındaki üst tutamaçla paneli taşı, alt tutamaçla büyüt ya da küçült. Ortadaki + ve - hızı değiştirir. İki parmakla yazıyı büyütüp küçültebilirsin. Panele bir kez dokununca metin durur ya da devam eder, iki kez dokununca bu ekran açılır. Dikey ve yatay ekranın yeri ve boyutu ayrı ayrı hatırlanır.")
                }

                Section {
                    Picker("Görüntü kalitesi", selection: $settings.quality) {
                        ForEach(VideoQuality.allCases) { quality in
                            Text(quality.title).tag(quality)
                        }
                    }
                    Picker("Geri sayım", selection: $settings.countdownSeconds) {
                        Text("Kapalı").tag(0)
                        Text("3 saniye").tag(3)
                        Text("5 saniye").tag(5)
                    }
                    Toggle("Kayıt başlayınca metin kaysın", isOn: $settings.autoScrollOnRecord)
                    Toggle("Her kayıtta metni başa al", isOn: $settings.resetOnRecord)
                    Toggle("Ön kamera videosunu aynala", isOn: $settings.mirrorFrontVideo)
                } header: {
                    Text("Kayıt")
                } footer: {
                    Text("Aynalama kapalıyken video, karşındakinin seni gördüğü gibi kaydedilir ve yazılar ters çıkmaz.")
                }

                Section {
                    Picker("Mikrofon", selection: $settings.microphone) {
                        ForEach(MicrophoneChoice.allCases) { choice in
                            Text(choice.title).tag(choice)
                        }
                    }
                    .pickerStyle(.segmented)
                    TimelineView(.periodic(from: Date(), by: 1)) { _ in
                        Label(microphoneText(), systemImage: "mic")
                    }
                    if settings.microphone == .airpods {
                        Stepper(value: $settings.bluetoothAudioDelayMs, in: -300...600, step: 10) {
                            HStack {
                                Text("Ses gecikmesi düzeltmesi")
                                Spacer()
                                Text("\(settings.bluetoothAudioDelayMs) ms")
                                    .foregroundColor(.secondary)
                                    .monospacedDigit()
                            }
                        }
                    }
                } header: {
                    Text("Mikrofon")
                } footer: {
                    Text("AirPods seçiliyken AirPods bağlıysa ses AirPods'un mikrofonundan alınır, bağlı değilse telefondaki mikrofondan. AirPods 1'in mikrofonu telefon görüşmesi kalitesindedir. Videoda ses dudaklardan geri kalıyorsa gecikme düzeltmesini artır: kayıt bitince ses bu kadar öne alınır. iPhone mikrofonu seçiliyken telefona kablolu bir mikrofon takılıysa o kullanılır.")
                }
            }
            .navigationTitle("Ayarlar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Tamam") {
                        onDone()
                    }
                }
            }
        }
    }
}

struct SliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let format: (Double) -> String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                Text(format(value))
                    .foregroundColor(.secondary)
                    .monospacedDigit()
            }
            Slider(value: $value, in: range, step: step)
        }
        .padding(.vertical, 4)
    }
}
