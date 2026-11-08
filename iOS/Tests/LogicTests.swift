import XCTest
@testable import StorageAutopilot

final class LogicTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("sa-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        KeptStore.storageDirectory = dir
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    private func write(_ name: String, bytes: Int) throws {
        try Data(count: bytes).write(to: dir.appendingPathComponent(name))
    }

    func testFolderScannerKeepsOnlyLargeFilesSortedBySize() throws {
        try write("small.bin", bytes: 10_000)
        try write("big.bin", bytes: 3_000_000)
        try write("bigger.bin", bytes: 6_000_000)
        let result = FolderScanner.scan(root: dir, minimumBytes: 1_000_000, cancel: CancelFlag())
        XCTAssertEqual(result.examined, 3)
        XCTAssertEqual(result.groups.first?.items.map(\.title), ["bigger.bin", "big.bin"])
        XCTAssertEqual(result.groups.first?.kind, .files)
    }

    func testFolderScannerSkipsHiddenFilesAndReturnsNilWhenNothingMatches() throws {
        try write(".hidden.bin", bytes: 5_000_000)
        try write("tiny.bin", bytes: 100)
        XCTAssertTrue(FolderScanner.scan(root: dir, minimumBytes: 1_000_000, cancel: CancelFlag()).groups.isEmpty)
    }

    func testFolderScannerHonoursCancellation() throws {
        try write("a.bin", bytes: 2_000_000)
        let flag = CancelFlag(); flag.cancel()
        XCTAssertTrue(FolderScanner.scan(root: dir, minimumBytes: 1, cancel: flag).groups.isEmpty)
    }

    func testDiskInfoFractionsAreClamped() {
        let disk = DiskInfo(total: 100, available: 25)
        XCTAssertEqual(disk.used, 75)
        XCTAssertEqual(disk.freeFraction, 0.25, accuracy: 0.0001)
        XCTAssertEqual(DiskInfo(total: 100, available: 500).freeFraction, 1)
        XCTAssertEqual(DiskInfo(total: 0, available: 0).freeFraction, 0)
    }

    func testHistoryRecordRespectsMinimumIntervalAndCapsCleanings() {
        var store = HistoryStore()
        let disk = DiskInfo(total: 100, available: 40)
        store.record(disk, minimumInterval: 3600)
        store.record(disk, minimumInterval: 3600)
        XCTAssertEqual(store.samples.count, 1)
        for _ in 0..<205 { store.cleanings.insert(CleanResult(movedBytes: 1, itemCount: 1, measuredChange: 0, lines: []), at: 0) }
        store.add(CleanResult(movedBytes: 2, itemCount: 1, measuredChange: 0, lines: []))
        XCTAssertEqual(store.cleanings.count, 200)
        XCTAssertEqual(store.cleanings.first?.movedBytes, 2)
    }

    func testScanGroupBytesAddUp() {
        let items = [ScanItem(id: "1", title: "a", detail: "", bytes: 10, date: nil, kind: .photo),
                     ScanItem(id: "2", title: "b", detail: "", bytes: 32, date: nil, kind: .photo)]
        XCTAssertEqual(ScanGroup(kind: .duplicates, title: "", footer: "", symbol: "", items: items).bytes, 42)
    }

    @MainActor func testSelectionTotalsAndToggle() {
        let model = CleanerModel()
        let items = [ScanItem(id: "1", title: "a", detail: "", bytes: 10, date: nil, kind: .photo),
                     ScanItem(id: "2", title: "b", detail: "", bytes: 32, date: nil, kind: .screenshot)]
        model.groups = [ScanGroup(kind: .duplicates, title: "", footer: "", symbol: "", items: items)]
        XCTAssertTrue(model.selection.isEmpty, "nothing is preselected")
        model.toggle(items[1])
        XCTAssertEqual(model.selectedBytes, 32)
        model.setAll(model.groups[0], selected: true)
        XCTAssertEqual(model.selectedBytes, 42)
        model.setAll(model.groups[0], selected: false)
        XCTAssertEqual(model.selectedItems.count, 0)
    }

    @MainActor func testKeepAllDeletesNothingAndRemembersItems() {
        let model = CleanerModel()
        model.kept = KeptStore(ids: [])
        let items = [ScanItem(id: "a", title: "a", detail: "", bytes: 10, date: nil, kind: .photo),
                     ScanItem(id: "b", title: "b", detail: "", bytes: 32, date: nil, kind: .screenshot)]
        model.groups = [ScanGroup(kind: .screenshots, title: "", footer: "", symbol: "", items: items)]
        model.keepAll()
        XCTAssertEqual(model.kept.ids, ["a", "b"])
        XCTAssertTrue(model.groups.isEmpty)
        XCTAssertEqual(model.phase, .kept(2))
        XCTAssertTrue(KeptStore.load().ids.isSuperset(of: ["a", "b"]), "the choice survives a relaunch")
        model.resetKept()
        XCTAssertTrue(model.kept.ids.isEmpty)
    }

    func testOptimizationEstimates() {
        // 4K-class video at ~40 Mbps for 10 s: worth re-encoding; a light 1080p clip or a short low-res one is not.
        XCTAssertGreaterThan(CompressionEstimate.savings(bytes: 50_000_000, duration: 10, longSide: 1920, preset: .hd1080), 30_000_000)
        XCTAssertEqual(CompressionEstimate.savings(bytes: 8_000_000, duration: 10, longSide: 1920, preset: .hd1080), 0)
        XCTAssertEqual(CompressionEstimate.savings(bytes: 50_000_000, duration: 10, longSide: 1280, preset: .hd1080), 0)
        XCTAssertEqual(ImageRecompressor.estimatedSavings(bytes: 12_000_000), 9_000_000)
        XCTAssertEqual(ImageRecompressor.estimatedSavings(bytes: 500_000), 0)
    }

    @MainActor func testTrashTrackerResetsWhenSpaceReturns() {
        let model = CleanerModel()
        model.markEmptied()
        model.noteMovedToRecentlyDeleted(5_000_000_000, baseline: 10_000_000_000)
        XCTAssertEqual(model.awaitingEmptyBytes, 5_000_000_000)
        model.markEmptied()
        XCTAssertEqual(model.awaitingEmptyBytes, 0)
    }
}
