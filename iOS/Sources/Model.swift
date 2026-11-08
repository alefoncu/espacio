import Foundation
import Photos

/// One thing the user can approve for removal: a photo/video asset or a file picked from Files.
struct ScanItem: Identifiable, Hashable, Sendable {
    enum Kind: Sendable { case photo, video, screenshot, file }
    let id: String
    var title: String
    var detail: String
    var bytes: Int64
    var date: Date?
    var kind: Kind
    var fileURL: URL? = nil
    /// True when the original lives only in iCloud: it takes no space on this iPhone.
    var inCloud = false
    var duration: Double = 0
    var longSide: Int = 0
    /// iCloud Drive file downloaded to this iPhone: its download can be removed and the file stays in iCloud.
    var evictable = false
    var isAsset: Bool { kind != .file }
}

struct ScanGroup: Identifiable, Sendable {
    enum Kind: String, Sendable { case duplicates, similar, screenshots, largeVideos, files, icloudDrive }
    let kind: Kind
    var id: String { kind.rawValue }
    var title: String
    var footer: String
    var symbol: String
    var items: [ScanItem]
    var bytes: Int64 { items.reduce(0) { $0 + $1.bytes } }
}

/// Read-only picture of what the Photos library holds on this device.
struct LibraryOverview: Sendable {
    var photoBytes: Int64 = 0
    var screenshotBytes: Int64 = 0
    var videoBytes: Int64 = 0
    var photoCount = 0
    var screenshotCount = 0
    var videoCount = 0
    var largest: [ScanItem] = []
    /// Originals that exist only in iCloud (iCloud Photos with «Optimizar almacenamiento»): no local space used.
    var cloudBytes: Int64 = 0
    var cloudCount = 0
    var unverifiedLocality = 0
    var examined = 0
    var limitedAccess = false
    var unverifiedCandidates = 0
    var total: Int64 { photoBytes + screenshotBytes + videoBytes }
}

/// What the main button reports while it works; `fraction` is nil only when the work has no measurable length.
struct ScanProgress: Equatable, Sendable {
    var title: String
    var detail: String = ""
    var fraction: Double? = nil
}

struct CleanResult: Equatable, Codable, Identifiable {
    struct Line: Equatable, Codable { var label: String; var bytes: Int64; var count: Int }
    var id = UUID()
    var date = Date()
    var movedBytes: Int64
    var itemCount: Int
    var measuredChange: Int64
    var lines: [Line]
    var failures: Int = 0
    /// Net bytes saved by compressing videos (originals minus compressed copies); nil for plain deletions.
    var savedBytes: Int64? = nil
}

