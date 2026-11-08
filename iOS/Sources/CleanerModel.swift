import SwiftUI
import Photos
import WidgetKit

@MainActor
final class CleanerModel: ObservableObject {
    enum Phase: Equatable { case idle, working(ScanProgress), review, done, nothing, kept(Int) }
    enum ReviewMode { case photos, folder }

    @Published var disk: DiskInfo? = DiskInfo.read()
    @Published var phase: Phase = .idle { didSet { syncLiveActivity() } }
    @Published var groups: [ScanGroup] = []
    @Published var folderGroups: [ScanGroup] = []
    /// Bytes moved to Recently Deleted that Photos still holds until it is emptied (the system offers no way to empty it from an app).
    @Published var awaitingEmptyBytes: Int64 = Int64(UserDefaults.standard.integer(forKey: "awaitingEmptyBytes"))
    private var awaitingBase: Int64 = Int64(UserDefaults.standard.integer(forKey: "awaitingBase"))
    @Published var selection: Set<String> = []
    @Published var overview: LibraryOverview?
    @Published var result: CleanResult?
    @Published var notice: String?
    @Published var photoStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    @Published var showReview = false
    @Published var showCompress = false
    @Published var compressible: [ScanItem] = []
    /// Originals whose compressed copy is already saved but that the user has not moved to Recently Deleted yet.
    @Published var pendingOriginals: [CompressedVideo] = []
    @Published var reviewMode: ReviewMode = .photos
    @Published var history = HistoryStore.load()
    @Published var kept = KeptStore.load()

    private let live = LiveActivityController()
    private var task: Task<Void, Never>?
    private var cancel = CancelFlag()
    private var scopedFolder: URL?

    var largeVideoBytes: Int64 {
        // Launch arguments (-largeVideoMB 10) arrive as strings in the argument domain.
        let megabytes = UserDefaults.standard.string(forKey: "largeVideoMB").flatMap { Int($0) } ?? 100
        return Int64(max(0, megabytes)) * 1_000_000
    }
    var currentGroups: [ScanGroup] { reviewMode == .folder ? folderGroups : groups }
    var selectedItems: [ScanItem] { currentGroups.flatMap(\.items).filter { selection.contains($0.id) } }
    var selectedBytes: Int64 { selectedItems.reduce(0) { $0 + $1.bytes } }
    var reviewableBytes: Int64 { groups.reduce(0) { $0 + $1.bytes } }
    var isWorking: Bool { if case .working = phase { return true }; return false }
    var progress: ScanProgress? { if case .working(let value) = phase { return value }; return nil }
    var photoAccessDenied: Bool { photoStatus == .denied || photoStatus == .restricted }

    func refreshDisk() {
        guard let info = DiskInfo.read() else { return }
        disk = info
        if awaitingEmptyBytes > 0, info.available - awaitingBase >= Int64(Double(awaitingEmptyBytes) * 0.8) { markEmptied() }
        history.record(info)
        WidgetCenter.shared.reloadAllTimelines()
    }

    func noteMovedToRecentlyDeleted(_ bytes: Int64, baseline: Int64?) {
        guard bytes > 0 else { return }
        if awaitingEmptyBytes == 0 { awaitingBase = baseline ?? disk?.available ?? 0 }
        awaitingEmptyBytes += bytes
        persistAwaiting()
    }

    func markEmptied() { awaitingEmptyBytes = 0; persistAwaiting() }

    private func persistAwaiting() {
        UserDefaults.standard.set(Int(awaitingEmptyBytes), forKey: "awaitingEmptyBytes")
        UserDefaults.standard.set(Int(awaitingBase), forKey: "awaitingBase")
    }

    private func syncLiveActivity() {
        live.sync(phase, available: disk?.available ?? 0, reviewCount: groups.reduce(0) { $0 + $1.items.count },
                  reviewBytes: reviewableBytes, result: result)
    }

    // MARK: Main action

    func primaryAction() {
        switch phase {
        case .working: stop()
        case .review: reviewMode = .photos; showReview = true
        default: startClean()
        }
    }

    func stop() { cancel.cancel() }

    func startClean() {
        guard task == nil else { return }
        result = nil
        notice = nil
        cancel = CancelFlag()
        task = Task {
            await runClean()
            task = nil
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "autoCompress"), !compressible.isEmpty { compress(compressible, preset: .hd1080) }
            #endif
        }
    }

    private func runClean() async {
        refreshDisk()
        phase = .working(ScanProgress(title: "Limpiando temporales de la app", fraction: 0))
        let appFreed = await Task.detached { AppCaches.clear() }.value

        var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if status == .notDetermined {
            phase = .working(ScanProgress(title: "Esperando tu permiso para Fotos"))
            status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        }
        photoStatus = status
        guard status == .authorized || status == .limited else {
            phase = .idle
            notice = "Sin acceso a Fotos no puedo buscar copias, capturas ni vídeos pesados. Puedes concederlo en Ajustes."
            return
        }

        phase = .working(ScanProgress(title: "Examinando fotos y vídeos", fraction: 0))
        let threshold = largeVideoBytes
        let keptIDs = kept.ids
        let flag = cancel
        let report: @Sendable (ScanProgress) -> Void = { [weak self] update in
            Task { @MainActor in
                guard let self, self.isWorking else { return }
                self.phase = .working(update)
            }
        }
        let output = await Task.detached(priority: .userInitiated) {
            await PhotoScanner.scan(largeVideoBytes: threshold, kept: keptIDs, cancel: flag, progress: report)
        }.value

        if flag.isCancelled { phase = .idle; return }
        overview = output.overview
        groups = output.groups
        compressible = output.compressible
        selection = []
        refreshDisk()
        if output.overview.limitedAccess { notice = "Acceso limitado a Fotos: solo se analizan las fotos que elegiste." }
        if output.overview.cloudCount > 0 {
            let extra = "\(output.overview.cloudCount) elementos (\(Format.bytes(output.overview.cloudBytes))) viven solo en iCloud y no ocupan espacio en el iPhone; no se proponen para borrar."
            notice = [notice, extra].compactMap { $0 }.joined(separator: " ")
        }
        if output.overview.unverifiedCandidates > 0 {
            let extra = "\(output.overview.unverifiedCandidates) posibles copias no se verificaron (están en iCloud o superan el límite de lectura) y se conservan."
            notice = [notice, extra].compactMap { $0 }.joined(separator: " ")
        }
        if output.groups.isEmpty {
            phase = .nothing
            if !output.compressible.isEmpty { notice = [notice, "No hay nada que borrar, pero puedes comprimir vídeos pesados sin perderlos."].compactMap { $0 }.joined(separator: " ") }
            if appFreed > 0 { notice = [notice, "Temporales de la app liberados: \(Format.bytes(appFreed))."].compactMap { $0 }.joined(separator: " ") }
        } else {
            phase = .review
            reviewMode = .photos
            showReview = true
        }
    }

    // MARK: Files folder

    func scanFolder(_ url: URL) {
        guard task == nil else { return }
        closeFolderScope()
        guard url.startAccessingSecurityScopedResource() else {
            notice = "No tengo permiso para leer esa carpeta."
            return
        }
        scopedFolder = url
        cancel = CancelFlag()
        let flag = cancel
        phase = .working(ScanProgress(title: "Examinando «\(url.lastPathComponent)»"))
        task = Task {
            let outcome = await Task.detached(priority: .userInitiated) {
                FolderScanner.scan(root: url, minimumBytes: 25_000_000, cancel: flag)
            }.value
            task = nil
            phase = groups.isEmpty ? .idle : .review
            guard !flag.isCancelled else { closeFolderScope(); return }
            if !outcome.groups.isEmpty {
                folderGroups = outcome.groups
                selection = []
                reviewMode = .folder
                showReview = true
            } else {
                closeFolderScope()
                notice = "No hay archivos grandes (más de 25 MB) ni descargas de iCloud Drive que quitar en esa carpeta (\(outcome.examined) examinados)."
            }
        }
    }

    func closeFolderScope() {
        scopedFolder?.stopAccessingSecurityScopedResource()
        scopedFolder = nil
        if reviewMode == .folder { selection = [] }
        folderGroups = []
    }

    func dismissReview() {
        showReview = false
        if reviewMode == .folder { closeFolderScope(); reviewMode = .photos }
    }

    // MARK: Compression

    var compressionPotential: Int64 {
        compressible.reduce(0) { $0 + CompressionEstimate.savings(for: $1, preset: .hd1080) }
    }

    func compress(_ items: [ScanItem], preset: CompressionPreset) {
        guard !items.isEmpty, task == nil else { return }
        result = nil
        notice = nil
        cancel = CancelFlag()
        task = Task { await runCompression(items, preset: preset); task = nil }
    }

    private func runCompression(_ items: [ScanItem], preset: CompressionPreset) async {
        let flag = cancel
        var done: [CompressedVideo] = []
        var skipped = 0
        for (index, item) in items.enumerated() {
            if flag.isCancelled { break }
            let total = Double(items.count)
            let verb = item.kind == .video ? "Comprimiendo vídeo" : "Convirtiendo a HEIC"
            phase = .working(ScanProgress(title: "\(verb) \(index + 1) de \(items.count)", detail: item.title, fraction: Double(index) / total))
            let report: @Sendable (Double) -> Void = { [weak self] part in
                Task { @MainActor in
                    guard let self, self.isWorking else { return }
                    self.phase = .working(ScanProgress(title: "\(verb) \(index + 1) de \(items.count)", detail: item.title,
                                                       fraction: (Double(index) + part) / total))
                }
            }
            do {
                if item.kind == .video {
                    done.append(try await VideoCompressor.compress(item: item, preset: preset, cancel: flag, progress: report))
                } else {
                    done.append(try await ImageRecompressor.recompress(item: item, cancel: flag))
                }
            } catch VideoCompressor.Failure.cancelled {
                break
            } catch {
                NSLog("OPTIMIZE failed for %@: %@", item.title, "\(error)")
                skipped += 1
            }
        }
        let finished = Set(done.map(\.originalID))
        compressible.removeAll { finished.contains($0.id) }
        if skipped > 0 { notice = "\(skipped) elementos no se optimizaron (no ahorraban lo suficiente o no se pudieron procesar) y se conservan tal cual." }
        guard !done.isEmpty else { phase = phaseAfterWork(); return }
        pendingOriginals += done
        await finishPending()
    }

    /// Moves the originals of already-compressed videos to Recently Deleted (one system confirmation).
    func finishPending() async {
        let batch = pendingOriginals
        guard !batch.isEmpty else { return }
        let before = DiskInfo.read()
        phase = .working(ScanProgress(title: "Moviendo los originales a Eliminados recientemente"))
        let fetched = PHAsset.fetchAssets(withLocalIdentifiers: batch.map(\.originalID), options: nil)
        var assets: [PHAsset] = []
        fetched.enumerateObjects { asset, _, _ in assets.append(asset) }
        do {
            try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.deleteAssets(assets as NSArray) }
        } catch {
            notice = "Se guardaron \(batch.count) copias comprimidas, pero los originales siguen en tu fototeca: hasta que los muevas a «Eliminados recientemente» no se libera espacio."
            phase = phaseAfterWork()
            return
        }
        pendingOriginals = []
        refreshDisk()
        let originalBytes = batch.reduce(0) { $0 + $1.originalBytes }
        let saved = originalBytes - batch.reduce(0) { $0 + $1.newBytes }
        let outcome = CleanResult(movedBytes: originalBytes, itemCount: batch.count,
                                  measuredChange: (DiskInfo.read()?.available ?? 0) - (before?.available ?? 0),
                                  lines: [.init(label: "Optimizados (HEIC / vídeo ligero)", bytes: saved, count: batch.count)], savedBytes: saved)
        history.add(outcome)
        result = outcome
        noteMovedToRecentlyDeleted(originalBytes, baseline: before?.available)
        phase = .done
    }

    func startFinishPending() {
        guard task == nil else { return }
        task = Task { await finishPending(); task = nil }
    }

    private func phaseAfterWork() -> Phase { groups.isEmpty ? .idle : .review }

    // MARK: Keep everything

    /// «Conservar todo»: nothing is deleted and these items are not suggested again.
    func keepAll() {
        let items = currentGroups.flatMap(\.items)
        guard !items.isEmpty else { return }
        if reviewMode == .photos {
            kept.keep(items.filter(\.isAsset).map(\.id))
            groups = []
        }
        selection = []
        let count = items.count
        closeFolderScope()
        reviewMode = .photos
        showReview = false
        phase = .kept(count)
    }

    func resetKept() { kept.reset() }

    // MARK: Selection

    func toggle(_ item: ScanItem) {
        if selection.contains(item.id) { selection.remove(item.id) } else { selection.insert(item.id) }
    }
    func setAll(_ group: ScanGroup, selected: Bool) {
        let ids = Set(group.items.map(\.id))
        if selected { selection.formUnion(ids) } else { selection.subtract(ids) }
    }

    // MARK: Apply

    func applySelection() {
        let chosen = selectedItems
        guard !chosen.isEmpty, task == nil else { return }
        task = Task { await apply(chosen); task = nil }
    }

    private func apply(_ chosen: [ScanItem]) async {
        let before = DiskInfo.read()
        phase = .working(ScanProgress(title: "Moviendo a Eliminados recientemente"))
        var moved: [ScanItem] = []
        var failures = 0

        let assetItems = chosen.filter(\.isAsset)
        if !assetItems.isEmpty {
            let fetched = PHAsset.fetchAssets(withLocalIdentifiers: assetItems.map(\.id), options: nil)
            var assets: [PHAsset] = []
            fetched.enumerateObjects { asset, _, _ in assets.append(asset) }
            do {
                try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.deleteAssets(assets as NSArray) }
                let found = Set(assets.map(\.localIdentifier))
                moved += assetItems.filter { found.contains($0.id) }
                failures += assetItems.count - assets.count
            } catch {
                let nsError = error as NSError
                if nsError.domain == PHPhotosErrorDomain, nsError.code == PHPhotosError.userCancelled.rawValue {
                    phase = .review
                    return
                }
                failures += assetItems.count
                notice = "No se pudo mover a Eliminados recientemente: \(error.localizedDescription)"
            }
        }
        for item in chosen where !item.isAsset {
            guard let url = item.fileURL else { failures += 1; continue }
            do {
                if item.evictable { try FileManager.default.evictUbiquitousItem(at: url) }
                else { try FileManager.default.trashItem(at: url, resultingItemURL: nil) }
                moved.append(item)
            } catch { failures += 1 }
        }

        let movedIDs = Set(moved.map(\.id))
        groups = groups.map { var g = $0; g.items.removeAll { movedIDs.contains($0.id) }; return g }.filter { !$0.items.isEmpty }
        folderGroups = folderGroups.map { var g = $0; g.items.removeAll { movedIDs.contains($0.id) }; return g }.filter { !$0.items.isEmpty }
        selection.subtract(movedIDs)

        refreshDisk()
        let after = DiskInfo.read()
        let lines = Dictionary(grouping: moved, by: { Self.label($0) }).map { label, items in
            CleanResult.Line(label: label, bytes: items.reduce(0) { $0 + $1.bytes }, count: items.count)
        }.sorted { $0.bytes > $1.bytes }
        // Only photos and files moved to a trash wait for it to be emptied; evicted iCloud Drive files free space at once.
        noteMovedToRecentlyDeleted(moved.filter { $0.isAsset }.reduce(0) { $0 + $1.bytes }, baseline: before?.available)
        let outcome = CleanResult(movedBytes: moved.reduce(0) { $0 + $1.bytes }, itemCount: moved.count,
                                  measuredChange: (after?.available ?? 0) - (before?.available ?? 0), lines: lines, failures: failures)
        if outcome.itemCount > 0 { history.add(outcome); result = outcome }
        closeFolderScope()
        reviewMode = .photos
        showReview = false
        phase = outcome.itemCount > 0 ? .done : (groups.isEmpty ? .nothing : .review)
    }

    private static func label(_ item: ScanItem) -> String {
        if item.evictable { return "Descargas de iCloud Drive" }
        switch item.kind {
        case .photo: return "Fotos"
        case .screenshot: return "Capturas"
        case .video: return "Vídeos"
        case .file: return "Archivos"
        }
    }
}
