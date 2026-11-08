import Foundation

/// Capacity of the data volume as Settings › General › iPhone Storage reports it (purgeable space counts as available).
struct DiskInfo: Equatable {
    var total: Int64
    var available: Int64
    var used: Int64 { max(0, total - available) }
    var freeFraction: Double { min(1, max(0, Double(available) / Double(max(1, total)))) }
    /// Below this, the app shows the orange state.
    static let lowThreshold: Int64 = 5_000_000_000

    static func read() -> DiskInfo? {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        guard let values = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]),
              let total = values.volumeTotalCapacity, let available = values.volumeAvailableCapacityForImportantUsage else { return nil }
        return DiskInfo(total: Int64(total), available: available)
    }
}

/// The app's own temporary files and caches: the only caches iOS lets an app clear.
enum AppCaches {
    static func clear() -> Int64 {
        let fm = FileManager.default
        var freed: Int64 = 0
        let roots = [URL(fileURLWithPath: NSTemporaryDirectory()),
                     fm.urls(for: .cachesDirectory, in: .userDomainMask).first].compactMap { $0 }
        for root in roots {
            guard let children = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { continue }
            for child in children {
                let size = allocatedSize(of: child)
                if (try? fm.removeItem(at: child)) != nil { freed += size }
            }
        }
        return freed
    }

    static func allocatedSize(of url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .isRegularFileKey]
        if let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true {
            return Int64(values.totalFileAllocatedSize ?? 0)
        }
        guard let walker = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys)) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in walker {
            if let values = try? file.resourceValues(forKeys: keys), values.isRegularFile == true {
                total += Int64(values.totalFileAllocatedSize ?? 0)
            }
        }
        return total
    }
}
