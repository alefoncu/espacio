import Foundation
import Darwin

public struct DirectScanner: Sendable {
    public let limit: Int
    public let retainLimit: Int
    public let resourceBudget: ResourceBudget?
    public init(limit: Int = 500_000, retainLimit: Int = 25_000, resourceBudget: ResourceBudget? = nil) { self.limit = limit; self.retainLimit = retainLimit; self.resourceBudget = resourceBudget }
    public func scan(roots: [URL], home: URL, applications: [ApplicationRecord] = [], currentDirectory: @Sendable (URL) -> Void = { _ in }, rootProgress: @Sendable (Int, Int) -> Void = { _, _ in }, progress: @Sendable (Int) -> Void = { _ in }) -> ScanReport {
        var report = ScanReport()
        var retention = CandidateRetention(limit: retainLimit)
        let userTemporaryRoot = PathPolicy.userTemporaryDirectory()
        let initialBudget = resourceBudget ?? ResourceBudget.current()
        if initialBudget.memoryPressureHigh || initialBudget.thermalSerious { report.truncated = true; report.truncationReason = initialBudget.memoryPressureHigh ? .memoryPressure : .thermal; return report }
        let reader = MetadataReader()
        let database = RuleDatabase.bundled()
        let knowledge = KnowledgeMatcher(database: database, home: home)
        let ownersByID = Dictionary(grouping: applications, by: \.bundleID)
        var resources = WorkResourceGuard(resourceBudget)
        var directoryUpdates = DirectoryProgressReporter()
        let fm = FileManager.default
        let homeDevice = (try? FileFingerprint.read(home))?.device
        var seen = Set<String>()
        let cloudRoots = ["Library/CloudStorage", "Library/Mobile Documents"].map { home.appendingPathComponent($0, isDirectory: true) }
        let personalRoots = ["Documents", "Pictures", "Movies", "Music", "Desktop"].map { home.appendingPathComponent($0, isDirectory: true) }
        let downloadsRoot = home.appendingPathComponent("Downloads", isDirectory: true)
        let applicationsRoot = URL(fileURLWithPath: "/Applications", isDirectory: true)
        var lastExaminedWasDirectory = false
        var processedRoots: [URL] = []
        var discoveredProjectRoots: [URL] = []
        func issue(_ url: URL, _ error: Error) {
            report.issueCount += 1
            if report.issues.count < 1_000 {
                let e = error as NSError
                let denied = e.code == NSFileReadNoPermissionError || e.domain == NSPOSIXErrorDomain && [Int(EPERM), Int(EACCES)].contains(e.code)
                report.issues.append(ScanIssue(path: url.path, state: denied ? .denied : .unknown, reason: e.localizedDescription))
            }
        }
        func examine(_ url: URL, root: URL) -> Bool {
            lastExaminedWasDirectory = false
            do {
                let cloudRoot = cloudRoots.contains { PathPolicy.contains($0, url) }
                var c = try reader.read(url, cloudRoot: cloudRoot)
                lastExaminedWasDirectory = c.isDirectory
                directoryUpdates.report(c.isDirectory && !c.isSymlink ? url : url.deletingLastPathComponent(), to: currentDirectory)
                report.examined += 1
                if c.isDirectory { report.directoriesExamined += 1 } else { report.filesExamined += 1 }
                if report.examined % 250 == 0 { progress(report.examined) }
                guard let f = c.fingerprint, let target = homeDevice, f.device == target,
                      !c.isCloud || c.isMaterialized != false else {
                    report.omittedHierarchies += c.isDirectory ? 1 : 0
                    if c.isCloud { c.recommendedAction = .keep; c.decisionReason = "Placeholder sin inspección del contenido." }
                    else { c.recommendedAction = .protected; c.decisionReason = "Volumen externo o identidad de volumen desconocida." }
                    retention.offer(c)
                    return false
                }
                if let known = knowledge.location(for: url) {
                    c.category = known.category; c.subcategory = known.meaning
                    c.relatedApplications = known.bundleIDs
                    let owners = known.bundleIDs.flatMap { ownersByID[$0] ?? [] }
                    c.relatedApplicationRunning = known.bundleIDs.isEmpty || Set(owners.map(\.bundleID)).count != Set(known.bundleIDs).count ? nil : owners.contains { $0.isRunning }
                    c.evidence.append("KNOWN_LOCATION:" + database.ruleVersion)
                    if known.regenerable { c.evidence.append("REGENERABLE_KNOWLEDGE") }
                } else if PathPolicy.contains(applicationsRoot, url) || c.isApplication { c.category = .applications }
                else if personalRoots.contains(where: { PathPolicy.contains($0, url) }) { c.category = .personal }
                if !c.isDirectory && ["dmg", "pkg", "xip"].contains(c.fileExtension.lowercased()) && PathPolicy.contains(downloadsRoot, url) { c.category = .installers }
                if c.isDirectory && !c.isCloud && !c.isSymlink && !c.isPackage {
                    // Only test metadata for project markers. Never read source contents.
                    switch ProjectBoundary().directory(url) {
                    case .project(let project): discoveredProjectRoots.append(project)
                    case .unknown:
                        discoveredProjectRoots.append(url)
                        issue(url, CocoaError(.fileReadNoPermission))
                    case .clear: break
                    }
                }
                if let project = discoveredProjectRoots.first(where: { PathPolicy.contains($0, url) }) { c.projectContext = project.path }
                if c.isApplication, let bundle = Bundle(url: c.url) {
                    c.bundleIdentifier = bundle.bundleIdentifier
                    c.applicationContext = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
                }
                let userTemporary = userTemporaryRoot.map { PathPolicy.contains($0, url) } == true && c.owner == getuid()
                if userTemporary { c.category = .temporary; c.evidence.append("PUBLIC_USER_TEMPORARY_DIRECTORY") }
                c = RuleEngine().classify(c, home: home)
                c = XcodeStorageAnalyzer().analyze(c, home: home)
                c.importance = ImportanceEngine().evaluate(c)
                let identity = "\(f.device):\(f.inode)"
                if c.isFile && !c.isSymlink && seen.insert(identity).inserted {
                    let allocated = max(0, c.allocatedSize ?? 0)
                    report.allocatedBytes += allocated
                    report.categoryBytes[c.category, default: 0] += allocated
                    report.rootSizes[root.path, default: 0] += allocated
                    if c.allocatedSize == nil { report.bytesWithUnknownAllocation += c.logicalSize ?? 0 }
                    if c.category == .unknown { report.unknownBytes += allocated }
                    if c.recommendedAction == .protected { report.protectedBytes += allocated }
                }
                if c.isDirectory && !c.isCloud && (c.isPackage || c.projectContext != nil || c.ruleIdentifier == "XCODE_PRESERVATION_V1") {
                    if let size = PackageMetadataAnalyzer().measure(c, limit: min(10_000, max(0, limit - report.examined)), alreadyCounted: seen, resourceBudget: resourceBudget, currentDirectory: currentDirectory) {
                        seen.formUnion(size.countedIdentities)
                        c.allocatedSize = size.allocatedBytes; c.logicalSize = size.logicalBytes
                        report.examined += size.examined
                        report.allocatedBytes += size.allocatedBytes
                        report.categoryBytes[c.category, default: 0] += size.allocatedBytes
                        report.rootSizes[root.path, default: 0] += size.allocatedBytes
                        if c.recommendedAction == .protected { report.protectedBytes += size.allocatedBytes }
                        if c.category == .unknown { report.unknownBytes += size.allocatedBytes }
                        c.warnings.append(size.complete ? "Medición de metadatos del paquete; bloques APFS exclusivos desconocidos." : "Medición parcial del paquete; no se interpreta como tamaño completo.")
                    }
                }
                if let rule = c.ruleIdentifier { report.ruleHits[rule, default: 0] += 1 }
                // Preserve interesting opportunities after the metadata budget has filled.
                retention.offer(c)
                let descend = c.isDirectory && !c.isSymlink && !c.isAlias && !c.isPackage && !c.isCloud && c.projectContext == nil && (c.recommendedAction != .protected || userTemporary && c.ruleIdentifier != "XCODE_PRESERVATION_V1")
                if c.isDirectory && !descend { report.omittedHierarchies += 1 }
                return descend
            } catch { issue(url, error); return false }
        }
        func truncate() {
            report.truncated = true
            report.truncationReason = report.examined >= limit ? .itemLimit : (resources.blockedBy ?? .other)
        }
        var completedRoots = 0
        rootProgress(0, roots.count)
        for root in roots {
            defer {
                if !report.cancelled && !report.truncated {
                    completedRoots += 1
                    rootProgress(completedRoots, roots.count)
                }
            }
            if processedRoots.contains(where: { PathPolicy.contains($0, root) }) { continue }
            let previouslyScanned = processedRoots
            processedRoots.append(root)
            if Task.isCancelled { report.cancelled = true; break }
            if report.examined >= limit || !resources.checkpoint() { truncate(); break }
            if PathPolicy.contains(home, root) {
                switch ProjectBoundary().ancestors(of: root, home: home) {
                case .project(let project): discoveredProjectRoots.append(project)
                case .unknown: discoveredProjectRoots.append(root)
                case .clear: break
                }
            }
            guard examine(root, root: root) else { continue }
            guard let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: nil, options: [], errorHandler: { url, error in issue(url, error); return true }) else {
                issue(root, CocoaError(.fileReadUnknown)); continue
            }
            for case let url as URL in enumerator {
                if previouslyScanned.contains(where: { PathPolicy.contains($0, url) }) {
                    enumerator.skipDescendants(); continue
                }
                if Task.isCancelled { report.cancelled = true; break }
                if report.examined >= limit || !resources.checkpoint() { truncate(); break }
                if !examine(url, root: root), lastExaminedWasDirectory {
                    enumerator.skipDescendants()
                }
            }
            if report.cancelled || report.truncated { break }
        }
        report.candidates = retention.candidates; report.candidatesTruncated = retention.omitted
        report.finished = Date(); progress(report.examined)
        return report
    }
}

// Monotonic throttling keeps directory updates readable without adding filesystem work.
struct DirectoryProgressReporter {
    private var lastDirectory: URL?
    private var lastUpdate = -Double.infinity
    mutating func report(_ directory: URL, to callback: @Sendable (URL) -> Void) {
        let now = ProcessInfo.processInfo.systemUptime
        guard directory != lastDirectory, now - lastUpdate >= 0.2 else { return }
        lastDirectory = directory; lastUpdate = now
        callback(directory)
    }
}
