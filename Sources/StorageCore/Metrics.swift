import Foundation

public struct CoreMetrics: Codable, Sendable {
    public let classificationOfObservedBytesPercent: Double?
    public let percentageOfDiskUnderstood: Double?
    public let systemDataExplainedPercentage: Double?
    public let safeRecoverableBytes: Int64
    public let duplicateRecoverableBytes: Int64?
    public let cloudOffloadableBytes: Int64?
    public let protectedBytesObserved: Int64
    public let unknownBytesObserved: Int64
    public let inaccessibleBytes: Int64?
    public let questionRate: Double?
    public let decisionAccuracy: Double?
    public let falsePositiveRate: Double?
    public let estimatedRecoveryAccuracy: Double?
    public let scanDurationSeconds: Double?
    public let repeatedRegenerationRate: Double?
    public init(report: ScanReport, plan: StoragePlan) {
        classificationOfObservedBytesPercent = report.allocatedBytes > 0 ? Double(max(0, report.allocatedBytes - report.unknownBytes)) / Double(report.allocatedBytes) * 100 : nil
        // APFS shared blocks, inaccessible and protected hierarchies prevent honest whole-disk percentages.
        percentageOfDiskUnderstood = nil; systemDataExplainedPercentage = nil
        safeRecoverableBytes = plan.guaranteedRecovery
        duplicateRecoverableBytes = report.duplicateGroups.isEmpty ? 0 : nil
        cloudOffloadableBytes = nil
        protectedBytesObserved = report.protectedBytes; unknownBytesObserved = report.unknownBytes
        inaccessibleBytes = report.inaccessibleBytes
        questionRate = report.candidates.isEmpty ? nil : Double(plan.questions.count) / Double(report.candidates.count)
        decisionAccuracy = nil; falsePositiveRate = nil; estimatedRecoveryAccuracy = nil
        scanDurationSeconds = report.finished.map { $0.timeIntervalSince(report.started) }
        repeatedRegenerationRate = nil
    }
}
