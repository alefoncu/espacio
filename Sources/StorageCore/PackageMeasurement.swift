import Foundation
import Darwin

public struct SemanticSize: Sendable {
    public let allocatedBytes: Int64
    public let logicalBytes: Int64
    public let examined: Int
    public let complete: Bool
    public let countedIdentities: Set<String>
}
public struct PackageMetadataAnalyzer: Sendable {
    public init() {}
    public func measure(_ candidate: StorageCandidate, limit: Int = 10_000, alreadyCounted: Set<String> = [], resourceBudget: ResourceBudget? = nil, currentDirectory: @Sendable (URL) -> Void = { _ in }) -> SemanticSize? {
        guard (candidate.isPackage || candidate.projectContext != nil || candidate.ruleIdentifier == "XCODE_PRESERVATION_V1"), candidate.isDirectory, !candidate.isCloud, !candidate.isSymlink,
              let device = candidate.fingerprint?.device, !PathPolicy.hasSymlinkAncestor(candidate.url) else { return nil }
        // Package or protected project is one semantic object. Only size metadata is observed; no child is a cleanup candidate.
        var complete = true
        guard let enumerator = FileManager.default.enumerator(at: candidate.url, includingPropertiesForKeys: nil, options: [], errorHandler: { _, _ in complete = false; return false }) else { return nil }
        var count = 0, allocated: Int64 = 0, logical: Int64 = 0
        var seen = Set<String>()
        var resources = WorkResourceGuard(resourceBudget)
        var directoryUpdates = DirectoryProgressReporter()
        for case let url as URL in enumerator {
            if Task.isCancelled || count >= limit || (count % 250 == 0 && !resources.checkpoint()) { complete = false; break }
            guard let f = try? FileFingerprint.read(url) else { complete = false; continue }
            guard f.device == device else {
                complete = false
                if f.mode & 0o170000 == 0o040000 { enumerator.skipDescendants() }
                continue
            }
            directoryUpdates.report(f.mode & 0o170000 == 0o040000 ? url : url.deletingLastPathComponent(), to: currentDirectory)
            count += 1
            if f.mode & 0o170000 == 0o120000 || f.flags & UInt32(SF_DATALESS) != 0 {
                if f.mode & 0o170000 == 0o040000 { enumerator.skipDescendants() }
                continue
            }
            if f.mode & 0o170000 == 0o100000 && !alreadyCounted.contains("\(f.device):\(f.inode)"), seen.insert("\(f.device):\(f.inode)").inserted {
                allocated += f.blocks * 512; logical += f.size
            }
        }
        return SemanticSize(allocatedBytes: allocated, logicalBytes: logical, examined: count, complete: complete, countedIdentities: seen)
    }
}
