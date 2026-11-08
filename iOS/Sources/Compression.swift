import AVFoundation
import Photos

/// Re-encodes heavy videos to HEVC at a lower resolution. The original is only offered for deletion after the compressed copy
/// is saved in the library with the same date, place and favourite state.
enum CompressionPreset: String, CaseIterable, Identifiable {
    case hd1080, hd720
    var id: String { rawValue }
    var title: String { self == .hd1080 ? "1080p (recomendado)" : "720p (máximo ahorro)" }
    var exportPreset: String { self == .hd1080 ? AVAssetExportPresetHEVC1920x1080 : AVAssetExportPreset1280x720 }
    /// Typical bitrate of the result, used only for the estimate shown before compressing.
    var estimatedBitrate: Double { self == .hd1080 ? 7_000_000 : 3_500_000 }
}

enum CompressionEstimate {
    static let minimumSourceBitrate: Double = 14_000_000
    static let minimumSavingsShare = 0.3

    /// Estimated bytes saved, or 0 when the video is already light, short on pixels or has no measurable duration.
    static func savings(bytes: Int64, duration: Double, longSide: Int, preset: CompressionPreset) -> Int64 {
        guard duration > 1, longSide >= 1920, bytes > 0 else { return 0 }
        let sourceBitrate = Double(bytes) * 8 / duration
        guard sourceBitrate >= minimumSourceBitrate else { return 0 }
        let target = Int64(duration * preset.estimatedBitrate / 8)
        let saved = bytes - target
        return Double(saved) >= Double(bytes) * minimumSavingsShare ? saved : 0
    }
}

extension CompressionEstimate {
    /// Estimated bytes saved for a video (by preset) or a PNG image (re-saved as HEIC).
    static func savings(for item: ScanItem, preset: CompressionPreset) -> Int64 {
        item.kind == .video ? savings(bytes: item.bytes, duration: item.duration, longSide: item.longSide, preset: preset)
                            : ImageRecompressor.estimatedSavings(bytes: item.bytes)
    }
}

struct CompressedVideo {
    var originalID: String
    var originalBytes: Int64
    var newBytes: Int64
    var title: String
}

enum VideoCompressor {
    enum Failure: Error { case notOnDevice, exportFailed, notSmaller, saveFailed, cancelled }

    /// Exports and saves one video. `progress` reports 0…1 of this video.
    static func compress(item: ScanItem, preset: CompressionPreset, cancel: CancelFlag,
                         progress: @escaping @Sendable (Double) -> Void) async throws -> CompressedVideo {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [item.id], options: nil).firstObject else { throw Failure.exportFailed }
        let source = try await localAVAsset(for: asset)
        guard let session = AVAssetExportSession(asset: source, presetName: preset.exportPreset) else { throw Failure.exportFailed }
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("compressed-\(UUID().uuidString).mov")
        session.outputURL = output
        session.outputFileType = .mov
        session.shouldOptimizeForNetworkUse = false

        let watcher = Task {
            while !Task.isCancelled {
                progress(Double(session.progress))
                if cancel.isCancelled { session.cancelExport() }
                try? await Task.sleep(nanoseconds: 300_000_000)
            }
        }
        await session.export()
        watcher.cancel()
        if cancel.isCancelled { try? FileManager.default.removeItem(at: output); throw Failure.cancelled }
        guard session.status == .completed else { try? FileManager.default.removeItem(at: output); throw Failure.exportFailed }
        progress(1)

        let newBytes = (try? output.resourceValues(forKeys: [.fileSizeKey]).fileSize).flatMap { Int64($0) } ?? 0
        guard newBytes > 0, Double(newBytes) < Double(item.bytes) * 0.85 else {
            try? FileManager.default.removeItem(at: output)
            throw Failure.notSmaller
        }
        // The copy must last as long as the original, within half a second, before the original may be touched.
        let copyDuration = (try? await AVURLAsset(url: output).load(.duration).seconds) ?? 0
        guard abs(copyDuration - asset.duration) < 0.5 else {
            try? FileManager.default.removeItem(at: output)
            throw Failure.exportFailed
        }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                let options = PHAssetResourceCreationOptions()
                options.shouldMoveFile = true
                request.addResource(with: .video, fileURL: output, options: options)
                request.creationDate = asset.creationDate
                request.location = asset.location
                request.isFavorite = asset.isFavorite
            }
        } catch {
            try? FileManager.default.removeItem(at: output)
            throw Failure.saveFailed
        }
        return CompressedVideo(originalID: item.id, originalBytes: item.bytes, newBytes: newBytes, title: item.title)
    }

    private static func localAVAsset(for asset: PHAsset) async throws -> AVAsset {
        try await withCheckedThrowingContinuation { continuation in
            let options = PHVideoRequestOptions()
            options.isNetworkAccessAllowed = false
            options.deliveryMode = .highQualityFormat
            options.version = .current
            PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { avAsset, _, _ in
                if let avAsset { continuation.resume(returning: avAsset) } else { continuation.resume(throwing: Failure.notOnDevice) }
            }
        }
    }
}
