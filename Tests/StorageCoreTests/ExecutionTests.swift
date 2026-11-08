import XCTest
import Darwin
import CryptoKit
@testable import StorageCore

final class ExecutionTests: XCTestCase {
    func fixture() throws -> URL {
        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".storage-autopilot-execution-fixture-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return root
    }
    func file(_ path: String, root: URL, object: Bool = false, old: Bool = false) throws -> StorageCandidate {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var bytes = [UInt8](repeating: 0, count: 4096)
        if object { bytes[0..<4] = [0xcf, 0xfa, 0xed, 0xfe]; bytes[4] = 0x0c; bytes[7] = 1; bytes[12] = 1 }
        try Data(bytes).write(to: url)
        if old { try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-30 * 86_400)], ofItemAtPath: url.path) }
        var c = try MetadataReader().read(url)
        if ["dmg", "pkg", "xip"].contains(c.fileExtension) { c.category = .installers; c.recommendedAction = .askUser }
        return c
    }
    var objectPath: String { "Library/Developer/Xcode/DerivedData/Fixture-hash/Build/Intermediates.noindex/App.build/Debug/App.build/Objects-normal/arm64/File.o" }
    func engine(_ root: URL, idle: Bool = true, trusted: Bool = true, failTrash: Bool = false) -> ReviewedCleaningEngine {
        ReviewedCleaningEngine(home: root, store: BoundedLocalStore(directory: root.appendingPathComponent("State")), activity: { _ in idle }, xcodeTrusted: { trusted }, trash: { url in
            if failTrash { throw CocoaError(.fileWriteUnknown) }
            let trash = root.appendingPathComponent("FixtureTrash")
            try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let destination = trash.appendingPathComponent(UUID().uuidString + "-" + url.lastPathComponent)
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        })
    }
    func report(_ candidates: [StorageCandidate]) -> ScanReport { var r = ScanReport(); r.candidates = candidates; return r }
    func cacheBlob(root: URL, old: Bool = true, data: Data = Data(repeating: 42, count: 1_048_576)) throws -> StorageCandidate {
        let digest = SHA512.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let url = NpmCacheRule.root(home: root).appendingPathComponent(String(digest.prefix(2))).appendingPathComponent(String(digest.dropFirst(2).prefix(2))).appendingPathComponent(String(digest.dropFirst(4)))
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try data.write(to: url)
        if old { try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-30 * 86_400)], ofItemAtPath: url.path) }
        return try MetadataReader().read(url)
    }
    func testVerifiedNpmCacheActuallyDeletesWithoutDefaultDocumentHandler() async throws {
        let root = try fixture(), cache = try cacheBlob(root: root), e = engine(root, idle: false)
        let personal = try file("Downloads/needed.pdf", root: root)
        let review = try XCTUnwrap(e.prepare(report([cache, personal])).first)
        XCTAssertEqual(review.kind, .npmCache)
        XCTAssertEqual(review.candidates.map(\.id), [cache.id])
        XCTAssertEqual(review.candidates.first?.confidence, .verified)
        let outcome = try await e.executeApproved(review, targetFreeBytes: Int64.max)
        XCTAssertEqual(outcome.completed, 1); XCTAssertEqual(outcome.deferred, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: cache.url.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: personal.url.path))
        let journal = try await OperationJournal(store: BoundedLocalStore(directory: root.appendingPathComponent("State"))).records()
        XCTAssertEqual(journal.first?.action, .deleteRegenerable)
        XCTAssertEqual(journal.first?.state, .completed)
    }
    func testNpmCacheHashMismatchAndRecentBlobNeverOffered() throws {
        let root = try fixture(), c = try cacheBlob(root: root)
        try Data(repeating: 7, count: 1_048_576).write(to: c.url)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-30 * 86_400)], ofItemAtPath: c.url.path)
        XCTAssertTrue(engine(root).prepare(report([try MetadataReader().read(c.url)])).isEmpty)
        let recent = try cacheBlob(root: root, old: false, data: Data(repeating: 99, count: 4096))
        XCTAssertTrue(engine(root).prepare(report([recent])).isEmpty)
    }
    func testNpmCacheChangedAfterApprovalIsPreserved() async throws {
        let root = try fixture(), c = try cacheBlob(root: root), e = engine(root)
        let review = try XCTUnwrap(e.prepare(report([c])).first)
        try Data(repeating: 9, count: 1_048_576).write(to: c.url)
        let outcome = try await e.executeApproved(review, targetFreeBytes: Int64.max)
        XCTAssertEqual(outcome.completed, 0); XCTAssertTrue(FileManager.default.fileExists(atPath: c.url.path))
    }
    func testNpmCacheDoesNotIncludeConfigurationIndexesOrInstalledPackages() throws {
        let root = try fixture()
        let protected = try [".npm/.npmrc", ".npm/_cacache/index-v5/aa/bb/entry", ".npm/_npx/app/node_modules/pkg/asset", "project/node_modules/pkg/asset"].map { try file($0, root: root, old: true) }
        XCTAssertTrue(engine(root).prepare(report(protected)).isEmpty)
    }
    func testNpmCacheSymlinkHardLinkLockedAndIgnoredNeverOffered() throws {
        let root = try fixture(), c = try cacheBlob(root: root)
        var ignored = c; ignored.recommendedAction = .ignore
        var locked = c; locked.isLocked = true
        var linked = c; linked.isHardLink = true
        XCTAssertTrue(engine(root).prepare(report([ignored, locked, linked])).isEmpty)
        let original = c.url.appendingPathExtension("retained")
        try FileManager.default.moveItem(at: c.url, to: original)
        try FileManager.default.createSymbolicLink(at: c.url, withDestinationURL: original)
        XCTAssertTrue(engine(root).prepare(report([c])).isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: original.path))
    }
    func testNpmCacheHealthyTargetPreservesBlob() async throws {
        let root = try fixture(), c = try cacheBlob(root: root), e = engine(root)
        let outcome = try await e.executeApproved(try XCTUnwrap(e.prepare(report([c])).first), targetFreeBytes: 0)
        XCTAssertEqual(outcome.completed, 0); XCTAssertTrue(FileManager.default.fileExists(atPath: c.url.path))
    }
    func testNpmCacheCrashRecoveryRestoresOriginalInsteadOfRepeatingDelete() async throws {
        let root = try fixture(), c = try cacheBlob(root: root), id = UUID()
        let store = BoundedLocalStore(directory: root.appendingPathComponent("State"))
        let stage = store.directory.appendingPathComponent("Quarantine").appendingPathComponent(id.uuidString).appendingPathComponent(c.name)
        try FileManager.default.createDirectory(at: stage.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try FileManager.default.moveItem(at: c.url, to: stage)
        var record = OperationRecord(id: id, candidateID: c.id, action: .deleteRegenerable, sourceURL: c.url, expectedFingerprint: c.fingerprint, expectedResult: "fixture", state: .executing, detail: "fixture", created: Date())
        record.stagingURL = stage
        try await OperationJournal(store: store).append(record)
        _ = try await engine(root).recoverInterrupted()
        XCTAssertTrue(FileManager.default.fileExists(atPath: c.url.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: stage.path))
        XCTAssertEqual(try Data(contentsOf: c.url), Data(repeating: 42, count: 1_048_576))
    }
    func testApprovedInstallerMovesOnlyFixtureAndJournalsDestination() async throws {
        let root = try fixture(), c = try file("Downloads/a.dmg", root: root)
        let e = engine(root), review = try XCTUnwrap(e.prepare(report([c])).first)
        let result = try await e.executeApproved(review, targetFreeBytes: Int64.max)
        XCTAssertEqual(result.completed, 1); XCTAssertGreaterThan(result.measurement.movedToTrashBytes, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: c.url.path))
        let records = try await OperationJournal(store: BoundedLocalStore(directory: root.appendingPathComponent("State"))).records()
        let record = try XCTUnwrap(records.first)
        XCTAssertEqual(record.state, .completed)
        XCTAssertTrue(FileManager.default.fileExists(atPath: try XCTUnwrap(record.resultURL).path))
        XCTAssertNil(result.measurement.expectedRecoveredBytes)
    }
    func testApprovedVerifiedObjectActuallyDeletesFixture() async throws {
        let root = try fixture(), c = try file(objectPath, root: root, object: true, old: true)
        let e = engine(root), review = try XCTUnwrap(e.prepare(report([c])).first)
        XCTAssertEqual(review.kind, .compilerObjects)
        let result = try await e.executeApproved(review, targetFreeBytes: Int64.max)
        XCTAssertEqual(result.completed, 1); XCTAssertEqual(result.measurement.movedToTrashBytes, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: c.url.path))
    }
    func testTrashFailureRestoresOriginalBytes() async throws {
        let root = try fixture(), c = try file("Downloads/a.dmg", root: root)
        let before = try Data(contentsOf: c.url), e = engine(root, failTrash: true)
        let result = try await e.executeApproved(try XCTUnwrap(e.prepare(report([c])).first), targetFreeBytes: Int64.max)
        XCTAssertEqual(result.completed, 0); XCTAssertEqual(result.deferred, 1)
        XCTAssertEqual(try Data(contentsOf: c.url), before)
    }
    func testChangedFileCannotExecuteOldReview() async throws {
        let root = try fixture(), c = try file("Downloads/a.dmg", root: root), e = engine(root)
        let review = try XCTUnwrap(e.prepare(report([c])).first)
        try Data("new personal contents".utf8).write(to: c.url)
        let result = try await e.executeApproved(review, targetFreeBytes: Int64.max)
        XCTAssertEqual(result.completed, 0)
        XCTAssertEqual(try Data(contentsOf: c.url), Data("new personal contents".utf8))
    }
    func testHealthyTargetDoesNotMutate() async throws {
        let root = try fixture(), c = try file("Downloads/a.dmg", root: root), e = engine(root)
        let result = try await e.executeApproved(try XCTUnwrap(e.prepare(report([c])).first), targetFreeBytes: 0)
        XCTAssertEqual(result.completed, 0); XCTAssertTrue(FileManager.default.fileExists(atPath: c.url.path))
    }
    func testSymlinkEscapeCannotBePrepared() throws {
        let root = try fixture(), c = try file("Downloads/a.dmg", root: root)
        try FileManager.default.moveItem(at: c.parentURL, to: root.appendingPathComponent("Moved"))
        try FileManager.default.createSymbolicLink(at: c.parentURL, withDestinationURL: root.appendingPathComponent("Moved"))
        XCTAssertTrue(engine(root).prepare(report([c])).isEmpty)
    }
    func testExactDuplicateCannotDeleteCanonicalInstaller() throws {
        let root = try fixture()
        var canonical = try file("Downloads/a.dmg", root: root), extra = try file("Downloads/b.dmg", root: root)
        canonical.recommendedAction = .keep
        let review = try XCTUnwrap(engine(root).prepare(report([canonical, extra])).first)
        XCTAssertEqual(review.candidates.map(\.id), [extra.id])
    }
    func testPersonalCloudTaggedLockedAndHardLinkedFilesStay() throws {
        let root = try fixture(), plain = try file("Downloads/a.dmg", root: root)
        var tagged = plain; tagged.finderTags = ["Keep"]
        var pinned = plain; pinned.recommendedAction = .keepLocal
        var locked = plain; locked.isLocked = true
        var cloud = plain; cloud.cloudState = .unknown
        var protected = plain; protected.recommendedAction = .protected
        var link = plain; link.isHardLink = true
        let personal = try file("Documents/a.dmg", root: root)
        XCTAssertTrue(engine(root).prepare(report([tagged, pinned, locked, cloud, protected, link, personal])).isEmpty)
    }
    func testObjectRuleRejectsFakeSourceRecentArchiveAndMissingXcode() throws {
        let root = try fixture()
        let fake = try file(objectPath, root: root, old: true)
        XCTAssertTrue(engine(root).prepare(report([fake])).isEmpty)
        let recent = try file(objectPath, root: root, object: true)
        XCTAssertTrue(engine(root).prepare(report([recent])).isEmpty)
        let old = try file(objectPath, root: root, object: true, old: true)
        XCTAssertTrue(engine(root, trusted: false).prepare(report([old])).isEmpty)
        XCTAssertTrue(engine(root, idle: false).prepare(report([old])).isEmpty)
        let archive = try file(objectPath.replacingOccurrences(of: "Intermediates.noindex", with: "Intermediates.noindex/ArchiveIntermediates"), root: root, object: true, old: true)
        XCTAssertTrue(engine(root).prepare(report([archive])).isEmpty)
    }
    func testReviewExpiresAndCannotDuplicateAnItem() async throws {
        let root = try fixture(), c = try file("Downloads/a.dmg", root: root), e = engine(root)
        let expired = CleaningReview(id: UUID(), kind: .installers, candidates: [c], created: Date().addingTimeInterval(-400))
        do { _ = try await e.executeApproved(expired, targetFreeBytes: Int64.max); XCTFail("Expired review executed") } catch {}
        let repeated = CleaningReview(id: UUID(), kind: .installers, candidates: [c, c], created: Date())
        do { _ = try await e.executeApproved(repeated, targetFreeBytes: Int64.max); XCTFail("Repeated resource executed") } catch {}
        XCTAssertTrue(FileManager.default.fileExists(atPath: c.url.path))
    }
    func testUnsafeJournalPreventsAllMutations() async throws {
        let root = try fixture(), c = try file("Downloads/a.dmg", root: root), e = engine(root)
        let review = try XCTUnwrap(e.prepare(report([c])).first)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("State"), withDestinationURL: root)
        let result = try await e.executeApproved(review, targetFreeBytes: Int64.max)
        XCTAssertEqual(result.completed, 0); XCTAssertTrue(FileManager.default.fileExists(atPath: c.url.path))
    }
    func testActivityChangingAfterStagingRestoresOriginal() async throws {
        let root = try fixture(), c = try file("Downloads/a.dmg", root: root)
        let e = ReviewedCleaningEngine(home: root, store: BoundedLocalStore(directory: root.appendingPathComponent("State")), activity: { !($0.path.contains("Quarantine")) }, xcodeTrusted: { true }, trash: { _ in XCTFail("Busy staged file must not be trashed"); throw CocoaError(.fileWriteUnknown) })
        let result = try await e.executeApproved(try XCTUnwrap(e.prepare(report([c])).first), targetFreeBytes: Int64.max)
        XCTAssertEqual(result.completed, 0); XCTAssertTrue(FileManager.default.fileExists(atPath: c.url.path))
    }
    func testCrashRecoveryRestoresStagedFixtureWithoutRepeatingCleanup() async throws {
        let root = try fixture(), c = try file("Downloads/a.dmg", root: root), e = engine(root)
        let operation = UUID(), state = root.appendingPathComponent("State")
        let staged = state.appendingPathComponent("Quarantine").appendingPathComponent(operation.uuidString).appendingPathComponent(c.name)
        try FileManager.default.createDirectory(at: staged.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var record = OperationRecord(id: operation, candidateID: c.id, action: .moveToTrash, sourceURL: c.url, expectedFingerprint: c.fingerprint, expectedResult: "fixture", state: .executing, detail: "interrupted", created: Date())
        record.stagingURL = staged
        let journal = OperationJournal(store: BoundedLocalStore(directory: state))
        try await journal.append(record)
        try FileManager.default.moveItem(at: c.url, to: staged)
        let firstRecovery = try await e.recoverInterrupted()
        XCTAssertFalse(firstRecovery.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: c.url.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: staged.path))
        let secondRecovery = try await e.recoverInterrupted()
        XCTAssertTrue(secondRecovery.isEmpty)
    }
    func testRecoveryNeverOverwritesNewFileAtOriginalPath() async throws {
        let root = try fixture(), c = try file("Downloads/a.dmg", root: root), e = engine(root)
        let operation = UUID(), state = root.appendingPathComponent("State")
        let staged = state.appendingPathComponent("Quarantine").appendingPathComponent(operation.uuidString).appendingPathComponent(c.name)
        try FileManager.default.createDirectory(at: staged.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var record = OperationRecord(id: operation, candidateID: c.id, action: .moveToTrash, sourceURL: c.url, expectedFingerprint: c.fingerprint, expectedResult: "fixture", state: .executing, detail: "interrupted", created: Date())
        record.stagingURL = staged
        try await OperationJournal(store: BoundedLocalStore(directory: state)).append(record)
        try FileManager.default.moveItem(at: c.url, to: staged)
        try Data("new original".utf8).write(to: c.url)
        do { _ = try await e.recoverInterrupted(); XCTFail("Collision overwritten") } catch {}
        XCTAssertEqual(try Data(contentsOf: c.url), Data("new original".utf8))
        XCTAssertTrue(FileManager.default.fileExists(atPath: staged.path))
    }
    func testProductionAccessRequirementPreventsFixtureMutation() async throws {
        let root = try fixture(), c = try file("Downloads/a.dmg", root: root)
        let e = ReviewedCleaningEngine(home: root, store: BoundedLocalStore(directory: root.appendingPathComponent("State")), requireCompleteAccess: true, activity: { _ in true }, xcodeTrusted: { true }, trash: { _ in XCTFail("Missing access executed"); throw CocoaError(.fileWriteUnknown) })
        let result = try await e.executeApproved(try XCTUnwrap(e.prepare(report([c])).first), targetFreeBytes: Int64.max)
        XCTAssertEqual(result.completed, 0); XCTAssertTrue(FileManager.default.fileExists(atPath: c.url.path))
    }

    func testUndoReturnsFixtureTrashToOriginalDownloads() async throws {
        let root = try fixture(), c = try file("Downloads/a.dmg", root: root)
        let e = ReviewedCleaningEngine(home: root, store: BoundedLocalStore(directory: root.appendingPathComponent("State")), activity: { _ in true }, xcodeTrusted: { true }, trash: { url in
            let directory = root.appendingPathComponent(".Trash")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let destination = directory.appendingPathComponent("fixture.dmg")
            try FileManager.default.moveItem(at: url, to: destination); return destination
        })
        _ = try await e.executeApproved(try XCTUnwrap(e.prepare(report([c])).first), targetFreeBytes: Int64.max)
        let restored = try await e.undoLastTrashReview()
        XCTAssertEqual(restored, 1); XCTAssertTrue(FileManager.default.fileExists(atPath: c.url.path))
        let repeated = try await e.undoLastTrashReview(); XCTAssertEqual(repeated, 0)
    }
    func testCancellationAfterFirstOperationLeavesRemainingFiles() async throws {
        let root = try fixture(), a = try file("Downloads/a.dmg", root: root), b = try file("Downloads/b.pkg", root: root), e = engine(root)
        let review = try XCTUnwrap(e.prepare(report([a, b])).first)
        let operation = Task {
            try await e.executeApproved(review, targetFreeBytes: Int64.max) { n, _ in
                if n == 1 { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }
        let result = try await operation.value
        XCTAssertEqual(result.completed, 1)
        let remaining = [a, b].filter { FileManager.default.fileExists(atPath: $0.url.path) }
        XCTAssertEqual(remaining.count, 1)
    }
    func testMovedParentAfterCapturePreventsDeletion() async throws {
        let root = try fixture(), c = try file(objectPath, root: root, object: true, old: true)
        let parent = c.parentURL, moved = parent.deletingLastPathComponent().appendingPathComponent("moved-parent")
        let e = ReviewedCleaningEngine(home: root, store: BoundedLocalStore(directory: root.appendingPathComponent("State")), activity: { url in
            if url.path.contains("Quarantine"), FileManager.default.fileExists(atPath: parent.path) {
                try? FileManager.default.moveItem(at: parent, to: moved)
            }
            return true
        }, xcodeTrusted: { true }, trash: { _ in throw CocoaError(.fileWriteUnknown) })
        let result = try await e.executeApproved(try XCTUnwrap(e.prepare(report([c])).first), targetFreeBytes: Int64.max)
        XCTAssertEqual(result.completed, 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: moved.appendingPathComponent(c.name).path))
    }

    func testDeferredQuarantineSurvivesJournalRotation() async throws {
        let root = try fixture(), c = try file("Downloads/a.dmg", root: root)
        let journal = OperationJournal(store: BoundedLocalStore(directory: root.appendingPathComponent("State")))
        var pending = OperationRecord(id: UUID(), candidateID: c.id, action: .moveToTrash, sourceURL: c.url, expectedFingerprint: c.fingerprint, expectedResult: "fixture", state: .deferred, detail: "unresolved", created: Date())
        pending.stagingURL = root.appendingPathComponent("State/Quarantine/pending/a.dmg")
        try await journal.append(pending)
        for _ in 0..<260 {
            let done = OperationRecord(id: UUID(), candidateID: c.id, action: .moveToTrash, sourceURL: c.url, expectedFingerprint: c.fingerprint, expectedResult: "fixture", state: .completed, detail: "done", created: Date())
            try await journal.append(done)
        }
        let records = try await journal.records()
        XCTAssertEqual(records.count, 257)
        XCTAssertTrue(records.contains { $0.id == pending.id && $0.requiresRecovery })
    }
    func testDuplicateJournalIdentityFailsClosed() async throws {
        let root = try fixture(), c = try file("Downloads/a.dmg", root: root)
        let store = BoundedLocalStore(directory: root.appendingPathComponent("State")), journal = OperationJournal(store: store)
        let record = OperationRecord(id: UUID(), candidateID: c.id, action: .moveToTrash, sourceURL: c.url, expectedFingerprint: c.fingerprint, expectedResult: "fixture", state: .prepared, detail: "fixture", created: Date())
        try await journal.append(record)
        do { try await journal.append(record); XCTFail("Duplicate accepted") } catch {}
        try store.write([record, record], name: "journal.json")
        do { _ = try await journal.records(); XCTFail("Ambiguous history accepted") } catch {}
    }
    func testUnstartedInterruptedOperationClearsQuarantineReference() async throws {
        let root = try fixture(), c = try file("Downloads/a.dmg", root: root)
        let store = BoundedLocalStore(directory: root.appendingPathComponent("State")), journal = OperationJournal(store: store)
        var record = OperationRecord(id: UUID(), candidateID: c.id, action: .moveToTrash, sourceURL: c.url, expectedFingerprint: c.fingerprint, expectedResult: "fixture", state: .executing, detail: "fixture", created: Date())
        record.stagingURL = store.directory.appendingPathComponent("Quarantine").appendingPathComponent(record.id.uuidString).appendingPathComponent(c.name)
        try await journal.append(record)
        _ = try await engine(root).recoverInterrupted()
        let records = try await journal.records()
        XCTAssertFalse(try XCTUnwrap(records.first).requiresRecovery)
        XCTAssertTrue(FileManager.default.fileExists(atPath: c.url.path))
    }
    func testMissingOriginalAndStagingRemainUnresolved() async throws {
        let root = try fixture(), c = try file("Downloads/a.dmg", root: root)
        let store = BoundedLocalStore(directory: root.appendingPathComponent("State")), journal = OperationJournal(store: store)
        var record = OperationRecord(id: UUID(), candidateID: c.id, action: .moveToTrash, sourceURL: c.url, expectedFingerprint: c.fingerprint, expectedResult: "fixture", state: .executing, detail: "fixture", created: Date())
        record.stagingURL = store.directory.appendingPathComponent("Quarantine").appendingPathComponent(record.id.uuidString).appendingPathComponent(c.name)
        try await journal.append(record)
        try FileManager.default.removeItem(at: c.url)
        do { _ = try await engine(root).recoverInterrupted(); XCTFail("Missing treated as success") } catch {}
        let records = try await journal.records()
        XCTAssertTrue(try XCTUnwrap(records.first).requiresRecovery)
    }

    func testProjectAppearingAfterReviewPreventsMutation() async throws {
        let root = try fixture(), c = try file("Downloads/a.dmg", root: root), e = engine(root)
        let review = try XCTUnwrap(e.prepare(report([c])).first)
        try Data("fixture project marker".utf8).write(to: root.appendingPathComponent("Package.swift"))
        let result = try await e.executeApproved(review, targetFreeBytes: Int64.max)
        XCTAssertEqual(result.completed, 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: c.url.path))
    }
    func testProjectAppearingAfterStagingRestoresOriginal() async throws {
        let root = try fixture(), c = try file("Downloads/a.dmg", root: root)
        let e = ReviewedCleaningEngine(home: root, store: BoundedLocalStore(directory: root.appendingPathComponent("State")), activity: { url in
            if url.path.contains("Quarantine") { try? Data("fixture".utf8).write(to: root.appendingPathComponent("package.json")) }
            return true
        }, xcodeTrusted: { true }, trash: { _ in XCTFail("Project must stay intact"); throw CocoaError(.fileWriteUnknown) })
        let result = try await e.executeApproved(try XCTUnwrap(e.prepare(report([c])).first), targetFreeBytes: Int64.max)
        XCTAssertEqual(result.completed, 0)
        XCTAssertFalse(result.requiresRecovery)
        XCTAssertTrue(FileManager.default.fileExists(atPath: c.url.path))
    }

    func nativeFixtureTrashEngine(_ root: URL) -> ReviewedCleaningEngine {
        ReviewedCleaningEngine(home: root, store: BoundedLocalStore(directory: root.appendingPathComponent("State")), activity: { _ in true }, xcodeTrusted: { true }, trash: { url in
            let target = root.appendingPathComponent(".Trash")
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let destination = target.appendingPathComponent(UUID().uuidString + "-" + url.lastPathComponent)
            try FileManager.default.moveItem(at: url, to: destination); return destination
        })
    }
    func testSelectedPersonalDownloadsAreRecoverableBeforeSecondReview() async throws {
        let root = try fixture(), a = try file("Downloads/old.pdf", root: root), b = try file("Downloads/keep.zip", root: root)
        let e = nativeFixtureTrashEngine(root), review = try XCTUnwrap(e.prepare(report([a, b])).first)
        XCTAssertEqual(review.kind, .downloads)
        let selected = try review.selecting([a.id])
        let outcome = try await e.executeApproved(selected, targetFreeBytes: Int64.max)
        XCTAssertEqual(outcome.completed, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: b.url.path))
        let final = try await e.prepareTrashReview(reviewID: review.id)
        XCTAssertEqual(try XCTUnwrap(final).candidates.count, 1)
        let undone = try await e.undoLastTrashReview()
        XCTAssertEqual(undone, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: a.url.path))
    }
    func testPermanentRemovalTouchesOnlyReviewedFixtureBatch() async throws {
        let root = try fixture(), a = try file("Downloads/remove.pdf", root: root), e = nativeFixtureTrashEngine(root)
        let unrelated = try file(".Trash/unrelated.pdf", root: root)
        let review = try XCTUnwrap(e.prepare(report([a])).first)
        _ = try await e.executeApproved(review, targetFreeBytes: Int64.max)
        let prepared = try await e.prepareTrashReview(reviewID: review.id)
        let final = try XCTUnwrap(prepared)
        let outcome = try await e.executeApproved(final, targetFreeBytes: Int64.max)
        XCTAssertEqual(outcome.completed, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: final.candidates[0].url.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: unrelated.url.path))
        XCTAssertEqual(outcome.measurement.movedToTrashBytes, 0)
        let undo = try await e.undoLastTrashReview(); XCTAssertEqual(undo, 0)
    }
    func testChangedTrashCannotUseOldPermanentReview() async throws {
        let root = try fixture(), a = try file("Downloads/keep.pdf", root: root), e = nativeFixtureTrashEngine(root)
        let review = try XCTUnwrap(e.prepare(report([a])).first)
        _ = try await e.executeApproved(review, targetFreeBytes: Int64.max)
        let prepared = try await e.prepareTrashReview(reviewID: review.id)
        let final = try XCTUnwrap(prepared), url = final.candidates[0].url
        try Data("new personal contents".utf8).write(to: url)
        let outcome = try await e.executeApproved(final, targetFreeBytes: Int64.max)
        XCTAssertEqual(outcome.completed, 0)
        XCTAssertEqual(try Data(contentsOf: url), Data("new personal contents".utf8))
    }
    func testSelectionCannotAddAnUnreviewedFileOrBeEmpty() throws {
        let root = try fixture(), a = try file("Downloads/keep.pdf", root: root)
        let review = try XCTUnwrap(nativeFixtureTrashEngine(root).prepare(report([a])).first)
        XCTAssertThrowsError(try review.selecting([]))
        XCTAssertThrowsError(try review.selecting([UUID()]))
    }
    func testTrashOutsideJournalIsNeverOfferedForPermanentRemoval() async throws {
        let root = try fixture(), e = nativeFixtureTrashEngine(root)
        _ = try file(".Trash/keep.pdf", root: root)
        let result = try await e.prepareTrashReview(reviewID: UUID())
        XCTAssertNil(result)
    }

    func testDirectedDiscoveryReturnsActualCoverageAndReviewWithoutDeepScan() throws {
        let root = try fixture()
        _ = try file("Downloads/review.pdf", root: root)
        _ = try file("Documents/protected-work.swift", root: root)
        let e = nativeFixtureTrashEngine(root)
        let discovered = e.discoverReviewsWithReport(resourceBudget: .fixtureNormal)
        XCTAssertEqual(discovered.reviews.first?.kind, .downloads)
        XCTAssertFalse(discovered.report.candidates.contains { $0.fileExtension == "swift" })
        XCTAssertTrue(discovered.report.rootSizes.keys.contains { $0.hasSuffix("Downloads") })
        XCTAssertFalse(discovered.report.isComplete)
    }

    func testNestedPersonalDownloadIsReviewedAndRestoredToItsOwnFolder() async throws {
        let root = try fixture(), a = try file("Downloads/Completed/report.pdf", root: root), e = nativeFixtureTrashEngine(root)
        let review = try XCTUnwrap(e.prepare(report([a])).first)
        XCTAssertEqual(review.kind, .downloads)
        _ = try await e.executeApproved(review, targetFreeBytes: Int64.max)
        let recovered = try await e.undoLastTrashReview()
        XCTAssertEqual(recovered, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: a.url.path))
    }
    func testOfficeOwnerFilesAreNotPersonalDocumentOpportunities() throws {
        let root = try fixture(), a = try file("Downloads/~$report.docx", root: root)
        XCTAssertTrue(nativeFixtureTrashEngine(root).prepare(report([a])).isEmpty)
    }
    func testNestedDownloadInsideProjectIsNeverPrepared() throws {
        let root = try fixture(), a = try file("Downloads/Project/report.pdf", root: root)
        try Data("fixture".utf8).write(to: a.parentURL.appendingPathComponent("package.json"))
        XCTAssertTrue(nativeFixtureTrashEngine(root).prepare(report([a])).isEmpty)
    }

    func testExplicitSparseDocumentReviewUsesAllocatedBytesAndMovesRecoverably() async throws {
        let root = try fixture(), initial = try file("Downloads/sparse.pdf", root: root)
        let handle = try FileHandle(forWritingTo: initial.url)
        try handle.truncate(atOffset: 16 * 1024 * 1024); try handle.close()
        let candidate = try MetadataReader().read(initial.url)
        XCTAssertTrue(candidate.isSparse)
        XCTAssertLessThan(candidate.allocatedSize ?? Int64.max, candidate.logicalSize ?? 0)
        let e = nativeFixtureTrashEngine(root), review = try XCTUnwrap(e.prepare(report([candidate])).first)
        XCTAssertEqual(review.kind, .downloads)
        let outcome = try await e.executeApproved(review, targetFreeBytes: Int64.max)
        XCTAssertEqual(outcome.completed, 1)
        let restored = try await e.undoLastTrashReview()
        XCTAssertEqual(restored, 1)
        XCTAssertEqual(try FileFingerprint.read(candidate.url).size, 16 * 1024 * 1024)
    }

}
