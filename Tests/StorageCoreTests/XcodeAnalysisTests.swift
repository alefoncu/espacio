import XCTest
@testable import StorageCore

final class XcodeAnalysisTests: XCTestCase {
    func classify(_ path: String) throws -> StorageCandidate {
        let home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".storage-xcode-fixture-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: home) }
        let url = home.appendingPathComponent("Library/Developer/" + path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("synthetic metadata fixture".utf8).write(to: url)
        return XcodeStorageAnalyzer().analyze(RuleEngine().classify(try MetadataReader().read(url), home: home), home: home)
    }
    func testArchivesAndSimulatorPersonalStateAreProtected() throws {
        for path in ["Xcode/Archives/2026/App.xcarchive/data", "Xcode/DerivedData/A/Build/Intermediates.noindex/ArchiveIntermediates/App/symbols", "CoreSimulator/Devices/UUID/data/file", "CoreSimulator/Profiles/Runtimes/iOS.simruntime/file"] {
            let c = try classify(path)
            XCTAssertEqual(c.recommendedAction, .protected, path)
            XCTAssertEqual(c.risk, .critical)
            XCTAssertEqual(c.estimatedRecoverableBytes, 0)
        }
    }
    func testSourcePackagesAreNotDisposableBuildCache() throws {
        let c = try classify("Xcode/DerivedData/Project/SourcePackages/checkouts/Dependency/notes.txt")
        XCTAssertEqual(c.recommendedAction, .protected)
        XCTAssertEqual(c.subcategory, "Dependencias y repositorios de SwiftPM")
    }
    func testIndexModulesAndBuildProductsHaveDifferentMeanings() throws {
        let paths = ["Xcode/DerivedData/Project/Index.noindex/store/record", "Xcode/DerivedData/ModuleCache.noindex/module.pcm", "Xcode/DerivedData/Project/Build/Products/Debug/App", "Xcode/DerivedData/Project/Build/Intermediates.noindex/App.build/record"]
        let items = try paths.map(classify)
        XCTAssertEqual(Set(items.compactMap(\.subcategory)).count, 4)
        for c in items {
            XCTAssertEqual(c.recommendedAction, .deferAction)
            XCTAssertNil(c.expectedRecovery)
            XCTAssertEqual(c.estimatedRecoverableBytes, 0)
        }
    }
    func testUnknownXcodeContentIsNeverDeleted() throws {
        let c = try classify("Xcode/FutureFormat/cache-looking-file")
        XCTAssertEqual(c.recommendedAction, .deferAction)
        XCTAssertEqual(c.confidence, .unknown)
    }
    func testProjectNameDoesNotImpersonateIndexLocation() throws {
        let c = try classify("Xcode/DerivedData/Index.noindex/Unrecognized/file")
        XCTAssertEqual(c.subcategory, "DerivedData sin tipo verificado")
    }
}
