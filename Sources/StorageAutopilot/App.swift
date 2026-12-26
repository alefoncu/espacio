import SwiftUI
import AppKit
import StorageCore
import UserNotifications
import ServiceManagement
import WidgetKit

enum StorageSheet: Identifiable {
    case assessment(StorageAssessment)
    var id: String {
        switch self {
        case .assessment(let assessment): "assessment:" + assessment.id.uuidString
        }
    }
}
@MainActor @Observable final class AppModel {
    var capacity: Capacity?
    var capabilities: [Capability] = []
    var report: ScanReport?
    var result: IntelligenceResult?
    var scanning = false
    var examined = 0
    var message = ""
    var details = false
    var accessReady = false
    /// Until the first real read has happened nothing is claimed about the permission.
    var accessChecked = false
    var checkingAccess = false
    var operation = Operation.analyzing
    /// «Ahora no»: the list is kept and the home screen offers to return to it.
    var resultsHidden = false
    /// Only what can be freed at once was searched, because the disk was almost full.
    var quickScan = false
    var reviews: [CleaningReview] = []
    /// What the user has ticked in the results. Survives refreshes of the list.
    var picked: Set<UUID> = []
    /// Technical text and file behind a problem, shown only on demand.
    var errorDetail: String?
    var problemURL: URL?
    var growth: [GrowthFinding] = []
    /// Second, explicit step for what was just moved to the Trash.
    var trashReview: CleaningReview?
    var notice: String?
    var confirmingIrreversible = false
    var assessment: StorageAssessment?
    var presentedAssessment: StorageAssessment?
    var activeSheet: StorageSheet? { presentedAssessment.map { .assessment($0) } }
    var showConsumers = false
    var consumers: [SpaceConsumer] = []
    var loadingConsumers = false
    private var scanWhenReady = false
    func requestScan() {
        guard !scanning else { return }
        // A shortcut must never throw away a list the person has not decided about.
        if !reviews.isEmpty { showResults(); return }
        if accessReady { scan() } else { scanWhenReady = true; refresh() }
    }
    var hasHiddenResults: Bool { resultsHidden && !reviews.isEmpty }
    func showResults() { resultsHidden = false }
    func postponeResults() { resultsHidden = true; notice = nil; message = "" }
    var largeFiles: [LargeFile] = []
    var showHistory = false
    var samples: [FreeSpaceSample] = []
    var cleaningLog: [CleaningLogEntry] = []
    func openHistory() {
        showHistory = true
        guard !previewing else { return }
        Task { [weak self] in
            let (s, c) = await Task.detached(priority: .utility) { let log = ActivityLog(); return (log.samples(), log.cleanings()) }.value
            self?.samples = s; self?.cleaningLog = c
            let history = (try? await StorageHistory().samples()) ?? []
            self?.growth = RootCauseEngine().analyze(history)
        }
    }
    var consumersProgress = ""
    private var consumersTask: Task<Void, Never>?
    /// The deep analysis that follows the list of results.
    var deepening = false
    private var deepTask: Task<Void, Never>?
    func loadConsumers() {
        guard !previewing else { return }
        guard !loadingConsumers else { showConsumers = true; return }
        showConsumers = true; loadingConsumers = true; consumers = []; largeFiles = []; consumersProgress = ""
        consumersTask = Task { [weak self] in
            let worker = Task.detached(priority: .utility) {
                await LargestConsumersEngine().scan(progress: { name in Task { @MainActor in self?.consumersProgress = name } }, update: { partial in Task { @MainActor in self?.consumers = partial } })
            }
            let found = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
            guard !Task.isCancelled else { self?.loadingConsumers = false; return }
            self?.consumers = found; self?.consumersProgress = "archivos grandes"
            let filesWorker = Task.detached(priority: .utility) { LargeFilesEngine().scan() }
            let files = await withTaskCancellationHandler { await filesWorker.value } onCancel: { filesWorker.cancel() }
            guard !Task.isCancelled else { self?.loadingConsumers = false; return }
            self?.largeFiles = files; self?.loadingConsumers = false
        }
    }
    func closeConsumers() { consumersTask?.cancel(); showConsumers = false }
    var cleaningResult: CleaningExecutionResult?
    var executing = false
    var progress = 0.0
    var analysisPhase: AnalysisPhase = .access
    var currentDirectory: URL?
    var executionTotal = 0
    var failed = false
    var stopped = false
    private(set) var executionBlocked = true
    /// Blocked for a reason the person has to know, not merely while the journal is being read.
    private(set) var executionProblem = false
    #if DEBUG
    private var previewing = UserDefaults.standard.string(forKey: "PreviewState") != nil
    #else
    private let previewing = false
    #endif
    var task: Task<Void, Never>?
    var needsAccess: Bool { !accessReady }
    let changes = FileSystemChangeTracker()
    let spotlight = SpotlightAccelerator()
    let network = NetworkPolicyMonitor()
    private var workspaceObservers: [NSObjectProtocol] = []
    private var resumeAfterWake = false
    private var setupStarted = false
    private var scanGeneration = UUID()
    func refresh() {
        guard !checkingAccess, !previewing else { return }
        checkingAccess = true
        Task { [weak self] in
            let snapshot = await Task.detached(priority: .utility) { AccessCapabilityEngine().snapshot() }.value
            let capacity = try? await Task.detached(priority: .utility) { try StorageTopologyEngine().capacity() }.value
            guard let self else { return }
            let accessWasReady = self.accessReady
            if accessWasReady && !snapshot.canStartCompleteAnalysis {
                self.cancel(); self.report = nil; self.result = nil
                self.clearResults(); self.cleaningResult = nil; self.presentedAssessment = nil; self.assessment = nil
                self.message = String(localized: "El acceso ha cambiado. Necesito verificarlo de nuevo.")
            }
            self.capabilities = snapshot.capabilities
            self.accessReady = snapshot.canStartCompleteAnalysis
            self.accessChecked = true
            if !accessWasReady && self.accessReady && !self.executionProblem { self.message = "" }
            self.capacity = capacity
            self.checkingAccess = false
            WidgetCenter.shared.reloadAllTimelines()
            WidgetSuggestion.refresh()
            if self.scanWhenReady && self.accessReady && !self.scanning { self.scanWhenReady = false; self.scan() }
            struct AccessDiagnostics: Codable, Sendable {
                let observedAt: Date
                let readable: [String]
                let unavailable: [String: AccessState]
                let ready: Bool
            }
            let diagnostic = AccessDiagnostics(observedAt: Date(), readable: snapshot.capabilities.filter { $0.state == .complete }.map(\.name), unavailable: Dictionary(uniqueKeysWithValues: snapshot.capabilities.filter { $0.state != .complete }.map { ($0.name, $0.state) }), ready: snapshot.canStartCompleteAnalysis)
            // Historical observation only, never a stored permission grant. No file names or contents.
            Task.detached(priority: .utility) { try? BoundedLocalStore().write(diagnostic, name: "access-status.json") }
        }
    }
    func loadLog() {
        guard !previewing else { return }
        Task { [weak self] in
            let c = await Task.detached(priority: .utility) { ActivityLog().cleanings() }.value
            self?.cleaningLog = c
            let history = (try? await StorageHistory().samples()) ?? []
            self?.growth = RootCauseEngine().analyze(history)
        }
    }
    #if DEBUG
    /// `-PreviewState results|done|working|nothing` shows a screen with invented data; nothing can be executed.
    private func startPreview() -> Bool {
        guard let state = UserDefaults.standard.string(forKey: "PreviewState") else { return false }
        accessReady = true; accessChecked = true; executionBlocked = false
        capacity = PreviewFixtures.capacity(free: 15_300_000_000)
        consumers = PreviewFixtures.consumers(); largeFiles = PreviewFixtures.largeFiles()
        samples = PreviewFixtures.samples(); cleaningLog = PreviewFixtures.cleanings(); growth = PreviewFixtures.growth()
        assessment = PreviewFixtures.assessment()
        NSApp.setActivationPolicy(.regular); NSApp.activate(ignoringOtherApps: true)
        switch state {
        case "results": reviews = PreviewFixtures.reviews(); picked = Self.preselection(reviews); report = ScanReport()
        case "confirm": reviews = PreviewFixtures.reviews(); picked = Set(resultItems.map(\.id)); report = ScanReport(); confirmingIrreversible = true
        case "done": cleaningResult = PreviewFixtures.result(); report = ScanReport(); capacity = PreviewFixtures.capacity(free: 16_390_000_000)
        case "working": scanning = true; progress = 0.42; examined = 122_500; message = "Explorando carpetas…"
        case "failed": failed = true; message = String(localized: "No he podido terminar el análisis. Tus archivos están intactos; prueba otra vez."); errorDetail = "NSPOSIXErrorDomain 28"
        case "access": accessReady = false
        case "quick": reviews = PreviewFixtures.reviews(); picked = Self.preselection(reviews); report = ScanReport(); quickScan = true; capacity = PreviewFixtures.capacity(free: 6_200_000_000)
        case "unticked": reviews = PreviewFixtures.reviews(); picked = []; report = ScanReport()
        case "hidden": reviews = PreviewFixtures.reviews(); resultsHidden = true; report = ScanReport()
        case "blocked": report = ScanReport(); executionBlocked = true; executionProblem = true; message = String(localized: "Una limpieza anterior quedó a medias. El archivo está guardado y no limpiaré nada más hasta que lo recuperes.")
        case "stopped": stopped = true; message = String(localized: "Análisis detenido. Tus archivos se han conservado.")
        case "low": capacity = PreviewFixtures.capacity(free: 6_200_000_000)
        case "nothing": report = ScanReport(); report?.truncated = true; report?.truncationReason = .memoryPressure
        default: break
        }
        return true
    }
    #endif
    func start() {
        #if DEBUG
        if startPreview() { return }
        #endif
        refresh()
        loadLog()
        guard !setupStarted else { return }
        setupStarted = true
        let home = FileManager.default.homeDirectoryForCurrentUser
        changes.start(roots: StorageTopologyEngine().analysisRoots(home: home, deep: true))
        network.start()
        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.resumeAfterWake = self.scanning && !self.executing
                if self.scanning { self.clearResults(); self.cancel() }
                self.changes.invalidate(reason: "Suspensión del Mac; revalidar después de despertar.")
            }
        })
        workspaceObservers.append(center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.refresh()
                if self.resumeAfterWake {
                    self.resumeAfterWake = false
                    let previous = self.task
                    await previous?.value
                    self.scan()
                }
            }
        })
        Task.detached(priority: .utility) { SmartCleaningEngine().purgeQuarantine() }
        Task {
            let journal = OperationJournal()
            do {
                let notes = try await ReviewedCleaningEngine().recoverInterrupted()
                if !notes.isEmpty { message = notes.joined(separator: " ") }
                let entries = try await journal.records()
                executionBlocked = false
                for recovered in RecoveryEngine().recover(entries) where recovered.state == .deferred || recovered.requiresRecovery {
                    try await journal.replace(recovered)
                    if recovered.requiresRecovery {
                        self.executionBlocked = true; self.executionProblem = true
                        self.problemURL = recovered.stagingURL ?? recovered.sourceURL
                        self.errorDetail = self.problemURL?.path
                        self.message = String(localized: "Una limpieza anterior quedó a medias. El archivo está guardado y no limpiaré nada más hasta que lo recuperes.")
                    }
                }
            } catch { executionBlocked = true; executionProblem = true; errorDetail = error.localizedDescription; message = String(localized: "No puedo leer el registro de limpiezas anteriores, así que no voy a borrar nada. Puedes analizar y mirar.") }
        }
    }
    /// What can be cleaned is found first and shown at once; the slow reading of the whole disk (duplicates,
    /// what is growing) carries on behind and never touches the list on screen.
    func scan(thorough: Bool = false) {
        guard !previewing else { return }
        guard !scanning, accessReady else { refresh(); return }
        stopDeepening()
        progress = 0; analysisPhase = .planning; currentDirectory = nil; failed = false; stopped = false
        operation = .analyzing; resultsHidden = false; quickScan = false
        scanning = true; assessment = nil; presentedAssessment = nil; report = nil; result = nil; cleaningResult = nil; clearResults(); examined = 0; message = String(localized: "Buscando lo que se puede quitar…")
        if !executionBlocked { errorDetail = nil; problemURL = nil }
        let generation = UUID(); scanGeneration = generation
        task = Task { [self] in
            let worker = Task.detached(priority: .userInitiated) { [self] in
                let home = FileManager.default.homeDirectoryForCurrentUser
                let access = AccessCapabilityEngine().snapshot(home: home)
                guard access.canStartCompleteAnalysis else { throw IntelligenceError.completeAccessRequired }
                let smart = SmartCleaningEngine().review { directory in
                    Task { @MainActor [self] in
                        guard self.scanning, self.scanGeneration == generation else { return }
                        self.currentDirectory = directory
                    }
                }
                try Task.checkCancellation()
                let coversNpm = smart?.candidates.contains { $0.url.lastPathComponent == "_cacache" } == true
                let targeted = ReviewedCleaningEngine().discoverReviewsWithReport()
                try Task.checkCancellation()
                let reviews = [smart].compactMap { $0 } + targeted.reviews.filter { !(coversNpm && $0.kind == .npmCache) }
                return (targeted.report, reviews, try StorageTopologyEngine().capacity(at: home), access)
            }
            do {
                let (observed, proposed, measured, access) = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                report = observed; capacity = measured
                capabilities = access.capabilities
                // Always offer verified cleaning: the user asked for space, not for a target.
                reviews = executionBlocked ? [] : Self.worthAsking(proposed)
                picked = Self.preselection(reviews)
                if executionBlocked { } // keeps the recovery message visible
                else { message = reviews.isEmpty ? String(localized: "He terminado de mirar. No hay nada que se pueda quitar con garantías.") : "" }
                // A nearly full disk gets the space back first; the deep reading waits to be asked for.
                if !thorough && measured.available < LowSpaceMonitor.threshold { quickScan = true }
                else { deepen(generation: generation) }
            } catch is CancellationError { stopped = true; message = String(localized: "Análisis detenido. Tus archivos se han conservado.") }
            catch { failed = true; errorDetail = error.localizedDescription; message = String(localized: "No he podido terminar el análisis. Tus archivos están intactos; prueba otra vez."); refresh() }
            scanning = false; task = nil
        }
    }

    private func stopDeepening() { deepTask?.cancel(); deepTask = nil; deepening = false; spotlight.stop() }

    private func deepen(generation: UUID) {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let eventID = changes.snapshot().latestEventID
        deepening = true
        deepTask = Task { [self] in
            // One heavy reading at a time: measuring the folders for the list on screen goes first.
            try? await Task.sleep(for: .seconds(2))
            while loadingConsumers && !Task.isCancelled { try? await Task.sleep(for: .seconds(2)) }
            guard !Task.isCancelled, scanGeneration == generation else { return }
            spotlight.start(home: FileManager.default.homeDirectoryForCurrentUser)
            let worker = Task.detached(priority: .utility) {
                try await StorageIntelligenceEngine().analyze(runningBundleIDs: running, deep: true) { _ in }
            }
            let analysis = try? await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
            guard !Task.isCancelled, scanGeneration == generation else { return }
            if let analysis {
                result = analysis; assessment = analysis.assessment
                if analysis.report.isComplete { changes.markScanCompleted(startedEventID: eventID) }
                else { changes.invalidate(reason: "Análisis dirigido; no acredita un análisis completo del disco.") }
                loadLog()
            }
            spotlight.stop(); deepening = false; deepTask = nil
        }
    }

    // MARK: Results

    var homeState: HomeState {
        if needsAccess && accessChecked { return .access }
        if scanning { return .working }
        if cleaningResult != nil { return .done }
        if failed { return .failed }
        if !reviews.isEmpty { return resultsHidden ? .idle : .results }
        if stopped { return .stopped }
        if executionProblem && report != nil { return .blocked }
        return report != nil ? .nothing : .idle
    }
    var resultItems: [ResultItem] { reviews.flatMap { review in review.candidates.map { ResultItem(candidate: $0, kind: review.kind) } } }
    /// A review is only executable for five minutes after it was checked against the disk.
    var validUntil: Date? { reviews.map(\.created).min().map { $0.addingTimeInterval(300) } }
    nonisolated static func preselects(_ candidate: StorageCandidate, kind: ReviewedCleaningKind) -> Bool {
        switch kind {
        case .regenerable: candidate.evidence.contains("PRESELECTED") && candidate.recoverability != .irreversible
        case .npmCache: true
        default: false
        }
    }
    static func preselection(_ reviews: [CleaningReview]) -> Set<UUID> {
        Set(reviews.flatMap { review in review.candidates.filter { preselects($0, kind: review.kind) }.map(\.id) })
    }
    static func worthAsking(_ reviews: [CleaningReview]) -> [CleaningReview] {
        DecisionThreshold.pruning(reviews) { preselects($0, kind: $1) }
    }
    private func clearResults() {
        reviews = []; picked = []; trashReview = nil; notice = nil; confirmingIrreversible = false; resultsHidden = false; quickScan = false
    }
    func finishDone() { clearResults(); cleaningResult = nil; report = nil; assessment = nil; message = ""; failed = false }
    func reviewRemaining() { cleaningResult = nil; message = ""; if let validUntil, Date() >= validUntil { refreshReviews() } }
    func showAssessment() { presentedAssessment = assessment }
    func closeAssessment() { presentedAssessment = nil }
    func rescanAssessment() { presentedAssessment = nil; scan() }

    func requestLiberate() {
        guard !scanning, !executionBlocked, accessReady, !picked.isEmpty else { return }
        if let validUntil, Date() >= validUntil.addingTimeInterval(-5) { refreshReviews(); return }
        if resultItems.contains(where: { $0.lostForever && picked.contains($0.id) }) { confirmingIrreversible = true } else { liberate() }
    }
    /// The second way out of the confirmation: keep everything that cannot come back.
    func liberateKeepingLost() {
        picked.subtract(resultItems.filter(\.lostForever).map(\.id))
        liberate()
    }
    /// Checks the list against the disk again (no full analysis) and keeps what was ticked, by path.
    func refreshReviews() {
        guard !scanning, !previewing, accessReady, let report else { scan(); return }
        let chosen = Set(resultItems.filter { picked.contains($0.id) }.map(\.candidate.url.path))
        let known = Set(resultItems.map(\.candidate.url.path))
        operation = .checking; currentDirectory = nil
        scanning = true; progress = 0; examined = 0; stopped = false; message = String(localized: "Comprobando de nuevo la lista…")
        task = Task { [self] in
            let worker = Task.detached(priority: .userInitiated) {
                let smart = SmartCleaningEngine().review()
                let coversNpm = smart?.candidates.contains { $0.url.lastPathComponent == "_cacache" } == true
                return [smart].compactMap { $0 } + ReviewedCleaningEngine().discoverReviews(report).filter { !(coversNpm && $0.kind == .npmCache) }
            }
            let fresh = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
            scanning = false; task = nil
            guard !Task.isCancelled else { message = String(localized: "No se ha borrado nada."); clearResults(); stopped = true; return }
            reviews = Self.worthAsking(fresh)
            picked = Set(resultItems.filter { item in
                let path = item.candidate.url.path
                // Irreversible items must be ticked again by hand after any refresh.
                return !item.lostForever && (chosen.contains(path) || (!known.contains(path) && Self.preselects(item.candidate, kind: item.kind)))
            }.map(\.id))
            message = reviews.isEmpty ? String(localized: "La lista ha cambiado y ya no queda nada que quitar.") : ""
            notice = String(localized: "He comprobado la lista otra vez. Revísala y confirma.")
        }
    }
    /// Runs exactly what is ticked, one verified batch at a time.
    func liberate() {
        confirmingIrreversible = false
        guard !previewing, !scanning, !executionBlocked, accessReady, !picked.isEmpty else { return }
        var batches: [CleaningReview] = [], remaining: [CleaningReview] = []
        for review in reviews {
            let ids = Set(review.candidates.map(\.id))
            if let chosen = try? review.selecting(ids.intersection(picked)) { batches.append(chosen) }
            if let rest = try? review.selecting(ids.subtracting(picked)) { remaining.append(rest) }
        }
        run(batches, keeping: remaining)
    }
    func emptyReviewedTrash() {
        guard !previewing, !scanning, !executionBlocked, accessReady, let review = trashReview else { return }
        if Date().timeIntervalSince(review.created) < 295 { run([review], keeping: reviews); return }
        Task { [self] in
            if let fresh = try? await ReviewedCleaningEngine().prepareTrashReview(reviewID: trashSource ?? review.id) {
                run([fresh], keeping: reviews)
            } else {
                trashReview = nil; message = String(localized: "Esos archivos ya no están como los dejé; revísalos en la Papelera.")
                cleaningResult?.deferred += 1
            }
        }
    }
    /// The approved review that moved files to the Trash, needed to prepare the permanent removal again.
    private var trashSource: UUID?
    private func run(_ batches: [CleaningReview], keeping remaining: [CleaningReview]) {
        let total = batches.reduce(0) { $0 + $1.candidates.count }
        guard total > 0 else { return }
        let emptyingTrash = batches.contains { $0.kind == .reviewedTrash }
        stopDeepening()
        operation = .cleaning; currentDirectory = nil
        progress = 0; executionTotal = total; failed = false; stopped = false; notice = nil; scanning = true; executing = true; examined = 0
        message = String(localized: "Comprobando cada elemento antes de tocarlo…")
        task = Task { [self] in
            var combined = emptyingTrash ? cleaningResult : nil
            var followup: CleaningReview?
            var unfinished: [CleaningReview] = []
            var done = 0
            for (index, review) in batches.enumerated() {
                if Task.isCancelled || failed { unfinished.append(contentsOf: batches[index...]); break }
                // The approval is only good while the check is fresh; anything older goes back to the list.
                if Date().timeIntervalSince(review.created) >= 298 { unfinished.append(review); continue }
                let offset = done
                let worker = Task.detached(priority: .userInitiated) {
                    let engine = ReviewedCleaningEngine()
                    var outcome = try await engine.executeApproved(review, targetFreeBytes: Int64.max) { completed, _ in
                        Task { @MainActor [self] in
                            guard self.executing else { return }
                            self.examined = offset + completed
                            self.progress = Double(offset + completed) / Double(max(1, total))
                            self.message = String(localized: "Limpiando: \(offset + completed) de \(total)")
                        }
                    }
                    var next: CleaningReview?
                    if review.movesToTrash && !outcome.requiresRecovery && !Task.isCancelled {
                        do { next = try await engine.prepareTrashReview(reviewID: review.id) }
                        catch {
                            outcome.requiresRecovery = true
                            outcome.notes.append("Los archivos movidos siguen en la Papelera; no se ha podido preparar su revisión definitiva. La ejecución se bloquea hasta verificar el diario.")
                        }
                    }
                    return (outcome, next)
                }
                do {
                    let (outcome, next) = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                    if let next { followup = next; trashSource = review.id }
                    combined = Self.merge(combined, outcome)
                    if outcome.requiresRecovery { failed = true; executionBlocked = true; executionProblem = true }
                } catch {
                    failed = true
                    errorDetail = error.localizedDescription
                    message = String(localized: "La limpieza se ha parado a mitad. Lo que no he tocado sigue igual; revisa el historial antes de repetirla.")
                    executionBlocked = (error as? CleaningExecutionError) == .journalUnavailable || (error as? CleaningExecutionError) == .retainedInQuarantine
                    executionProblem = executionBlocked
                }
                done += review.candidates.count
            }
            progress = 1
            capacity = try? await Task.detached(priority: .utility) { try StorageTopologyEngine().capacity() }.value
            cleaningResult = combined
            trashReview = followup
            reviews = failed ? [] : remaining + unfinished
            picked = Set(unfinished.flatMap { $0.candidates.filter { $0.recoverability != .irreversible }.map(\.id) })
            if let combined, !failed { message = combined.deferred > 0 ? String(localized: "\(combined.deferred) elementos se han conservado. ") + (combined.notes.first ?? "") : "" }
            if !unfinished.isEmpty && !failed { notice = String(localized: "Parte de la lista no se ha tocado: revísala y vuelve a confirmar.") }
            WidgetCenter.shared.reloadAllTimelines()
            WidgetSuggestion.refresh(force: true)
            scanning = false; executing = false; task = nil
        }
    }
    private static func merge(_ previous: CleaningExecutionResult?, _ outcome: CleaningExecutionResult) -> CleaningExecutionResult {
        guard let previous else { return outcome }
        var combined = outcome
        combined.completed += previous.completed; combined.deferred += previous.deferred
        combined.notes = previous.notes + outcome.notes; combined.cleaned = previous.cleaned + outcome.cleaned
        combined.requiresRecovery = previous.requiresRecovery || outcome.requiresRecovery
        combined.measurement = RecoveryMeasurement(expectedRecoveredBytes: nil, beforeFreeBytes: previous.measurement.beforeFreeBytes, afterFreeBytes: outcome.measurement.afterFreeBytes, movedToTrashBytes: SafeArithmetic.add(previous.measurement.movedToTrashBytes, outcome.measurement.movedToTrashBytes))
        return combined
    }
    func cancel() { if scanning { stopped = true }; task?.cancel(); stopDeepening() }
    func undoTrash() {
        guard !previewing, !scanning else { return }
        operation = .restoring; currentDirectory = nil
        scanning = true; progress = 0; message = String(localized: "Restaurando archivos…"); errorDetail = nil
        task = Task {
            do {
                let count = try await ReviewedCleaningEngine().undoLastTrashReview()
                message = count > 0 ? String(localized: "\(count) archivos restaurados a Descargas.") : String(localized: "No hay nada que deshacer.")
                // Only a real undo leaves the result screen; an empty ⌘Z changes nothing.
                if count > 0 { cleaningResult = nil; trashReview = nil }
            } catch { errorDetail = error.localizedDescription; problemURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash"); message = String(localized: "No he podido devolver los archivos. Siguen en la Papelera: puedes arrastrarlos tú a Descargas.") }
            scanning = false; task = nil; refresh()
        }
    }
    func primaryAction() {
        if scanning { cancel() }
        else if needsAccess { permissions() }
        else if hasHiddenResults { showResults() }
        else if homeState == .results { requestLiberate() }
        else if homeState == .done { finishDone() }
        else { scan() }
    }
    func shutdown() {
        cancel(); changes.stop(); network.stop(); spotlight.stop()
        for observer in workspaceObservers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        workspaceObservers = []; setupStarted = false
    }
    func permissions() {
        // Apple DTS documents this destination for macOS 13 and later.
        // Opening Settings never grants access; refresh() verifies actual reads on return.
        let destinations = [
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles",
            "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"
        ]
        for destination in destinations {
            if let url = URL(string: destination), NSWorkspace.shared.open(url) {
                message = String(localized: "Activa Espacio en Acceso total al disco y vuelve a abrir la app.")
                return
            }
        }
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/System Settings.app"))
        message = String(localized: "Abre Privacidad y seguridad → Acceso total al disco y activa Espacio.")
    }
}

enum SidebarItem: Hashable {
    case overview, consumers, history
}
extension Notification.Name { static let storageAutopilotSelectSection = Notification.Name("StorageAutopilotSelectSection") }

// One screen: cleaning. The read-only views open on top of it and go back.
struct HomeView: View {
    @State private var model: AppModel
    init(model: AppModel) { _model = State(initialValue: model) }
    @AppStorage(Prefs.onboardingDone) private var onboardingDone = false
    @State private var operationStart: Date?
    @State private var lastProgressChange = Date()
    @State private var now = Date()
    @State private var selection: SidebarItem? = .overview
    @State private var consumersTab: ConsumersTab = .map
    @State private var windowSize = CGSize(width: 900, height: 620)
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private func bytes(_ value: Int64) -> String { ByteCountFormatter.string(fromByteCount: value, countStyle: .decimal) }
    // A sheet wider than its window is clipped on macOS; follow the window instead.
    private func sheetWidth(ideal: CGFloat) -> CGFloat { max(300, min(ideal, windowSize.width - 24)) }
    /// Tiempo restante estimado a partir del avance; solo cuando hay datos suficientes.
    private var remainingText: String? {
        guard model.scanning, let start = operationStart, model.progress > 0.08, model.progress < 0.98 else { return nil }
        // Si el avance lleva parado más de 20 s (fases largas sin porcentaje propio), una estimación sería engañosa.
        guard now.timeIntervalSince(lastProgressChange) < 20 else { return nil }
        let elapsed = now.timeIntervalSince(start)
        guard elapsed > 5 else { return nil }
        let seconds = elapsed * (1 - model.progress) / model.progress
        guard seconds.isFinite, seconds > 3 else { return nil }
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = seconds >= 90 ? [.minute] : [.second]
        formatter.unitsStyle = .full
        formatter.maximumUnitCount = 1
        guard let text = formatter.string(from: seconds.rounded()) else { return nil }
        return String(localized: "Quedan unos \(text)")
    }
    private func updateDock() {
        DockStatus.update(scanning: model.scanning, progress: model.progress, available: model.capacity?.available)
    }
    private var progressDetail: String {
        model.executing ? "\(model.examined.formatted()) de \(model.executionTotal.formatted()) elementos" : "\(model.examined.formatted()) elementos revisados"
    }
    @ViewBuilder private func destination(_ item: SidebarItem) -> some View {
        switch item {
        case .overview:
            EmptyView()
        case .consumers:
            ConsumersView(consumers: model.consumers, files: model.largeFiles, loading: model.loadingConsumers, current: model.consumersProgress,
                          blocked: model.needsAccess ? .access : (model.scanning && model.consumers.isEmpty && !model.loadingConsumers ? .busy : nil),
                          grantAccess: { model.permissions() }, rescan: { model.loadConsumers() }, goToCleaning: { selection = .overview; model.requestScan() }, tab: $consumersTab)
                .navigationTitle("Tu disco")
        case .history:
            HistoryView(samples: model.samples, cleanings: model.cleaningLog, growth: model.growth).navigationTitle("Historial")
        }
    }
    private var touchBarLayout: TouchBarLayout {
        let available = model.activeSheet == nil && !model.details
        let sections: [SidebarItem] = [.overview, .consumers, .history]
        var elements: [TouchBarElement] = [.segments(.init(
            id: .navigation, labels: [String(localized: "Limpieza"), String(localized: "Tu disco"), String(localized: "Historial")],
            symbols: ["sparkles", "chart.pie", "clock.arrow.circlepath"],
            selected: sections.firstIndex(of: selection ?? .overview) ?? 0, enabled: available))]
        if model.scanning {
            let operation = model.executing ? "Limpiando" : (model.message == String(localized: "Restaurando archivos…") ? "Restaurando" : "Analizando")
            let percentage = min(1, max(0, model.progress)).formatted(.percent.precision(.fractionLength(0)))
            elements += [
                .status(.init(text: model.progress > 0 ? operation + " · " + percentage : operation,
                              symbol: model.executing ? "sparkles" : "magnifyingglass",
                              progress: model.progress > 0 ? model.progress : -1,
                              accessibilityLabel: operation + ", " + progressDetail)),
                .button(.init(id: .primary, title: model.stopped ? String(localized: "Deteniendo…") : String(localized: "Detener"), symbol: "stop.fill",
                              enabled: available && !model.stopped))
            ]
            return .init(name: "operation", elements: elements)
        }
        switch selection ?? .overview {
        case .overview:
            if let capacity = model.capacity {
                elements.append(.status(.init(text: bytes(capacity.available) + " libres", symbol: "internaldrive")))
            }
            let title: String
            switch model.homeState {
            case .access: title = "Abrir Ajustes"
            case .results: title = "Liberar espacio"
            case .done: title = "Listo"
            default: title = model.hasHiddenResults ? "Ver lo encontrado" : "Buscar espacio"
            }
            elements.append(.button(.init(id: .primary, title: title,
                                         symbol: model.needsAccess ? "lock.open" : "sparkle.magnifyingglass",
                                         enabled: available && !model.checkingAccess, emphasis: .primary)))
        case .consumers:
            elements.append(.segments(.init(id: .viewMode, labels: [String(localized: "Carpetas"), String(localized: "Apps"), String(localized: "Archivos")],
                                            selected: ConsumersTab.allCases.firstIndex(of: consumersTab) ?? 0, enabled: available)))
            elements.append(.button(.init(id: .primary, title: model.loadingConsumers ? "Midiendo…" : "Actualizar", symbol: "arrow.clockwise",
                                          enabled: available && !model.loadingConsumers && !model.needsAccess)))
        case .history:
            elements.append(.status(.init(text: "\(model.cleaningLog.count) limpiezas", symbol: "clock.arrow.circlepath")))
            elements.append(.button(.init(id: .primary, title: "Actualizar", symbol: "arrow.clockwise", enabled: available)))
        }
        return .init(name: "main.\(selection ?? .overview)", elements: elements, customizable: true)
    }
    private func touchBarAction(_ id: TouchBarID, _ index: Int) {
        guard model.activeSheet == nil, !model.details else { return }
        switch id {
        case .navigation:
            let sections: [SidebarItem] = [.overview, .consumers, .history]
            if sections.indices.contains(index) { selection = sections[index] }
        case .viewMode:
            if ConsumersTab.allCases.indices.contains(index) { consumersTab = ConsumersTab.allCases[index] }
        case .primary:
            if model.scanning { if !model.stopped { model.cancel() }; return }
            guard !model.checkingAccess else { return }
            switch selection ?? .overview {
            case .overview: model.primaryAction()
            case .consumers: if !model.needsAccess && !model.loadingConsumers { model.loadConsumers() }
            case .history: model.openHistory()
            }
        default: break
        }
    }
    /// The single screen, with the two read-only places pushed on top of it.
    private var path: Binding<[SidebarItem]> {
        Binding(get: { (selection ?? .overview) == .overview ? [] : [selection ?? .overview] },
                set: { selection = $0.last ?? .overview })
    }
    var body: some View {
        NavigationStack(path: path) {
            HomeScreen(model: model, openHistory: { selection = .history }, openConsumers: { selection = .consumers }, remaining: remainingText)
                .navigationTitle("Espacio")
                .toolbar {
                    ToolbarItemGroup(placement: .primaryAction) {
                        Button { selection = .consumers } label: { Label("Tu disco", systemImage: "chart.pie") }
                            .help("Tu disco (⌘2)")
                        Button { selection = .history } label: { Label("Historial", systemImage: "clock.arrow.circlepath") }
                            .help("Historial (⌘3)")
                    }
                }
                .navigationDestination(for: SidebarItem.self) { item in destination(item) }
        }
        .frame(minWidth: 640, minHeight: 520)
        .tint(AppTheme.brand)
        .background(NativeTouchBar(layout: touchBarLayout, action: touchBarAction).frame(width: 0, height: 0))
        .background(GeometryReader { proxy in
            Color.clear.onAppear { windowSize = proxy.size }.onChange(of: proxy.size) { _, size in windowSize = size }
        })
        .onChange(of: selection) { _, item in
            switch item {
            case .consumers: if model.consumers.isEmpty && !model.loadingConsumers && !model.scanning && !model.needsAccess { model.loadConsumers() }
            case .history: model.openHistory()
            default: break
            }
        }
        // Esc goes back first; it only stops the work when the work is what is on screen.
        .onExitCommand { if (selection ?? .overview) != .overview { selection = .overview } else if model.scanning { model.cancel() } }
        .onOpenURL { url in
            // Deep links from the desktop widget.
            switch url.host {
            case "scan": selection = .overview; model.requestScan()
            case "consumers": selection = .consumers
            case "history": selection = .history
            default: selection = .overview
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .storageAutopilotSelectSection)) { note in
            if let item = note.object as? SidebarItem { selection = item }
        }
        .task {
            model.start()
            #if DEBUG
            switch UserDefaults.standard.string(forKey: "PreviewScreen") {
            case "consumers": selection = .consumers
            case "apps": consumersTab = .apps; selection = .consumers
            case "files": consumersTab = .files; selection = .consumers
            case "history": selection = .history
            case "assessment": model.showAssessment()
            default: break
            }
            #endif
            if PendingActions.scan { PendingActions.scan = false; selection = .overview; model.requestScan() }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("StorageAutopilotStartScan"))) { _ in
            PendingActions.scan = false; selection = .overview; model.requestScan()
        }
        .onChange(of: phase) { _, p in if p == .active { model.refresh(); model.loadLog() } }
        .onChange(of: model.scanning) { _, busy in if !busy { model.loadLog() } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.refresh() }
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in
            if model.scanning { now = Date() }  // solo alimenta el tiempo restante; en reposo no se redibuja la vista
            if model.needsAccess && !model.scanning { model.refresh() }
        }
        .onChange(of: model.scanning) { _, busy in
            operationStart = busy ? Date() : nil
            lastProgressChange = Date()
            updateDock()
        }
        .onChange(of: model.progress) { _, _ in lastProgressChange = Date(); updateDock() }
        .onChange(of: model.capacity?.available) { _, _ in updateDock() }
        .onChange(of: model.cleaningResult?.completed) { _, completed in
            guard completed != nil, !model.scanning else { return }
            Feedback.play(model.failed ? .warning : .success)
        }
        .onChange(of: model.failed) { _, failed in if failed { Feedback.play(.warning) } }
        .onChange(of: model.homeState) { _, state in
            if state == .results { Feedback.play(.tap) }
            announce(state)
        }
        .background(
            Color.clear.sheet(isPresented: Binding(get: { !onboardingDone }, set: { if !$0 { onboardingDone = true } })) {
                OnboardingSheet(finish: { onboardingDone = true; LowSpaceMonitor.shared.askPermission() })
            }
        )
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("StorageAutopilotUndoTrash"))) { _ in model.undoTrash() }
        .sheet(item: Binding(get: { model.activeSheet }, set: { _ in })) { sheet in
            switch sheet {
            case .assessment(let assessment):
                StorageAssessmentSheet(assessment: assessment, close: { model.closeAssessment() }, rescan: { model.rescanAssessment() })
                    .frame(width: sheetWidth(ideal: 620)).id(sheet.id)
            }
        }
        #if DEBUG
        .sheet(isPresented: $model.details) { diagnostics }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("StorageAutopilotDebugReport"))) { _ in model.details = true }
        #endif
    }
    /// VoiceOver users are told when a long wait ends; the screen changing is silent otherwise.
    private func announce(_ state: HomeState) {
        let text: String? = switch state {
        case .results: String(localized: "Análisis terminado. Hay cosas que puedes liberar.")
        case .blocked: model.message
        case .nothing: String(localized: "Análisis terminado. No hay nada que limpiar.")
        case .done: String(localized: "Limpieza terminada.")
        case .failed: model.message
        default: nil
        }
        if let text { AccessibilityNotification.Announcement(text).post() }
    }
    private var diagnostics: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack { Text("Análisis local").font(.title2); Spacer(); Button("Listo") { model.details = false } }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Capacidades verificadas").font(.headline)
                    ForEach(model.capabilities) { c in
                        HStack { Text(c.name); Spacer(); Text(c.state.rawValue).foregroundStyle(.secondary) }.font(.caption)
                    }
                    if let report = model.report {
                        Divider()
                        Text("\(report.examined) elementos · \(bytes(report.allocatedBytes)) asignados observados")
                        Text("Tamaños asignados por archivo: no equivalen a bloques APFS exclusivos. Las zonas omitidas y sensibles no se consideran vacías.").font(.caption).foregroundStyle(.secondary)
                        Text("\(report.issues.count) incidencias · \(report.candidates.count) registros retenidos")
                        let outcomes = Dictionary(grouping: ShadowEngine().simulate(report), by: \.outcome)
                        ForEach(outcomes.keys.sorted(), id: \.self) { outcome in Text("\(outcome): \(outcomes[outcome]?.count ?? 0)").font(.caption.monospaced()) }
                        Text(model.cleaningResult.map { "Cambio neto de espacio libre: \(bytes($0.measurement.actualFreedBytes)) · \($0.completed) operaciones · \($0.deferred) aplazadas" } ?? "Solo análisis; no se ha ejecutado ninguna operación.").font(.caption)
                        if let result = model.result {
                            Text("Aplicaciones: \(result.applications.count) · Volúmenes: \(result.volumes.count) · Instantáneas: \(result.snapshots.names.count)")
                            Text("Datos del sistema explicados según nuestras categorías: \(bytes(result.systemData.explainedBytes))")
                            Text("Duplicados: \(report.duplicateGroups.count) grupos · hash: \(bytes(report.hashBytes))")
                            Text("Objetivo: \(bytes(result.plan.targetFreeBytes)) · automático garantizado: \(bytes(result.plan.guaranteedRecovery))")
                            Text(model.spotlight.status)
                            Text(model.changes.snapshot().reason)
                            ForEach(result.plan.questions) { q in Text("\(q.title): \(bytes(q.logicalBytes)) · \(q.reason)").font(.caption) }
                            ForEach(report.categoryBytes.keys.sorted(by: { $0.rawValue < $1.rawValue }), id: \.self) { category in
                                Text("\(category.rawValue): \(bytes(report.categoryBytes[category] ?? 0))").font(.caption)
                            }
                            ForEach(result.growth) { g in Text("Crecimiento \(g.category.rawValue): \(bytes(g.growthBytes))").font(.caption) }
                            ForEach(Array(report.candidates.filter { $0.contentHash != nil }.prefix(10).enumerated()), id: \.offset) { _, c in
                                Text("\(c.name) · modificado: \(c.modificationDate?.formatted() ?? "desconocido") · \(c.decisionReason)").font(.caption)
                            }
                        }
                        Divider()
                        ForEach(Array(report.issues.prefix(30).enumerated()), id: \.offset) { _, issue in
                            Text("\(issue.path)\n\(issue.reason)").font(.caption).textSelection(.enabled)
                        }
                    }
                }
            }
        }.padding(24).frame(width: 640, height: 540)
            .foregroundStyle(AppTheme.ink).background(AppTheme.background).tint(AppTheme.brand)
    }
}
enum PendingActions { @MainActor static var scan = false }

/// Warns before the disk is full. Only reads free capacity; it never starts a cleaning by itself.
@MainActor final class LowSpaceMonitor: NSObject, UNUserNotificationCenterDelegate {
    static let shared = LowSpaceMonitor()
    private var timer: Timer?
    /// Umbral de «poco espacio»; se elige en Ajustes (10 GB por defecto).
    nonisolated static var threshold: Int64 { Prefs.thresholdBytes }
    private static let lastKey = "lowSpaceLastNotification"
    /// Asked once the introduction has been read, never on top of it.
    func askPermission() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }
    func start() {
        guard timer == nil, Bundle.main.bundleIdentifier != nil else { return }
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        if UserDefaults.standard.bool(forKey: Prefs.onboardingDone) { askPermission() }
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in Task { @MainActor in self?.check() } }
        check()
    }
    func check() {
        Task.detached(priority: .utility) {
            guard let capacity = try? StorageTopologyEngine().capacity() else { return }
            ActivityLog().record(available: capacity.available, total: capacity.total)
            await Self.evaluate(available: capacity.available)
        }
    }
    private static func evaluate(available: Int64) async {
        let defaults = UserDefaults.standard
        if available >= threshold + 2_000_000_000 { defaults.removeObject(forKey: lastKey); return }
        guard available < threshold else { return }
        // Again only after six hours, or once the Mac has recovered and dropped again.
        if let last = defaults.object(forKey: lastKey) as? Date, Date().timeIntervalSince(last) < 6 * 3600 { return }
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
        // Read-only estimate of what the app could offer: regenerable data only, nothing is deleted from here.
        let offered = SmartCleaningEngine().discover()
        let safe = offered.filter { $0.evidence.contains("PRESELECTED") }.reduce(Int64(0)) { $0 + ($1.allocatedSize ?? 0) }
        let total = offered.reduce(Int64(0)) { $0 + ($1.allocatedSize ?? 0) }
        func gb(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .decimal) }
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Poco espacio en tu Mac")
        var body = String(localized: "Quedan \(gb(available)) libres.")
        if safe >= 200_000_000 { body += " " + String(localized: "Puedo liberar unos \(gb(safe)) de datos que se regeneran.") + (total > safe + 200_000_000 ? " " + String(localized: "Hay hasta \(gb(total)) si revisas más.") : "") }
        else if total >= 200_000_000 { body += " " + String(localized: "Hay hasta \(gb(total)) por revisar contigo.") }
        content.body = body + " " + String(localized: "Nada se borra sin tu aprobación.")
        content.sound = .default
        try? await center.add(UNNotificationRequest(identifier: "low-space", content: content, trigger: nil))
        defaults.set(Date(), forKey: lastKey)
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        completionHandler()
        Task { @MainActor in
            PendingActions.scan = true
            NSApp.activate(ignoringOtherApps: true)
            (NSApp.windows.first { $0.title == "Espacio" })?.makeKeyAndOrderFront(nil)
            NotificationCenter.default.post(name: Notification.Name("StorageAutopilotStartScan"), object: nil)
        }
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}

struct LoginItemCommands: Commands {
    @State private var enabled = SMAppService.mainApp.status == .enabled
    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Toggle("Abrir al iniciar sesión (avisos de poco espacio)", isOn: Binding(get: { enabled }, set: { value in
                do { if value { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch {}
                enabled = SMAppService.mainApp.status == .enabled
            }))
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    // The window can be closed while the app keeps watching free space.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    /// Acciones rápidas al mantener pulsado el icono del Dock; usan el esquema storageautopilot://.
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        for (title, host, symbol) in [(String(localized: "Buscar espacio"), "scan", "sparkle.magnifyingglass"),
                                      (String(localized: "Tu disco"), "consumers", "chart.pie"),
                                      (String(localized: "Historial"), "history", "clock.arrow.circlepath")] {
            let item = NSMenuItem(title: title, action: #selector(openLink(_:)), keyEquivalent: "")
            item.target = self; item.representedObject = host
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            menu.addItem(item)
        }
        return menu
    }
    @objc private func openLink(_ sender: NSMenuItem) {
        guard let host = sender.representedObject as? String, let url = URL(string: "storageautopilot://\(host)") else { return }
        NSWorkspace.shared.open(url)
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in LowSpaceMonitor.shared.start() }
        // `-ForceAppearance dark|light` lets the two looks be checked without changing the system setting.
        switch UserDefaults.standard.string(forKey: "ForceAppearance") {
        case "dark": NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
        case "light": NSApplication.shared.appearance = NSAppearance(named: .aqua)
        default: NSApplication.shared.appearance = nil
        }
        NSTouchBar.isAutomaticCustomizeTouchBarMenuItemEnabled = true
        // Use the bundle's layered Icon Composer asset so macOS can apply its
        // native lighting and appearance. CFBundleIconFile supplies the legacy fallback.
    }
}
@main struct StorageAutopilotApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()
    @AppStorage(Prefs.menuBar) private var menuBarOn = false
    var body: some Scene {
        Window("Espacio", id: "home") {
            #if DEBUG
            switch UserDefaults.standard.string(forKey: "PreviewScreen") {
            case "settings": SettingsView()
            case "onboarding": OnboardingSheet(finish: {})
            default: HomeView(model: model)
            }
            #else
            HomeView(model: model)
            #endif
        }
            .windowToolbarStyle(.unified)
            .defaultSize(width: 760, height: 700).windowResizability(.contentMinSize)
        .commands {
            CommandGroup(before: .sidebar) {
                Button("Limpieza") { NotificationCenter.default.post(name: .storageAutopilotSelectSection, object: SidebarItem.overview) }.keyboardShortcut("1")
                Button("Tu disco") { NotificationCenter.default.post(name: .storageAutopilotSelectSection, object: SidebarItem.consumers) }.keyboardShortcut("2")
                Button("Historial") { NotificationCenter.default.post(name: .storageAutopilotSelectSection, object: SidebarItem.history) }.keyboardShortcut("3")
                Divider()
            }
            LoginItemCommands()
            CommandMenu("Disco") {
                Button("Buscar espacio") { model.requestScan() }.keyboardShortcut("r").disabled(model.scanning || model.needsAccess)
                Button("Detener") { model.cancel() }.keyboardShortcut(".").disabled(!model.scanning)
            }
            CommandGroup(replacing: .undoRedo) {
                Button("Deshacer movimiento a la Papelera") {
                    NotificationCenter.default.post(name: Notification.Name("StorageAutopilotUndoTrash"), object: nil)
                }.keyboardShortcut("z", modifiers: .command)
            }
        }
        #if DEBUG
        .commands {
            CommandGroup(after: .help) {
                Button("Diagnósticos de desarrollo") { NotificationCenter.default.post(name: Notification.Name("StorageAutopilotDebugReport"), object: nil) }.keyboardShortcut("d", modifiers: [.command, .option])
            }
        }
        #endif
        MenuBarExtra(isInserted: $menuBarOn) { MenuBarPanel(model: model) } label: { MenuBarLabel(model: model) }
            .menuBarExtraStyle(.window)
        Settings { SettingsView() }
    }
}
