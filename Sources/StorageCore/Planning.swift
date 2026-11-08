import Foundation

public enum AutopilotRiskBudget: String, Codable, Sendable { case conservative, smart, manual }
public enum RolloutStage: Int, Codable, Sendable { case readOnly, shadow, reversible, regenerable, duplicates, cloud, learned, autopilot }
public struct RolloutPolicy: Codable, Sendable {
    public var stage: RolloutStage = .shadow
    public var budget: AutopilotRiskBudget = .conservative
    public var reviewedRuleIDs: Set<String> = []
    public init() {}
    public func permits(_ c: StorageCandidate) -> Bool {
        // Hard development ceiling. No UI preference can bypass real-Mac validation.
        guard Self.productionMutationValidated, stage.rawValue >= RolloutStage.reversible.rawValue,
              c.confidence == .verified, [.none, .minimal].contains(c.risk),
              [.disposable, .low].contains(c.importance),
              let rule = c.ruleIdentifier, reviewedRuleIDs.contains(rule),
              !c.isLocked, !c.isSymlink, !c.isAlias, c.projectContext == nil else { return false }
        return c.recommendedAction == .moveToTrash && c.recoverability == .trashRecoverable
    }
    public static let productionMutationValidated = false
}
public struct ResourceBudget: Sendable {
    public var thermalSerious: Bool
    public var lowPower: Bool
    public var emergency: Bool
    public var memoryPressureHigh = false
    public var batteryLow = false
    public var allowsHeavyWork: Bool { !thermalSerious && !lowPower && !emergency && !memoryPressureHigh && !batteryLow }
    public static func current(emergency: Bool = false) -> Self {
        let state = ProcessInfo.processInfo.thermalState
        let power = PowerSnapshot.current()
        return Self(thermalSerious: state == .serious || state == .critical, lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled, emergency: emergency, memoryPressureHigh: MemoryPressureMonitor.shared.isHigh(), batteryLow: power.onBattery == true && (power.batteryPercent ?? 100) < 15)
    }
}
public struct TargetContext: Sendable {
    public var physicalMemory: Int64 = Int64(ProcessInfo.processInfo.physicalMemory)
    public var expectedTemporaryWrites: Int64 = 0
    public var recentDailyGrowth: Int64 = 0
    public init() {}
}
public struct FreeSpaceTargetEngine: Sendable {
    public init() {}
    public func target(_ capacity: Capacity, context: TargetContext) -> Int64 {
        guard capacity.total > 0 else { return 0 }
        let baseline = capacity.total / 10
        let workload = min(context.physicalMemory / 2, capacity.total / 100 * 6)
        let forecast = SafeArithmetic.add(SafeArithmetic.multiply(max(0, context.recentDailyGrowth), 3), max(0, context.expectedTemporaryWrites))
        return min(capacity.total / 4, max(capacity.total / 20, SafeArithmetic.add(SafeArithmetic.add(baseline, workload), forecast)))
    }
}
public struct PlanItem: Identifiable, Codable, Sendable {
    public var id: UUID { candidateID }
    public let candidateID: UUID
    public let action: Action
    public let expectedBytes: Int64?
    public let automatic: Bool
    public let reason: String
    public let cpuCost: String
    public let ioCost: String
    public let networkCost: String
}
public struct StoragePlan: Codable, Sendable {
    public var items: [PlanItem]
    public var targetFreeBytes: Int64
    public var requiredBytes: Int64
    public var guaranteedRecovery: Int64
    public var possibleRecovery: Int64
    public var targetReachable: Bool
    public var questions: [SmartQuestion]
    public var notes: [String]
}
public struct SmartQuestion: Identifiable, Codable, Sendable {
    public let id: String
    public let candidateIDs: [UUID]
    public let title: String
    public let reason: String
    public let logicalBytes: Int64
    public let consequence: String
    public let recoverability: Recoverability
}
public struct StoragePlanEngine: Sendable {
    public init() {}
    public func build(_ report: ScanReport, capacity: Capacity, context: TargetContext = TargetContext(), policy: RolloutPolicy = RolloutPolicy()) -> StoragePlan {
        let target = FreeSpaceTargetEngine().target(capacity, context: context)
        let required = max(0, target - capacity.available)
        var plan = StoragePlan(items: [], targetFreeBytes: target, requiredBytes: required, guaranteedRecovery: 0, possibleRecovery: 0, targetReachable: required == 0, questions: [], notes: [])
        guard required > 0 else { plan.notes.append("El objetivo ya está alcanzado; no se propone modificar archivos."); return plan }
        let eligible = report.candidates.filter { $0.recommendedAction != .protected && $0.recommendedAction != .keep && $0.recommendedAction != .ignore && $0.recommendedAction != .deferAction && $0.recommendedAction != .keepLocal && $0.recommendedAction != .pinLocal && $0.recommendedAction != .retryLater && $0.isFile && ($0.allocatedSize ?? 0) > 0 }
        let sorted = eligible.sorted { lhs, rhs in
            let score: [Risk: Int] = [.none: 0, .minimal: 1, .low: 2, .medium: 3, .high: 4, .critical: 5]
            let a = score[lhs.risk] ?? 5, b = score[rhs.risk] ?? 5
            return a == b ? (lhs.expectedRecovery ?? 0) > (rhs.expectedRecovery ?? 0) : a < b
        }
        var questionGroups: [String: [StorageCandidate]] = [:]
        for c in sorted {
            if plan.guaranteedRecovery >= required { break }
            let automatic = policy.permits(c)
            let expected = c.recommendedAction == .moveToTrash ? Int64(0) : c.expectedRecovery
            let action = automatic ? c.recommendedAction : .askUser
            if automatic { plan.guaranteedRecovery += max(0, expected ?? 0) }
            plan.possibleRecovery = SafeArithmetic.add(plan.possibleRecovery, max(0, c.estimatedRecoverableBytes))
            if plan.items.count < 2_000 {
                plan.items.append(PlanItem(candidateID: c.id, action: action, expectedBytes: expected, automatic: automatic, reason: c.decisionReason, cpuCost: c.duplicateGroupID != nil ? "hash verificado" : "bajo", ioCost: "según tamaño", networkCost: c.isCloud ? "dependiente del proveedor" : "ninguno"))
            }
            if !automatic {
                let key = [c.category.rawValue, c.risk.rawValue, c.recoverability.rawValue, c.importance.rawValue, c.confidence.rawValue, c.cloudState.rawValue, c.decisionReason].joined(separator: "|")
                questionGroups[key, default: []].append(c)
            }
        }
        plan.questions = questionGroups.keys.sorted().compactMap { key in
            guard let group = questionGroups[key], let first = group.first else { return nil }
            return SmartQuestion(id: key, candidateIDs: group.map(\.id), title: "\(group.count) elementos de \(first.category.rawValue.lowercased())", reason: first.decisionReason, logicalBytes: group.reduce(0) { SafeArithmetic.add($0, max(0, $1.logicalSize ?? 0)) }, consequence: "Se conservan durante la simulación. Mover a la Papelera permitiría recuperarlos y no liberaría espacio por sí solo.", recoverability: first.recoverability)
        }
        plan.targetReachable = plan.guaranteedRecovery >= required
        plan.notes.append("Shadow + Conservador: estimación sin modificar archivos.")
        if !plan.targetReachable { plan.notes.append("No se ha demostrado una recuperación automática suficiente. Se conserva lo desconocido.") }
        return plan
    }
}
public struct RecoveryMeasurement: Codable, Sendable {
    public let expectedRecoveredBytes: Int64?
    public let beforeFreeBytes: Int64
    public let afterFreeBytes: Int64
    public let movedToTrashBytes: Int64
    public init(expectedRecoveredBytes: Int64?, beforeFreeBytes: Int64, afterFreeBytes: Int64, movedToTrashBytes: Int64) {
        self.expectedRecoveredBytes = expectedRecoveredBytes; self.beforeFreeBytes = beforeFreeBytes
        self.afterFreeBytes = afterFreeBytes; self.movedToTrashBytes = movedToTrashBytes
    }
    public var measuredStorageChange: Int64 { afterFreeBytes - beforeFreeBytes }
    public var actualFreedBytes: Int64 { max(0, measuredStorageChange) }
}
public struct DynamicPlanSession: Sendable {
    public private(set) var completedCandidateIDs: Set<UUID> = []
    public init() {}
    public mutating func completed(_ id: UUID) { completedCandidateIDs.insert(id) }
    public func shouldStop(currentFree: Int64, target: Int64) -> Bool { currentFree >= target }
    public func remaining(_ report: ScanReport, capacity: Capacity, policy: RolloutPolicy) -> StoragePlan {
        var remaining = report
        remaining.candidates.removeAll { completedCandidateIDs.contains($0.id) }
        return StoragePlanEngine().build(remaining, capacity: capacity, policy: policy)
    }
}
