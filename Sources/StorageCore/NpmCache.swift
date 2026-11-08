import Foundation
import CryptoKit
import Darwin

/// Only immutable content blobs in cacache's documented v2 / SHA-512 layout.
/// Indexes, credentials, configuration, npx installations and project dependencies
/// are excluded. Removing cached downloads can affect subsequent offline installs,
/// so this rule requires a separate, explicit grouped approval.
struct NpmCacheRule {
    static let identifier = "NPM_CONTENT_V2_SHA512_REVIEW_V1"
    static func root(home: URL) -> URL { home.appendingPathComponent(".npm/_cacache/content-v2/sha512") }
    static func digest(_ candidate: StorageCandidate, home: URL, now: Date = Date()) -> String? {
        let root = root(home: home)
        guard PathPolicy.contains(root, candidate.url), candidate.isFile,
              !candidate.isSparse, !candidate.isCompressed, !candidate.isCloud,
              let modified = candidate.modificationDate, now.timeIntervalSince(modified) >= 14 * 86_400,
              let size = candidate.logicalSize, size > 0, size <= 128 * 1_048_576 else { return nil }
        let parts = Array(candidate.url.pathComponents.dropFirst(root.pathComponents.count))
        guard parts.count == 3, parts[0].count == 2, parts[1].count == 2, parts[2].count == 124 else { return nil }
        let digest = parts.joined()
        guard digest.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else { return nil }
        return digest
    }
    static func verifies(_ url: URL, digest: String, expected: FileFingerprint, budget: Int64 = 128 * 1_048_576) throws -> Bool {
        guard !PathPolicy.hasSymlinkAncestor(url), expected.size > 0, expected.size <= budget else { return false }
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw HashError.ioFailure }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, FileFingerprint(info) == expected,
              info.st_mode & UInt16(S_IFMT) == UInt16(S_IFREG), info.st_nlink == 1,
              info.st_flags & UInt32(SF_DATALESS) == 0,
              flock(fd, LOCK_EX | LOCK_NB) == 0 else { return false }
        defer { _ = flock(fd, LOCK_UN) }
        var hash = SHA512(), consumed: Int64 = 0
        var buffer = [UInt8](repeating: 0, count: 65_536)
        var resources = WorkResourceGuard()
        while consumed < expected.size {
            try Task.checkCancellation()
            guard resources.checkpoint() else { throw HashError.resourcePressure }
            let count = buffer.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, Int(min(65_536, expected.size - consumed))) }
            guard count > 0 else { throw HashError.ioFailure }
            hash.update(data: Data(buffer.prefix(count))); consumed += Int64(count)
        }
        guard fstat(fd, &info) == 0, FileFingerprint(info) == expected,
              try FileFingerprint.read(url) == expected else { throw HashError.changedDuringRead }
        return hash.finalize().map { String(format: "%02x", $0) }.joined() == digest
    }
}
