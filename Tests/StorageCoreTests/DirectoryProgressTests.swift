import Foundation
import XCTest
@testable import StorageCore

private final class DirectoryObservations: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [URL] = []
    func append(_ url: URL) { lock.lock(); defer { lock.unlock() }; values.append(url) }
    func snapshot() -> [URL] { lock.lock(); defer { lock.unlock() }; return values }
}

private final class ProgressObservations: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Double] = []
    func append(_ value: Double) { lock.lock(); defer { lock.unlock() }; values.append(value) }
    func snapshot() -> [Double] { lock.lock(); defer { lock.unlock() }; return values }
}

final class DirectoryProgressTests: XCTestCase {
    private func fixture() throws -> URL {
        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".storage-autopilot-fixture-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return root
    }
    func testScannerReportsRealDirectoryWithoutReadingFileContentsOrFollowingLinks() throws {
        let root = try fixture(), outside = try fixture()
        let file = root.appendingPathComponent("keep.txt")
        let contents = Data("preserve me".utf8)
        try contents.write(to: file)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("outside"), withDestinationURL: outside)
        let observed = DirectoryObservations()
        let report = DirectScanner(resourceBudget: .fixtureNormal).scan(roots: [root], home: root, currentDirectory: { observed.append($0) })
        XCTAssertEqual(observed.snapshot().first, root)
        XCTAssertFalse(observed.snapshot().contains(file))
        XCTAssertFalse(observed.snapshot().contains(outside))
        XCTAssertEqual(report.examined, 3)
        XCTAssertEqual(try Data(contentsOf: file), contents)
    }
    func testAnalysisForwardsDirectoryAlongsideFilesystemPhase() async throws {
        let root = try fixture()
        try Data("fixture".utf8).write(to: root.appendingPathComponent("a.txt"))
        let observations = DirectoryObservations()
        let engine = StorageIntelligenceEngine(home: root, store: BoundedLocalStore(directory: root.appendingPathComponent("state")), analysisRoots: [root], applicationRoots: [], resourceBudget: .fixtureNormal, capacity: Capacity(total: 245_000_000_000, available: 100_000_000_000, important: nil, opportunistic: nil))
        _ = try await engine.analyze(runningBundleIDs: [], deep: false, requireCompleteAccess: false) { update in
            if update.phase == .filesystem, let directory = update.currentDirectory { observations.append(directory) }
        }
        XCTAssertEqual(observations.snapshot().first, root)
    }
    func testRootProgressAdvancesAndDoesNotFinishTruncatedTraversal() throws {
        let root = try fixture()
        let a = root.appendingPathComponent("a"), b = root.appendingPathComponent("b")
        try FileManager.default.createDirectory(at: a, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: b, withIntermediateDirectories: true)
        try Data("keep".utf8).write(to: a.appendingPathComponent("file.txt"))
        let observed = ProgressObservations()
        _ = DirectScanner(resourceBudget: .fixtureNormal).scan(roots: [a, b], home: root, rootProgress: { done, total in
            observed.append(Double(done) / Double(total))
        })
        XCTAssertEqual(observed.snapshot(), [0, 0.5, 1])
        let partial = ProgressObservations()
        let report = DirectScanner(limit: 1, resourceBudget: .fixtureNormal).scan(roots: [a, b], home: root, rootProgress: { done, total in
            partial.append(Double(done) / Double(total))
        })
        XCTAssertTrue(report.truncated)
        XCTAssertEqual(partial.snapshot(), [0])
    }

    func testAnalysisProgressNeverRegressesDuringDirectoryUpdates() async throws {
        let root = try fixture()
        try Data("fixture".utf8).write(to: root.appendingPathComponent("file.txt"))
        let observed = ProgressObservations()
        let engine = StorageIntelligenceEngine(home: root, store: BoundedLocalStore(directory: root.appendingPathComponent("state")), analysisRoots: [root], applicationRoots: [], resourceBudget: .fixtureNormal, capacity: Capacity(total: 245_000_000_000, available: 100_000_000_000, important: nil, opportunistic: nil))
        // Consumers keep the maximum: directory-only events carry no new work fraction.
        _ = try await engine.analyze(runningBundleIDs: [], deep: false, requireCompleteAccess: false) { update in
            if update.fractionCompleted != nil || update.currentDirectory == nil && update.examined == nil {
                observed.append(update.overallFraction)
            }
        }
        let values = observed.snapshot()
        XCTAssertEqual(values.first, 0)
        XCTAssertEqual(values.last, 1)
        XCTAssertEqual(values, values.sorted())
        XCTAssertTrue(values.contains(0.82))
    }

    func testCancelledScanDoesNotCompleteRootProgress() async throws {
        let root = try fixture()
        let observed = ProgressObservations()
        let task = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            return DirectScanner(resourceBudget: .fixtureNormal).scan(roots: [root], home: root, rootProgress: { done, total in
                observed.append(Double(done) / Double(total))
            })
        }
        let report = await task.value
        XCTAssertTrue(report.cancelled)
        XCTAssertEqual(observed.snapshot(), [0])
    }

}
