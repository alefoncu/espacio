import Foundation
import XCTest
@testable import StorageCore

final class AssessmentTests: XCTestCase {
    func fixture() throws -> URL {
        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".storage-assessment-fixture-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return root
    }
    func file(_ path: String, home: URL, days: Double = 0, data: Data = Data(repeating: 71, count: 1_048_576)) throws -> StorageCandidate {
        let url = home.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
        if days > 0 { try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-days * 86_400)], ofItemAtPath: url.path) }
        var c = RuleEngine().classify(try MetadataReader().read(url), home: home)
        c.category = PathPolicy.contains(home.appendingPathComponent("Downloads"), url) ? .downloads : .personal
        return c
    }
    let capacity = Capacity(total: 245_000_000_000, available: 6_000_000_000, important: nil, opportunistic: nil)
    func report(_ candidates: [StorageCandidate]) -> ScanReport { var r = ScanReport(); r.candidates = candidates; return r }
    func assessment(_ r: ScanReport, home: URL, threshold: Int64 = 512_000) -> StorageAssessment {
        StorageAssessmentEngine().analyze(r, capacity: capacity, home: home, largeThreshold: threshold)
    }
    func testLargeOldAndTemporaryAreRecommendationsWithoutDeletionPermission() throws {
        let home = try fixture()
        var old = try file("Downloads/old.pdf", home: home, days: 200)
        old.lastAccessDate = Date().addingTimeInterval(-200 * 86_400)
        let temporary = try file("Downloads/incomplete.crdownload", home: home, days: 14)
        let installer = try file("Downloads/old.dmg", home: home, days: 100)
        let original = report([old, temporary, installer])
        let findings = assessment(original, home: home).findings
        XCTAssertTrue(findings.contains { $0.kind == .large })
        XCTAssertTrue(findings.contains { $0.kind == .inactive })
        XCTAssertTrue(findings.contains { $0.kind == .temporary })
        XCTAssertTrue(findings.contains { $0.kind == .oldDownloads })
        XCTAssertTrue(findings.contains { $0.kind == .oldInstallers })
        XCTAssertFalse(findings.flatMap(\.candidates).contains { $0.recommendedAction == .deleteVerifiedJunk || $0.recommendedAction == .deleteRegenerable })
        for c in original.candidates { XCTAssertTrue(FileManager.default.fileExists(atPath: c.url.path)) }
    }
    func testRecentUnknownAndFutureAccessDatesCannotProveInactivity() throws {
        let home = try fixture()
        var c = try file("Documents/old.pdf", home: home, days: 200)
        for access in [Optional<Date>.none, Date(timeIntervalSince1970: 0), Date(), Date().addingTimeInterval(86_400)] {
            c.lastAccessDate = access
            XCTAssertFalse(assessment(report([c]), home: home).findings.contains { $0.kind == .inactive })
        }
    }
    func testProtectedOriginalLargeIsVisibleButNotProposedAsOldJunk() throws {
        let home = try fixture(), c = try file("Movies/original.mov", home: home, days: 500)
        let findings = assessment(report([c]), home: home).findings
        XCTAssertEqual(findings.count, 1)
        XCTAssertEqual(findings.first?.kind, .large)
        XCTAssertEqual(findings.first?.protected, true)
        XCTAssertEqual(findings.first?.candidates.first?.recommendedAction, .protected)
    }
    func testCloudOnlySymlinksAndHardLinksNotPresentedAsIndependentOpportunities() throws {
        let home = try fixture(), c = try file("Downloads/a.pdf", home: home, days: 200)
        // The model's immutable isCloud is set by the metadata reader.
        let cloudMetadata = try MetadataReader().read(c.url, cloudRoot: true)
        var hardLink = c; hardLink.isHardLink = true
        let link = home.appendingPathComponent("Downloads/link.pdf")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: c.url)
        XCTAssertTrue(assessment(report([cloudMetadata, hardLink, try MetadataReader().read(link)]), home: home).findings.isEmpty)
    }
    func testExactDuplicatesOutsideDownloadsAreSuggestedAndKeepCanonical() throws {
        let home = try fixture()
        _ = try file("Documents/client-one/photo.png", home: home)
        _ = try file("Desktop/export/photo-copy.png", home: home)
        let scan = DirectScanner(resourceBudget: .fixtureNormal).scan(roots: [home], home: home)
        let duplicates = DuplicateEngine(resourceBudget: .fixtureNormal).analyze(scan, home: home)
        XCTAssertEqual(duplicates.duplicateGroups.count, 1)
        XCTAssertFalse(try XCTUnwrap(duplicates.duplicateGroups.first).semanticRedundancyVerified)
        XCTAssertNil(duplicates.duplicateGroups.first?.physicallyRecoverableBytes)
        XCTAssertEqual(duplicates.candidates.filter { $0.contentHash != nil && $0.recommendedAction == .keep }.count, 1)
        XCTAssertFalse(duplicates.candidates.contains { $0.recommendedAction == .deleteExactRedundantCopy })
        XCTAssertEqual(assessment(duplicates, home: home).findings.filter { $0.kind == .duplicates }.count, 1)
    }
    func testProjectMembershipExcludesContentHashingButMeasuresProtectedUnit() throws {
        let home = try fixture()
        _ = try file("Documents/project-one/data.bin", home: home)
        _ = try file("Documents/project-two/data.bin", home: home)
        for p in ["project-one", "project-two"] {
            try FileManager.default.createDirectory(at: home.appendingPathComponent("Documents/\(p)/.git"), withIntermediateDirectories: true)
        }
        let scan = DirectScanner(resourceBudget: .fixtureNormal).scan(roots: [home], home: home)
        let result = DuplicateEngine(resourceBudget: .fixtureNormal).analyze(scan, home: home)
        XCTAssertTrue(result.duplicateGroups.isEmpty)
        XCTAssertEqual(result.hashBytes, 0)
        let projects = scan.candidates.filter { $0.projectContext != nil }
        XCTAssertEqual(projects.count, 2)
        XCTAssertTrue(projects.allSatisfy { $0.isDirectory && $0.recommendedAction == .protected && ($0.allocatedSize ?? 0) >= 1_048_576 })
    }
    func testLateLargePersonalFileSurvivesFullRetentionBudget() throws {
        let home = try fixture()
        _ = try file("Library/Caches/early.cache", home: home, data: Data(repeating: 1, count: 4096))
        let late = try file("Documents/important.pdf", home: home)
        let scan = DirectScanner(retainLimit: 1, resourceBudget: .fixtureNormal).scan(roots: [home.appendingPathComponent("Library/Caches"), home], home: home)
        XCTAssertEqual(scan.candidates.count, 1)
        XCTAssertEqual(scan.candidates.first?.url, late.url)
        XCTAssertTrue(scan.candidatesTruncated)
        XCTAssertGreaterThanOrEqual(scan.allocatedBytes, 1_048_576 + 4096)
    }
    func testCandidateHeapKeepsLargestRegardlessOfArrivalOrder() throws {
        let home = try fixture()
        let small = try file("Library/Caches/small", home: home, data: Data(repeating: 1, count: 4096))
        let medium = try file("Library/Caches/medium", home: home, data: Data(repeating: 2, count: 8192))
        let large = try file("Library/Caches/large", home: home, data: Data(repeating: 3, count: 16384))
        var buffer = CandidateRetention(limit: 2)
        for c in [large, small, medium] { buffer.offer(c) }
        XCTAssertEqual(Set(buffer.candidates.map(\.url)), Set([large.url, medium.url]))
    }
    func testCoverageReportsDeniedOmissionsRetentionAndHashBudget() throws {
        let home = try fixture()
        var scan = ScanReport(); scan.truncated = true; scan.candidatesTruncated = true; scan.omittedHierarchies = 7; scan.issueCount = 2; scan.duplicateAnalysisLimited = true
        let result = assessment(scan, home: home)
        XCTAssertTrue(result.scanLimited); XCTAssertTrue(result.recommendationsLimited); XCTAssertTrue(result.duplicatesLimited)
        XCTAssertEqual(result.issues, 2); XCTAssertEqual(result.excludedHierarchies, 7)
        XCTAssertTrue(result.coverageDescription.contains("no se han contabilizado como carpetas vacías"))
    }
    func testDuplicateHashBudgetDoesNotClaimExhaustiveSearch() throws {
        let home = try fixture()
        _ = try file("Documents/one.pdf", home: home)
        _ = try file("Documents/two.pdf", home: home)
        let scan = DirectScanner(resourceBudget: .fixtureNormal).scan(roots: [home], home: home)
        let result = DuplicateEngine(workloadLimit: 1, resourceBudget: .fixtureNormal).analyze(scan, home: home)
        XCTAssertTrue(result.duplicateGroups.isEmpty); XCTAssertTrue(result.duplicateAnalysisLimited)
    }
    func testCriticalSpaceStillRunsWholeAnalysisAndFindsDuplicates() async throws {
        let home = try fixture()
        _ = try file("Documents/one.pdf", home: home)
        _ = try file("Desktop/two.pdf", home: home)
        let engine = StorageIntelligenceEngine(home: home, store: BoundedLocalStore(directory: home.appendingPathComponent("State")), analysisRoots: [home], applicationRoots: [], resourceBudget: .fixtureNormal, capacity: capacity)
        let result = try await engine.analyze(runningBundleIDs: [], deep: true, requireCompleteAccess: false) { _ in }
        XCTAssertEqual(result.report.duplicateGroups.count, 1)
        XCTAssertTrue(result.assessment.findings.contains { $0.kind == .duplicates })
    }
    func testNeverTouchPreferenceIsAppliedBeforeDuplicateHashing() async throws {
        let home = try fixture()
        _ = try file("Documents/one.pdf", home: home)
        _ = try file("Desktop/two.pdf", home: home)
        let store = BoundedLocalStore(directory: home.appendingPathComponent("State"))
        try store.write([UserPolicy(id: UUID(), kind: .neverTouch, root: home, category: nil, created: Date(), explicitApproval: true)], name: "user-policies.json")
        let engine = StorageIntelligenceEngine(home: home, store: store, analysisRoots: [home], applicationRoots: [], resourceBudget: .fixtureNormal, capacity: capacity)
        let result = try await engine.analyze(runningBundleIDs: [], deep: true, requireCompleteAccess: false) { _ in }
        XCTAssertTrue(result.report.duplicateGroups.isEmpty)
        XCTAssertEqual(result.report.hashBytes, 0)
    }
    func testProjectInPublicTemporaryDirectoryStillHasNoInternalCandidates() throws {
        let home = try fixture()
        let temporary = try XCTUnwrap(PathPolicy.userTemporaryDirectory()).appendingPathComponent("storage-assessment-project-fixture-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        addTeardownBlock { try? FileManager.default.removeItem(at: temporary) }
        try Data("// synthetic project marker".utf8).write(to: temporary.appendingPathComponent("Package.swift"))
        try Data(repeating: 3, count: 4096).write(to: temporary.appendingPathComponent("data.bin"))
        let scan = DirectScanner(resourceBudget: .fixtureNormal).scan(roots: [temporary], home: home)
        XCTAssertEqual(scan.candidates.count, 1)
        XCTAssertEqual(scan.candidates.first?.projectContext, temporary.path)
        XCTAssertEqual(scan.candidates.first?.recommendedAction, .protected)
        XCTAssertGreaterThan(scan.candidates.first?.allocatedSize ?? 0, 0, "fixture: url=\(scan.candidates.first?.url.path ?? "nil") symlinkAncestor=\(PathPolicy.hasSymlinkAncestor(temporary)) cloud=\(scan.candidates.first?.isCloud.description ?? "nil") warnings=\(scan.candidates.first?.warnings ?? []) issues=\(scan.issues)")
    }
}

final class IntelligenceHeuristicsTests: XCTestCase {
    func testInstallerMatchesInstalledApplicationName() {
        let names: Set<String> = ["firefox", "visualstudiocode"]
        XCTAssertTrue(StorageAssessmentEngine.installerMatches("Firefox 120.0", names))
        XCTAssertFalse(StorageAssessmentEngine.installerMatches("Unrelated-Tool 2", names))
        XCTAssertFalse(StorageAssessmentEngine.installerMatches("fi", names))
    }
    func testCopyNamesAreRecognised() {
        XCTAssertTrue(CanonicalCopyEngine.looksLikeCopy("report (1)"))
        XCTAssertTrue(CanonicalCopyEngine.looksLikeCopy("report copia"))
        XCTAssertFalse(CanonicalCopyEngine.looksLikeCopy("report"))
    }
}
