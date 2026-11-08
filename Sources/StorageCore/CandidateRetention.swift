import Foundation

/// Bounded min-heap. Later high-value metadata can replace early small cache entries.
struct CandidateRetention {
    let limit: Int
    private(set) var omitted = false
    private var heap: [(score: Int64, candidate: StorageCandidate)] = []
    init(limit: Int) { self.limit = max(0, limit) }
    var candidates: [StorageCandidate] { heap.map(\.candidate) }
    mutating func offer(_ c: StorageCandidate) {
        guard limit > 0 else { omitted = true; return }
        var score = max(0, c.allocatedSize ?? 0)
        if c.isFile, !c.isCloud, !c.isSymlink, c.recommendedAction != .protected {
            if c.category == .personal || c.category == .downloads || c.category == .installers { score = SafeArithmetic.add(score, 512 * 1_048_576) }
            if ["tmp", "partial", "crdownload", "download", "part"].contains(c.fileExtension.lowercased()) { score = SafeArithmetic.add(score, 256 * 1_048_576) }
        }
        let entry = (score, c)
        if heap.count < limit {
            heap.append(entry)
            var i = heap.count - 1
            while i > 0 {
                let parent = (i - 1) / 2
                guard heap[i].score < heap[parent].score else { break }
                heap.swapAt(i, parent); i = parent
            }
        } else {
            omitted = true
            guard score > heap[0].score else { return }
            heap[0] = entry
            var i = 0
            while i * 2 + 1 < heap.count {
                var child = i * 2 + 1
                if child + 1 < heap.count && heap[child + 1].score < heap[child].score { child += 1 }
                guard heap[child].score < heap[i].score else { break }
                heap.swapAt(child, i); i = child
            }
        }
    }
}
