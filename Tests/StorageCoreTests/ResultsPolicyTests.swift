import XCTest
@testable import StorageCore

final class ResultsPolicyTests: XCTestCase {
    private func path(_ p: String) -> URL { URL(fileURLWithPath: "/Users/x/" + p) }

    func testTinyDecisionsAreDroppedButAutomaticOnesStay() {
        let reviews = PreviewFixtures.reviews()
        let all = reviews.flatMap(\.candidates)
        let kept = DecisionThreshold.pruning(reviews, minimum: Int64.max) { c, _ in c.evidence.contains("PRESELECTED") }.flatMap(\.candidates)
        XCTAssertFalse(kept.isEmpty)
        XCTAssertTrue(kept.allSatisfy { $0.evidence.contains("PRESELECTED") && $0.recoverability != .irreversible })
        XCTAssertLessThan(kept.count, all.count)
        XCTAssertEqual(DecisionThreshold.pruning(reviews, minimum: 0) { _, _ in false }.flatMap(\.candidates).count, all.count)
    }

    func testEachConsumerPointsToWhereItCanBeManaged() {
        XCTAssertEqual(ConsumerAction.of(path("Pictures/Fotos.photoslibrary"), isApplication: false), .openApplication(bundleID: "com.apple.Photos"))
        XCTAssertEqual(ConsumerAction.of(path("Library/Application Support/Claude"), isApplication: false), .openApplication(bundleID: "com.anthropic.claudefordesktop"))
        XCTAssertEqual(ConsumerAction.of(path("Library/Containers/com.apple.mail"), isApplication: false), .openApplication(bundleID: "com.apple.mail"))
        XCTAssertEqual(ConsumerAction.of(path("Library/Caches/pip"), isApplication: false), .goToCleaning)
        XCTAssertEqual(ConsumerAction.of(path(".Trash"), isApplication: false), .openTrash)
        XCTAssertEqual(ConsumerAction.of(path("Documents"), isApplication: false), .none)
    }
}
