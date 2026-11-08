import Foundation
import Photos
import CryptoKit
import Vision
import UniformTypeIdentifiers
import UIKit

/// Thread-safe cancellation flag shared with detached scan work.
final class CancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false
    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return flag }
    func cancel() { lock.lock(); flag = true; lock.unlock() }
}

private final class HashBox: @unchecked Sendable {
    var hasher = SHA256()
}

extension PHAssetResource {
    // PhotoKit has no public size API; "fileSize" and "locallyAvailable" are the long-standing KVC keys. Guarded so a missing key can never throw.
    var fileSizeBytes: Int64 {
        guard responds(to: NSSelectorFromString("fileSize")) else { return 0 }
        return (value(forKey: "fileSize") as? NSNumber)?.int64Value ?? 0
    }
    var isLocallyAvailable: Bool {
        guard responds(to: NSSelectorFromString("locallyAvailable")) else { return true }
        return (value(forKey: "locallyAvailable") as? NSNumber)?.boolValue ?? true
    }
}

struct PhotoScanOutput: Sendable {
    var groups: [ScanGroup]
    var overview: LibraryOverview
    var compressible: [ScanItem] = []
}

enum PhotoScanner {
    private struct Entry {
        var id: String
        var type: PHAssetMediaType
        var screenshot: Bool
        var screenRecording: Bool
        var specialVideo: Bool
        var isPNG: Bool
        var favorite: Bool
        var width: Int
        var height: Int
        var duration: Double
        var date: Date?
        var name: String
        var primary: PHAssetResource?
        var primarySize: Int64
        var onDevicePrimary: Bool
        var localBytes: Int64
        var cloudBytes: Int64
        var verified = false
        var inCloudOnly: Bool { localBytes == 0 && cloudBytes > 0 }
    }

    static let hashBudget: Int64 = 6 << 30
    static let similarBudget: TimeInterval = 120
    static let similarThreshold: Float = 0.35
    /// Time allowed for confirming, biggest files first, which originals really are on the device.
    static let verifyBudget: TimeInterval = 120

    static func scan(largeVideoBytes: Int64, kept: Set<String>, cancel: CancelFlag,
                     progress: @escaping @Sendable (ScanProgress) -> Void) async -> PhotoScanOutput {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        let fetch = PHAsset.fetchAssets(with: options)
        let count = max(fetch.count, 1)
        var entries: [Entry] = []
        entries.reserveCapacity(fetch.count)
        var overview = LibraryOverview()
        overview.limitedAccess = PHPhotoLibrary.authorizationStatus(for: .readWrite) == .limited

        // 1. Inventory (0 – 40 %)
        fetch.enumerateObjects { asset, index, stop in
            if cancel.isCancelled { stop.pointee = true; return }
            if index % 250 == 0 {
                progress(ScanProgress(title: "Examinando fotos", detail: "\(index) de \(fetch.count)", fraction: 0.30 * Double(index) / Double(count)))
            }
            guard asset.mediaType == .image || asset.mediaType == .video else { return }
            let resources = PHAssetResource.assetResources(for: asset)
            let primary = resources.first { $0.type == .photo || $0.type == .video } ?? resources.first
            var local: Int64 = 0, cloud: Int64 = 0
            for resource in resources {
                if resource.isLocallyAvailable { local += resource.fileSizeBytes } else { cloud += resource.fileSizeBytes }
            }
            let primaryLocal = primary?.isLocallyAvailable ?? false
            entries.append(Entry(id: asset.localIdentifier, type: asset.mediaType,
                                 screenshot: asset.mediaSubtypes.contains(.photoScreenshot),
                                 screenRecording: asset.mediaSubtypes.contains(.videoScreenRecording),
                                 specialVideo: !asset.mediaSubtypes.isDisjoint(with: [.videoHighFrameRate, .videoTimelapse, .videoCinematic]),
                                 isPNG: primary?.uniformTypeIdentifier == UTType.png.identifier,
                                 favorite: asset.isFavorite,
                                 width: asset.pixelWidth, height: asset.pixelHeight, duration: asset.duration,
                                 date: asset.creationDate, name: primary?.originalFilename ?? "Sin nombre",
                                 primary: primary, primarySize: primaryLocal ? (primary?.fileSizeBytes ?? 0) : 0,
                                 onDevicePrimary: primaryLocal, localBytes: local, cloudBytes: cloud))
        }
        overview.examined = entries.count
        if cancel.isCancelled { return PhotoScanOutput(groups: [], overview: overview) }

        // 2. Confirm what is physically on the device (40 – 65 %). The system flag is a hint; asking for the bytes is the proof.
        let order = entries.indices.filter { entries[$0].onDevicePrimary && entries[$0].primary != nil && entries[$0].primarySize > 0 }
            .sorted { entries[$0].primarySize > entries[$1].primarySize }
        let started = Date()
        var next = 0
        var done = 0
        await withTaskGroup(of: (Int, Bool).self) { group in
            func launch() {
                guard next < order.count, Date().timeIntervalSince(started) < verifyBudget, !cancel.isCancelled else { return }
                let index = order[next]; next += 1
                let resource = entries[index].primary!
                group.addTask { (index, await LocalProbe.isOnDevice(resource)) }
            }
            for _ in 0..<12 { launch() }
            for await (index, onDevice) in group {
                done += 1
                entries[index].verified = true
                if !onDevice {
                    entries[index].cloudBytes += entries[index].localBytes
                    entries[index].localBytes = 0
                    entries[index].primarySize = 0
                    entries[index].onDevicePrimary = false
                }
                if done % 40 == 0 {
                    progress(ScanProgress(title: "Comprobando espacio real", detail: "\(done) de \(order.count) archivos",
                                          fraction: 0.30 + 0.20 * Double(done) / Double(max(order.count, 1))))
                }
                launch()
            }
        }
        overview.unverifiedLocality = order.count - done
        if cancel.isCancelled { return PhotoScanOutput(groups: [], overview: overview) }

        for entry in entries {
            overview.cloudBytes += entry.cloudBytes
            if entry.inCloudOnly { overview.cloudCount += 1 }
            switch (entry.type, entry.screenshot) {
            case (.video, _): overview.videoBytes += entry.localBytes; overview.videoCount += entry.localBytes > 0 ? 1 : 0
            case (_, true): overview.screenshotBytes += entry.localBytes; overview.screenshotCount += entry.localBytes > 0 ? 1 : 0
            default: overview.photoBytes += entry.localBytes; overview.photoCount += entry.localBytes > 0 ? 1 : 0
            }
        }
        overview.largest = entries.sorted { ($0.localBytes + $0.cloudBytes) > ($1.localBytes + $1.cloudBytes) }.prefix(30).map { item($0, detailPrefix: nil) }

        // 3. Exact duplicates among originals that are on the device (65 – 100 %): same type, pixel size, byte size and
        // duration, confirmed by a full SHA-256 of the original.
        progress(ScanProgress(title: "Buscando copias exactas", detail: "", fraction: 0.50))
        var buckets: [String: [Entry]] = [:]
        for entry in entries where entry.primarySize > 0 && entry.primary != nil && entry.onDevicePrimary && !kept.contains(entry.id) {
            buckets["\(entry.type.rawValue)|\(entry.width)x\(entry.height)|\(entry.primarySize)|\(Int(entry.duration.rounded()))", default: []].append(entry)
        }
        let candidates = buckets.values.filter { $0.count > 1 }.sorted { ($0.first?.primarySize ?? 0) > ($1.first?.primarySize ?? 0) }
        var budget = hashBudget
        var duplicates: [ScanItem] = []
        var clusteredIDs = Set<String>()
        for (index, bucket) in candidates.enumerated() {
            if cancel.isCancelled { break }
            let size = bucket[0].primarySize
            if size * Int64(bucket.count) > budget { overview.unverifiedCandidates += bucket.count; continue }
            budget -= size * Int64(bucket.count)
            progress(ScanProgress(title: "Comparando copias", detail: "\(index + 1) de \(candidates.count) posibles grupos",
                                  fraction: 0.50 + 0.20 * Double(index) / Double(max(candidates.count, 1))))
            var clusters: [String: [Entry]] = [:]
            for entry in bucket {
                guard let resource = entry.primary, let digest = await sha256(of: resource) else { overview.unverifiedCandidates += 1; continue }
                clusters[digest, default: []].append(entry)
            }
            for cluster in clusters.values where cluster.count > 1 {
                let ordered = cluster.sorted { lhs, rhs in
                    if lhs.favorite != rhs.favorite { return lhs.favorite }
                    return (lhs.date ?? .distantFuture) < (rhs.date ?? .distantFuture)
                }
                let keeper = ordered[0]
                clusteredIDs.formUnion(ordered.map(\.id))
                for extra in ordered.dropFirst() { duplicates.append(item(extra, detailPrefix: "Idéntica a \(keeper.name)")) }
            }
        }
        duplicates.sort { $0.bytes > $1.bytes }

        // 4. Near-identical shots taken seconds apart (bursts, repeated attempts), compared with Vision feature prints.
        let similar = await similarPhotos(entries: entries, excluding: clusteredIDs.union(kept), cancel: cancel, progress: progress)
        clusteredIDs.formUnion(similar.clustered)

        // Screenshots (favourites are kept) and large videos. Only originals that take space here are proposed, and anything in a
        // duplicate cluster is left out, so the keeper of a cluster can never be selected through another group.
        let screenshots = entries.filter { !clusteredIDs.contains($0.id) && !kept.contains($0.id) && $0.screenshot && !$0.favorite && $0.type == .image && $0.localBytes > 0 }
            .sorted { $0.localBytes > $1.localBytes }.prefix(3000).map { item($0, detailPrefix: nil) }
        let videos = entries.filter { !clusteredIDs.contains($0.id) && !kept.contains($0.id) && $0.type == .video && !$0.favorite
                && $0.localBytes >= ($0.screenRecording ? min(largeVideoBytes, 30_000_000) : largeVideoBytes) }
            .sorted { $0.localBytes > $1.localBytes }.prefix(300).map { item($0, detailPrefix: nil) }

        // Videos that can be re-encoded to a lighter file: on the device, 1080p or more, high bitrate, not slo-mo/cinematic/timelapse.
        // Heavy PNG images (screenshots are PNG) can be re-saved as HEIC at the same pixel size.
        let optimizable: [ScanItem] = entries.filter {
            guard !kept.contains($0.id) else { return false }
            if $0.type == .video {
                return !$0.specialVideo && $0.localBytes >= largeVideoBytes
                    && CompressionEstimate.savings(bytes: $0.localBytes, duration: $0.duration, longSide: max($0.width, $0.height), preset: .hd1080) > 0
            }
            return $0.type == .image && $0.isPNG && $0.localBytes >= ImageRecompressor.minimumBytes
        }.map {
            var entryItem = item($0, detailPrefix: nil)
            entryItem.duration = $0.duration
            entryItem.longSide = max($0.width, $0.height)
            return entryItem
        }
        let compressible = Array(optimizable.sorted { CompressionEstimate.savings(for: $0, preset: .hd1080) > CompressionEstimate.savings(for: $1, preset: .hd1080) }.prefix(400))

        var groups: [ScanGroup] = []
        if !duplicates.isEmpty {
            groups.append(ScanGroup(kind: .duplicates, title: "Copias exactas",
                                    footer: "Contenido idéntico byte a byte. De cada grupo se conserva el favorito o el más antiguo; aquí solo aparecen las copias sobrantes.",
                                    symbol: "square.on.square", items: duplicates))
        }
        if !similar.items.isEmpty {
            groups.append(ScanGroup(kind: .similar, title: "Fotos muy parecidas",
                                    footer: "Hechas con segundos de diferencia y casi iguales (ráfagas, intentos repetidos). De cada serie se conserva el favorito o la más pesada. Mira las miniaturas antes de marcar.",
                                    symbol: "square.stack.3d.down.right", items: similar.items))
        }
        if !screenshots.isEmpty {
            groups.append(ScanGroup(kind: .screenshots, title: "Capturas de pantalla",
                                    footer: "Solo capturas que están de verdad en el iPhone. Las favoritas no aparecen. Revisa que no guarden algo que necesites.",
                                    symbol: "camera.viewfinder", items: Array(screenshots)))
        }
        if !videos.isEmpty {
            groups.append(ScanGroup(kind: .largeVideos, title: "Vídeos pesados",
                                    footer: "Ordenados por el espacio que ocupan en el iPhone. Los vídeos solo de iCloud y los favoritos no aparecen.",
                                    symbol: "video.fill", items: Array(videos)))
        }
        NSLog("SCAN entries=%d videos=%d stills=%d similarExtras=%d compressible=%d dupExtras=%d cloud=%d", entries.count, entries.filter { $0.type == .video }.count, entries.filter { $0.type == .image }.count, similar.items.count, compressible.count, duplicates.count, overview.cloudCount)
        return PhotoScanOutput(groups: groups, overview: overview, compressible: compressible)
    }

    private static func similarPhotos(entries: [Entry], excluding: Set<String>, cancel: CancelFlag,
                                      progress: @escaping @Sendable (ScanProgress) -> Void) async -> (items: [ScanItem], clustered: Set<String>) {
        // Windows of consecutive stills taken within 10 s of each other.
        let stills = entries.filter { $0.type == .image && !$0.screenshot && $0.localBytes > 0 && $0.date != nil && !excluding.contains($0.id) }
            .sorted { $0.date! < $1.date! }
        var windows: [[Entry]] = []
        var current: [Entry] = []
        for entry in stills {
            if let last = current.last, entry.date!.timeIntervalSince(last.date!) > 10 || current.count >= 40 {
                if current.count > 1 { windows.append(current) }
                current = []
            }
            current.append(entry)
        }
        if current.count > 1 { windows.append(current) }
        let total = windows.reduce(0) { $0 + $1.count }
        guard total > 0 else { return ([], []) }

        let started = Date()
        var processed = 0
        var items: [ScanItem] = []
        var clustered = Set<String>()
        for window in windows {
            if cancel.isCancelled || Date().timeIntervalSince(started) > similarBudget { break }
            progress(ScanProgress(title: "Buscando fotos parecidas", detail: "\(processed) de \(total) fotos",
                                  fraction: 0.70 + 0.30 * Double(processed) / Double(total)))
            processed += window.count
            var prints: [Signature?] = []
            for entry in window { prints.append(await signature(id: entry.id)) }
            var used = Set<Int>()
            for i in window.indices where !used.contains(i) {
                guard let seed = prints[i] else { continue }
                var group = [i]
                for j in window.indices where j > i && !used.contains(j) {
                    guard let other = prints[j] else { continue }
                    if seed.isNear(other) { group.append(j) }
                }
                guard group.count > 1 else { continue }
                used.formUnion(group)
                let ordered = group.map { window[$0] }.sorted { lhs, rhs in
                    if lhs.favorite != rhs.favorite { return lhs.favorite }
                    if lhs.localBytes != rhs.localBytes { return lhs.localBytes > rhs.localBytes }
                    return lhs.date! < rhs.date!
                }
                clustered.formUnion(ordered.map(\.id))
                for extra in ordered.dropFirst() { items.append(item(extra, detailPrefix: "Muy parecida a \(ordered[0].name)")) }
            }
        }
        return (items.sorted { $0.bytes > $1.bytes }, clustered)
    }

    /// Vision feature print plus a 16×16 grayscale thumbnail. Two independent signals must agree before two photos count as the same shot.
    private struct Signature {
        var print: VNFeaturePrintObservation
        var tiny: [UInt8]
        static let maxMeanDifference = 20.0
        func isNear(_ other: Signature) -> Bool {
            var distance: Float = 0
            guard (try? print.computeDistance(&distance, to: other.print)) != nil, distance < PhotoScanner.similarThreshold else { return false }
            let total = zip(tiny, other.tiny).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
            return Double(total) / Double(max(tiny.count, 1)) <= Signature.maxMeanDifference
        }
    }

    private static func signature(id: String) async -> Signature? {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { return nil }
        let image: CGImage? = await withCheckedContinuation { continuation in
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.resizeMode = .fast
            options.isNetworkAccessAllowed = false
            PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: 360, height: 360), contentMode: .aspectFit, options: options) { image, _ in
                continuation.resume(returning: image?.cgImage)
            }
        }
        guard let image else { return nil }
        let request = VNGenerateImageFeaturePrintRequest()
        #if targetEnvironment(simulator)
        request.usesCPUOnly = true // the simulator has no neural engine
        #endif
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        guard (try? handler.perform([request])) != nil else { return nil }
        guard let observation = request.results?.first else { return nil }
        var pixels = [UInt8](repeating: 0, count: 16 * 16)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 16,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: 16, height: 16))
            return true
        }
        return drawn ? Signature(print: observation, tiny: pixels) : nil
    }

    private static func item(_ entry: Entry, detailPrefix: String?) -> ScanItem {
        let kind: ScanItem.Kind = entry.type == .video ? .video : (entry.screenshot ? .screenshot : .photo)
        var parts: [String] = []
        if let detailPrefix { parts.append(detailPrefix) }
        if let date = entry.date { parts.append(date.formatted(date: .abbreviated, time: .omitted)) }
        if entry.type == .video { parts.append(Duration.seconds(entry.duration).formatted(.time(pattern: .minuteSecond))) }
        let cloud = entry.inCloudOnly
        if entry.screenRecording { parts.append("Grabación de pantalla") }
        if cloud { parts.append("Solo en iCloud") }
        return ScanItem(id: entry.id, title: entry.name, detail: parts.joined(separator: " · "),
                        bytes: cloud ? entry.cloudBytes : entry.localBytes, date: entry.date, kind: kind, inCloud: cloud)
    }

    private static func sha256(of resource: PHAssetResource) async -> String? {
        await withCheckedContinuation { continuation in
            let box = HashBox()
            let options = PHAssetResourceRequestOptions()
            options.isNetworkAccessAllowed = false
            PHAssetResourceManager.default().requestData(for: resource, options: options,
                dataReceivedHandler: { box.hasher.update(data: $0) },
                completionHandler: { error in
                    continuation.resume(returning: error == nil ? box.hasher.finalize().map { String(format: "%02x", $0) }.joined() : nil)
                })
        }
    }
}

/// Files picked by the user through the system document picker. The scan only reads metadata.
enum FolderScanner {
    static func scan(root: URL, minimumBytes: Int64, cancel: CancelFlag) -> (groups: [ScanGroup], examined: Int) {
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .isRegularFileKey, .contentModificationDateKey,
                                      .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys,
                                                          options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return ([], 0) }
        var local: [ScanItem] = []
        var downloaded: [ScanItem] = []
        var examined = 0
        let evictMinimum = max(minimumBytes / 5, 1_000_000)
        for case let url as URL in walker {
            if cancel.isCancelled { break }
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
            examined += 1
            let size = Int64(values.totalFileAllocatedSize ?? 0)
            var relative = url.path.replacingOccurrences(of: root.path, with: "")
            if relative.hasPrefix("/") { relative.removeFirst() }
            let modified = values.contentModificationDate?.formatted(date: .abbreviated, time: .omitted) ?? ""
            let detail = [relative, modified].filter { !$0.isEmpty }.joined(separator: " · ")
            if values.isUbiquitousItem == true {
                // iCloud Drive: only files fully downloaded take space here; removing the download keeps the file in iCloud.
                guard values.ubiquitousItemDownloadingStatus == .current, size >= evictMinimum else { continue }
                downloaded.append(ScanItem(id: url.path, title: url.lastPathComponent, detail: detail, bytes: size, date: values.contentModificationDate,
                                           kind: .file, fileURL: url, evictable: true))
            } else if size >= minimumBytes {
                local.append(ScanItem(id: url.path, title: url.lastPathComponent, detail: detail, bytes: size, date: values.contentModificationDate,
                                      kind: .file, fileURL: url))
            }
        }
        var groups: [ScanGroup] = []
        if !downloaded.isEmpty {
            groups.append(ScanGroup(kind: .icloudDrive, title: "Descargados de iCloud Drive",
                                    footer: "Quitar la descarga libera espacio en el iPhone y el archivo sigue en iCloud Drive: se vuelve a bajar al abrirlo. No se borra nada.",
                                    symbol: "icloud.and.arrow.down", items: Array(downloaded.sorted { $0.bytes > $1.bytes }.prefix(300))))
        }
        if !local.isEmpty {
            groups.append(ScanGroup(kind: .files, title: "Archivos grandes en «\(root.lastPathComponent)»",
                                    footer: "Se mueven a «Eliminados recientemente» de Archivos cuando la ubicación lo permite; si no, se conservan.",
                                    symbol: "doc.fill", items: Array(local.sorted { $0.bytes > $1.bytes }.prefix(300))))
        }
        return (groups, examined)
    }
}
