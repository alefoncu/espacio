import Foundation

/// Which findings are worth asking the user about.
public enum DecisionThreshold {
    /// Below this a whole group is not worth a decision: the risk of a mistake outweighs the space.
    public static let minimumBytes: Int64 = 50_000_000

    /// Drops the groups that need a decision (personal files, irreversible, unticked) when all of one group adds up to very little.
    /// What is ticked automatically is never dropped.
    public static func pruning(_ reviews: [CleaningReview], minimum: Int64 = minimumBytes,
                               isAutomatic: (StorageCandidate, ReviewedCleaningKind) -> Bool) -> [CleaningReview] {
        func group(_ c: StorageCandidate, _ kind: ReviewedCleaningKind) -> Int? {
            if c.recoverability == .irreversible { return 0 }
            if kind == .installers || kind == .downloads { return 1 }
            return isAutomatic(c, kind) ? nil : 2
        }
        var totals: [Int: Int64] = [:]
        for review in reviews {
            for c in review.candidates {
                if let key = group(c, review.kind) { totals[key] = SafeArithmetic.add(totals[key] ?? 0, max(0, c.allocatedSize ?? 0)) }
            }
        }
        return reviews.compactMap { review in
            let kept = review.candidates.filter { c in group(c, review.kind).map { (totals[$0] ?? 0) >= minimum } ?? true }
            return kept.count == review.candidates.count ? review : try? review.selecting(Set(kept.map(\.id)))
        }
    }
}

/// Where the user can act on something that is only listed, never removed from here.
public enum ConsumerAction: Equatable, Sendable {
    case openApplication(bundleID: String), launch(URL), openTrash, goToCleaning, none

    public static func of(_ url: URL, isApplication: Bool) -> ConsumerAction {
        let libraries = ["photoslibrary": "com.apple.Photos", "musiclibrary": "com.apple.Music", "imovielibrary": "com.apple.iMovieApp",
                         "tvlibrary": "com.apple.TV", "fcpbundle": "com.apple.FinalCut"]
        if let bundleID = libraries[url.pathExtension.lowercased()] { return .openApplication(bundleID: bundleID) }
        if isApplication || ["utm", "pvm"].contains(url.pathExtension.lowercased()) { return .launch(url) }
        let name = url.lastPathComponent.lowercased(), parent = url.deletingLastPathComponent().lastPathComponent
        if name == ".trash" { return .openTrash }
        if parent == "Application Support" && name == "claude" { return .openApplication(bundleID: "com.anthropic.claudefordesktop") }
        if parent == "Caches" || [".colima", "coresimulator", "downloads"].contains(name) || (parent == "Developer" && name == "xcode") { return .goToCleaning }
        if parent == "Containers" && name.contains(".") { return .openApplication(bundleID: url.lastPathComponent) }
        return .none
    }
}
