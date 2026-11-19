import Foundation
import CryptoKit
import Darwin

public struct DuplicateGroup: Codable, Sendable {
    public let id: String
    public let candidateIDs: [UUID]
    public let canonicalCopyID: UUID
    public let contentHash: String
    public let logicalRedundantBytes: Int64
    public let physicallyRecoverableBytes: Int64?
    public let semanticRedundancyVerified: Bool
}
public struct HashResult: Sendable { public let hash: String; public let bytesRead: Int64 }
public enum HashError: Error { case unsafeResource, budgetExceeded, changedDuringRead, ioFailure, resourcePressure }
public struct BoundedHasher: Sendable {
    public init() {}
    public func hash(_ candidate: StorageCandidate, quick: Bool, budget: Int64, resourceBudget: ResourceBudget? = nil) throws -> HashResult {
        guard candidate.isFile, !candidate.isSymlink, !candidate.isAlias, !candidate.isCloud,
              candidate.recommendedAction != .protected, candidate.projectContext == nil,
              let expected = candidate.fingerprint, !PathPolicy.hasSymlinkAncestor(candidate.url) else { throw HashError.unsafeResource }
        let expectedRead = quick ? min(expected.size, 131_072) : expected.size
        guard expectedRead <= budget else { throw HashError.budgetExceeded }
        try DryRunExecutor().validate(candidate)
        let fd = candidate.url.withUnsafeFileSystemRepresentation { ptr in ptr.map { open($0, O_RDONLY | O_NOFOLLOW | O_NONBLOCK) } ?? -1 }
        guard fd >= 0 else { throw HashError.ioFailure }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, FileFingerprint(info) == expected,
              info.st_flags & UInt32(SF_DATALESS) == 0 else { throw HashError.unsafeResource }
        var hasher = SHA256()
        var consumed: Int64 = 0
        var resources = WorkResourceGuard(resourceBudget)
        var nextResourceCheck: Int64 = 0
        var buffer = [UInt8](repeating: 0, count: 65_536)
        func readChunk(_ count: Int) throws -> Int {
            if Task.isCancelled { throw CancellationError() }
            if consumed >= nextResourceCheck {
                guard resources.checkpoint() else { throw HashError.resourcePressure }
                nextResourceCheck = consumed + 1_048_576
            }
            let result = buffer.withUnsafeMutableBytes { raw -> Int in
                let n = Darwin.read(fd, raw.baseAddress, count)
                if n > 0 { hasher.update(bufferPointer: UnsafeRawBufferPointer(rebasing: raw[..<n])) }
                return n
            }
            guard result >= 0 else { throw HashError.ioFailure }
            if result > 0 { consumed += Int64(result) }
            return result
        }
        if quick {
            _ = try readChunk(Int(min(expected.size, 65_536)))
            if expected.size > 65_536 {
                guard lseek(fd, max(65_536, expected.size - 65_536), SEEK_SET) >= 0 else { throw HashError.ioFailure }
                _ = try readChunk(Int(min(65_536, expected.size - 65_536)))
            }
        } else {
            while consumed < expected.size {
                if try readChunk(Int(min(65_536, expected.size - consumed))) == 0 { throw HashError.changedDuringRead }
            }
            guard try readChunk(1) == 0 else { throw HashError.changedDuringRead }
        }
        guard fstat(fd, &info) == 0, FileFingerprint(info) == expected,
              try FileFingerprint.read(candidate.url) == expected else { throw HashError.changedDuringRead }
        return HashResult(hash: hasher.finalize().map { String(format: "%02x", $0) }.joined(), bytesRead: consumed)
    }
}
public struct CanonicalCopyEngine: Sendable {
    public init() {}
    /// Prefer the copy most likely to be the intentional original: organised personal
    /// locations over Downloads, names without "copy"/"(1)" suffixes, then the oldest
    /// creation date. Ties fall back to a stable lexical path.
    public func choose(_ candidates: [StorageCandidate], home: URL? = nil) -> StorageCandidate? {
        let downloads = (home ?? FileManager.default.homeDirectoryForCurrentUser).appendingPathComponent("Downloads")
        func score(_ c: StorageCandidate) -> Int {
            var value = 0
            if !c.finderTags.isEmpty { value += 8 }
            if c.category == .personal { value += 4 }
            if !PathPolicy.contains(downloads, c.url) { value += 2 }
            if !Self.looksLikeCopy(c.url.deletingPathExtension().lastPathComponent) { value += 1 }
            return value
        }
        return candidates.sorted { a, b in
            let sa = score(a), sb = score(b)
            if sa != sb { return sa > sb }
            if let da = a.creationDate, let db = b.creationDate, da != db { return da < db }
            return a.url.path < b.url.path
        }.first
    }
    static func looksLikeCopy(_ stem: String) -> Bool {
        let lower = stem.lowercased()
        if lower.range(of: #"\s\(\d+\)$"#, options: .regularExpression) != nil { return true }
        return [" copy", " copia", "-copy", "_copy", " copy 2", " copia 2"].contains { lower.hasSuffix($0) }
    }
}
public struct DuplicateEngine: Sendable {
    public let workloadLimit: Int64
    public let resourceBudget: ResourceBudget?
    public init(workloadLimit: Int64 = 512_000_000, resourceBudget: ResourceBudget? = nil) { self.workloadLimit = workloadLimit; self.resourceBudget = resourceBudget }
    public func analyze(_ report: ScanReport, home: URL, emergency: Bool = false) -> ScanReport {
        var result = report
        guard !emergency && (resourceBudget ?? ResourceBudget.current()).allowsHeavyWork else { result.duplicateAnalysisLimited = true; return result }
        let userRoots = ["Downloads", "Documents", "Desktop", "Pictures", "Movies", "Music"].map { home.appendingPathComponent($0) }
        let candidates = report.candidates.filter { c in
            userRoots.contains { PathPolicy.contains($0, c.url) } && c.isFile && !c.isPackage &&
            !c.isSymlink && !c.isAlias && !c.isCloud && !c.isHardLink && !c.isSparse && !c.isCompressed && !c.isLocked &&
            c.projectContext == nil && c.finderTags.isEmpty && c.recommendedAction != .protected &&
            ![.ignore, .pinLocal, .keepLocal].contains(c.recommendedAction) &&
            NeverTouchEngine().reason(for: c.url, home: home) == nil && (c.logicalSize ?? 0) > 0 &&
            !c.name.hasPrefix("~$") && !c.isHidden
        }
        var remaining = workloadLimit
        let indexByID = Dictionary(result.candidates.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        let sized = Dictionary(grouping: candidates, by: { $0.logicalSize ?? 0 })
        for size in sized.keys.sorted(by: >) {
            guard let batch = sized[size], batch.count > 1 else { continue }
            if Task.isCancelled { break }
            var fingerprints: [String: [StorageCandidate]] = [:]
            for c in batch {
                do {
                    let hash = try BoundedHasher().hash(c, quick: true, budget: remaining, resourceBudget: resourceBudget)
                    remaining -= hash.bytesRead; result.hashBytes += hash.bytesRead
                    fingerprints[hash.hash, default: []].append(c)
                } catch { result.duplicateAnalysisLimited = true; if case HashError.resourcePressure = error { return result }; continue }
            }
            for bucket in fingerprints.values where bucket.count > 1 {
                var complete: [String: [StorageCandidate]] = [:]
                for c in bucket {
                    do {
                        let hash = try BoundedHasher().hash(c, quick: false, budget: remaining, resourceBudget: resourceBudget)
                        remaining -= hash.bytesRead; result.hashBytes += hash.bytesRead
                        complete[hash.hash, default: []].append(c)
                    } catch { result.duplicateAnalysisLimited = true; if case HashError.resourcePressure = error { return result }; continue }
                }
                for (hash, group) in complete where group.count > 1 {
                    guard let canonical = CanonicalCopyEngine().choose(group, home: home) else { continue }
                    let groupID = "sha256:" + hash
                    result.duplicateGroups.append(DuplicateGroup(id: groupID, candidateIDs: group.map(\.id), canonicalCopyID: canonical.id, contentHash: hash, logicalRedundantBytes: SafeArithmetic.multiply(size, Int64(group.count - 1)), physicallyRecoverableBytes: nil, semanticRedundancyVerified: false))
                    for c in group {
                        guard let index = indexByID[c.id] else { continue }
                        result.candidates[index].duplicateGroupID = groupID
                        result.candidates[index].canonicalCopyID = canonical.id
                        result.candidates[index].contentHash = hash
                        result.candidates[index].evidence += ["FULL_SHA256_MATCH", "USER_FILE_CONTEXT_REQUIRES_REVIEW", "RETAIN_CANONICAL_COPY"]
                        result.candidates[index].confidence = .verified
                        result.candidates[index].recoverability = .exactDuplicate
                        result.candidates[index].risk = .high
                        result.candidates[index].importance = .important
                        result.candidates[index].recommendedAction = c.id == canonical.id ? .keep : .askUser
                        result.candidates[index].decisionReason = c.id == canonical.id ? "Copia canónica conservada." : "Contenido idéntico; cada ubicación puede tener un uso intencional. Redundancia semántica y bloques APFS exclusivos desconocidos."
                        result.candidates[index].expectedRecovery = nil
                    }
                }
            }
        }
        return result
    }
}
