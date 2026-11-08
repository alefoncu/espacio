import Foundation
import CoreServices

public struct ChangeSnapshot: Codable, Sendable {
    public var latestEventID: UInt64 = 0
    public var dirtyHierarchies: Set<String> = []
    public var requiresFullRescan = true
    public var reason = "Historial no disponible; realizar análisis completo."
    public init() {}
    public mutating func record(path: String, flags: UInt32, eventID: UInt64) {
        latestEventID = max(latestEventID, eventID)
        let lost = UInt32(kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagUserDropped | kFSEventStreamEventFlagKernelDropped | kFSEventStreamEventFlagEventIdsWrapped | kFSEventStreamEventFlagRootChanged | kFSEventStreamEventFlagUnmount)
        if flags & lost != 0 || dirtyHierarchies.count >= 512 {
            requiresFullRescan = true; reason = "Eventos incompletos o volumen cambiado: volver a analizar."
        }
        if dirtyHierarchies.count < 512 { dirtyHierarchies.insert(path) }
    }
}
private final class ChangeState: @unchecked Sendable {
    let lock = NSLock()
    var snapshot = ChangeSnapshot()
    func read() -> ChangeSnapshot { lock.lock(); defer { lock.unlock() }; return snapshot }
    func apply(_ block: (inout ChangeSnapshot) -> Void) { lock.lock(); defer { lock.unlock() }; block(&snapshot) }
}
public final class FileSystemChangeTracker: @unchecked Sendable {
    // Stream lifecycle is confined to the owner's main actor; callback state is locked.
    private let state = ChangeState()
    private var stream: FSEventStreamRef?
    private let lifecycleLock = NSRecursiveLock()
    public init() {}
    public func start(roots: [URL], previousEventID: UInt64? = nil) {
        lifecycleLock.lock(); defer { lifecycleLock.unlock() }
        stop()
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(state).toOpaque(), retain: { raw in
            guard let raw else { return nil }
            _ = Unmanaged<ChangeState>.fromOpaque(raw).retain(); return raw
        }, release: { raw in
            if let raw { Unmanaged<ChangeState>.fromOpaque(raw).release() }
        }, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, raw, count, paths, flags, ids in
            guard let raw else { return }
            let state = Unmanaged<ChangeState>.fromOpaque(raw).takeUnretainedValue()
            let strings = unsafeBitCast(paths, to: NSArray.self) as? [String] ?? []
            state.apply { snapshot in
                for i in 0..<min(count, strings.count) { snapshot.record(path: strings[i], flags: flags[i], eventID: ids[i]) }
            }
        }
        stream = FSEventStreamCreate(kCFAllocatorDefault, callback, &context, roots.map(\.path) as CFArray, previousEventID ?? FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 2, FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagWatchRoot | kFSEventStreamCreateFlagIgnoreSelf))
        if let stream {
            FSEventStreamSetDispatchQueue(stream, DispatchQueue(label: "local.storageautopilot.fsevents", qos: .utility))
            if !FSEventStreamStart(stream) { stop() }
        }
    }
    public func snapshot() -> ChangeSnapshot { state.read() }
    public func markScanCompleted(startedEventID: UInt64) {
        state.apply { s in
            // Events arriving during scanning invalidate an incremental baseline.
            if s.latestEventID <= startedEventID {
                s.dirtyHierarchies = []; s.requiresFullRescan = false
                s.reason = "Jerarquías vigiladas; los archivos se revalidan siempre."
            }
        }
    }
    public func invalidate(reason: String) { state.apply { $0.requiresFullRescan = true; $0.reason = reason } }
    public func stop() {
        lifecycleLock.lock(); defer { lifecycleLock.unlock() }
        if let stream { FSEventStreamStop(stream); FSEventStreamInvalidate(stream); FSEventStreamRelease(stream); self.stream = nil }
    }
    deinit { stop() }
}
@MainActor public final class SpotlightAccelerator {
    private let query = NSMetadataQuery()
    private var observer: NSObjectProtocol?
    public private(set) var urls: [URL] = []
    public private(set) var status = "No iniciado"
    public init() {}
    public func start(home: URL) {
        stop()
        query.searchScopes = [home.path]
        query.predicate = NSPredicate(format: "%K >= %lld", NSMetadataItemFSSizeKey, 100_000_000)
        observer = NotificationCenter.default.addObserver(forName: .NSMetadataQueryDidFinishGathering, object: query, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.finished(home: home) }
        }
        status = query.start() ? "Buscando metadatos grandes" : "Spotlight no disponible; continúa el scanner directo"
    }
    private func finished(home: URL) {
        query.disableUpdates()
        urls = query.results.prefix(500).compactMap { value in
            guard let item = value as? NSMetadataItem, let path = item.value(forAttribute: NSMetadataItemPathKey) as? String else { return nil }
            let url = URL(fileURLWithPath: path)
            guard PathPolicy.contains(home, url), (try? FileFingerprint.read(url)) != nil else { return nil }
            return url
        }
        status = "\(urls.count) pistas; se confirman mediante el filesystem"
        query.stop()
    }
    public func stop() { query.stop(); if let observer { NotificationCenter.default.removeObserver(observer); self.observer = nil } }
}
