import Foundation

public enum AnalysisPhase: String, Sendable {
    case access = "Comprobando acceso…", topology = "Entendiendo tu Mac…", applications = "Aplicaciones", filesystem = "Datos del sistema", duplicates = "Duplicados", cloud = "iCloud", history = "Entendiendo el crecimiento…", planning = "Preparando la opción más segura…", validation = "Verificando las decisiones…", finished = "Análisis terminado"
}
public struct AnalysisProgress: Sendable {
    public let phase: AnalysisPhase
    public let examined: Int?
    public let currentDirectory: URL?
    public let fractionCompleted: Double?
    public init(phase: AnalysisPhase, examined: Int? = nil, currentDirectory: URL? = nil, fractionCompleted: Double? = nil) {
        self.phase = phase; self.examined = examined; self.currentDirectory = currentDirectory; self.fractionCompleted = fractionCompleted
    }
    /// Stage-based progress. Root counts refine the scan stage; this is not a byte percentage.
    public var overallFraction: Double {
        if let fractionCompleted { return min(1, max(0, fractionCompleted)) }
        switch phase {
        case .access: return 0
        case .topology: return 0.03
        case .applications: return 0.06
        case .filesystem: return 0.12
        case .duplicates: return 0.82
        case .cloud: return 0.86
        case .history: return 0.90
        case .planning: return 0.94
        case .validation: return 0.97
        case .finished: return 1
        }
    }
}
public struct IntelligenceResult: Sendable {
    public let access: AccessSnapshot
    public let capacityBefore: Capacity
    public let capacityAfter: Capacity
    public let volumes: [VolumeRecord]
    public let snapshots: SnapshotReport
    public let applications: [ApplicationRecord]
    public let report: ScanReport
    public let assessment: StorageAssessment
    public let systemData: SystemDataAnalysis
    public let plan: StoragePlan
    public let dryRun: [DryRunResult]
    public let shadow: [ShadowDecision]
    public let growth: [GrowthFinding]
    public let providerCapabilities: [CloudCapabilities]
    public let measurement: RecoveryMeasurement
    public let storageErrors: [String]
}
public enum IntelligenceError: Error { case completeAccessRequired }
public struct StorageIntelligenceEngine: Sendable {
    public let home: URL
    public let store: BoundedLocalStore
    private let suppliedAnalysisRoots: [URL]?
    private let suppliedApplicationRoots: [URL]?
    private let suppliedResourceBudget: ResourceBudget?
    private let suppliedCapacity: Capacity?
    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser, store: BoundedLocalStore = BoundedLocalStore(), analysisRoots: [URL]? = nil, applicationRoots: [URL]? = nil, resourceBudget: ResourceBudget? = nil, capacity: Capacity? = nil) { self.home = home; self.store = store; suppliedAnalysisRoots = analysisRoots; suppliedApplicationRoots = applicationRoots; suppliedResourceBudget = resourceBudget; suppliedCapacity = capacity }
    public func analyze(runningBundleIDs: Set<String>, deep: Bool, requireCompleteAccess: Bool = true, progress: @escaping @Sendable (AnalysisProgress) -> Void) async throws -> IntelligenceResult {
        progress(AnalysisProgress(phase: .access))
        let access = AccessCapabilityEngine().snapshot(home: home)
        if requireCompleteAccess && !access.canStartCompleteAnalysis { throw IntelligenceError.completeAccessRequired }
        try Task.checkCancellation()
        progress(AnalysisProgress(phase: .topology))
        let topology = StorageTopologyEngine()
        let before = try suppliedCapacity ?? topology.capacity(at: home)
        let volumes = topology.inventory(home: home)
        let emergency = before.status == "EMERGENCIA"
        progress(AnalysisProgress(phase: .applications))
        let applicationRoots = suppliedApplicationRoots ?? [URL(fileURLWithPath: "/Applications"), URL(fileURLWithPath: "/System/Applications"), home.appendingPathComponent("Applications")]
        let snapshots = suppliedAnalysisRoots == nil && !emergency ? await SnapshotAnalyzer().inspect() : SnapshotReport(state: .unknown, names: [], estimatedRecoverableBytes: nil, reason: "Consulta aplazada durante emergencia o fixtures")
        let inventory = ApplicationInventory().scan(roots: applicationRoots, runningBundleIDs: runningBundleIDs)
        try Task.checkCancellation()
        progress(AnalysisProgress(phase: .filesystem))
        let roots = suppliedAnalysisRoots ?? topology.analysisRoots(home: home, deep: deep)
        var report = DirectScanner(limit: emergency ? 100_000 : 2_000_000, resourceBudget: suppliedResourceBudget).scan(roots: roots, home: home, applications: inventory, currentDirectory: { directory in
            progress(AnalysisProgress(phase: .filesystem, currentDirectory: directory))
        }, rootProgress: { completed, total in
            let fraction = 0.12 + 0.70 * Double(completed) / Double(max(1, total))
            progress(AnalysisProgress(phase: .filesystem, fractionCompleted: fraction))
        }) { n in progress(AnalysisProgress(phase: .filesystem, examined: n)) }
        try Task.checkCancellation()
        var errors: [String] = []
        let policies: [UserPolicy]
        do { policies = try store.read("user-policies.json", as: [UserPolicy].self) ?? [] }
        catch { policies = []; errors.append("Preferencias locales no verificables; se conservan las políticas de seguridad.") }
        report.candidates = report.candidates.map { DecisionSafetyValidator().sanitize(UserBehaviourEngine().apply(policies, to: $0), home: home) }
        if !emergency {
            progress(AnalysisProgress(phase: .duplicates))
            report = DuplicateEngine(resourceBudget: suppliedResourceBudget).analyze(report, home: home, emergency: emergency)
        } else { report.duplicateAnalysisLimited = true }
        try Task.checkCancellation()
        progress(AnalysisProgress(phase: .cloud))
        var providers: [CloudCapabilities] = []
        // Probe only representative metadata. Never enumerate or materialize providers.
        let representatives = report.candidates.filter(\.isCloud).prefix(4)
        for c in representatives {
            try Task.checkCancellation()
            if c.cloudProvider == "iCloud (Foundation)" { providers.append(await ICloudAdapter().capabilities(for: c)) }
            else { providers.append(await FileProviderAdapter().capabilities(for: c)) }
        }
        progress(AnalysisProgress(phase: .history))
        let history = StorageHistory(store: store)
        var samples: [HistorySample] = []
        do { try await history.record(report, capacity: before); samples = try await history.samples() }
        catch { errors.append("No se ha podido guardar el historial local: \(error.localizedDescription)") }
        var context = TargetContext()
        let growth = RootCauseEngine().analyze(samples)
        context.recentDailyGrowth = growth.reduce(0) { SafeArithmetic.add($0, SafeArithmetic.nonnegativeInteger(Double($1.growthBytes) / $1.days)) }
        progress(AnalysisProgress(phase: .planning))
        let after = try suppliedCapacity ?? topology.capacity(at: home)
        let plan = StoragePlanEngine().build(report, capacity: after, context: context)
        progress(AnalysisProgress(phase: .validation))
        let dryRun = DryRunExecutor().run(report, plan: plan, home: home)
        let shadow = ShadowEngine().simulate(report)
        try Task.checkCancellation()
        let assessment = StorageAssessmentEngine().analyze(report, capacity: after, home: home, installedApplications: inventory)
        struct AnalysisDiagnostics: Codable {
            let observedAt: Date
            let examined: Int
            let retained: Int
            let traversalLimited: Bool
            let recommendationsLimited: Bool
            let inaccessibleOrFailed: Int
            let excludedHierarchies: Int
            let duplicateGroups: Int
            let hashBytes: Int64
            let duplicateSearchLimited: Bool
            let findings: [String: Int]
            let truncationReason: String?
        }
        do {
            let counts = Dictionary(grouping: assessment.findings, by: { $0.kind.rawValue }).mapValues(\.count)
            try store.write(AnalysisDiagnostics(observedAt: Date(), examined: report.examined, retained: report.candidates.count, traversalLimited: assessment.scanLimited, recommendationsLimited: assessment.recommendationsLimited, inaccessibleOrFailed: assessment.issues, excludedHierarchies: assessment.excludedHierarchies, duplicateGroups: report.duplicateGroups.count, hashBytes: report.hashBytes, duplicateSearchLimited: assessment.duplicatesLimited, findings: counts, truncationReason: report.truncationReason?.rawValue), name: "analysis-status.json")
        } catch { errors.append("No se pudo guardar el resumen agregado del análisis.") }
        progress(AnalysisProgress(phase: .finished))
        return IntelligenceResult(access: access, capacityBefore: before, capacityAfter: after, volumes: volumes, snapshots: snapshots, applications: inventory, report: report, assessment: assessment, systemData: SystemDataAnalyzer().analyze(report), plan: plan, dryRun: dryRun, shadow: shadow, growth: growth, providerCapabilities: providers, measurement: RecoveryMeasurement(expectedRecoveredBytes: 0, beforeFreeBytes: before.available, afterFreeBytes: after.available, movedToTrashBytes: 0), storageErrors: errors)
    }
}
