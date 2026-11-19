import Foundation
import Darwin
import UniformTypeIdentifiers

public enum CloudState: String, Codable, Sendable {
    case notCloud, localOnly, targetedForICloud, uploading, uploadedAndLocal, cloudOnly, downloading, unsynced, conflicted, pinned, offline, accountUnavailable, quotaExceeded, unknown
}
public struct FileFingerprint: Codable, Equatable, Sendable, CustomStringConvertible {
    public let device: Int32
    public let inode: UInt64
    public let size: Int64
    public let blocks: Int64
    public let mode: UInt16
    public let links: UInt16
    public let flags: UInt32
    public let owner: UInt32
    public let modifiedSeconds: Int64
    public let modifiedNanos: Int64
    public let changedSeconds: Int64
    public let changedNanos: Int64
    public var description: String { "\(device):\(inode):\(size):\(modifiedSeconds):\(modifiedNanos):\(changedSeconds):\(changedNanos):\(flags)" }
    public init(_ info: stat) {
        device = info.st_dev; inode = info.st_ino; size = info.st_size; blocks = info.st_blocks
        mode = info.st_mode; links = info.st_nlink; flags = info.st_flags; owner = info.st_uid
        modifiedSeconds = Int64(info.st_mtimespec.tv_sec); modifiedNanos = Int64(info.st_mtimespec.tv_nsec)
        changedSeconds = Int64(info.st_ctimespec.tv_sec); changedNanos = Int64(info.st_ctimespec.tv_nsec)
    }
    public static func read(_ url: URL) throws -> FileFingerprint { FileFingerprint(try readStat(url)) }
    static func readStat(_ url: URL) throws -> stat {
        var info = stat()
        guard url.withUnsafeFileSystemRepresentation({ ptr in ptr.map { lstat($0, &info) } ?? -1 }) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        return info
    }
}
public enum PathPolicy {
    /// Resolve only Foundation's legitimate per-user temporary directory for
    /// read-only discovery. Foundation may retain the /var system alias.
    /// This does not change NeverTouch or authorize any mutation under /private.
    public static func userTemporaryDirectory() -> URL? {
        let path = FileManager.default.temporaryDirectory.withUnsafeFileSystemRepresentation { input -> String? in
            guard let input, let resolved = Darwin.realpath(input, nil) else { return nil }
            defer { free(resolved) }
            return String(validatingCString: resolved)
        }
        return path.map { URL(fileURLWithPath: $0, isDirectory: true) }
    }
    /// `standardizedFileURL` touches the filesystem (reachability checks), which is very
    /// costly per scanned item. Paths without dot segments, duplicate slashes or the
    /// /private, /var, /tmp, /etc aliases are already standard, so they skip it.
    public static func standardizedPath(_ url: URL) -> String {
        var path = url.path
        return isAlreadyStandard(&path) ? path : url.standardizedFileURL.path
    }
    private static func isAlreadyStandard(_ path: inout String) -> Bool {
        path.withUTF8 { buf in
            guard buf.count > 0, buf[0] == 0x2F else { return false }
            if buf.count == 1 { return true }
            if buf[buf.count - 1] == 0x2F { return false }
            var index = 1, component = 0
            while index <= buf.count {
                var end = index
                while end < buf.count, buf[end] != 0x2F { end += 1 }
                let length = end - index
                if length == 0 { return false }
                if length == 1 && buf[index] == 0x2E { return false }
                if length == 2 && buf[index] == 0x2E && buf[index + 1] == 0x2E { return false }
                if component == 0 {
                    let name = String(decoding: UnsafeBufferPointer(rebasing: buf[index..<end]), as: UTF8.self).lowercased()
                    if name == "private" || name == "var" || name == "tmp" || name == "etc" { return false }
                }
                component += 1
                index = end + 1
            }
            return true
        }
    }
    public static func contains(_ parent: URL, _ child: URL) -> Bool {
        let p = standardizedPath(parent)
        let c = standardizedPath(child)
        return c == p || c.hasPrefix(p == "/" ? "/" : p + "/")
    }
    public static func hasSymlinkAncestor(_ url: URL) -> Bool {
        guard url.isFileURL, !url.pathComponents.contains(".."), !url.pathComponents.contains(".") else { return true }
        var path = URL(fileURLWithPath: url.path)
        while path.path != "/" {
            guard let f = try? FileFingerprint.read(path) else { return true }
            if f.mode & UInt16(S_IFMT) == UInt16(S_IFLNK) { return true }
            path.deleteLastPathComponent()
        }
        return false
    }
}
public struct MetadataReader: Sendable {
    public init() {}
    public func read(_ input: URL, cloudRoot: Bool = false) throws -> StorageCandidate {
        // Keep the actual pathname for lstat and ancestor validation. Foundation's
        // standardization can rewrite /private/var as its /var symlink alias.
        // Canonical identity is tracked separately; execution rejects link ancestors.
        let url = URL(fileURLWithPath: input.path)
        let statInfo = try FileFingerprint.readStat(url)
        let f = FileFingerprint(statInfo)
        let mode = f.mode & UInt16(S_IFMT)
        let link = mode == UInt16(S_IFLNK)
        let directory = mode == UInt16(S_IFDIR)
        // Never query the destination of a symbolic link or read data from a placeholder.
        // Finder tags are expensive to resolve; only ask when the tag attribute exists.
        let hasTags = !link && url.withUnsafeFileSystemRepresentation { ptr in ptr.map { getxattr($0, "com.apple.metadata:_kMDItemUserTags", nil, 0, 0, XATTR_NOFOLLOW) >= 0 } ?? true }
        let v = link ? nil : try url.resourceValues(forKeys: [.isAliasFileKey, .isPackageKey, .isHiddenKey, .isUserImmutableKey, .typeIdentifierKey, .creationDateKey, .contentModificationDateKey, .volumeIsLocalKey, .volumeIsReadOnlyKey, .volumeIsRemovableKey, .isUbiquitousItemKey, .ubiquitousItemIsUploadedKey, .ubiquitousItemIsUploadingKey, .ubiquitousItemIsDownloadingKey, .ubiquitousItemHasUnresolvedConflictsKey, .ubiquitousItemDownloadingStatusKey, .totalFileAllocatedSizeKey])
        let tags = hasTags ? (try? url.resourceValues(forKeys: [.tagNamesKey]))?.tagNames : nil
        let dataless = f.flags & UInt32(SF_DATALESS) != 0
        let cloud = cloudRoot || v?.isUbiquitousItem == true || dataless
        var c = StorageCandidate(id: UUID(), url: url, canonicalURL: link ? url : url.resolvingSymlinksInPath(), resourceIdentifier: "\(f.device):\(f.inode)", volumeIdentifier: String(f.device), logicalSize: f.size, allocatedSize: directory ? nil : Int64(v?.totalFileAllocatedSize ?? Int(f.blocks * 512)), isDirectory: directory, isPackage: v?.isPackage == true, isSymlink: link, linkCount: Int(f.links), isCloud: cloud, category: .unknown)
        c.fingerprint = f; c.isFile = mode == UInt16(S_IFREG); c.isAlias = v?.isAliasFile == true
        c.isApplication = c.fileExtension.lowercased() == "app"; c.isHardLink = !directory && f.links > 1
        c.isSparse = c.isFile && f.size > f.blocks * 512
        c.isCompressed = f.flags & UInt32(UF_COMPRESSED) != 0
        c.isLocked = f.flags & UInt32(UF_IMMUTABLE | SF_IMMUTABLE | UF_APPEND | SF_APPEND) != 0 || v?.isUserImmutable == true
        c.isHidden = v?.isHidden == true || c.name.hasPrefix(".")
        c.owner = f.owner; c.typeIdentifier = v?.typeIdentifier; c.finderTags = tags ?? []
        c.creationDate = v?.creationDate
        c.modificationDate = Date(timeIntervalSince1970: Double(f.modifiedSeconds) + Double(f.modifiedNanos) / 1e9)
        c.metadataChangeDate = Date(timeIntervalSince1970: Double(f.changedSeconds) + Double(f.changedNanos) / 1e9)
        c.volumeIsLocal = v?.volumeIsLocal; c.volumeIsReadOnly = v?.volumeIsReadOnly
        c.volumeIsRemovable = v?.volumeIsRemovable; c.volumeIsNetwork = v?.volumeIsLocal.map { !$0 }
        if !link && !dataless {
            c.filesystemType = FilesystemTypeCache.shared.type(device: f.device, path: url.path)
        }
        if cloud {
            c.cloudState = .unknown
            c.isMaterialized = dataless ? false : nil
            c.isUploaded = v?.ubiquitousItemIsUploaded; c.isUploading = v?.ubiquitousItemIsUploading
            c.isDownloading = v?.ubiquitousItemIsDownloading; c.hasConflict = v?.ubiquitousItemHasUnresolvedConflicts
            if dataless { c.cloudState = .cloudOnly }
            else if c.hasConflict == true { c.cloudState = .conflicted }
            else if c.isUploading == true { c.cloudState = .uploading }
            else if c.isDownloading == true { c.cloudState = .downloading }
            else if c.isUploaded == true && v?.ubiquitousItemDownloadingStatus == .current {
                c.cloudState = .uploadedAndLocal; c.isMaterialized = true
            }
            if v?.isUbiquitousItem == true { c.cloudProvider = "iCloud (Foundation)" }
        }
        // Reading may update atime. It is intentionally not part of mutation validation.
        c.lastAccessDate = Date(timeIntervalSince1970: Double(statInfo.st_atimespec.tv_sec))
        return c
    }
}

/// One statfs per device instead of one per scanned item.
final class FilesystemTypeCache: @unchecked Sendable {
    static let shared = FilesystemTypeCache()
    private let lock = NSLock()
    private var types: [Int32: String] = [:]
    func type(device: Int32, path: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        if let known = types[device] { return known }
        var filesystem = statfs()
        guard statfs(path, &filesystem) == 0 else { return nil }
        let name = withUnsafeBytes(of: &filesystem.f_fstypename) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        types[device] = name
        return name
    }
}
