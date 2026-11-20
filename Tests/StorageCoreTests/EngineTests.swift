import XCTest
import Darwin
import CoreServices
@testable import StorageCore

final class EngineTests: XCTestCase {
    func fixture() throws -> URL {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".storage-autopilot-fixture-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }
    func file(_ name: String = "data", in root: URL, data: Data = Data("fixture".utf8)) throws -> StorageCandidate {
        let url = root.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
        return try MetadataReader().read(url)
    }
    func testSameSizeChangeIsRejected() throws {
        let root = try fixture(), c = try file(in: root)
        try Data("changed".utf8).write(to: c.url)
        XCTAssertThrowsError(try DryRunExecutor().validate(c))
    }
    func testMovedAndRemovedFileAreRejected() throws {
        let root = try fixture(), c = try file(in: root)
        try FileManager.default.moveItem(at: c.url, to: root.appendingPathComponent("moved"))
        XCTAssertThrowsError(try DryRunExecutor().validate(c))
    }
    func testSymlinkReplacementIsRejected() throws {
        let root = try fixture(), c = try file(in: root)
        let target = try file("target", in: root)
        try FileManager.default.removeItem(at: c.url)
        try FileManager.default.createSymbolicLink(at: c.url, withDestinationURL: target.url)
        XCTAssertThrowsError(try DryRunExecutor().validate(c))
        XCTAssertThrowsError(try BoundedHasher().hash(c, quick: false, budget: 100))
    }
    func testProjectMarkersProtectWholeHierarchy() throws {
        let root = try fixture()
        _ = try file("Project/Package.swift", in: root)
        _ = try file("Project/Sources/precious.swift", in: root)
        let r = DirectScanner(resourceBudget: .fixtureNormal).scan(roots: [root], home: root)
        XCTAssertEqual(r.candidates.first { $0.name == "Project" }?.recommendedAction, .protected)
        XCTAssertFalse(r.candidates.contains { $0.name == "precious.swift" })
    }
    func testDependenciesAreProtected() throws {
        let root = try fixture()
        _ = try file("node_modules/module.js", in: root)
        let r = DirectScanner(resourceBudget: .fixtureNormal).scan(roots: [root], home: root)
        XCTAssertEqual(r.candidates.first { $0.name == "node_modules" }?.recommendedAction, .protected)
        XCTAssertFalse(r.candidates.contains { $0.name == "module.js" })
    }
    func testSparseFileUsesAllocatedBlocks() throws {
        let root = try fixture(), url = root.appendingPathComponent("sparse")
        let fd = open(url.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
        XCTAssertGreaterThanOrEqual(fd, 0)
        XCTAssertEqual(ftruncate(fd, 100_000_000), 0); close(fd)
        let c = try MetadataReader().read(url)
        XCTAssertTrue(c.isSparse)
        XCTAssertEqual(c.logicalSize, 100_000_000)
        XCTAssertLessThan(c.allocatedSize ?? 100_000_000, 100_000_000)
    }
    func testHardLinkCannotBeRedundantPhysicalCopy() throws {
        let root = try fixture(), c = try file("a", in: root)
        try FileManager.default.linkItem(at: c.url, to: root.appendingPathComponent("b"))
        let linked = try MetadataReader().read(c.url)
        XCTAssertTrue(linked.isHardLink)
        XCTAssertEqual(linked.linkCount, 2)
    }
    func testExactInstallerPipelineKeepsCanonicalAndDoesNotPromisePhysicalBytes() throws {
        let root = try fixture()
        _ = try file("Downloads/one.dmg", in: root)
        _ = try file("Downloads/two.dmg", in: root)
        let scan = DirectScanner(resourceBudget: .fixtureNormal).scan(roots: [root], home: root)
        let r = DuplicateEngine(resourceBudget: .fixtureNormal).analyze(scan, home: root)
        XCTAssertEqual(r.duplicateGroups.count, 1)
        XCTAssertNil(r.duplicateGroups.first?.physicallyRecoverableBytes)
        XCTAssertEqual(r.candidates.filter { $0.contentHash != nil && $0.recommendedAction == .keep }.count, 1)
        XCTAssertEqual(r.candidates.filter { $0.contentHash != nil && $0.recommendedAction == .askUser }.count, 1)
    }
    func testSameNameDifferentContentIsNotDuplicate() throws {
        let root = try fixture()
        _ = try file("Downloads/a.dmg", in: root, data: Data("one".utf8))
        _ = try file("Downloads/b.dmg", in: root, data: Data("two".utf8))
        XCTAssertTrue(DuplicateEngine(resourceBudget: .fixtureNormal).analyze(DirectScanner(resourceBudget: .fixtureNormal).scan(roots: [root], home: root), home: root).duplicateGroups.isEmpty)
    }
    func testEqualPersonalFilesAreNotAutoRedundant() throws {
        let root = try fixture()
        _ = try file("Documents/ClientOne/a.dmg", in: root)
        _ = try file("Documents/ClientTwo/b.dmg", in: root)
        let result = DuplicateEngine(resourceBudget: .fixtureNormal).analyze(DirectScanner(resourceBudget: .fixtureNormal).scan(roots: [root], home: root), home: root)
        XCTAssertEqual(result.duplicateGroups.count, 1)
        XCTAssertFalse(try XCTUnwrap(result.duplicateGroups.first).semanticRedundancyVerified)
        XCTAssertFalse(result.candidates.contains { $0.recommendedAction == .deleteExactRedundantCopy })
    }
    func testHashBudgetAndCloudInspectionAreBlocked() throws {
        let root = try fixture(), c = try file(in: root)
        XCTAssertThrowsError(try BoundedHasher().hash(c, quick: false, budget: 1))
        let cloud = try MetadataReader().read(c.url, cloudRoot: true)
        XCTAssertThrowsError(try BoundedHasher().hash(cloud, quick: false, budget: 100))
    }
    func testEmergencySkipsDuplicateHashing() throws {
        let root = try fixture()
        _ = try file("Downloads/a.dmg", in: root); _ = try file("Downloads/b.dmg", in: root)
        let r = DuplicateEngine(resourceBudget: .fixtureNormal).analyze(DirectScanner(resourceBudget: .fixtureNormal).scan(roots: [root], home: root), home: root, emergency: true)
        XCTAssertEqual(r.hashBytes, 0)
    }
    func testUnknownCloudSyncPinnedUploadAndConflictStayLocal() throws {
        let root = try fixture(), base = try file(in: root)
        for state in [CloudState.unknown, .uploading, .unsynced, .conflicted, .pinned, .offline, .quotaExceeded, .cloudOnly] {
            var c = base; c.cloudState = state; c.recommendedAction = .evictLocalCloudCopy
            let decision = DecisionSafetyValidator().sanitize(c, home: root)
            XCTAssertFalse(RolloutPolicy().permits(decision))
            XCTAssertNotEqual(decision.recommendedAction, .evictLocalCloudCopy)
        }
    }
    func testAllRiskAndRecoveryUnknownsFailClosed() throws {
        let root = try fixture(), c = try file(in: root)
        for action in [Action.deleteRegenerable, .deleteVerifiedJunk, .emptyTrash, .deleteExactRedundantCopy, .archiveToICloud, .evictLocalCloudCopy, .uninstallUsingSupportedMethod] {
            var input = c; input.recommendedAction = action
            XCTAssertEqual(DecisionSafetyValidator().sanitize(input, home: root).recommendedAction, .deferAction)
        }
    }
    func testNeverTouchOutranksEvenVerifiedPolicy() throws {
        let root = try fixture()
        var c = try file("Passwords.kdbx", in: root)
        c.confidence = .verified; c.risk = .minimal; c.recommendedAction = .deleteRegenerable
        XCTAssertEqual(DecisionSafetyValidator().sanitize(c, home: root).recommendedAction, .protected)
    }
    func testHealthyTargetHasEmptyPlan() throws {
        let root = try fixture()
        let r = DirectScanner(resourceBudget: .fixtureNormal).scan(roots: [root], home: root)
        let capacity = Capacity(total: 245_000_000_000, available: 100_000_000_000, important: nil, opportunistic: nil)
        XCTAssertTrue(StoragePlanEngine().build(r, capacity: capacity).items.isEmpty)
    }
    func testDynamicSessionStopsWhenAnotherAppFreedEnough() {
        XCTAssertTrue(DynamicPlanSession().shouldStop(currentFree: 40_000_000_000, target: 35_000_000_000))
    }
    func testTrashIsNotRecoveredBytes() {
        let m = RecoveryMeasurement(expectedRecoveredBytes: 0, beforeFreeBytes: 100, afterFreeBytes: 95, movedToTrashBytes: 200)
        XCTAssertEqual(m.actualFreedBytes, 0); XCTAssertEqual(m.measuredStorageChange, -5)
    }
    func testFSEventsDropRequiresFullRescan() {
        var s = ChangeSnapshot(); s.requiresFullRescan = false
        s.record(path: "/fake", flags: UInt32(kFSEventStreamEventFlagKernelDropped), eventID: 42)
        XCTAssertTrue(s.requiresFullRescan); XCTAssertEqual(s.latestEventID, 42)
    }
    func testFutureUnvalidatedOSDoesNotEnableAutoRules() throws {
        let policy = try RuleVersionPolicy.load()
        XCTAssertFalse(policy.validates(osVersion: "99.0.0", applicationID: nil, version: nil))
    }
    func testCandidateRetentionDoesNotStopAggregateAccounting() throws {
        let root = try fixture()
        _ = try file("a", in: root); _ = try file("b", in: root)
        let full = DirectScanner(resourceBudget: .fixtureNormal).scan(roots: [root], home: root)
        let bounded = DirectScanner(retainLimit: 1, resourceBudget: .fixtureNormal).scan(roots: [root], home: root)
        XCTAssertTrue(bounded.candidatesTruncated)
        XCTAssertEqual(full.allocatedBytes, bounded.allocatedBytes)
    }
    func testDeniedDirectoryIsIssueNotEmpty() throws {
        let root = try fixture(), denied = root.appendingPathComponent("denied")
        try FileManager.default.createDirectory(at: denied, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: denied.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: denied.path) }
        let r = DirectScanner(resourceBudget: .fixtureNormal).scan(roots: [root], home: root)
        XCTAssertTrue(r.issues.contains { $0.state == .denied })
        XCTAssertFalse(r.isComplete)
    }
    func testLocalStoreBlocksSymlinkAndHardLinkTargets() throws {
        let root = try fixture(), outside = try fixture()
        let destination = outside.appendingPathComponent("do-not-overwrite.json")
        try Data("preserve".utf8).write(to: destination)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("history.json"), withDestinationURL: destination)
        XCTAssertThrowsError(try BoundedLocalStore(directory: root).write([1], name: "history.json"))
        XCTAssertEqual(try Data(contentsOf: destination), Data("preserve".utf8))
        try FileManager.default.removeItem(at: root.appendingPathComponent("history.json"))
        try FileManager.default.linkItem(at: destination, to: root.appendingPathComponent("history.json"))
        XCTAssertThrowsError(try BoundedLocalStore(directory: root).write([1], name: "history.json"))
    }
    func testLocalStoreBlocksSymlinkAncestorBeforeCreatingFiles() throws {
        let root = try fixture(), outside = try fixture(), link = root.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)
        XCTAssertThrowsError(try BoundedLocalStore(directory: link.appendingPathComponent("nested")).write([1], name: "history.json"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: outside.appendingPathComponent("nested").path))
    }
    func testBoundedAtomicHistoryRoundTrip() throws {
        let root = try fixture(), store = BoundedLocalStore(directory: root)
        try store.write([1, 2, 3], name: "history.json")
        XCTAssertEqual(try store.read("history.json", as: [Int].self), [1, 2, 3])
        XCTAssertThrowsError(try BoundedLocalStore(directory: root, maxBytes: 1).write([1, 2], name: "too-large.json"))
    }
    func testArchiveKeepsOriginalWithoutRemoteProof() throws {
        let root = try fixture(), c = try file(in: root)
        let tx = ArchiveTransaction(id: UUID(), source: c, approvedDestination: root.appendingPathComponent("archive"))
        let result = TransactionalArchiveEngine().evaluate(tx, network: NetworkPolicy(online: true, expensive: false, constrained: false, onBattery: false), quotaAvailable: nil, home: root)
        XCTAssertEqual(result.state, .sourceRetained)
        XCTAssertFalse(result.canReleaseSource)
        XCTAssertTrue(FileManager.default.fileExists(atPath: c.url.path))
    }
    func testHotspotOfflineAndQuotaDoNotArchive() {
        XCTAssertFalse(NetworkPolicy(online: false).permitsArchive(bytes: 1))
        XCTAssertFalse(NetworkPolicy(online: true, expensive: true, constrained: false, onBattery: false).permitsArchive(bytes: 100_000_000_000))
    }
    func testRecoveryNeverReplaysInterruptedOperations() throws {
        let root = try fixture(), c = try file(in: root)
        let item = OperationRecord(id: UUID(), candidateID: c.id, action: .moveToTrash, sourceURL: c.url, expectedFingerprint: c.fingerprint, expectedResult: "Trash", state: .executing, detail: "", created: Date())
        let recovered = RecoveryEngine().recover([item])
        XCTAssertEqual(recovered.first?.state, .deferred)
        XCTAssertEqual(try Data(contentsOf: c.url), Data("fixture".utf8))
    }
    func testGrowthDoesNotConfuseDifferentCoverage() {
        let a = HistorySample(timestamp: Date(), freeBytes: 1, categoryBytes: [.caches: 1], rootBytes: [:], complete: true, scope: "A")
        let b = HistorySample(timestamp: Date(), freeBytes: 1, categoryBytes: [.caches: 500_000_000], rootBytes: [:], complete: true, scope: "B")
        XCTAssertTrue(RootCauseEngine().analyze([a, b]).isEmpty)
    }
    func testLearningCannotSilentlyCreateDeletion() throws {
        let root = try fixture(), c = try file(in: root)
        let policy = UserPolicy(id: UUID(), kind: .autoCleanCategory, root: root, category: nil, created: Date(), explicitApproval: false)
        XCTAssertEqual(UserBehaviourEngine().apply([policy], to: c).recommendedAction, .keep)
    }
    func testFixtureUnicodeZeroLengthAndLongName() throws {
        let root = try fixture()
        _ = try file("😀 café e\u{301} " + String(repeating: "x", count: 180), in: root, data: Data())
        let report = DirectScanner(resourceBudget: .fixtureNormal).scan(roots: [root], home: root)
        XCTAssertEqual(report.filesExamined, 1)
        XCTAssertTrue(report.candidates.contains { $0.isFile && $0.logicalSize == 0 })
    }
}

extension EngineTests {
    func testCloneAccountingDoesNotPromiseLogicalRecovery() throws {
        let root = try fixture(), a = try file("Downloads/first.dmg", in: root, data: Data(repeating: 7, count: 32_768))
        let b = root.appendingPathComponent("Downloads/second.dmg")
        guard clonefile(a.url.path, b.path, 0) == 0 else { throw XCTSkip("El volumen del fixture no soporta clonefile") }
        let report = DuplicateEngine(resourceBudget: .fixtureNormal).analyze(DirectScanner(resourceBudget: .fixtureNormal).scan(roots: [root], home: root), home: root)
        XCTAssertEqual(report.duplicateGroups.count, 1)
        XCTAssertNil(report.duplicateGroups.first?.physicallyRecoverableBytes)
    }
    func testNestedProtectedPackageCannotEscapeNeverTouch() throws {
        let root = try fixture()
        let path = root.appendingPathComponent("Photos.photoslibrary/resources/tempting.cache")
        XCTAssertNotNil(NeverTouchEngine().reason(for: path, home: root))
    }
    func testOnlySingleQuestionGroupForEquivalentInstallers() throws {
        let root = try fixture()
        _ = try file("Downloads/a.dmg", in: root); _ = try file("Downloads/b.dmg", in: root, data: Data("different".utf8))
        let report = DirectScanner(resourceBudget: .fixtureNormal).scan(roots: [root], home: root)
        let plan = StoragePlanEngine().build(report, capacity: Capacity(total: 245_000_000_000, available: 6_000_000_000, important: nil, opportunistic: nil))
        XCTAssertEqual(plan.questions.count, 1)
        XCTAssertEqual(plan.questions.first?.candidateIDs.count, 2)
        XCTAssertEqual(plan.guaranteedRecovery, 0)
    }
    func testRuleResourceIsPackagedAndKnowledgeIsNotAnAutomaticRule() throws {
        XCTAssertGreaterThan(RuleDatabase.bundled().locations.count, 25)
        let policy = try RuleVersionPolicy.load()
        XCTAssertTrue(policy.safeCleaningRules.isEmpty)
        XCTAssertTrue(policy.validatedAutomaticMacOSVersions.isEmpty)
    }
    func testJournalRoundTripAndRecoveryKeepFiles() async throws {
        let root = try fixture(), c = try file(in: root)
        let store = BoundedLocalStore(directory: root.appendingPathComponent("journal"))
        let journal = OperationJournal(store: store)
        let record = OperationRecord(id: UUID(), candidateID: c.id, action: .moveToTrash, sourceURL: c.url, expectedFingerprint: c.fingerprint, expectedResult: "reversible", state: .prepared, detail: "fixture", created: Date())
        try await journal.append(record)
        let records = try await journal.records()
        XCTAssertEqual(records.count, 1)
        let recovered = try XCTUnwrap(RecoveryEngine().recover(records).first)
        XCTAssertEqual(recovered.state, .deferred)
        try await journal.replace(recovered)
        let final = try await journal.records()
        XCTAssertEqual(final.first?.state, .deferred)
        XCTAssertTrue(FileManager.default.fileExists(atPath: c.url.path))
    }
    func testHistoryBoundedAndLowSpaceDoesNotWrite() async throws {
        let root = try fixture(), store = BoundedLocalStore(directory: root.appendingPathComponent("store"))
        let history = StorageHistory(store: store)
        try await history.record(ScanReport(), capacity: Capacity(total: 100_000_000, available: 1, important: nil, opportunistic: nil))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.directory.path))
    }
    func testFullIntelligenceFlowUsesOnlySyntheticFixtureAndNoMutation() async throws {
        let root = try fixture()
        _ = try file("Downloads/a.dmg", in: root)
        _ = try file("Downloads/b.dmg", in: root)
        let storage = root.appendingPathComponent("engine-state")
        let engine = StorageIntelligenceEngine(home: root, store: BoundedLocalStore(directory: storage), analysisRoots: [root], applicationRoots: [], resourceBudget: .fixtureNormal, capacity: Capacity(total: 245_000_000_000, available: 100_000_000_000, important: nil, opportunistic: nil))
        let result = try await engine.analyze(runningBundleIDs: [], deep: false, requireCompleteAccess: false, progress: { _ in })
        XCTAssertEqual(result.report.duplicateGroups.count, 1)
        XCTAssertEqual(result.measurement.expectedRecoveredBytes, 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("Downloads/a.dmg").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("Downloads/b.dmg").path))
        XCTAssertEqual(result.plan.guaranteedRecovery, 0)
    }
    func testUnknownAndMissingAccessCannotAuthorizeCompleteScan() async throws {
        let root = try fixture()
        XCTAssertFalse(AccessCapabilityEngine().snapshot(home: root).canStartCompleteAnalysis)
        let engine = StorageIntelligenceEngine(home: root, store: BoundedLocalStore(directory: root.appendingPathComponent("store")), analysisRoots: [root], applicationRoots: [], resourceBudget: .fixtureNormal, capacity: Capacity(total: 245_000_000_000, available: 100_000_000_000, important: nil, opportunistic: nil))
        do {
            _ = try await engine.analyze(runningBundleIDs: [], deep: false, progress: { _ in })
            XCTFail("Debe exigir evidencia real de acceso")
        } catch IntelligenceError.completeAccessRequired { }
    }
    func testAsyncDeadlineCanResolveOnlyOnce() async {
        let reply = AsyncReply<Int>()
        reply.finish(1)
        let answer = await withCheckedContinuation { continuation in reply.install(continuation); reply.finish(2) }
        XCTAssertEqual(answer, 1)
    }
    func testProductionStageCannotBeEnabledByPreferences() throws {
        let root = try fixture()
        var c = try file(in: root)
        c.confidence = .verified; c.risk = .minimal; c.importance = .low
        c.recoverability = .trashRecoverable; c.recommendedAction = .moveToTrash; c.ruleIdentifier = "pretend-verified"
        var policy = RolloutPolicy(); policy.stage = .autopilot; policy.reviewedRuleIDs.insert("pretend-verified")
        XCTAssertFalse(policy.permits(c))
    }
}

extension EngineTests {
    func testScopedPreferenceDoesNotExpandBeyondFolderAndCategory() throws {
        let root = try fixture()
        var c = try file("Other/data", in: root); c.category = .caches
        let policy = UserPolicy(id: UUID(), kind: .keepLocal, root: root.appendingPathComponent("Approved"), category: .caches, created: Date(), explicitApproval: true)
        XCTAssertEqual(UserBehaviourEngine().apply([policy], to: c).recommendedAction, .keep)
    }
    func testExtremeForecastCannotOverflowOrCrashPlanner() {
        let capacity = Capacity(total: Int64.max, available: 1, important: nil, opportunistic: nil)
        var context = TargetContext(); context.recentDailyGrowth = .max; context.expectedTemporaryWrites = .max
        let target = FreeSpaceTargetEngine().target(capacity, context: context)
        XCTAssertGreaterThan(target, 0)
        XCTAssertLessThanOrEqual(target, capacity.total / 4)
    }
    func testNegativeCorruptHistoryIsNotAStorageGrowthSignal() {
        let old = HistorySample(timestamp: Date(timeIntervalSince1970: 1), freeBytes: 1, categoryBytes: [.caches: .min], rootBytes: [:], complete: true, scope: "same")
        let new = HistorySample(timestamp: Date(timeIntervalSince1970: 2), freeBytes: 1, categoryBytes: [.caches: .max], rootBytes: [:], complete: true, scope: "same")
        XCTAssertTrue(RootCauseEngine().analyze([old, new]).isEmpty)
    }
    func testUnavailableOwningAppIsNotTreatedAsClosedOrUninstalled() throws {
        let root = try fixture()
        _ = try file("Library/Developer/Xcode/DerivedData/cache.o", in: root)
        let scan = DirectScanner(resourceBudget: .fixtureNormal).scan(roots: [root], home: root, applications: [])
        let c = try XCTUnwrap(scan.candidates.first { $0.name == "cache.o" })
        XCTAssertNil(c.relatedApplicationRunning)
        XCTAssertEqual(c.recommendedAction, .deferAction)
    }
    func testInstallerEqualityDoesNotProveSemanticRedundancy() throws {
        let root = try fixture()
        _ = try file("Downloads/one.dmg", in: root); _ = try file("Downloads/two.dmg", in: root)
        let r = DuplicateEngine(resourceBudget: .fixtureNormal).analyze(DirectScanner(resourceBudget: .fixtureNormal).scan(roots: [root], home: root), home: root)
        XCTAssertEqual(r.duplicateGroups.first?.semanticRedundancyVerified, false)
    }
}

final class PrioritizedScanTests: XCTestCase {
    func testOverlappingRootsAreNotRecountedAndKeepPriority() throws {
        let home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".storage-scan-fixture-" + UUID().uuidString)
        let priority = home.appendingPathComponent("Downloads")
        try FileManager.default.createDirectory(at: priority, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        try Data(repeating: 1, count: 8192).write(to: priority.appendingPathComponent("first.dmg"))
        try Data(repeating: 2, count: 4096).write(to: home.appendingPathComponent("later.txt"))
        let ordered = DirectScanner(resourceBudget: .fixtureNormal).scan(roots: [priority, home], home: home)
        let ordinary = DirectScanner(resourceBudget: .fixtureNormal).scan(roots: [home], home: home)
        XCTAssertEqual(ordered.allocatedBytes, ordinary.allocatedBytes, String(describing: ordinary.candidates.map { ($0.name, $0.isDirectory, $0.isAlias, $0.isPackage, $0.isCloud, $0.isSymlink, $0.volumeIsLocal, $0.recommendedAction, $0.decisionReason) }))
        XCTAssertEqual(ordered.filesExamined, 2)
        XCTAssertEqual(ordered.candidates.first?.url.path, priority.path)
        let emergency = DirectScanner(limit: 2, resourceBudget: .fixtureNormal).scan(roots: [priority, home], home: home)
        XCTAssertEqual(emergency.candidates.last?.name, "first.dmg")
        XCTAssertTrue(emergency.truncated)
        XCTAssertEqual(emergency.truncationReason, .itemLimit)
    }
    func testTargetedScanChecksProjectAncestors() throws {
        let home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".storage-project-fixture-" + UUID().uuidString)
        let downloads = home.appendingPathComponent("Downloads")
        try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        try Data("fixture".utf8).write(to: home.appendingPathComponent("Cargo.toml"))
        try Data("personal installer in repository".utf8).write(to: downloads.appendingPathComponent("a.dmg"))
        let report = DirectScanner(resourceBudget: .fixtureNormal).scan(roots: [downloads], home: home)
        XCTAssertEqual(report.candidates.first?.recommendedAction, .protected)
        XCTAssertEqual(report.filesExamined, 0)
    }
    func testOmittedHierarchyCannotBecomeCompleteHistory() async throws {
        let home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".storage-history-fixture-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let store = BoundedLocalStore(directory: home)
        var report = ScanReport(); report.omittedHierarchies = 1
        let history = StorageHistory(store: store)
        try await history.record(report, capacity: Capacity(total: 100_000_000, available: 50_000_000, important: nil, opportunistic: nil))
        let samples = try await history.samples()
        XCTAssertFalse(try XCTUnwrap(samples.first).complete)
    }
}

extension ResourceBudget {
    static var fixtureNormal: Self { Self(thermalSerious: false, lowPower: false, emergency: false) }
}

extension EngineTests {
    func testSystemAndPrivateAliasesAreAlwaysProtected() {
        let home = URL(fileURLWithPath: "/Users/Test")
        for path in ["/System/Library/example", "/SYSTEM/Library/example", "/private/var/vm/swapfile0", "/var/vm/swapfile0", "/tmp/unknown", "/Library/Keychains/login.keychain-db", "/Users/Other/Documents/personal"] {
            XCTAssertNotNil(NeverTouchEngine().reason(for: URL(fileURLWithPath: path), home: home), path)
        }
    }
}

final class PerformanceSafetyTests: XCTestCase {
    func testPreparedKnowledgePreservesLongestMatchAndPathBoundaries() {
        let home = URL(fileURLWithPath: "/Users/Test")
        let database = RuleDatabase.bundled()
        let matcher = KnowledgeMatcher(database: database, home: home)
        for location in database.locations {
            for suffix in ["", "/child/deep/file", "-unrelated", "/../elsewhere"] {
                let url = home.appendingPathComponent(location.path + suffix)
                XCTAssertEqual(matcher.location(for: url)?.path, database.location(for: url, home: home)?.path, url.path)
            }
        }
        XCTAssertNil(matcher.location(for: URL(fileURLWithPath: "/Users/Other/Library/Caches")))
    }
    func testResourceGuardStopsForHeatAndMemoryButAllowsHealthyWork() {
        var healthy = WorkResourceGuard(.fixtureNormal)
        XCTAssertTrue(healthy.checkpoint())
        var hotBudget = ResourceBudget.fixtureNormal
        hotBudget.thermalSerious = true
        var hot = WorkResourceGuard(hotBudget)
        XCTAssertFalse(hot.checkpoint())
        var memoryBudget = ResourceBudget.fixtureNormal
        memoryBudget.memoryPressureHigh = true
        var memory = WorkResourceGuard(memoryBudget)
        XCTAssertFalse(memory.checkpoint())
    }
    func testKnowledgeLookupBenchmark() {
        let home = URL(fileURLWithPath: "/Users/Test")
        let database = RuleDatabase.bundled()
        let matcher = KnowledgeMatcher(database: database, home: home)
        let urls = database.locations.map { home.appendingPathComponent($0.path + "/child/file") }
        let start = ProcessInfo.processInfo.systemUptime
        var oldHits = 0
        for _ in 0..<20 { for url in urls { if database.location(for: url, home: home) != nil { oldHits += 1 } } }
        let middle = ProcessInfo.processInfo.systemUptime
        var newHits = 0
        for _ in 0..<20 { for url in urls { if matcher.location(for: url) != nil { newHits += 1 } } }
        let end = ProcessInfo.processInfo.systemUptime
        XCTAssertEqual(oldHits, newHits)
        print("Knowledge lookup benchmark: previous=\(middle - start)s prepared=\(end - middle)s matches=\(newHits)")
    }
}

extension EngineTests {
    func testHashAndPackageMeasurementStopUnderResourcePressure() throws {
        let root = try fixture()
        let candidate = try file("Downloads/example.dmg", in: root)
        var pressure = ResourceBudget.fixtureNormal
        pressure.memoryPressureHigh = true
        XCTAssertThrowsError(try BoundedHasher().hash(candidate, quick: false, budget: 100, resourceBudget: pressure)) { error in
            guard case HashError.resourcePressure = error else { return XCTFail("Expected resource pressure: \(error)") }
        }
        _ = try file("Example.app/Contents/data", in: root)
        let package = try MetadataReader().read(root.appendingPathComponent("Example.app"))
        XCTAssertTrue(package.isPackage)
        let size = PackageMetadataAnalyzer().measure(package, resourceBudget: pressure)
        XCTAssertEqual(size?.examined, 0)
        XCTAssertEqual(size?.complete, false)
        let report = DirectScanner(resourceBudget: pressure).scan(roots: [root], home: root)
        XCTAssertTrue(report.truncated)
        XCTAssertEqual(report.truncationReason, .memoryPressure)
        XCTAssertEqual(report.examined, 0)
    }
}
