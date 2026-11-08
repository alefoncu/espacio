import Foundation

struct SpaceSample: Codable, Identifiable, Equatable {
    var id: Date { date }
    var date: Date
    var available: Int64
}

/// Local-only history: free-space samples and a record of every cleaning. Stored in Application Support.
struct HistoryStore: Codable, Equatable {
    var samples: [SpaceSample] = []
    var cleanings: [CleanResult] = []

    private static var url: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("history.json")
    }

    static func load() -> HistoryStore {
        guard let data = try? Data(contentsOf: url), let store = try? JSONDecoder().decode(HistoryStore.self, from: data) else { return HistoryStore() }
        return store
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: Self.url, options: [.atomic, .completeFileProtection])
    }

    mutating func record(_ disk: DiskInfo, minimumInterval: TimeInterval = 300) {
        if let last = samples.last, Date().timeIntervalSince(last.date) < minimumInterval { return }
        samples.append(SpaceSample(date: Date(), available: disk.available))
        if samples.count > 2000 { samples.removeFirst(samples.count - 2000) }
        save()
    }

    mutating func add(_ result: CleanResult) {
        cleanings.insert(result, at: 0)
        if cleanings.count > 200 { cleanings.removeLast(cleanings.count - 200) }
        save()
    }
}

/// Photos the user chose to keep: never suggested again until they are restored from History.
struct KeptStore {
    private(set) var ids: Set<String>

    /// Tests point this at a temporary folder so they never touch the user's list.
    static var storageDirectory: URL?

    private static var url: URL {
        let base = storageDirectory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("kept.json")
    }

    static func load() -> KeptStore {
        guard let data = try? Data(contentsOf: url), let list = try? JSONDecoder().decode([String].self, from: data) else { return KeptStore(ids: []) }
        return KeptStore(ids: Set(list))
    }

    mutating func keep(_ newIDs: some Sequence<String>) { ids.formUnion(newIDs); save() }
    mutating func reset() { ids = []; save() }
    private func save() {
        guard let data = try? JSONEncoder().encode(Array(ids)) else { return }
        try? data.write(to: Self.url, options: [.atomic, .completeFileProtection])
    }
}
