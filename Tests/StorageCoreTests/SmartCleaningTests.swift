import XCTest
import Darwin
@testable import StorageCore

final class SmartCleaningTests: XCTestCase {
    func fixture() throws -> URL {
        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".storage-autopilot-smart-fixture-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return root
    }
    @discardableResult
    func write(_ path: String, root: URL, bytes: Int = 2_097_152, age: TimeInterval = 40 * 86_400) throws -> URL {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try Data(repeating: 7, count: bytes).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-age)], ofItemAtPath: url.path)
        return url
    }
    func engine(_ root: URL, running: [String] = [], simulators: String = #"{"devices":{}}"#, deleted: SimctlLog = SimctlLog()) -> SmartCleaningEngine {
        SmartCleaningEngine(home: root, store: BoundedLocalStore(directory: root.appendingPathComponent("State")), running: { RunningApplications(bundleIDs: running, names: []) }, simulatorTool: { args in
            if args.first == "delete" { deleted.append(args); return Data() }
            return Data(simulators.utf8)
        })
    }
    final class SimctlLog: @unchecked Sendable {
        private let lock = NSLock(); private var calls: [[String]] = []
        func append(_ c: [String]) { lock.lock(); calls.append(c); lock.unlock() }
        var all: [[String]] { lock.lock(); defer { lock.unlock() }; return calls }
    }

    func testDiscoversOnlyRegenerableDataOfClosedApps() throws {
        let root = try fixture()
        try write("Library/Caches/com.example.closed/blob", root: root)
        try write("Library/Caches/com.example.open/blob", root: root)
        try write("Library/Caches/com.apple.system/blob", root: root)
        try write("Library/Caches/com.example.busy/blob", root: root, age: 60)
        try write(".npm/_cacache/content-v2/blob", root: root)
        try write("Library/Developer/Xcode/DerivedData/App-abc/Build/out", root: root)
        try write("Library/Logs/old.log", root: root)
        try write("Library/Logs/new.log", root: root, age: 60)
        try write("Documents/report.pdf", root: root)
        try write("Library/Application Support/Slack/Cache/data_1", root: root)
        try write("Library/Application Support/Slack/storage/keep.db", root: root)
        let items = engine(root, running: ["com.example.open"]).discover()
        let paths = Set(items.map { $0.url.path.replacingOccurrences(of: root.path + "/", with: "") })
        XCTAssertTrue(paths.contains("Library/Caches/com.example.closed"))
        XCTAssertTrue(paths.contains(".npm/_cacache"))
        XCTAssertTrue(paths.contains("Library/Developer/Xcode/DerivedData/App-abc"))
        XCTAssertTrue(paths.contains("Library/Logs"))
        XCTAssertTrue(paths.contains("Library/Application Support/Slack/Cache"))
        XCTAssertFalse(paths.contains("Library/Caches/com.example.open"), "Open application cache offered")
        XCTAssertFalse(paths.contains("Library/Caches/com.apple.system"), "Apple daemon cache offered")
        XCTAssertFalse(paths.contains("Library/Caches/com.example.busy"), "Recently written cache offered")
        XCTAssertFalse(paths.contains { $0.hasPrefix("Documents") || $0.contains("storage") })
        XCTAssertTrue(items.allSatisfy { $0.ruleIdentifier.flatMap(RegenerableRule.init(rawValue:)) != nil })
    }

    func testExecutionKeepsPersonalDataAndRecentLogs() async throws {
        let root = try fixture()
        try write("Library/Caches/com.example.closed/a/blob", root: root)
        try write("Library/Developer/Xcode/DerivedData/App-abc/Build/out", root: root)
        try write("Library/Logs/old.log", root: root)
        let recent = try write("Library/Logs/new.log", root: root, age: 60)
        let personal = try write("Documents/report.pdf", root: root)
        let e = engine(root)
        let items = e.discover()
        let review = CleaningReview(id: UUID(), kind: .regenerable, candidates: items, created: Date())
        let result = await e.execute(review)
        XCTAssertEqual(result.completed, items.count)
        XCTAssertGreaterThan(result.removedBytes, 4_000_000)
        let fm = FileManager.default
        XCTAssertTrue(fm.fileExists(atPath: root.appendingPathComponent("Library/Caches/com.example.closed").path), "Cache folder itself must remain")
        XCTAssertFalse(fm.fileExists(atPath: root.appendingPathComponent("Library/Caches/com.example.closed/a").path))
        XCTAssertFalse(fm.fileExists(atPath: root.appendingPathComponent("Library/Developer/Xcode/DerivedData/App-abc").path))
        XCTAssertFalse(fm.fileExists(atPath: root.appendingPathComponent("Library/Logs/old.log").path))
        XCTAssertTrue(fm.fileExists(atPath: recent.path))
        XCTAssertTrue(fm.fileExists(atPath: personal.path))
        let leftovers = (try? fm.contentsOfDirectory(atPath: root.appendingPathComponent("State/RegenerableQuarantine").path)) ?? []
        XCTAssertTrue(leftovers.isEmpty)
    }

    func testEmptyingTrashKeepsWhatArrivedAfterTheReview() async throws {
        let root = try fixture()
        let reviewed = try write(".Trash/old.bin", root: root)
        let e = engine(root)
        let items = e.discover().filter { $0.ruleIdentifier == RegenerableRule.trash.rawValue }
        XCTAssertEqual(items.count, 1)
        let review = CleaningReview(id: UUID(), kind: .regenerable, candidates: items, created: Date())
        try await Task.sleep(for: .milliseconds(1200))
        let late = try write(".Trash/late.bin", root: root)
        let result = await e.execute(review)
        XCTAssertEqual(result.completed, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: reviewed.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: late.path), "Deleted something the person never saw")
    }

    func testAppOpenedAfterReviewIsDeferred() async throws {
        let root = try fixture()
        let blob = try write("Library/Caches/com.example.late/blob", root: root)
        let items = engine(root).discover()
        let review = CleaningReview(id: UUID(), kind: .regenerable, candidates: items, created: Date())
        let result = await engine(root, running: ["com.example.late"]).execute(review)
        XCTAssertEqual(result.completed, 0)
        XCTAssertEqual(result.deferred, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: blob.path))
    }

    func testReplacedDirectoryIsDeferred() async throws {
        let root = try fixture()
        try write("Library/Caches/com.example.swap/blob", root: root)
        let items = engine(root).discover()
        let dir = root.appendingPathComponent("Library/Caches/com.example.swap")
        try FileManager.default.removeItem(at: dir)
        let replacement = try write("Library/Caches/com.example.swap/other", root: root)
        let result = await engine(root).execute(CleaningReview(id: UUID(), kind: .regenerable, candidates: items, created: Date()))
        XCTAssertEqual(result.completed, 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: replacement.path))
    }

    func testSymlinkedCacheIsNeverFollowed() throws {
        let root = try fixture()
        let target = try write("Documents/precious/blob", root: root)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Library/Caches"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("Library/Caches/com.example.link"), withDestinationURL: target.deletingLastPathComponent())
        XCTAssertTrue(engine(root).discover().isEmpty)
    }

    func testUnavailableSimulatorDeletedThroughSimctlOnly() async throws {
        let root = try fixture()
        let udid = "542B943F-AFE7-41BC-A0E6-C0AE040323DD"
        try write("Library/Developer/CoreSimulator/Devices/\(udid)/data/blob", root: root)
        try write("Library/Developer/CoreSimulator/Devices/11111111-AFE7-41BC-A0E6-C0AE040323DD/data/blob", root: root)
        let json = #"{"devices":{"com.apple.CoreSimulator.SimRuntime.iOS-26-5":[{"udid":"\#(udid)","isAvailable":false,"state":"Shutdown","name":"iPhone 17 Pro"}]}}"#
        let log = SimctlLog()
        let e = engine(root, simulators: json, deleted: log)
        let items = e.discover().filter { $0.ruleIdentifier == RegenerableRule.unavailableSimulator.rawValue }
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first?.subcategory, "Simulador iPhone 17 Pro (iOS 26.5)")
        let result = await e.execute(CleaningReview(id: UUID(), kind: .regenerable, candidates: items, created: Date()))
        XCTAssertEqual(result.completed, 1)
        XCTAssertEqual(log.all, [["delete", udid]])
    }

    func testSimulatorWithDataIsOfferedUnselectedAndDeletedThroughSimctl() async throws {
        let root = try fixture()
        let udid = "542B943F-AFE7-41BC-A0E6-C0AE040323DD"
        try write("Library/Developer/CoreSimulator/Devices/\(udid)/data/blob", root: root)
        let json = #"{"devices":{"com.apple.CoreSimulator.SimRuntime.iOS-27-0":[{"udid":"\#(udid)","isAvailable":true,"state":"Shutdown","name":"QA","dataPathSize":3000000000},{"udid":"11111111-AFE7-41BC-A0E6-C0AE040323DD","isAvailable":true,"state":"Shutdown","name":"Limpio","dataPathSize":18000000}]}}"#
        let log = SimctlLog()
        let e = engine(root, simulators: json, deleted: log)
        let items = e.discover().filter { $0.ruleIdentifier == RegenerableRule.simulatorWithData.rawValue }
        XCTAssertEqual(items.count, 1)
        XCTAssertFalse(items[0].evidence.contains("PRESELECTED"))
        let result = await e.execute(CleaningReview(id: UUID(), kind: .regenerable, candidates: items, created: Date()))
        XCTAssertEqual(result.completed, 1)
        XCTAssertEqual(log.all, [["delete", udid]])
    }

    func testReadOnlyDirectoriesAreActuallyRemoved() throws {
        let root = try fixture()
        let tree = root.appendingPathComponent("q/app/Contents")
        try FileManager.default.createDirectory(at: tree, withIntermediateDirectories: true)
        try Data(repeating: 1, count: 4096).write(to: tree.appendingPathComponent("f"))
        chmod(tree.path, 0o555); chmod(tree.deletingLastPathComponent().path, 0o555)
        SmartCleaningEngine.removeTree(root.appendingPathComponent("q"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("q").path))
    }

    func testDockerImagesOfferedUnselectedAndPrunedOnlyWithApproval() async throws {
        SmartCleaningEngine.trimPauseSeconds = 0
        let root = try fixture()
        try write(".colima/default/colima.yaml", root: root)
        let log = SimctlLog()
        let df = #"{"Type":"Images","Reclaimable":"6.09GB (69%)"}"# + "\n" + #"{"Type":"Containers","Reclaimable":"0B (0%)"}"#
        let e = SmartCleaningEngine(home: root, store: BoundedLocalStore(directory: root.appendingPathComponent("State")), running: { RunningApplications(bundleIDs: [], names: []) }, simulatorTool: { _ in Data(#"{"devices":{}}"#.utf8) }, containerTool: { args in
            log.append(args)
            if args.starts(with: ["docker", "system", "df"]) { return Data(df.utf8) }
            if args.starts(with: ["docker", "image", "prune"]) { return Data("Total reclaimed space: 6.09GB".utf8) }
            if args.contains("fstrim") { return Data("/var/lib/docker: 5.4 GiB (5757919232 bytes) trimmed".utf8) }
            return Data("ok".utf8)
        })
        let items = e.discover().filter { $0.ruleIdentifier == RegenerableRule.dockerImages.rawValue }
        XCTAssertEqual(items.count, 1)
        XCTAssertFalse(items[0].evidence.contains("PRESELECTED"))
        XCTAssertFalse(log.all.contains { $0.contains("prune") })
        let result = await e.execute(CleaningReview(id: UUID(), kind: .regenerable, candidates: items, created: Date()))
        XCTAssertEqual(result.completed, 1)
        XCTAssertEqual(result.cleaned.first?.bytes, 5_757_919_232)
        XCTAssertTrue(log.all.contains { $0.contains("fstrim") })
        XCTAssertTrue(log.all.contains(["docker", "image", "prune", "-a", "-f"]))
        XCTAssertFalse(log.all.contains { $0.contains("volume") || $0.contains("rm") })
    }

    func testRecentlyWrittenDeveloperCacheIsOfferedUnselected() throws {
        let root = try fixture()
        try write(".pub-cache/hosted/pkg/a", root: root, age: 60)
        let items = engine(root).discover().filter { $0.url.path.hasSuffix(".pub-cache/hosted") }
        XCTAssertEqual(items.count, 1)
        XCTAssertFalse(items[0].evidence.contains("PRESELECTED"))
        XCTAssertTrue(items[0].evidence.contains("ALLOW_RECENT"))
    }

    func testTrashIsOfferedButNotPreselected() throws {
        let root = try fixture()
        try write(".Trash/old.zip", root: root)
        let trash = try XCTUnwrap(engine(root).discover().first { $0.ruleIdentifier == RegenerableRule.trash.rawValue })
        XCTAssertFalse(trash.evidence.contains("PRESELECTED"))
        XCTAssertEqual(trash.recoverability, .irreversible)
    }

    func testRunningApplicationOwnership() {
        let apps = RunningApplications(bundleIDs: ["com.google.Chrome", "com.openai.codex"], names: ["Claude"])
        XCTAssertTrue(apps.owns("Google"))
        XCTAssertTrue(apps.owns("com.google.Chrome.helper"))
        XCTAssertTrue(apps.owns("Codex"))
        XCTAssertTrue(apps.owns("Claude"))
        XCTAssertTrue(apps.owns("ab"), "Ambiguous short names are treated as in use")
        XCTAssertFalse(apps.owns("ms-playwright"))
        XCTAssertTrue(apps.owns("codex-runtimes"), "Embedded helper data must count as in use")
        XCTAssertFalse(RunningApplications(bundleIDs: [], names: ["Codex (Service)"]).owns("ms-playwright"))
        XCTAssertTrue(RunningApplications(bundleIDs: [], names: ["Codex (Service)"]).owns("Codex"))
        XCTAssertFalse(RunningApplications(bundleIDs: ["com.spotify.client"], names: []).owns("com.google.GeminiMacOS"))
    }
}

final class LargestConsumersTests: XCTestCase {
    func testRanksChildrenOnceAndExplainsThem() async throws {
        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".storage-autopilot-consumers-" + UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let fm = FileManager.default
        func blob(_ path: String, mb: Int) throws {
            let url = root.appendingPathComponent(path)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(repeating: 9, count: mb * 1_048_576).write(to: url)
        }
        try blob("Library/Application Support/Claude/vm.img", mb: 6)
        try blob("Library/Application Support/Tiny/a", mb: 1)
        try blob(".colima/disk", mb: 4)
        try blob("Library/Other/ignored", mb: 50)
        let result = await LargestConsumersEngine(home: root, applicationsRoot: root.appendingPathComponent("Applications")).scan(minimumBytes: 2 * 1_048_576)
        XCTAssertEqual(result.map(\.title), ["Claude", ".colima"])
        XCTAssertFalse(result[0].isApplication)
        XCTAssertTrue(result[0].note.contains("nunca lo borra"))
    }
}

final class DockerSizeTests: XCTestCase {
    func testParsesDockerDecimalSizes() {
        XCTAssertEqual(SmartCleaningEngine.parseDockerSize("6.09GB (69%)"), 6_090_000_000)
        XCTAssertEqual(SmartCleaningEngine.parseDockerSize("Total reclaimed space: 1.5kB"), 1_500)
        XCTAssertNil(SmartCleaningEngine.parseDockerSize("nada"))
    }
}

final class ActivityAndLargeFilesTests: XCTestCase {
    func testActivityLogKeepsSamplesLightAndRecordsCleanings() throws {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".storage-autopilot-activity-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let log = ActivityLog(store: BoundedLocalStore(directory: dir))
        let t = Date()
        log.record(available: 5_000_000_000, total: 245_000_000_000, now: t)
        log.record(available: 5_050_000_000, total: 245_000_000_000, now: t.addingTimeInterval(60))
        log.record(available: 9_000_000_000, total: 245_000_000_000, now: t.addingTimeInterval(120))
        XCTAssertEqual(log.samples().count, 2)
        log.recordCleaning(measuredBytes: 3_000_000_000, items: [CleanedItem(title: "A", bytes: 2, detail: "x"), CleanedItem(title: "B", bytes: 9, detail: "y")])
        XCTAssertEqual(log.cleanings().first?.items.map(\.title), ["B", "A"])
        XCTAssertEqual(log.totalMeasuredBytes(), 3_000_000_000)
    }

    func testLargeFilesListsOnlyBigPersonalFiles() throws {
        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".storage-autopilot-large-" + UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let movies = root.appendingPathComponent("Movies"); try FileManager.default.createDirectory(at: movies, withIntermediateDirectories: true)
        try Data(repeating: 1, count: 3 * 1_048_576).write(to: movies.appendingPathComponent("big.mov"))
        try Data(repeating: 1, count: 1024).write(to: movies.appendingPathComponent("small.mov"))
        let found = LargeFilesEngine(home: root).scan(minimumBytes: 2 * 1_048_576)
        XCTAssertEqual(found.map { $0.url.lastPathComponent }, ["big.mov"])
    }
}
