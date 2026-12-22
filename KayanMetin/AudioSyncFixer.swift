import AVFoundation

/// Bluetooth mikrofonun gecikmesini düzeltir: videodaki sesi görüntüye göre öne ya da geriye kaydırır.
/// Görüntü yeniden sıkıştırılmaz, olduğu gibi kopyalanır; bu yüzden kalite düşmez.
enum AudioSyncFixer {
    /// - Parameters:
    ///   - milliseconds: Artı değer sesi öne alır (ses geç geliyorsa), eksi değer geriye iter.
    ///   - completion: Ana iş parçacığında çağrılır. Başarısız olursa `nil` gelir.
    static func shiftAudio(in sourceURL: URL, byMilliseconds milliseconds: Int, completion: @escaping (URL?) -> Void) {
        Task {
            let result = await AudioSyncFixer.makeShiftedCopy(of: sourceURL, milliseconds: milliseconds)
            DispatchQueue.main.async {
                completion(result)
            }
        }
    }

    private static func makeShiftedCopy(of sourceURL: URL, milliseconds: Int) async -> URL? {
        guard milliseconds != 0 else { return nil }
        let asset = AVURLAsset(url: sourceURL)
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("kayit-\(UUID().uuidString)")
            .appendingPathExtension("mov")
        do {
            guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first,
                  let audioTrack = try await asset.loadTracks(withMediaType: .audio).first else {
                return nil
            }
            let videoRange = try await videoTrack.load(.timeRange)
            let audioRange = try await audioTrack.load(.timeRange)
            let transform = try await videoTrack.load(.preferredTransform)

            let composition = AVMutableComposition()
            guard let videoOut = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
                  let audioOut = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
                return nil
            }
            try videoOut.insertTimeRange(videoRange, of: videoTrack, at: videoRange.start)
            videoOut.preferredTransform = transform

            let shift = CMTime(value: CMTimeValue(abs(milliseconds)), timescale: 1000)
            if milliseconds > 0 {
                // Ses geç geliyor: sesin başından kes ve kalanını öne al.
                let start = CMTimeAdd(audioRange.start, shift)
                guard CMTimeCompare(start, audioRange.end) < 0 else { return nil }
                try audioOut.insertTimeRange(CMTimeRange(start: start, end: audioRange.end),
                                             of: audioTrack,
                                             at: audioRange.start)
            } else {
                // Ses erken geliyor: sesi geriye it ve sonundan kes.
                let end = CMTimeSubtract(audioRange.end, shift)
                guard CMTimeCompare(audioRange.start, end) < 0 else { return nil }
                try audioOut.insertTimeRange(CMTimeRange(start: audioRange.start, end: end),
                                             of: audioTrack,
                                             at: CMTimeAdd(audioRange.start, shift))
            }

            guard let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough) else {
                return nil
            }
            export.outputURL = outputURL
            export.outputFileType = .mov
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                export.exportAsynchronously {
                    continuation.resume()
                }
            }
            guard export.status == .completed else {
                try? FileManager.default.removeItem(at: outputURL)
                return nil
            }
            return outputURL
        } catch {
            try? FileManager.default.removeItem(at: outputURL)
            return nil
        }
    }
}
