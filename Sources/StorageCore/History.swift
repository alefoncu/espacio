import Foundation
import Darwin

public struct HistorySample: Codable, Sendable {
    public let timestamp: Date
    public let freeBytes: Int64
    public let categoryBytes: [Category: Int64]
    public let rootBytes: [String: Int64]
    public let complete: Bool
    public let scope: String
}
public struct GrowthFinding: Identifiable, Sendable {
    public var id: String { category.rawValue }
    public let category: Category
    public let growthBytes: Int64
    public let days: Double
    public let reason: String
}
public struct RootCauseEngine: Sendable {
    public init() {}
    public func analyze(_ history: [HistorySample]) -> [GrowthFinding] {
        guard let last = history.last else { return [] }
        // Only compare matching coverage; a bigger scan is not evidence of storage growth.
        guard let previous = history.dropLast().last(where: { $0.scope == last.scope && $0.complete && last.complete }) else { return [] }
        guard last.timestamp > previous.timestamp else { return [] }
        let days = max(1.0 / 24, last.timestamp.timeIntervalSince(previous.timestamp) / 86_400)
        return last.categoryBytes.compactMap { category, size in
            guard let old = previous.categoryBytes[category], size >= 0, old >= 0, size > old, size - old > 100_000_000 else { return nil }
            return GrowthFinding(category: category, growthBytes: size - old, days: days, reason: "Crecimiento observado entre análisis comparables; actividad concreta de la aplicación aún sin atribuir.")
        }.sorted { $0.growthBytes > $1.growthBytes }
    }
}
public enum LocalStoreError: Error { case unsafeLocation, oversizedData }
public struct BoundedLocalStore: Sendable {
    public let directory: URL
    public let maxBytes: Int
    public init(directory: URL? = nil, maxBytes: Int = 2_000_000) {
        self.directory = directory ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/StorageAutopilot")
        self.maxBytes = maxBytes
    }
    public func read<T: Decodable>(_ name: String, as type: T.Type) throws -> T? {
        try validateName(name)
        let parent: Int32
        do { parent = try openDirectory(create: false) }
        catch let error as NSError where error.domain == NSPOSIXErrorDomain && error.code == Int(ENOENT) { return nil }
        defer { close(parent) }
        let fd = openat(parent, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        if fd < 0 && errno == ENOENT { return nil }
        guard fd >= 0 else { throw LocalStoreError.unsafeLocation }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & UInt16(S_IFMT) == UInt16(S_IFREG), info.st_nlink == 1,
              info.st_uid == getuid(), info.st_size >= 0, info.st_size <= maxBytes else { throw LocalStoreError.unsafeLocation }
        var bytes = [UInt8](repeating: 0, count: Int(info.st_size))
        var offset = 0
        while offset < bytes.count {
            let remaining = bytes.count - offset
            let count = bytes.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress!.advanced(by: offset), remaining) }
            guard count > 0 else { throw LocalStoreError.unsafeLocation }; offset += count
        }
        var after = stat()
        guard fstat(fd, &after) == 0, FileFingerprint(info) == FileFingerprint(after) else { throw LocalStoreError.unsafeLocation }
        return try JSONDecoder().decode(type, from: Data(bytes))
    }
    public func write<T: Encodable>(_ value: T, name: String) throws {
        try validateName(name)
        let data = try JSONEncoder().encode(value)
        guard data.count <= maxBytes else { throw LocalStoreError.oversizedData }
        let parent = try openDirectory(create: true)
        defer { close(parent) }
        let temporaryName = ".pending-" + UUID().uuidString
        let fd = openat(parent, temporaryName, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw LocalStoreError.unsafeLocation }
        defer { close(fd); unlinkat(parent, temporaryName, 0) }
        var offset = 0
        while offset < data.count {
            let count = data.withUnsafeBytes { Darwin.write(fd, $0.baseAddress!.advanced(by: offset), data.count - offset) }
            guard count > 0 else { throw LocalStoreError.unsafeLocation }; offset += count
        }
        guard fsync(fd) == 0 else { throw LocalStoreError.unsafeLocation }
        var existing = stat()
        if fstatat(parent, name, &existing, AT_SYMLINK_NOFOLLOW) == 0 {
            guard existing.st_mode & UInt16(S_IFMT) == UInt16(S_IFREG), existing.st_nlink == 1, existing.st_uid == getuid() else { throw LocalStoreError.unsafeLocation }
        } else if errno != ENOENT { throw LocalStoreError.unsafeLocation }
        // renameat replaces the named entry itself; it never follows a destination symlink.
        guard renameat(parent, temporaryName, parent, name) == 0 else { throw LocalStoreError.unsafeLocation }
        _ = fsync(parent)
    }
    private func openDirectory(create: Bool) throws -> Int32 {
        guard directory.isFileURL, directory.path.hasPrefix("/") else { throw LocalStoreError.unsafeLocation }
        let parts = directory.pathComponents.filter { $0 != "/" }
        var fd = open("/", O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard fd >= 0 else { throw LocalStoreError.unsafeLocation }
        do {
            for part in parts {
                guard part != "..", part != "." else { throw LocalStoreError.unsafeLocation }
                if create && mkdirat(fd, part, 0o700) != 0 && errno != EEXIST { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
                let next = openat(fd, part, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
                guard next >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
                close(fd); fd = next
            }
            var info = stat()
            guard fstat(fd, &info) == 0, info.st_uid == getuid(), info.st_mode & 0o022 == 0 else { throw LocalStoreError.unsafeLocation }
            return fd
        } catch { close(fd); throw error }
    }
    private func validateName(_ name: String) throws {
        guard !name.isEmpty, name.count < 80, !name.contains("/"), !name.contains("..") else { throw LocalStoreError.unsafeLocation }
    }
}
public actor StorageHistory {
    private let store: BoundedLocalStore
    public init(store: BoundedLocalStore = BoundedLocalStore()) { self.store = store }
    public func samples() throws -> [HistorySample] { try store.read("history.json", as: [HistorySample].self) ?? [] }
    public func record(_ report: ScanReport, capacity: Capacity) throws {
        // Avoid growing diagnostics while the machine has almost no free storage.
        guard capacity.available > 1_000_000 else { return }
        var history = try samples()
        history.append(HistorySample(timestamp: Date(), freeBytes: capacity.available, categoryBytes: report.categoryBytes, rootBytes: report.rootSizes, complete: report.isComplete, scope: report.rootSizes.keys.sorted().joined(separator: "|")))
        history = Array(history.suffix(90))
        try store.write(history, name: "history.json")
    }
}
public enum UserPolicyKind: String, Codable, Sendable { case neverTouch, keepLocal, alwaysArchive, autoCleanCategory, ignore }
public struct UserPolicy: Identifiable, Codable, Sendable {
    public let id: UUID
    public let kind: UserPolicyKind
    public let root: URL?
    public let category: Category?
    public let created: Date
    public let explicitApproval: Bool
}
public struct UserBehaviourEngine: Sendable {
    public init() {}
    public func apply(_ policies: [UserPolicy], to input: StorageCandidate) -> StorageCandidate {
        var c = input
        if c.recommendedAction == .protected { return c }
        let matching = policies.filter { policy in
            let withinRoot = policy.root.map { PathPolicy.contains($0, c.url) } ?? true
            let withinCategory = policy.category.map { $0 == c.category } ?? true
            return policy.explicitApproval && (policy.root != nil || policy.category != nil) && withinRoot && withinCategory
        }
        if matching.contains(where: { $0.kind == .neverTouch }) { c.recommendedAction = .protected; c.decisionReason = "Protección explícita del usuario." }
        else if matching.contains(where: { $0.kind == .keepLocal }) { c.recommendedAction = .keepLocal; c.isPinned = true }
        else if matching.contains(where: { $0.kind == .ignore }) { c.recommendedAction = .ignore }
        else if matching.contains(where: { $0.kind == .alwaysArchive || $0.kind == .autoCleanCategory }) {
            c.evidence.append("EXPLICIT_USER_POLICY")
            // Learning is a signal, never authorization to bypass validated rollout/safety rules.
            c.recommendedAction = .askUser
        }
        return c
    }
}
