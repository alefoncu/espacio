import Photos
import ImageIO
import UniformTypeIdentifiers

/// Re-saves heavy PNG images (typically screenshots, 5–13 MB each) as HEIC at the same pixel size. The original is only offered
/// for deletion after the HEIC copy is in the library with the same date, place and favourite state.
enum ImageRecompressor {
    static let minimumBytes: Int64 = 1_000_000
    static let heicQuality = 0.8
    /// Typical share saved when a PNG becomes HEIC; shown only as an estimate before converting.
    static let estimatedShare = 0.75

    static func estimatedSavings(bytes: Int64) -> Int64 { bytes >= minimumBytes ? Int64(Double(bytes) * estimatedShare) : 0 }

    static func recompress(item: ScanItem, cancel: CancelFlag) async throws -> CompressedVideo {
        typealias Failure = VideoCompressor.Failure
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [item.id], options: nil).firstObject,
              let resource = PHAssetResource.assetResources(for: asset).first(where: { $0.type == .photo }) else { throw Failure.exportFailed }
        if cancel.isCancelled { throw Failure.cancelled }

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("recompress-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("source.png")
        let output = folder.appendingPathComponent("copy.heic")

        // 1. Original bytes, from this device only.
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = false
        do { try await PHAssetResourceManager.default().writeData(for: resource, toFile: source, options: options) }
        catch { throw Failure.notOnDevice }

        // 2. PNG → HEIC keeping metadata and orientation.
        guard let image = CGImageSourceCreateWithURL(source as CFURL, nil),
              let destination = CGImageDestinationCreateWithURL(output as CFURL, UTType.heic.identifier as CFString, 1, nil) else { throw Failure.exportFailed }
        CGImageDestinationAddImageFromSource(destination, image, 0, [kCGImageDestinationLossyCompressionQuality: heicQuality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw Failure.exportFailed }

        // 3. The copy must be much smaller and have the same pixels before the original may be touched.
        let newBytes = (try? output.resourceValues(forKeys: [.fileSizeKey]).fileSize).flatMap { Int64($0) } ?? 0
        guard newBytes > 0, Double(newBytes) < Double(item.bytes) * 0.6 else { throw Failure.notSmaller }
        guard let copy = CGImageSourceCreateWithURL(output as CFURL, nil),
              let before = CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [CFString: Any],
              let after = CGImageSourceCopyPropertiesAtIndex(copy, 0, nil) as? [CFString: Any],
              before[kCGImagePropertyPixelWidth] as? Int == after[kCGImagePropertyPixelWidth] as? Int,
              before[kCGImagePropertyPixelHeight] as? Int == after[kCGImagePropertyPixelHeight] as? Int else { throw Failure.exportFailed }
        if cancel.isCancelled { throw Failure.cancelled }

        // 4. Save the copy next to the original.
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                let creation = PHAssetResourceCreationOptions()
                creation.originalFilename = (resource.originalFilename as NSString).deletingPathExtension + ".HEIC"
                request.addResource(with: .photo, fileURL: output, options: creation)
                request.creationDate = asset.creationDate
                request.location = asset.location
                request.isFavorite = asset.isFavorite
            }
        } catch { throw Failure.saveFailed }
        return CompressedVideo(originalID: item.id, originalBytes: item.bytes, newBytes: newBytes, title: item.title)
    }
}
