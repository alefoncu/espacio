import Foundation

public enum AccessState: String, Codable, Sendable { case complete, partial, denied, adminRequired, systemProtected, providerRestricted, offline, unknown }
public enum Confidence: String, Codable, Sendable { case unknown, low, medium, high, veryHigh, verified }
public enum Risk: String, Codable, Sendable { case none, minimal, low, medium, high, critical }
public enum Recoverability: String, Codable, Sendable { case regenerable, redownloadable, exactDuplicate, cloudBacked, backedUp, trashRecoverable, irreversible, unknown }
public enum Importance: String, Codable, Sendable { case disposable, low, normal, important, critical }
public enum Action: String, Codable, Sendable { case keep, protected, askUser, deferAction, retryLater, ignore, keepLocal, pinLocal, deleteRegenerable, deleteVerifiedJunk, deleteExactRedundantCopy, removeObsoleteInstaller, removeBuildCache, moveToTrash, emptyTrash, evictLocalCloudCopy, archiveToICloud, archiveToSupportedCloud, uninstallUsingSupportedMethod, compressWhenAppropriate }
public enum Category: String, Codable, Sendable { case logs = "Registros", temporary = "Temporales", trash = "Papelera", installers = "Instaladores", applicationSupport = "Datos de aplicaciones", containers = "Contenedores", groupContainers = "Contenedores compartidos", packageManagers = "Gestores de paquetes", docker = "Docker", virtualization = "Máquinas virtuales", aiModels = "Modelos de IA", creative = "Creación y medios", iosBackups = "Copias de iPhone", snapshots = "Instantáneas", systemManaged = "Administrado por macOS", appLeftovers = "Restos de aplicaciones", protectedData = "Datos protegidos", caches = "Cachés", developer = "Desarrollo", downloads = "Descargas", applications = "Aplicaciones", cloud = "iCloud y proveedores", personal = "Datos personales", system = "Sistema", unknown = "Sin clasificar" }
public struct StorageCandidate: Identifiable, Codable, Sendable {
    public let id: UUID
    public let url: URL
    public let canonicalURL: URL
    public let resourceIdentifier: String?
    public let volumeIdentifier: String?
    public var logicalSize: Int64?
    public var allocatedSize: Int64?
    public let isDirectory: Bool
    public let isPackage: Bool
    public let isSymlink: Bool
    public let linkCount: Int?
    public let isCloud: Bool
    public var category: Category
    public var confidence: Confidence = .unknown
    public var risk: Risk = .high
    public var recoverability: Recoverability = .unknown
    public var importance: Importance = .normal
    public var evidence: [String] = []
    public var warnings: [String] = []
    public var recommendedAction: Action = .keep
    public var estimatedRecoverableBytes: Int64 = 0
    public var decisionReason: String = "No existe una regla validada para modificar este elemento."
    public var parentURL: URL { url.deletingLastPathComponent() }
    public var name: String { url.lastPathComponent }
    public var fileExtension: String { url.pathExtension }
    public var typeIdentifier: String?
    public var subcategory: String?
    public var creationDate: Date?
    public var modificationDate: Date?
    public var lastAccessDate: Date?
    public var metadataChangeDate: Date?
    public var fingerprint: FileFingerprint?
    public var isFile = false
    public var isApplication = false
    public var isAlias = false
    public var isHardLink = false
    public var isSparse = false
    public var isCompressed = false
    public var isHidden = false
    public var isLocked = false
    public var filesystemType: String?
    public var volumeIsLocal: Bool?
    public var volumeIsReadOnly: Bool?
    public var volumeIsRemovable: Bool?
    public var volumeIsNetwork: Bool?
    public var owner: UInt32?
    public var bundleIdentifier: String?
    public var relatedApplications: [String] = []
    public var relatedApplicationRunning: Bool?
    public var cloudProvider: String?
    public var cloudState: CloudState = .notCloud
    public var isMaterialized: Bool?
    public var isPinned: Bool?
    public var isUploading: Bool?
    public var isDownloading: Bool?
    public var isUploaded: Bool?
    public var hasUnsyncedChanges: Bool?
    public var hasConflict: Bool?
    public var duplicateGroupID: String?
    public var canonicalCopyID: UUID?
    public var projectContext: String?
    public var applicationContext: String?
    public var finderTags: [String] = []
    public var alternativeActions: [Action] = []
    public var expectedRecovery: Int64? // nil when physical/APFS exclusivity is unknown
    public var ruleIdentifier: String?
    public var contentHash: String?
    public var scanFingerprint: String { fingerprint?.description ?? "UNKNOWN" }

}
/// Why a scan stopped before covering everything it was asked to.
public enum TruncationReason: String, Codable, Sendable {
    case itemLimit, memoryPressure, thermal, other
    /// Spanish explanation shown to the user.
    public var explanation: String {
        switch self {
        case .itemLimit: return String(localized: "alcanzó el límite de elementos por análisis")
        case .memoryPressure: return String(localized: "el Mac tenía poca memoria disponible. Cierra apps pesadas y repítelo")
        case .thermal: return String(localized: "el Mac estaba demasiado caliente. Déjalo enfriar y repítelo")
        case .other: return String(localized: "límites de trabajo o recursos del Mac")
        }
    }
}
public struct ScanIssue: Codable, Sendable { public let path: String; public let state: AccessState; public let reason: String }
public struct ScanReport: Codable, Sendable {
    public var candidates: [StorageCandidate] = []
    public var issues: [ScanIssue] = []
    public var examined: Int = 0
    public var allocatedBytes: Int64 = 0
    public var protectedBytes: Int64 = 0
    public var truncated = false
    public var truncationReason: TruncationReason?
    public var cancelled = false
    public var started = Date()
    public var finished: Date?
    public var isComplete: Bool { !truncated && !cancelled && issues.isEmpty && omittedHierarchies == 0 }
    public var categoryBytes: [Category: Int64] = [:]
    public var unknownBytes: Int64 = 0
    public var bytesWithUnknownAllocation: Int64 = 0
    public var filesExamined = 0
    public var directoriesExamined = 0
    public var omittedHierarchies = 0
    public var candidatesTruncated = false
    public var issueCount = 0
    public var inaccessibleBytes: Int64? // permission failure cannot be quantified as zero
    public var rootSizes: [String: Int64] = [:]
    public var analysisScope = "Accesible del volumen Data; cobertura parcial"
    public var ruleHits: [String: Int] = [:]
    public var hashBytes: Int64 = 0
    public var duplicateAnalysisLimited = false
    public var duplicateGroups: [DuplicateGroup] = []
    public init() {}
}
public struct Capability: Identifiable, Sendable {
    public var id: String { name }
    public let name: String
    public let state: AccessState
    public let detail: String
}
public struct Capacity: Codable, Sendable {
    public let total: Int64
    public let available: Int64
    public let important: Int64?
    public let opportunistic: Int64?
    public var target: Int64 { min(total / 5, max(8_000_000_000, total / 100 * 14)) }
    public var required: Int64 { max(0, target - available) }
    public var status: String {
        let ratio = Double(available) / Double(max(1, total))
        if available < 1_000_000_000 { return "EMERGENCIA" }
        if ratio < 0.03 { return "CRÍTICO" }
        if ratio < 0.08 { return "BAJO" }
        if available < target { return "ATENCIÓN" }
        return "SALUDABLE"
    }
}
