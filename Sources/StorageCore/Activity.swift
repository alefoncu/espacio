import Foundation

public struct FreeSpaceSample: Codable, Sendable, Identifiable {
    public var id: Date { date }
    public let date: Date
    public let available: Int64
    public let total: Int64
}

public struct CleaningLogEntry: Codable, Sendable, Identifiable {
    public struct Item: Codable, Sendable { public let title: String; public let bytes: Int64 }
    public let id: UUID
    public let date: Date
    /// What macOS reported as free-space change, not what each tool claimed.
    public let measuredBytes: Int64
    public let items: [Item]
}

/// Local, aggregate-only activity: free-space samples and what each cleaning removed. No file contents, no network.
public struct ActivityLog: Sendable {
    private let store: BoundedLocalStore
    static let samplesName = "free-space-samples.json"
    static let cleaningsName = "cleaning-log.json"
    public init(store: BoundedLocalStore = BoundedLocalStore()) { self.store = store }

    public func samples() -> [FreeSpaceSample] { (try? store.read(Self.samplesName, as: [FreeSpaceSample].self)) ?? [] }
    public func cleanings() -> [CleaningLogEntry] { (try? store.read(Self.cleaningsName, as: [CleaningLogEntry].self)) ?? [] }

    /// Keeps the series light: skips near-duplicates, drops data older than 120 days, caps the count.
    public func record(available: Int64, total: Int64, now: Date = Date(), force: Bool = false) {
        var all = samples().filter { now.timeIntervalSince($0.date) < 120 * 86_400 }
        if let last = all.last, !force, now.timeIntervalSince(last.date) < 1_800, abs(last.available - available) < 200_000_000 { return }
        all.append(FreeSpaceSample(date: now, available: available, total: total))
        try? store.write(Array(all.suffix(2_000)), name: Self.samplesName)
    }

    public func recordCleaning(measuredBytes: Int64, items: [CleanedItem], now: Date = Date()) {
        guard !items.isEmpty || measuredBytes > 0 else { return }
        let entry = CleaningLogEntry(id: UUID(), date: now, measuredBytes: max(0, measuredBytes),
                                     items: items.sorted { $0.bytes > $1.bytes }.prefix(40).map { .init(title: $0.title, bytes: $0.bytes) })
        try? store.write(Array((cleanings() + [entry]).suffix(100)), name: Self.cleaningsName)
    }

    public func totalMeasuredBytes() -> Int64 { cleanings().reduce(0) { SafeArithmetic.add($0, $1.measuredBytes) } }
}
