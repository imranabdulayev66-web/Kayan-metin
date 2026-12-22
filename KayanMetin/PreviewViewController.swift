import UIKit
import AVKit
import Photos

final class PreviewViewController: UIViewController {
    var onFinish: ((String) -> Void)?

    private let videoURL: URL
    private let playerController = AVPlayerViewController()
    private var isBusy = false

    init(videoURL: URL) {
        self.videoURL = videoURL
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) kullanılmıyor")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        playerController.player = AVPlayer(url: videoURL)
        addChild(playerController)
        view.addSubview(playerController.view)
        playerController.didMove(toParent: self)

        let deleteButton = makeButton(title: "Sil", color: UIColor(red: 0.89, green: 0.29, blue: 0.29, alpha: 1), action: #selector(deleteTapped))
        let saveButton = makeButton(title: "Fotoğraflar'a kaydet", color: UIColor(red: 0.23, green: 0.43, blue: 0.07, alpha: 1), action: #selector(saveTapped))
        let stack = UIStackView(arrangedSubviews: [deleteButton, saveButton])
        stack.axis = .horizontal
        stack.spacing = 14
        stack.distribution = .fillEqually
        view.addSubview(stack)

        playerController.view.translatesAutoresizingMaskIntoConstraints = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            playerController.view.topAnchor.constraint(equalTo: guide.topAnchor),
            playerController.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            playerController.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            playerController.view.bottomAnchor.constraint(equalTo: stack.topAnchor, constant: -12),
            stack.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -20),
            stack.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -12),
            stack.heightAnchor.constraint(equalToConstant: 54)
        ])
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        playerController.player?.play()
    }

    private func makeButton(title: String, color: UIColor, action: Selector) -> UIButton {
        var config = UIButton.Configuration.filled()
        config.title = title
        config.baseBackgroundColor = color
        config.baseForegroundColor = .white
        config.cornerStyle = .large
        let button = UIButton(configuration: config)
        button.addTarget(self, action: action, for: .touchUpInside)
        return button
    }

    @objc private func saveTapped() {
        guard !isBusy else { return }
        isBusy = true
        playerController.player?.pause()
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { [weak self] status in
            DispatchQueue.main.async {
                guard let self = self else { return }
                guard status == .authorized || status == .limited else {
                    self.isBusy = false
                    self.showAlert(title: "İzin gerekli",
                                   message: "Videoyu kaydetmek için Ayarlar > Kayan Metin > Fotoğraflar bölümünden izin ver.")
                    return
                }
                self.saveToPhotos()
            }
        }
    }

    private func saveToPhotos() {
        let url = videoURL
        PHPhotoLibrary.shared().performChanges({
            let request = PHAssetCreationRequest.forAsset()
            let options = PHAssetResourceCreationOptions()
            options.shouldMoveFile = true
            request.addResource(with: .video, fileURL: url, options: options)
        }, completionHandler: { [weak self] success, error in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isBusy = false
                if success {
                    self.finish(message: "Video Fotoğraflar'a kaydedildi")
                } else {
                    self.showAlert(title: "Kaydedilemedi", message: error?.localizedDescription ?? "Bilinmeyen bir hata oluştu.")
                }
            }
        })
    }

    @objc private func deleteTapped() {
        guard !isBusy else { return }
        playerController.player?.pause()
        let alert = UIAlertController(title: "Video silinsin mi?",
                                      message: "Bu video kalıcı olarak silinecek.",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Vazgeç", style: .cancel))
        alert.addAction(UIAlertAction(title: "Sil", style: .destructive) { [weak self] _ in
            guard let self = self else { return }
            try? FileManager.default.removeItem(at: self.videoURL)
            self.finish(message: "Video silindi")
        })
        present(alert, animated: true)
    }

    private func finish(message: String) {
        playerController.player?.pause()
        playerController.player = nil
        let callback = onFinish
        dismiss(animated: true) {
            callback?(message)
        }
    }

    private func showAlert(title: String, message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Tamam", style: .default))
        present(alert, animated: true)
    }
}
