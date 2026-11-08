import XCTest
@testable import StorageCore

final class SafetyTests: XCTestCase {
    func fixture() throws -> URL {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".storage-autopilot-fixture-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }
    func testUnknownNeverDeletesAndDryRunCannotMutate() throws {
        let home = try fixture()
        let file = home.appendingPathComponent("personal.txt")
        try Data("important".utf8).write(to: file)
        let r = DirectScanner(resourceBudget: .fixtureNormal).scan(roots: [home], home: home)
        let c = try XCTUnwrap(r.candidates.first { $0.url.path == file.path })
        XCTAssertEqual(c.recommendedAction, .keep)
        XCTAssertEqual(c.estimatedRecoverableBytes, 0)
        XCTAssertThrowsError(try DryRunExecutor().execute(c))
        XCTAssertEqual(try Data(contentsOf: file), Data("important".utf8))
    }
    func testSymlinkLoopAndEscapeAreNotFollowed() throws {
        let home = try fixture()
        try FileManager.default.createSymbolicLink(at: home.appendingPathComponent("loop"), withDestinationURL: home)
        let outside = try fixture()
        try Data(repeating: 1, count: 4096).write(to: outside.appendingPathComponent("secret"))
        try FileManager.default.createSymbolicLink(at: home.appendingPathComponent("escape"), withDestinationURL: outside)
        let r = DirectScanner(resourceBudget: .fixtureNormal).scan(roots: [home], home: home)
        XCTAssertEqual(r.examined, 3)
        XCTAssertFalse(r.candidates.contains { $0.url.lastPathComponent == "secret" })
    }
    func testHardLinksCountOnceAndOverlappingRoots() throws {
        let home = try fixture()
        let a = home.appendingPathComponent("a")
        try Data(repeating: 1, count: 8192).write(to: a)
        try FileManager.default.linkItem(at: a, to: home.appendingPathComponent("b"))
        let r = DirectScanner(resourceBudget: .fixtureNormal).scan(roots: [home, home], home: home)
        let allocated = try XCTUnwrap(r.candidates.first { $0.url.path == a.path }?.allocatedSize)
        XCTAssertEqual(r.allocatedBytes, allocated)
        XCTAssertEqual(r.examined, 3)
    }
    func testProtectedLibraryIsNotTraversed() throws {
        let home = try fixture()
        let library = home.appendingPathComponent("Memories.photoslibrary")
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        try Data("private".utf8).write(to: library.appendingPathComponent("original"))
        let r = DirectScanner(resourceBudget: .fixtureNormal).scan(roots: [home], home: home)
        XCTAssertFalse(r.candidates.contains { $0.url.lastPathComponent == "original" })
        XCTAssertEqual(r.candidates.first { $0.url.path == library.path }?.recommendedAction, .protected)
    }
    func testMissingRootIsUnknownNotEmpty() throws {
        let home = try fixture()
        let r = DirectScanner(resourceBudget: .fixtureNormal).scan(roots: [home.appendingPathComponent("missing")], home: home)
        XCTAssertFalse(r.isComplete)
        XCTAssertEqual(r.issues.count, 1)
    }
    func testLimitIsReported() throws {
        let home = try fixture()
        try Data().write(to: home.appendingPathComponent("😀"))
        let r = DirectScanner(limit: 1, resourceBudget: .fixtureNormal).scan(roots: [home], home: home)
        XCTAssertTrue(r.truncated)
    }
    func testReplacedResourceInvalidatesDryRun() throws {
        let home = try fixture()
        let file = home.appendingPathComponent("a")
        try Data("a".utf8).write(to: file)
        let c = try XCTUnwrap(DirectScanner(resourceBudget: .fixtureNormal).scan(roots: [home], home: home).candidates.first { $0.url.path == file.path })
        try Data("changed".utf8).write(to: file)
        XCTAssertThrowsError(try DryRunExecutor().validate(c))
    }
}
