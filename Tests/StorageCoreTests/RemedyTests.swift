import XCTest
@testable import StorageCore

final class RemedyTests: XCTestCase {
    private func url(_ path: String) -> URL { URL(fileURLWithPath: "/Users/x/" + path) }

    func testPhotoAdviceOnlyWhenThereIsALibrary() {
        XCTAssertTrue(Remedy.of(url("Pictures"), isApplication: false, hasPhotoLibrary: true).steps.contains { $0.contains("iCloud") })
        XCTAssertFalse(Remedy.of(url("Pictures"), isApplication: false).steps.contains { $0.contains("Fotos en iCloud") })
    }

    func testClaudeCodeAdviceCoversDesktopSessionsAndProtectsMemory() {
        let remedy = Remedy.of(url(".claude"), isApplication: false)
        XCTAssertTrue(remedy.steps.contains { $0.contains("desktopSessionCleanupPeriodDays") })
        XCTAssertTrue(remedy.warning.contains("memoria"))
    }

    func testDockerAdviceWarnsAboutVolumes() {
        XCTAssertTrue(Remedy.of(url(".colima"), isApplication: false).warning.contains("volúmenes"))
    }

    func testSmallItemsTrashAndCachesAreNotListed() {
        XCTAssertFalse(Remedy.worthListing(url("Documents"), bytes: 1_000_000_000))
        XCTAssertFalse(Remedy.worthListing(url(".Trash"), bytes: 9_000_000_000))
        XCTAssertFalse(Remedy.worthListing(url("Library/Caches/com.app"), bytes: 9_000_000_000))
        XCTAssertTrue(Remedy.worthListing(url("Documents"), bytes: 9_000_000_000))
    }
}
