import Foundation

public enum OperationState: String, Codable, Sendable { case prepared, executing, completed, deferred, failed, alreadyGone, restored }
public struct OperationRecord: Identifiable, Codable, Sendable {
    public let id: UUID
    public let candidateID: UUID
    public let action: Action
    public let sourceURL: URL
    public let expectedFingerprint: FileFingerprint?
    public let expectedResult: String
    public var state: OperationState
    public var postFingerprint: FileFingerprint?
    public var measurement: RecoveryMeasurement?
    public var detail: String
    public let created: Date
    public var stagingURL: URL?
    public var resultURL: URL?
    public var reviewID: UUID?
    // Quarantine ownership survives a deferred state and history rotation.
    public var requiresRecovery: Bool {
        state == .prepared || state == .executing || (stagingURL != nil && state != .completed && state != .restored)
    }
}
public enum JournalError: Error { case duplicateOperation }
public actor OperationJournal {
    private let store: BoundedLocalStore
    public init(store: BoundedLocalStore = BoundedLocalStore()) { self.store = store }
    public func records() throws -> [OperationRecord] {
        let entries = try store.read("journal.json", as: [OperationRecord].self) ?? []
        guard Set(entries.map(\.id)).count == entries.count else { throw JournalError.duplicateOperation }
        return entries
    }
    public func append(_ record: OperationRecord) throws {
        var entries = try records()
        guard !entries.contains(where: { $0.id == record.id }) else { throw JournalError.duplicateOperation }
        let active = entries.filter { $0.requiresRecovery }
        guard active.count < 128 else { throw LocalStoreError.oversizedData }
        entries.append(record)
        // Preserve incomplete operations. Bound only completed history.
        let pending = entries.filter { $0.requiresRecovery }
        let completed = entries.filter { !$0.requiresRecovery }.suffix(256)
        try store.write(pending + completed, name: "journal.json")
    }
    public func replace(_ record: OperationRecord) throws {
        var entries = try records()
        guard let index = entries.firstIndex(where: { $0.id == record.id }) else { throw ExecutionError.changedResource }
        entries[index] = record
        try store.write(entries, name: "journal.json")
    }
}
public struct RecoveryEngine: Sendable {
    public init() {}
    public func recover(_ entries: [OperationRecord]) -> [OperationRecord] {
        entries.map { item in
            var result = item
            if item.state == .prepared || item.state == .executing {
                if (try? FileFingerprint.read(item.sourceURL)) == nil {
                    // Missing can mean permission revoked or moved. Never interpret it as success.
                    result.state = .deferred; result.detail = "Origen no verificable; no se repite la operación."
                } else {
                    result.state = .deferred; result.detail = "Operación interrumpida: requiere nueva planificación y verificación."
                }
            }
            return result
        }
    }
}
public struct SemanticHelperRequest: Codable, Sendable {
    public let candidateID: UUID
    public let ruleID: String
    public let action: Action
    public let expectedFingerprint: FileFingerprint
}
public struct PrivilegedBoundary: Sendable {
    public init() {}
    public func validate(_ request: SemanticHelperRequest, candidates: [UUID: StorageCandidate], trustedApplicationIdentity: Bool, policy: RolloutPolicy, home: URL) throws -> StorageCandidate {
        guard trustedApplicationIdentity, let c = candidates[request.candidateID],
              c.ruleIdentifier == request.ruleID, c.fingerprint == request.expectedFingerprint,
              c.recommendedAction == request.action, policy.permits(c),
              NeverTouchEngine().reason(for: c.canonicalURL, home: home) == nil else { throw ExecutionError.mutationsDisabled }
        try DryRunExecutor().validate(c)
        return c
    }
}
public struct DryRunResult: Sendable { public let candidateID: UUID; public let outcome: String; public let reason: String }
extension DryRunExecutor {
    public func run(_ report: ScanReport, plan: StoragePlan, home: URL) -> [DryRunResult] {
        var lookup: [UUID: StorageCandidate] = [:]
        var ambiguous = Set<UUID>()
        for candidate in report.candidates {
            if lookup.updateValue(candidate, forKey: candidate.id) != nil { ambiguous.insert(candidate.id) }
        }
        return plan.items.map { item in
            guard !ambiguous.contains(item.candidateID), let c = lookup[item.candidateID] else { return DryRunResult(candidateID: item.candidateID, outcome: "WOULD_FAIL", reason: "Candidato desconocido") }
            if NeverTouchEngine().reason(for: c.canonicalURL, home: home) != nil || c.recommendedAction == .protected {
                return DryRunResult(candidateID: c.id, outcome: "PROTECTED", reason: "NeverTouch prevalece")
            }
            do { try validate(c); return DryRunResult(candidateID: c.id, outcome: "WOULD_ASK", reason: item.reason) }
            catch { return DryRunResult(candidateID: c.id, outcome: "WOULD_DEFER", reason: "El estado del recurso cambió o no puede verificarse.") }
        }
    }
}
