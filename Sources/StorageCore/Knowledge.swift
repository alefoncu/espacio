import Foundation

public struct KnowledgeLocation: Codable, Sendable {
    public let path: String
    public let category: Category
    public let meaning: String
    public let bundleIDs: [String]
    public let regenerable: Bool
}
public struct RuleDatabase: Codable, Sendable {
    public let schemaVersion: Int
    public let ruleVersion: String
    public let locations: [KnowledgeLocation]
    public static func bundled() -> RuleDatabase {
        guard let data = try? RuleResources.data(named: "Knowledge"), let db = try? JSONDecoder().decode(Self.self, from: data),
              db.schemaVersion == 1, db.locations.count <= 512, db.locations.allSatisfy({ !$0.path.hasPrefix("/") && !$0.path.split(separator: "/").contains("..") }) else { return Self(schemaVersion: 1, ruleVersion: "UNAVAILABLE", locations: []) }
        return db
    }
    public func location(for url: URL, home: URL) -> KnowledgeLocation? {
        locations.sorted { $0.path.count > $1.path.count }.first {
            PathPolicy.contains(home.appendingPathComponent($0.path), url)
        }
    }
}
/// Prepared once per scan; lookup walks parents instead of sorting every rule per file.
public struct KnowledgeMatcher: Sendable {
    private let locationsByPath: [String: KnowledgeLocation]
    public init(database: RuleDatabase, home: URL) {
        var paths: [String: KnowledgeLocation] = [:]
        for location in database.locations {
            let path = PathPolicy.standardizedPath(home.appendingPathComponent(location.path, isDirectory: true))
            if paths[path] == nil { paths[path] = location }
        }
        locationsByPath = paths
    }
    public func location(for url: URL) -> KnowledgeLocation? {
        var path = PathPolicy.standardizedPath(url)
        while true {
            if let location = locationsByPath[path] { return location }
            if path == "/" { return nil }
            path = (path as NSString).deletingLastPathComponent
            if path.isEmpty { return nil }
        }
    }
}
public struct ApplicationRecord: Identifiable, Codable, Sendable {
    public var id: String { url.path }
    public let url: URL
    public let bundleID: String
    public let version: String?
    public let vendor: String?
    public let isRunning: Bool
}
public struct ApplicationInventory: Sendable {
    public init() {}
    public func scan(roots: [URL], runningBundleIDs: Set<String> = []) -> [ApplicationRecord] {
        var apps: [ApplicationRecord] = []
        var seen = Set<String>()
        for root in roots {
            guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isPackageKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles], errorHandler: { _, _ in true }) else { continue }
            for case let url as URL in enumerator {
                if Task.isCancelled || apps.count >= 5_000 { break }
                let values = try? url.resourceValues(forKeys: [.isPackageKey, .isSymbolicLinkKey])
                if values?.isSymbolicLink == true { enumerator.skipDescendants(); continue }
                if url.pathExtension == "app" {
                    enumerator.skipDescendants()
                    guard !PathPolicy.hasSymlinkAncestor(url), seen.insert(url.path).inserted,
                          let bundle = Bundle(url: url), let id = bundle.bundleIdentifier else { continue }
                    apps.append(ApplicationRecord(url: url, bundleID: id, version: bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String, vendor: nil, isRunning: runningBundleIDs.contains(id)))
                } else if values?.isPackage == true { enumerator.skipDescendants() }
            }
        }
        return apps
    }
}
public struct ImportanceEngine: Sendable {
    public init() {}
    public func evaluate(_ c: StorageCandidate) -> Importance {
        if c.recommendedAction == .protected || c.projectContext != nil { return .critical }
        if !c.finderTags.isEmpty || c.category == .personal || c.category == .creative || c.category == .iosBackups { return .important }
        if c.category == .caches && c.evidence.contains("REGENERABLE_KNOWLEDGE") { return .low }
        return .normal
    }
}
public struct SystemDataAnalysis: Sendable {
    public let classified: [Category: Int64]
    public let explainedBytes: Int64
    public let unknownBytes: Int64
    public let appleReportedBytes: Int64? // No documented source for Apple's private category.
    public let systemManagedExplanation: String
}
public struct SystemDataAnalyzer: Sendable {
    public init() {}
    public func analyze(_ report: ScanReport) -> SystemDataAnalysis {
        let categories: Set<Category> = [.caches, .logs, .temporary, .applicationSupport, .containers, .groupContainers, .developer, .packageManagers, .docker, .virtualization, .aiModels, .iosBackups, .appLeftovers, .cloud, .systemManaged]
        let known = report.categoryBytes.filter { categories.contains($0.key) }
        return SystemDataAnalysis(classified: known, explainedBytes: known.values.reduce(0, +), unknownBytes: report.unknownBytes, appleReportedBytes: nil, systemManagedExplanation: "APFS, instantáneas y almacenamiento administrado por macOS no se equiparan a archivos recuperables.")
    }
}
