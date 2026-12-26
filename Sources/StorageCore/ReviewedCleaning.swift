import Foundation
import Darwin
import AppKit
import Security

public enum ReviewedCleaningKind: String, Sendable { case regenerable, npmCache, compilerObjects, installers, downloads, reviewedTrash }
public struct CleaningReview: Identifiable, Sendable {
    public let id: UUID
    public let kind: ReviewedCleaningKind
    public let candidates: [StorageCandidate]
    public let created: Date
    public var allocatedBytes: Int64 { candidates.reduce(0) { SafeArithmetic.add($0, max(0, $1.allocatedSize ?? 0)) } }
    public var movesToTrash: Bool { kind == .installers || kind == .downloads }
    public var title: String {
        switch kind {
        case .regenerable: "Limpieza inteligente"
        case .npmCache: "Caché de descargas de npm"
        case .compilerObjects: "Objetos de compilación antiguos"
        case .installers: "Instaladores en Descargas"
        case .downloads: "Descargas para revisar"
        case .reviewedTrash: "Eliminar definitivamente el lote revisado"
        }
    }
    public var explanation: String {
        switch kind {
        case .regenerable:
            "Cachés, compilaciones, simuladores inservibles y registros antiguos que se regeneran solos. He descartado lo que usan apps abiertas. Tus documentos, proyectos y ajustes no se tocan."
        case .npmCache:
            "Son descargas de paquetes verificadas mediante SHA-512, sin modificar durante al menos 14 días. Se eliminarán para liberar espacio. Los proyectos y sus dependencias instaladas se conservan. Una futura instalación puede necesitar Internet y algunos paquetes antiguos podrían no estar disponibles. Se requiere aprobar este lote; no se asume que toda la carpeta .npm sea desechable."
        case .compilerObjects:
            "Son objetos binarios intermedios de Xcode, sin modificar durante al menos 14 días. Se eliminarán definitivamente. Para regenerarlos necesitarás conservar las fuentes y dependencias; no puedo garantizar que todos los proyectos vuelvan a compilar."
        case .installers:
            "Selecciona los instaladores que ya no necesitas. Se moverán a la Papelera y podrás recuperarlos. Este paso todavía no libera espacio."
        case .downloads:
            "Estos documentos y archivos están en Descargas. No sé cuáles necesitas: selecciona únicamente los que quieras retirar. Se moverán a la Papelera; podrás recuperarlos y todavía ocuparán espacio. No se selecciona nada por defecto."
        case .reviewedTrash:
            "Solo se muestran los archivos que acabas de aprobar y que esta app ha movido a la Papelera. Selecciona los que quieras eliminar definitivamente para liberar espacio. Esta acción no se puede deshacer. El resto de tu Papelera se conserva."
        }
    }
    public func selecting(_ ids: Set<UUID>) throws -> CleaningReview {
        guard !ids.isEmpty, ids.isSubset(of: Set(candidates.map(\.id))) else { throw CleaningExecutionError.invalidReview }
        return CleaningReview(id: id, kind: kind, candidates: candidates.filter { ids.contains($0.id) }, created: created)
    }

}
public struct CleaningExecutionResult: Sendable {
    public var measurement: RecoveryMeasurement
    public var completed = 0
    public var deferred = 0
    public var notes: [String] = []
    public var requiresRecovery = false
    public var cleaned: [CleanedItem] = []
}
public enum CleaningExecutionError: Error { case invalidReview, unsafeResource, activeOrUnknown, journalUnavailable, retainedInQuarantine }

// Reviews are immutable, session-scoped and expire. No arbitrary-path or arbitrary-command API.
public struct ReviewedCleaningEngine: Sendable {
    public let home: URL
    private let store: BoundedLocalStore
    private let activity: @Sendable (URL) -> Bool
    private let xcodeTrusted: @Sendable () -> Bool
    private let trash: @Sendable (URL) throws -> URL
    private let requireCompleteAccess: Bool
    private let smartRunning: @Sendable () -> RunningApplications
    private let smartSimulatorTool: @Sendable ([String]) throws -> Data
    private let smartContainerTool: @Sendable ([String]) throws -> Data
    public init() {
        let h = FileManager.default.homeDirectoryForCurrentUser
        self.init(home: h, store: BoundedLocalStore(), requireCompleteAccess: true, activity: { LocalActivityProbe.isIdle($0) }, xcodeTrusted: { Self.trustedXcode() }, trash: { url in
            var destination: NSURL?
            try FileManager.default.trashItem(at: url, resultingItemURL: &destination)
            guard let destination else { throw CleaningExecutionError.retainedInQuarantine }
            return destination as URL
        })
    }
    // Internal fixture dependency injection; production always uses the real capability and activity checks.
    init(home: URL, store: BoundedLocalStore, requireCompleteAccess: Bool = false, activity: @escaping @Sendable (URL) -> Bool, xcodeTrusted: @escaping @Sendable () -> Bool, trash: @escaping @Sendable (URL) throws -> URL, smartRunning: @escaping @Sendable () -> RunningApplications = { RunningApplications.current() }, smartSimulatorTool: @escaping @Sendable ([String]) throws -> Data = { try SmartCleaningEngine.runSimctl($0) }, smartContainerTool: @escaping @Sendable ([String]) throws -> Data = { try SmartCleaningEngine.runContainerTool($0) }) {
        self.home = home; self.store = store; self.activity = activity; self.xcodeTrusted = xcodeTrusted; self.trash = trash
        self.requireCompleteAccess = requireCompleteAccess
        self.smartRunning = smartRunning; self.smartSimulatorTool = smartSimulatorTool; self.smartContainerTool = smartContainerTool
    }
    public func prepare(_ report: ScanReport, now: Date = Date()) -> [CleaningReview] {
        let trusted = xcodeTrusted()
        var objects: [StorageCandidate] = [], installers: [StorageCandidate] = [], downloads: [StorageCandidate] = [], cache: [StorageCandidate] = []
        var hashBudget: Int64 = 768 * 1_048_576
        for c in report.candidates.sorted(by: { ($0.allocatedSize ?? 0) > ($1.allocatedSize ?? 0) }) {
            if Task.isCancelled { break }
            guard eligible(c) else { continue }
            if cache.count < 256, let digest = NpmCacheRule.digest(c, home: home, now: now),
               let fingerprint = c.fingerprint, fingerprint.size <= hashBudget {
                hashBudget -= fingerprint.size
                guard (try? NpmCacheRule.verifies(c.url, digest: digest, expected: fingerprint)) == true else { continue }
                var verified = c
                verified.category = .packageManagers; verified.confidence = .verified; verified.risk = .low
                verified.importance = .low; verified.recoverability = .redownloadable; verified.recommendedAction = .askUser
                verified.ruleIdentifier = NpmCacheRule.identifier; verified.contentHash = digest
                verified.evidence += ["CACACHE_CONTENT_V2_LAYOUT", "FULL_SHA512_MATCHES_CONTENT_ADDRESS", "UNMODIFIED_14_DAYS", "INSTALLED_DEPENDENCIES_EXCLUDED"]
                verified.decisionReason = "Descarga cacheada; requiere aprobación por su posible uso sin conexión."
                cache.append(verified)
            } else if trusted && objects.count < 256 && compilerObject(c, now: now) {
                var verified = c
                verified.confidence = .verified; verified.risk = .low; verified.importance = .low
                verified.recoverability = .unknown; verified.recommendedAction = .askUser
                verified.ruleIdentifier = "XCODE_MH_OBJECT_REVIEW_V1"
                verified.evidence += ["MACH_O_OBJECT_HEADER_VERIFIED", "EXACT_XCODE_INTERMEDIATE_CONTEXT", "APPLE_XCODE_27_0_SIGNATURE_VERIFIED", "UNMODIFIED_14_DAYS", "NO_OBSERVED_ACTIVITY"]
                verified.warnings.append("La disponibilidad de todas las fuentes y dependencias es desconocida; no hay autorización automática.")
                objects.append(verified)
            } else if installers.count < 128 && installer(c) {
                installers.append(c)
            } else if downloads.count < 128 && downloadableDocument(c) {
                var reviewed = c
                reviewed.recommendedAction = .askUser; reviewed.risk = .high
                reviewed.importance = .important; reviewed.recoverability = .trashRecoverable
                reviewed.decisionReason = "Documento personal: solo se retira tras selección explícita."
                downloads.append(reviewed)
            }
        }
        return [(ReviewedCleaningKind.npmCache, cache), (.compilerObjects, objects), (.installers, installers), (.downloads, downloads)].compactMap { kind, items in
            items.isEmpty ? nil : CleaningReview(id: UUID(), kind: kind, candidates: items.sorted { ($0.allocatedSize ?? 0) > ($1.allocatedSize ?? 0) }, created: now)
        }
    }
    public func discoverReviews(_ report: ScanReport) -> [CleaningReview] { discoverReviewsWithReport(report).reviews }
    public func discoverReviewsWithReport(_ report: ScanReport = ScanReport(), resourceBudget: ResourceBudget? = nil, currentDirectory: @Sendable (URL) -> Void = { _ in }, progress: @Sendable (Int) -> Void = { _ in }) -> (report: ScanReport, reviews: [CleaningReview]) {
        guard !Task.isCancelled else { return (ScanReport(), []) }
        let policies: [UserPolicy]
        do { policies = try store.read("user-policies.json", as: [UserPolicy].self) ?? [] }
        catch { return (ScanReport(), []) }
        let roots = [NpmCacheRule.root(home: home), home.appendingPathComponent("Downloads"), home.appendingPathComponent("Library/Developer/Xcode/DerivedData")]
        let targeted = DirectScanner(limit: 20_000, retainLimit: 20_000, resourceBudget: resourceBudget).scan(roots: roots, home: home, currentDirectory: currentDirectory, progress: progress)
        var lookup = Dictionary(report.candidates.map { ($0.url.path, $0) }, uniquingKeysWith: { first, _ in first })
        for c in targeted.candidates where lookup[c.url.path] == nil { lookup[c.url.path] = UserBehaviourEngine().apply(policies, to: c) }
        var merged = ScanReport(); merged.candidates = Array(lookup.values)
        return (targeted, prepare(merged))
    }
    private func eligible(_ c: StorageCandidate) -> Bool {
        guard ProjectBoundary().ancestors(of: c.parentURL, home: home) == .clear else { return false }
        guard c.isFile, !c.isPackage, !c.isCloud, c.cloudState == .notCloud, !c.isSymlink, !c.isAlias,
              !c.isHardLink, c.linkCount == 1, !c.isLocked,
              c.owner == getuid(), c.volumeIsLocal == true, c.volumeIsReadOnly == false,
              c.volumeIsRemovable == false, c.projectContext == nil, c.finderTags.isEmpty,
              c.recommendedAction != .protected, c.recommendedAction != .ignore, c.recommendedAction != .keepLocal,
              c.fingerprint?.device == (try? FileFingerprint.read(home))?.device,
              NeverTouchEngine().reason(for: c.url, home: home) == nil,
              PathPolicy.contains(home, c.url), !PathPolicy.hasSymlinkAncestor(c.url) else { return false }
        return true
    }
    private func installer(_ c: StorageCandidate) -> Bool {
        !c.isSparse && !c.isCompressed && c.category == .installers && c.recommendedAction == .askUser && c.parentURL == home.appendingPathComponent("Downloads") && ["dmg", "pkg", "xip"].contains(c.fileExtension.lowercased())
    }
    private func downloadableDocument(_ c: StorageCandidate) -> Bool {
        PathPolicy.contains(home.appendingPathComponent("Downloads"), c.url) &&
        !c.isHidden && !c.name.hasPrefix("~$") && !Self.looksLikeCredentials(c.name) &&
        [.keep, .askUser].contains(c.recommendedAction) &&
        ["pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "zip", "7z", "rar", "txt", "csv", "rtf"].contains(c.fileExtension.lowercased())
    }
    /// Recovery codes, keys and passwords: losing one can lock a person out, so they are never suggested.
    static func looksLikeCredentials(_ name: String) -> Bool {
        let folded = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        return ["recovery", "recuperacion", "backup-code", "backup_code", "backupcode", "password", "contrasena", "credential", "secret", "private-key", "private_key", "2fa"]
            .contains { folded.contains($0) }
    }
    public func prepareTrashReview(reviewID: UUID) async throws -> CleaningReview? {
        let entries = try await OperationJournal(store: store).records()
        var candidates: [StorageCandidate] = []
        for entry in entries where entry.reviewID == reviewID && entry.state == .completed && entry.action == .moveToTrash {
            guard let url = entry.resultURL, let fingerprint = entry.postFingerprint,
                  PathPolicy.contains(home.appendingPathComponent(".Trash"), url),
                  NeverTouchEngine().reason(for: entry.sourceURL, home: home) == nil else { continue }
            var c = try MetadataReader().read(url)
            guard c.fingerprint == fingerprint, eligible(c) else { continue }
            c.category = .trash; c.recommendedAction = .askUser; c.risk = .high
            c.recoverability = .irreversible; c.ruleIdentifier = "REVIEWED_TRASH_V1"
            c.decisionReason = "Eliminación definitiva solo tras una segunda selección explícita."
            candidates.append(c)
        }
        guard !candidates.isEmpty else { return nil }
        return CleaningReview(id: UUID(), kind: .reviewedTrash, candidates: candidates, created: Date())
    }
    private func verifiedTrash(_ c: StorageCandidate, journal: OperationJournal) async throws -> Bool {
        guard PathPolicy.contains(home.appendingPathComponent(".Trash"), c.url) else { return false }
        return try await journal.records().contains {
            $0.state == .completed && $0.action == .moveToTrash && $0.resultURL == c.url &&
            $0.postFingerprint == c.fingerprint && NeverTouchEngine().reason(for: $0.sourceURL, home: home) == nil
        }
    }
    private func compilerObject(_ c: StorageCandidate, now: Date) -> Bool {
        let root = home.appendingPathComponent("Library/Developer/Xcode/DerivedData")
        guard !c.isSparse, !c.isCompressed, PathPolicy.contains(root, c.url), c.fileExtension == "o", let modified = c.modificationDate,
              now.timeIntervalSince(modified) >= 14 * 86_400, now >= modified,
              !c.isHidden, let f = c.fingerprint else { return false }
        let parts = c.url.pathComponents.dropFirst(root.pathComponents.count)
        // Exactly a project DerivedData subtree, Build/Intermediates.noindex, a target.build, Objects-normal, architecture, file.
        let p = Array(parts)
        guard p.count >= 7, p[1] == "Build", p[2] == "Intermediates.noindex",
              let objects = p.firstIndex(of: "Objects-normal"), objects == p.count - 3,
              ["arm64", "arm64e", "x86_64"].contains(p[objects + 1]),
              p[3..<objects].contains(where: { $0.hasSuffix(".build") }),
              !p.contains(where: { $0 == "ArchiveIntermediates" || $0 == "Archives" }),
              activity(c.url) else { return false }
        return (try? Self.isMachObject(c.url, expected: f)) == true
    }
    private static func isMachObject(_ url: URL, expected: FileFingerprint? = nil) throws -> Bool {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw CleaningExecutionError.unsafeResource }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & UInt16(S_IFMT) == UInt16(S_IFREG), info.st_nlink == 1,
              expected.map({ $0 == FileFingerprint(info) }) ?? true else { throw ExecutionError.changedResource }
        var bytes = [UInt8](repeating: 0, count: 32)
        let count = bytes.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, 32) }
        var after = stat()
        guard fstat(fd, &after) == 0, FileFingerprint(info) == FileFingerprint(after) else { throw ExecutionError.changedResource }
        // Public Mach-O MH_MAGIC_64 and MH_OBJECT fields; no document-content analysis.
        func word(_ offset: Int) -> UInt32 {
            UInt32(bytes[offset]) | UInt32(bytes[offset + 1]) << 8 | UInt32(bytes[offset + 2]) << 16 | UInt32(bytes[offset + 3]) << 24
        }
        guard count == 32, word(0) == 0xfeedfacf, word(12) == 1,
              [UInt32(0x0100000c), UInt32(0x01000007)].contains(word(4)), word(16) <= 1_000,
              UInt64(word(20)) >= UInt64(word(16)) * 8, UInt64(word(20)) + 32 <= UInt64(info.st_size) else { return false }
        return true
    }
    private static func trustedXcode() -> Bool {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        guard os.majorVersion == 27 && os.minorVersion == 0 && os.patchVersion == 1 else { return false }
        let url = URL(fileURLWithPath: "/Applications/Xcode.app")
        guard let bundle = Bundle(url: url), bundle.bundleIdentifier == "com.apple.dt.Xcode",
              let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              version == "27.0" else { return false }
        var code: SecStaticCode?, requirement: SecRequirement?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess,
              SecRequirementCreateWithString("anchor apple and identifier com.apple.dt.Xcode" as CFString, [], &requirement) == errSecSuccess,
              let code, let requirement else { return false }
        return SecStaticCodeCheckValidity(code, [], requirement) == errSecSuccess
    }
    public func executeApproved(_ review: CleaningReview, targetFreeBytes: Int64, progress: @escaping @Sendable (Int, Int) -> Void = { _, _ in }) async throws -> CleaningExecutionResult {
        guard Date().timeIntervalSince(review.created) >= 0, Date().timeIntervalSince(review.created) < 300,
              !review.candidates.isEmpty, review.candidates.count <= 256,
              Set(review.candidates.map(\.id)).count == review.candidates.count else { throw CleaningExecutionError.invalidReview }
        let topology = StorageTopologyEngine()
        let before = try topology.capacity(at: home)
        if review.kind == .regenerable {
            guard !requireCompleteAccess || AccessCapabilityEngine().snapshot(home: home).canStartCompleteAnalysis else { throw CleaningExecutionError.invalidReview }
            let smart = await SmartCleaningEngine(home: home, store: store, running: smartRunning, simulatorTool: smartSimulatorTool, containerTool: smartContainerTool).execute(review, progress: progress)
            // APFS returns freed blocks asynchronously; measure once the free space stops rising.
            var after = try topology.capacity(at: home)
            if smart.removedBytes > 0 {
                for _ in 0..<10 {
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    let next = try topology.capacity(at: home)
                    if next.available <= after.available && next.available > before.available { break }
                    after = next
                }
            }
            var result = CleaningExecutionResult(measurement: RecoveryMeasurement(expectedRecoveredBytes: smart.removedBytes, beforeFreeBytes: before.available, afterFreeBytes: after.available, movedToTrashBytes: 0))
            result.completed = smart.completed; result.deferred = smart.deferred; result.notes = smart.notes; result.cleaned = smart.cleaned
            struct SmartDiagnostics: Codable { let observedAt: Date; let kind: String; let proposed: Int; let completed: Int; let deferred: Int; let removedBytes: Int64; let measurement: RecoveryMeasurement; let notes: [String] }
            try? store.write(SmartDiagnostics(observedAt: Date(), kind: review.kind.rawValue, proposed: review.candidates.count, completed: smart.completed, deferred: smart.deferred, removedBytes: smart.removedBytes, measurement: result.measurement, notes: Array(smart.notes.prefix(16))), name: "last-cleaning-status.json")
            let log = ActivityLog(store: store)
            log.recordCleaning(measuredBytes: result.measurement.actualFreedBytes, items: smart.cleaned)
            log.record(available: after.available, total: after.total, force: true)
            return result
        }
        var result = CleaningExecutionResult(measurement: RecoveryMeasurement(expectedRecoveredBytes: nil, beforeFreeBytes: before.available, afterFreeBytes: before.available, movedToTrashBytes: 0))
        var trashed: Int64 = 0
        let journal = OperationJournal(store: store)
        for (index, c) in review.candidates.enumerated() {
            if Task.isCancelled { result.notes.append(String(localized: "Operaciones restantes canceladas; se mantiene el resultado de las ya completadas.")); break }
            if requireCompleteAccess && !AccessCapabilityEngine().snapshot(home: home).canStartCompleteAnalysis { result.notes.append(String(localized: "Acceso revocado o no verificable; se detiene la ejecución.")); break }
            if try topology.capacity(at: home).available >= targetFreeBytes { result.notes.append(String(localized: "Objetivo alcanzado; se detienen las operaciones restantes.")); break }
            let kindValid: Bool
            switch review.kind {
            case .regenerable: kindValid = false
            case .npmCache: kindValid = c.ruleIdentifier == NpmCacheRule.identifier && c.contentHash == NpmCacheRule.digest(c, home: home)
            case .installers: kindValid = installer(c)
            case .downloads: kindValid = downloadableDocument(c)
            case .compilerObjects: kindValid = xcodeTrusted() && compilerObject(c, now: Date())
            case .reviewedTrash: kindValid = try await verifiedTrash(c, journal: journal)
            }
            guard eligible(c), kindValid else {
                result.deferred += 1
                if result.notes.count < 8 { result.notes.append(String(localized: "Archivo aplazado: el contexto o la regla de seguridad ya no permiten esta operación.")) }
                continue
            }
            guard review.kind == .npmCache || activity(c.url) else {
                result.deferred += 1
                if result.notes.count < 8 { result.notes.append(String(localized: "Archivo aplazado: la aplicación asociada está abierta o no se puede verificar su actividad. Cierra esa aplicación antes de repetir la revisión.")) }
                continue
            }
            do {
                try DryRunExecutor().validate(c)
                let fresh = try MetadataReader().read(c.url)
                guard eligible(fresh), fresh.fingerprint == c.fingerprint else { throw ExecutionError.changedResource }
                if review.kind == .npmCache {
                    guard let digest = c.contentHash, let fingerprint = fresh.fingerprint,
                          NpmCacheRule.digest(fresh, home: home) == digest,
                          try NpmCacheRule.verifies(c.url, digest: digest, expected: fingerprint) else { throw CleaningExecutionError.unsafeResource }
                }
                let operationID = UUID()
                let stagingURL = store.directory.appendingPathComponent("Quarantine").appendingPathComponent(operationID.uuidString).appendingPathComponent(c.name)
                var record = OperationRecord(id: operationID, candidateID: c.id, action: review.movesToTrash ? .moveToTrash : review.kind == .reviewedTrash ? .emptyTrash : review.kind == .npmCache ? .deleteRegenerable : .removeBuildCache, sourceURL: c.url, expectedFingerprint: c.fingerprint, expectedResult: review.movesToTrash ? "Papelera recuperable" : "Archivo explícitamente revisado eliminado", state: .prepared, detail: "Aprobación explícita de este lote; revalidación por descriptor.", created: Date())
                record.stagingURL = stagingURL
                record.reviewID = review.id
                try await persist(record, journal: journal, append: true)
                record.state = .executing; try await persist(record, journal: journal)
                let staged = try StagedResource.coordinated(candidate: c, destination: stagingURL)
                do {
                    try Task.checkCancellation()
                    try staged.revalidate()
                    guard (review.kind == .npmCache || activity(stagingURL)), ProjectBoundary().ancestors(of: c.parentURL, home: home) == .clear else { throw CleaningExecutionError.activeOrUnknown }
                    try staged.revalidate()
                    if review.movesToTrash {
                        record.resultURL = try trash(stagingURL)
                        record.postFingerprint = try FileFingerprint.read(record.resultURL!)
                        trashed = SafeArithmetic.add(trashed, max(0, c.allocatedSize ?? 0))
                    } else {
                        if review.kind == .npmCache {
                            guard let digest = c.contentHash,
                                  try NpmCacheRule.verifies(stagingURL, digest: digest, expected: FileFingerprint.read(stagingURL)) else { throw CleaningExecutionError.unsafeResource }
                        } else if review.kind == .compilerObjects {
                            guard xcodeTrusted(), try Self.isMachObject(stagingURL) else { throw CleaningExecutionError.unsafeResource }
                        } else {
                            guard try await verifiedTrash(c, journal: journal) else { throw CleaningExecutionError.unsafeResource }
                        }
                        try staged.removeVerifiedFile()
                    }
                    record.state = .completed; record.stagingURL = nil; result.completed += 1
                } catch {
                    let restored = staged.restoreWithoutReplacing()
                    record.state = .deferred
                    record.detail = restored ? String(localized: "El estado cambió o falló la operación; original restaurado.") : String(localized: "Archivo conservado en cuarentena: \(stagingURL.path). No se sobrescribe ningún archivo.")
                    if restored { record.stagingURL = nil }
                    else { result.requiresRecovery = true }
                    result.deferred += 1; result.notes.append(record.detail)
                }
                let after = try topology.capacity(at: home)
                record.measurement = RecoveryMeasurement(expectedRecoveredBytes: nil, beforeFreeBytes: before.available, afterFreeBytes: after.available, movedToTrashBytes: trashed)
                // If final journaling fails, stop. Startup recovery never repeats an incomplete mutation.
                try await persist(record, journal: journal)
                if review.kind == .reviewedTrash && record.state == .completed {
                    for var prior in try await journal.records() where prior.state == .completed && prior.action == .moveToTrash && prior.resultURL == c.url && prior.postFingerprint == c.fingerprint {
                        prior.state = .alreadyGone; prior.detail = "Eliminado definitivamente tras segunda revisión explícita."
                        try await persist(prior, journal: journal)
                    }
                }
                if result.requiresRecovery { break }
            } catch is CancellationError { result.notes.append(String(localized: "Operaciones restantes canceladas.")); break }
            catch {
                result.deferred += 1; result.notes.append(String(localized: "Operación aplazada: \(error.localizedDescription)"))
                // A journal/storage failure must not permit a second mutation in this session.
                if error is LocalStoreError || (error as? CleaningExecutionError) == .journalUnavailable || (error as? CleaningExecutionError) == .retainedInQuarantine {
                    result.requiresRecovery = true; break
                }
            }
            progress(index + 1, review.candidates.count)
        }
        let after = try topology.capacity(at: home)
        result.measurement = RecoveryMeasurement(expectedRecoveredBytes: nil, beforeFreeBytes: before.available, afterFreeBytes: after.available, movedToTrashBytes: trashed)
        // Unlike operation records, this also explains batches rejected before staging.
        struct BatchDiagnostics: Codable {
            let observedAt: Date
            let kind: String
            let proposed: Int
            let completed: Int
            let deferred: Int
            let measurement: RecoveryMeasurement
            let notes: [String]
        }
        do {
            try store.write(BatchDiagnostics(observedAt: Date(), kind: review.kind.rawValue, proposed: review.candidates.count, completed: result.completed, deferred: result.deferred, measurement: result.measurement, notes: Array(result.notes.prefix(16))), name: "last-cleaning-status.json")
        } catch { result.notes.append(String(localized: "No se ha podido guardar el resumen diagnóstico del lote; las operaciones conservan su diario independiente.")) }
        return result
    }
    private func persist(_ record: OperationRecord, journal: OperationJournal, append: Bool = false) async throws {
        do { if append { try await journal.append(record) } else { try await journal.replace(record) } }
        catch { throw CleaningExecutionError.journalUnavailable }
    }
    public func recoverInterrupted() async throws -> [String] {
        let journal = OperationJournal(store: store)
        var notes: [String] = []
        for var record in try await journal.records() where record.requiresRecovery {
            guard let staging = record.stagingURL, let expected = record.expectedFingerprint,
                  [.moveToTrash, .removeBuildCache, .deleteRegenerable, .emptyTrash].contains(record.action),
                  staging == store.directory.appendingPathComponent("Quarantine").appendingPathComponent(record.id.uuidString).appendingPathComponent(record.sourceURL.lastPathComponent),
                  expected.owner == getuid(), expected.links == 1,
                  PathPolicy.contains(home, record.sourceURL),
                  NeverTouchEngine().reason(for: record.sourceURL, home: home) == nil,
                  PathPolicy.contains(home.appendingPathComponent("Downloads"), record.sourceURL) || PathPolicy.contains(home.appendingPathComponent("Library/Developer/Xcode/DerivedData"), record.sourceURL) || record.action == .deleteRegenerable && PathPolicy.contains(NpmCacheRule.root(home: home), record.sourceURL) || record.action == .emptyTrash && PathPolicy.contains(home.appendingPathComponent(".Trash"), record.sourceURL) else { continue }
            do { _ = try FileFingerprint.read(staging) }
            catch {
                // Only a confirmed ENOENT plus the unchanged original proves staging never occurred.
                let error = error as NSError
                if error.domain == NSPOSIXErrorDomain && error.code == Int(ENOENT),
                   (try? FileFingerprint.read(record.sourceURL)) == expected,
                   !PathPolicy.hasSymlinkAncestor(record.sourceURL) {
                    record.state = .deferred; record.stagingURL = nil
                    record.detail = "Origen intacto; operación interrumpida antes del traslado."
                    try await persist(record, journal: journal)
                    continue
                }
                throw CleaningExecutionError.retainedInQuarantine
            }
            do {
                try StagedResource.restoreExisting(source: record.sourceURL, staging: staging, expected: expected)
                record.state = .deferred; record.stagingURL = nil; record.detail = "Original restaurado después de una interrupción. No se repite la limpieza."
                try await persist(record, journal: journal)
                notes.append(record.detail)
            } catch {
                throw CleaningExecutionError.retainedInQuarantine
            }
        }
        return notes
    }
    public func undoLastTrashReview() async throws -> Int {
        let journal = OperationJournal(store: store)
        let entries = try await journal.records()
        guard let last = entries.last(where: { $0.state == .completed && $0.action == .moveToTrash && $0.resultURL != nil }), let review = last.reviewID else { return 0 }
        var restored = 0
        for var record in entries.reversed() where record.reviewID == review && record.state == .completed && record.action == .moveToTrash {
            guard let destination = record.resultURL, let expected = record.expectedFingerprint,
                  expected.owner == getuid(), expected.links == 1,
                  PathPolicy.contains(home.appendingPathComponent("Downloads"), record.sourceURL),
                  PathPolicy.contains(home.appendingPathComponent(".Trash"), destination),
                  NeverTouchEngine().reason(for: record.sourceURL, home: home) == nil else { throw CleaningExecutionError.unsafeResource }
            try StagedResource.restoreExisting(source: record.sourceURL, staging: destination, expected: expected)
            record.state = .restored; record.detail = "Restaurado por el usuario desde la Papelera a su ubicación original."
            try await persist(record, journal: journal); restored += 1
        }
        return restored
    }
}

private final class StagedResource {
    private let sourceParent: Int32
    private let destinationParent: Int32
    private let sourceName: String
    private let destinationName: String
    private let expected: FileFingerprint
    private let stagedURL: URL
    private let sourceParentURL: URL
    static func coordinated(candidate: StorageCandidate, destination: URL) throws -> StagedResource {
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        var result: Result<StagedResource, Error>?
        coordinator.coordinate(writingItemAt: candidate.url, options: .forMoving, error: &coordinationError) { url in
            result = Result {
                guard url == candidate.url, !Task.isCancelled else { throw ExecutionError.changedResource }
                coordinator.item(at: url, willMoveTo: destination)
                let staged = try StagedResource(candidate: candidate, destination: destination)
                coordinator.item(at: url, didMoveTo: destination)
                return staged
            }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw CleaningExecutionError.unsafeResource }
        return try result.get()
    }
    init(candidate: StorageCandidate, destination: URL) throws {
        guard let expected = candidate.fingerprint else { throw CleaningExecutionError.unsafeResource }
        self.expected = expected; sourceName = candidate.name; destinationName = destination.lastPathComponent; stagedURL = destination; sourceParentURL = candidate.parentURL
        sourceParent = try Self.openDirectory(candidate.parentURL, create: false)
        do { destinationParent = try Self.openDirectory(destination.deletingLastPathComponent(), create: true) }
        catch { close(sourceParent); throw error }
        var info = stat()
        guard fstatat(sourceParent, sourceName, &info, AT_SYMLINK_NOFOLLOW) == 0, FileFingerprint(info) == expected,
              renameatx_np(sourceParent, sourceName, destinationParent, destinationName, UInt32(RENAME_EXCL)) == 0 else {
            close(sourceParent); close(destinationParent); throw ExecutionError.changedResource
        }
        // Rename can change ctime, so compare the immutable identity and all content/flags preconditions independently.
        do { try revalidate() }
        catch {
            let restored = restoreWithoutReplacing(); close(sourceParent); close(destinationParent)
            if !restored { throw CleaningExecutionError.retainedInQuarantine }
            throw error
        }
        _ = fsync(sourceParent); _ = fsync(destinationParent)
    }
    deinit { close(sourceParent); close(destinationParent) }
    func revalidate() throws {
        var parentInfo = stat()
        guard fstat(sourceParent, &parentInfo) == 0, let parentPath = try? FileFingerprint.read(sourceParentURL),
              parentPath.device == parentInfo.st_dev, parentPath.inode == parentInfo.st_ino,
              !PathPolicy.hasSymlinkAncestor(sourceParentURL) else { throw ExecutionError.changedResource }
        var info = stat()
        guard fstatat(destinationParent, destinationName, &info, AT_SYMLINK_NOFOLLOW) == 0 else { throw ExecutionError.changedResource }
        let now = FileFingerprint(info)
        guard now.device == expected.device, now.inode == expected.inode, now.size == expected.size,
              now.blocks == expected.blocks, now.mode == expected.mode, now.links == expected.links,
              now.flags == expected.flags, now.owner == expected.owner,
              now.modifiedSeconds == expected.modifiedSeconds, now.modifiedNanos == expected.modifiedNanos,
              !PathPolicy.hasSymlinkAncestor(stagedURL), (try? FileFingerprint.read(stagedURL)) == now else { throw ExecutionError.changedResource }
    }
    func restoreWithoutReplacing() -> Bool {
        renameatx_np(destinationParent, destinationName, sourceParent, sourceName, UInt32(RENAME_EXCL)) == 0
    }
    func removeVerifiedFile() throws {
        var coordinationError: NSError?
        var operationError: Error?
        var removed = false
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: stagedURL, options: .forDeleting, error: &coordinationError) { url in
            do {
                guard url.path == stagedURL.path else { throw ExecutionError.changedResource }
                try revalidate()
                guard unlinkat(destinationParent, destinationName, 0) == 0 else { throw CleaningExecutionError.retainedInQuarantine }
                _ = fsync(destinationParent)
                removed = true
            } catch { operationError = error }
        }
        if let coordinationError { throw coordinationError }
        if let operationError { throw operationError }
        guard removed else { throw CleaningExecutionError.unsafeResource }
    }
    static func restoreExisting(source: URL, staging: URL, expected: FileFingerprint) throws {
        guard !PathPolicy.hasSymlinkAncestor(staging) else { throw CleaningExecutionError.unsafeResource }
        let from = try openDirectory(staging.deletingLastPathComponent(), create: false)
        defer { close(from) }
        let to = try openDirectory(source.deletingLastPathComponent(), create: false)
        defer { close(to) }
        var info = stat()
        guard fstatat(from, staging.lastPathComponent, &info, AT_SYMLINK_NOFOLLOW) == 0 else { throw ExecutionError.changedResource }
        let f = FileFingerprint(info)
        guard f.device == expected.device, f.inode == expected.inode, f.owner == expected.owner,
              f.size == expected.size, f.mode == expected.mode, f.flags == expected.flags, f.links == expected.links,
              f.modifiedSeconds == expected.modifiedSeconds, f.modifiedNanos == expected.modifiedNanos,
              renameatx_np(from, staging.lastPathComponent, to, source.lastPathComponent, UInt32(RENAME_EXCL)) == 0 else { throw ExecutionError.changedResource }
        _ = fsync(from); _ = fsync(to)
    }
    private static func openDirectory(_ url: URL, create: Bool) throws -> Int32 {
        var fd = open("/", O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard fd >= 0 else { throw CleaningExecutionError.unsafeResource }
        do {
            for part in url.pathComponents.dropFirst() {
                guard part != ".", part != "..", !part.isEmpty else { throw CleaningExecutionError.unsafeResource }
                if create && mkdirat(fd, part, 0o700) != 0 && errno != EEXIST { throw CleaningExecutionError.unsafeResource }
                let next = openat(fd, part, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
                guard next >= 0 else { throw CleaningExecutionError.unsafeResource }
                close(fd); fd = next
            }
            var info = stat()
            guard fstat(fd, &info) == 0, info.st_uid == getuid(), info.st_mode & 0o022 == 0 else { throw CleaningExecutionError.unsafeResource }
            if create { guard info.st_mode & 0o077 == 0 else { throw CleaningExecutionError.unsafeResource } }
            return fd
        } catch { close(fd); throw error }
    }
}

private enum LocalActivityProbe {
    static func isIdle(_ url: URL) -> Bool {
        // libproc is explicitly documented as private/unstable in the SDK.
        // No public API proves that every compiler/process has released an object.
        if url.pathExtension.lowercased() == "o" { return false }
        guard let ownerURL = NSWorkspace.shared.urlForApplication(toOpen: url),
              let ownerID = Bundle(url: ownerURL)?.bundleIdentifier,
              !NSWorkspace.shared.runningApplications.contains(where: { $0.bundleIdentifier == ownerID }) else { return false }
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & UInt16(S_IFMT) == UInt16(S_IFREG) else { return false }
        // Advisory locks detect participating owners; they do not prove all handles are closed.
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { return false }
        _ = flock(fd, LOCK_UN)
        return true
    }
}
