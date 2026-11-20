import SwiftUI
import AppKit
import StorageCore
import UserNotifications
import ServiceManagement
import WidgetKit

enum StorageSheet: Identifiable {
    case assessment(StorageAssessment)
    case cleaning(CleaningReview)
    case cleaned(CleaningExecutionResult)
    var id: String {
        switch self {
        case .assessment(let assessment): "assessment:" + assessment.id.uuidString
        case .cleaning(let review): "cleaning:" + review.id.uuidString
        case .cleaned: "cleaned"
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
    var checkingAccess = false
    var reviews: [CleaningReview] = []
    var currentReview: CleaningReview?
    var assessment: StorageAssessment?
    var presentedAssessment: StorageAssessment?
    private var assessmentPending = false
    var activeSheet: StorageSheet? {
        if let presentedAssessment { return .assessment(presentedAssessment) }
        if let currentReview { return .cleaning(currentReview) }
        if showCleaned, let cleaningResult { return .cleaned(cleaningResult) }
        return nil
    }
    var showCleaned = false
    var showConsumers = false
    var consumers: [SpaceConsumer] = []
    var loadingConsumers = false
    private var scanWhenReady = false
    func requestScan() {
        guard !scanning else { return }
        if accessReady { scan() } else { scanWhenReady = true; refresh() }
    }
    var largeFiles: [LargeFile] = []
    var showHistory = false
    var samples: [FreeSpaceSample] = []
    var cleaningLog: [CleaningLogEntry] = []
    func openHistory() {
        showHistory = true
        Task { [weak self] in
            let (s, c) = await Task.detached(priority: .utility) { let log = ActivityLog(); return (log.samples(), log.cleanings()) }.value
            self?.samples = s; self?.cleaningLog = c
        }
    }
    var consumersProgress = ""
    private var consumersTask: Task<Void, Never>?
    func loadConsumers() {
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
    private var executionBlocked = true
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
        guard !checkingAccess else { return }
        checkingAccess = true
        Task { [weak self] in
            let snapshot = await Task.detached(priority: .utility) { AccessCapabilityEngine().snapshot() }.value
            let capacity = try? await Task.detached(priority: .utility) { try StorageTopologyEngine().capacity() }.value
            guard let self else { return }
            let accessWasReady = self.accessReady
            if accessWasReady && !snapshot.canStartCompleteAnalysis {
                self.cancel(); self.report = nil; self.result = nil
                self.reviews = []; self.currentReview = nil; self.pendingReviews = []; self.presentedAssessment = nil; self.assessment = nil; self.assessmentPending = false
                self.message = "El acceso ha cambiado. Necesito verificarlo de nuevo."
            }
            self.capabilities = snapshot.capabilities
            self.accessReady = snapshot.canStartCompleteAnalysis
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
        Task { [weak self] in
            let c = await Task.detached(priority: .utility) { ActivityLog().cleanings() }.value
            self?.cleaningLog = c
        }
    }
    func start() {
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
                self.resumeAfterWake = self.scanning && !self.executing; self.reviews = []; self.currentReview = nil; self.pendingReviews = []; self.cancel()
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
                        self.executionBlocked = true
                        self.message = "Una operación anterior quedó interrumpida. Archivo conservado en: \(recovered.stagingURL?.path ?? recovered.sourceURL.path). La ejecución está bloqueada hasta recuperarlo."
                    }
                }
            } catch { executionBlocked = true; message = "El historial de operaciones requiere revisión; la ejecución permanece bloqueada." }
        }
    }
    func scan() {
        guard !scanning, accessReady else { refresh(); return }
        progress = 0; analysisPhase = .access; currentDirectory = nil; failed = false; stopped = false
        scanning = true; assessment = nil; presentedAssessment = nil; assessmentPending = false; report = nil; result = nil; cleaningResult = nil; showCleaned = false; reviews = []; currentReview = nil; pendingReviews = []; reviewSelections = [:]; examined = 0; message = "Entendiendo tu Mac…"
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let eventID = changes.snapshot().latestEventID
        let generation = UUID(); scanGeneration = generation
        spotlight.start(home: FileManager.default.homeDirectoryForCurrentUser)
        task = Task { [self] in
            let worker = Task.detached(priority: .userInitiated) { [self] in
                let home = FileManager.default.homeDirectoryForCurrentUser
                let access = AccessCapabilityEngine().snapshot(home: home)
                guard access.canStartCompleteAnalysis else { throw IntelligenceError.completeAccessRequired }
                let current = try StorageTopologyEngine().capacity(at: home)
                // Nearly full disk: free space first. The deep analysis can follow once the Mac can breathe.
                if current.available < 10_000_000_000 {
                    Task { @MainActor [self] in
                        guard self.scanning, self.scanGeneration == generation else { return }
                        self.message = "Poco espacio: buscando lo que se puede liberar ya…"; self.analysisPhase = .planning; self.progress = 0.2
                    }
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
                    return (Optional<IntelligenceResult>.none, targeted.report, reviews, current, access)
                }
                let analysis = try await StorageIntelligenceEngine().analyze(runningBundleIDs: running, deep: true) { progress in
                    Task { @MainActor [self] in
                        guard self.scanning, self.scanGeneration == generation else { return }
                        self.message = progress.phase.rawValue
                        self.analysisPhase = progress.phase
                        if let directory = progress.currentDirectory { self.currentDirectory = directory }
                        else if progress.phase != .filesystem { self.currentDirectory = nil }
                        self.progress = max(self.progress, progress.overallFraction)
                        if let n = progress.examined { self.examined = n }
                    }
                }
                Task { @MainActor [self] in
                    guard self.scanning, self.scanGeneration == generation else { return }
                    self.message = "Buscando datos que se regeneran solos…"; self.analysisPhase = .planning
                }
                // Regenerable data first: it frees space immediately without touching personal files.
                let smart = SmartCleaningEngine().review { directory in
                    Task { @MainActor [self] in
                        guard self.scanning, self.scanGeneration == generation else { return }
                        self.currentDirectory = directory
                    }
                }
                try Task.checkCancellation()
                let coversNpm = smart?.candidates.contains { $0.url.lastPathComponent == "_cacache" } == true
                let reviews = [smart].compactMap { $0 } + ReviewedCleaningEngine().discoverReviews(analysis.report).filter { !(coversNpm && $0.kind == .npmCache) }
                try Task.checkCancellation()
                return (Optional(analysis), analysis.report, reviews, analysis.capacityAfter, analysis.access)
            }
            do {
                let (analysis, observed, proposed, measured, access) = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                result = analysis; report = observed; capacity = measured
                assessment = analysis?.assessment; assessmentPending = assessment != nil
                capabilities = access.capabilities
                if analysis != nil && observed.isComplete { changes.markScanCompleted(startedEventID: eventID) }
                else { changes.invalidate(reason: "Análisis dirigido; no acredita un análisis completo del disco.") }
                // Always offer verified cleaning: the user asked for space, not for a target.
                reviews = executionBlocked ? [] : proposed
                message = reviews.isEmpty ? "Análisis terminado. No hay acciones suficientemente verificadas para ejecutar ahora." : "He preparado \(reviews.count) decisiones agrupadas."
                if observed.truncated {
                    message = "Análisis parcial: " + (observed.truncationReason ?? .other).explanation + ". " + (reviews.isEmpty ? "Puedes repetirlo cuando el Mac tenga recursos disponibles." : "He preparado \(reviews.count) decisiones verificadas con lo analizado.")
                }
            } catch is CancellationError { stopped = true; message = "Análisis detenido. Tus archivos se han conservado." }
            catch { failed = true; message = "No puedo completar el análisis con seguridad. Tus archivos se han conservado."; refresh() }
            spotlight.stop(); scanning = false; task = nil
            presentNextReview()
        }
    }
    /// Decisiones aplazadas con «Revisar más tarde», con su selección guardada.
    var pendingReviews: [CleaningReview] = []
    var reviewSelections: [UUID: Set<UUID>] = [:]
    func deferCurrentReview(selection: Set<UUID>) {
        guard let review = currentReview else { return }
        reviewSelections[review.id] = selection
        pendingReviews.append(review)
        currentReview = nil
        presentNextReview()
    }
    func reopenPendingReview() {
        guard !scanning, currentReview == nil, presentedAssessment == nil, !pendingReviews.isEmpty else { return }
        // Una revisión se valida contra el estado del disco durante 5 minutos; pasado ese tiempo hay que analizar de nuevo.
        if Date().timeIntervalSince(pendingReviews[0].created) >= 300 {
            pendingReviews = []; reviewSelections = [:]
            message = String(localized: "Las decisiones aplazadas han caducado para garantizar que siguen siendo válidas. Analiza de nuevo.")
            return
        }
        currentReview = pendingReviews.removeFirst()
    }
    func presentNextReview() {
        guard !scanning, accessReady, currentReview == nil, presentedAssessment == nil else { return }
        // Cleaning comes first; the read-only assessment follows once the decisions are made.
        if !executionBlocked, !reviews.isEmpty { currentReview = reviews.removeFirst(); return }
        if assessmentPending, let assessment {
            assessmentPending = false; presentedAssessment = assessment
        }
    }
    func closeAssessment() { presentedAssessment = nil; presentNextReview() }
    func rescanAssessment() { presentedAssessment = nil; reviews = []; currentReview = nil; scan() }
    func keepCurrentReview() { currentReview = nil; presentNextReview() }
    func approveCurrentReview(selectedIDs: Set<UUID>) {
        guard let original = currentReview, !scanning, !executionBlocked, accessReady else { return }
        if Date().timeIntervalSince(original.created) >= 300 {
            currentReview = nil; reviews = []; scan(); return
        }
        guard let review = try? original.selecting(selectedIDs) else { return }
        currentReview = nil; progress = 0; executionTotal = review.candidates.count; failed = false; stopped = false; scanning = true; executing = true; examined = 0; message = "Revalidando y optimizando…"
        // The user approved this exact batch; complete it instead of stopping at the plan target.
        let target = Int64.max
        task = Task { [self] in
            let worker = Task.detached(priority: .userInitiated) {
                let engine = ReviewedCleaningEngine()
                var outcome = try await engine.executeApproved(review, targetFreeBytes: target) { completed, total in
                    Task { @MainActor [self] in
                        guard self.executing else { return }
                        self.progress = Double(completed) / Double(max(1, total)); self.executionTotal = total
                        self.examined = completed; self.message = "Optimizando: \(completed) de \(total) elementos"
                    }
                }
                var followup: CleaningReview?
                if review.movesToTrash && !outcome.requiresRecovery && !Task.isCancelled {
                    do { followup = try await engine.prepareTrashReview(reviewID: review.id) }
                    catch {
                        outcome.requiresRecovery = true
                        outcome.notes.append("Los archivos movidos siguen en la Papelera; no se ha podido preparar su revisión definitiva. La ejecución se bloquea hasta verificar el diario.")
                    }
                }
                return (outcome, followup)
            }
            do {
                let (outcome, followup) = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                if let followup { reviews.insert(followup, at: 0) }
                if let previous = cleaningResult {
                    var combined = outcome
                    combined.completed += previous.completed; combined.deferred += previous.deferred
                    combined.notes = previous.notes + outcome.notes; combined.cleaned = previous.cleaned + outcome.cleaned
                    combined.requiresRecovery = previous.requiresRecovery || outcome.requiresRecovery
                    combined.measurement = RecoveryMeasurement(expectedRecoveredBytes: nil, beforeFreeBytes: previous.measurement.beforeFreeBytes, afterFreeBytes: outcome.measurement.afterFreeBytes, movedToTrashBytes: SafeArithmetic.add(previous.measurement.movedToTrashBytes, outcome.measurement.movedToTrashBytes))
                    cleaningResult = combined
                } else { cleaningResult = outcome }
                progress = 1
                if outcome.requiresRecovery { failed = true; executionBlocked = true; reviews = [] }
                message = "\(outcome.completed) operaciones completadas · \(outcome.deferred) aplazadas."
                if !outcome.notes.isEmpty { message += " " + outcome.notes.joined(separator: " ") }
                if Task.isCancelled { reviews = [] }
            } catch {
                failed = true; reviews = []; message = "La ejecución se ha detenido. Comprueba el diario antes de volver a intentarlo: \(error.localizedDescription)"
                executionBlocked = (error as? CleaningExecutionError) == .journalUnavailable || (error as? CleaningExecutionError) == .retainedInQuarantine
            }
            capacity = try? await Task.detached(priority: .utility) { try StorageTopologyEngine().capacity() }.value
            WidgetCenter.shared.reloadAllTimelines()
            WidgetSuggestion.refresh(force: true)
            scanning = false; executing = false; task = nil
            presentNextReview()
        }
    }
    func cancel() { if scanning { stopped = true }; task?.cancel(); spotlight.stop() }
    func undoTrash() {
        guard !scanning, currentReview == nil else { return }
        scanning = true; progress = 0; message = "Restaurando archivos…"
        task = Task {
            do {
                let count = try await ReviewedCleaningEngine().undoLastTrashReview()
                message = count > 0 ? "\(count) archivos restaurados a Descargas." : "No hay un lote recuperable registrado."
            } catch { message = "No se ha sobrescrito ningún archivo. No puedo completar la recuperación: \(error.localizedDescription)" }
            cleaningResult = nil; scanning = false; task = nil; refresh()
        }
    }
    func primaryAction() {
        if scanning { cancel() }
        else if needsAccess { permissions() }
        else if let assessment { presentedAssessment = assessment }
        else if report != nil { scan() }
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
                message = "Activa Espacio en Acceso total al disco y vuelve a abrir la app."
                return
            }
        }
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/System Settings.app"))
        message = "Abre Privacidad y seguridad → Acceso total al disco y activa Espacio."
    }
}

enum SidebarItem: Hashable {
    case overview, consumers, history
}
extension Notification.Name { static let storageAutopilotSelectSection = Notification.Name("StorageAutopilotSelectSection") }

// Native macOS layout: source-list sidebar, grouped forms and standard controls.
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
    private var complete: Bool { model.report != nil && !model.scanning && model.currentReview == nil && model.presentedAssessment == nil }
    private var headline: String {
        if model.scanning { return model.executing ? String(localized: "Limpiando") : String(localized: "Analizando tu Mac") }
        if model.needsAccess { return String(localized: "Se necesita Acceso total al disco") }
        if model.failed { return String(localized: "Proceso interrumpido") }
        if model.stopped { return String(localized: "Proceso detenido") }
        if complete {
            if let cleaning = model.cleaningResult {
                let freed = bytes(cleaning.measurement.actualFreedBytes)
                return cleaning.measurement.actualFreedBytes > 0 ? String(localized: "Tu Mac respira: \(freed) de espacio libre ganado") : String(localized: "\(freed) de espacio libre ganado")
            }
            return String(localized: "Análisis terminado")
        }
        return String(localized: "Listo cuando quieras")
    }
    private var actionTitle: String {
        if model.scanning { return String(localized: "Detener") }
        if model.needsAccess { return String(localized: "Abrir Ajustes…") }
        if model.failed { return String(localized: "Reintentar") }
        if model.stopped { return String(localized: "Continuar") }
        if complete { return model.assessment != nil ? String(localized: "Ver análisis…") : String(localized: "Analizar de nuevo") }
        return String(localized: "Analizar y limpiar")
    }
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
    private var subtitle: String {
        if model.scanning {
            if !model.executing, let directory = model.currentDirectory { return ScanLocationName.name(for: directory) }
            return model.message
        }
        if model.needsAccess { return model.message.isEmpty ? "Activa Espacio en Ajustes del Sistema › Privacidad y seguridad › Acceso total al disco." : model.message }
        if model.failed || model.stopped { return model.message }
        if complete {
            if let cleaning = model.cleaningResult, cleaning.completed == 0, cleaning.deferred == 0, let note = cleaning.notes.first { return note }
            if let cleaning = model.cleaningResult, cleaning.deferred > 0 {
                return "\(cleaning.deferred) elementos aplazados. " + (cleaning.notes.first ?? "Se han conservado por seguridad.")
            }
            if let cleaning = model.cleaningResult, cleaning.measurement.movedToTrashBytes > 0 {
                return "\(bytes(cleaning.measurement.movedToTrashBytes)) en la Papelera."
            }
            return model.report?.truncated == true ? "Análisis parcial: " + (model.report?.truncationReason ?? .other).explanation + "." : model.message
        }
        return model.message.isEmpty ? String(localized: "Busca datos que se regeneran solos y archivos que puedes revisar.") : model.message
    }
    private var progressDetail: String {
        model.executing ? "\(model.examined.formatted()) de \(model.executionTotal.formatted()) elementos" : "\(model.examined.formatted()) elementos revisados"
    }
    private var symbol: (name: String, color: Color) {
        if model.needsAccess { return ("lock.fill", .orange) }
        if model.failed { return ("exclamationmark.triangle.fill", .orange) }
        if model.stopped { return ("pause.fill", .gray) }
        if model.executing { return ("sparkles", .accentColor) }
        if complete { return ("checkmark", .green) }
        if !model.scanning { return ("sparkles", .accentColor) }
        switch model.analysisPhase {
        case .access: return ("lock.shield", .accentColor)
        case .topology: return ("internaldrive", .accentColor)
        case .applications: return ("app.dashed", .accentColor)
        case .filesystem: return ("folder", .accentColor)
        case .duplicates: return ("doc.on.doc", .accentColor)
        case .cloud: return ("icloud", .accentColor)
        case .history: return ("chart.line.uptrend.xyaxis", .accentColor)
        case .planning: return ("list.bullet.clipboard", .accentColor)
        case .validation: return ("checkmark.shield", .accentColor)
        case .finished: return ("checkmark", .green)
        }
    }
    private var status: String {
        if model.scanning { return model.executing ? String(localized: "Limpiando…") : String(localized: "Analizando…") }
        if model.needsAccess { return String(localized: "Sin acceso") }
        if model.failed { return String(localized: "Interrumpido") }
        if model.stopped { return String(localized: "En pausa") }
        return complete ? String(localized: "Completado") : String(localized: "Listo")
    }
    private var cleaningCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 16) {
                ZStack {
                    Circle().fill(symbol.color.gradient)
                        .shadow(color: symbol.color.opacity(0.4), radius: 8, y: 3)
                    Image(systemName: symbol.name).font(.system(size: 24, weight: .semibold)).foregroundStyle(.white)
                        .contentTransition(.symbolEffect(.replace))
                        .symbolEffect(.pulse, isActive: model.scanning && !reduceMotion)
                        .symbolEffect(.bounce, value: complete)
                }.frame(width: 56, height: 56)
                .overlay { SparkleBurst(trigger: complete && model.cleaningResult != nil) }
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(headline).font(.title2.weight(.semibold))
                        .contentTransition(.numericText())
                    Text(subtitle).font(.callout).foregroundStyle(.secondary).lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .transaction { $0.animation = nil }
                }
                Spacer(minLength: 12)
                if model.scanning {
                    Button(actionTitle) { model.primaryAction() }
                        .secondaryButton()
                        .buttonBorderShape(.capsule).controlSize(.large).keyboardShortcut(.cancelAction)
                        .hoverLift(1.04)
                        .help("Detener el proceso conservando los archivos pendientes")
                } else {
                    Button(actionTitle) { model.primaryAction() }
                        .prominentButton().buttonBorderShape(.capsule).controlSize(.large)
                        .keyboardShortcut(.defaultAction).disabled(model.checkingAccess)
                        .hoverLift(1.04, glow: symbol.color)
                        .help("Analizar el disco y revisar las acciones de limpieza")
                }
            }
            if model.scanning {
                VStack(alignment: .leading, spacing: 6) {
                    if model.progress > 0 { ProgressView(value: min(1, model.progress)).tint(symbol.color).animation(.smooth, value: model.progress)
                        .accessibilityLabel(Text(model.executing ? "Limpiando" : "Analizando tu Mac"))
                        .accessibilityValue(Text(min(1, model.progress).formatted(.percent.precision(.fractionLength(0))))) }
                    else { ProgressView().progressViewStyle(.linear).tint(symbol.color) }
                    HStack {
                        Text(progressDetail)
                        if let remainingText { Text("· " + remainingText) }
                        Spacer()
                        if model.progress > 0 { Text(min(1, model.progress).formatted(.percent.precision(.fractionLength(0)))) }
                    }.font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
            }
        }
        .padding(20)
        .widget(tint: symbol.color)
    }
    private var overview: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                StorageMeter(available: model.capacity?.available, total: model.capacity?.total).appear(0)
                cleaningCard.appear(0.08)
                if !model.pendingReviews.isEmpty && !model.scanning {
                    ShortcutTile(symbol: "tray.full.fill", color: .teal, title: String(localized: "Decisiones pendientes"),
                                 subtitle: String(localized: "\(model.pendingReviews.count) por revisar; tu selección se ha guardado")) { model.reopenPendingReview() }
                }
                Text("Herramientas").font(.title3.weight(.semibold)).padding(.top, 8).appear(0.14)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 14)], spacing: 14) {
                    ShortcutTile(symbol: "chart.pie.fill", color: .purple, title: "Lo que más ocupa", subtitle: "Carpetas, apps y archivos grandes") { selection = .consumers }.appear(0.18)
                    ShortcutTile(symbol: "clock.arrow.circlepath", color: .orange, title: "Historial", subtitle: "Evolución del espacio libre y limpiezas") { selection = .history }.appear(0.24)
                    if model.cleaningResult != nil && !model.scanning {
                        ShortcutTile(symbol: "checkmark.seal.fill", color: .green, title: "Qué se ha limpiado", subtitle: "Detalle de la última limpieza") { model.showCleaned = true }
                    }
                }
                if !model.cleaningLog.isEmpty {
                    Text("Actividad").font(.title3.weight(.semibold)).padding(.top, 6)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 14)], spacing: 14) {
                        StatTile(title: "Espacio recuperado", value: bytes(model.cleaningLog.reduce(0) { $0 + max(0, $1.measuredBytes) }),
                                 note: model.cleaningLog.count == 1 ? String(localized: "en 1 limpieza") : String(localized: "en \(model.cleaningLog.count) limpiezas"), color: .green, symbol: "arrow.down.circle.fill")
                        if let last = model.cleaningLog.last {
                            StatTile(title: "Última limpieza", value: "+" + bytes(last.measuredBytes),
                                     note: last.date.formatted(.relative(presentation: .named)), color: .accentColor, symbol: "clock.arrow.circlepath")
                        }
                    }
                }
                Label("Nada se elimina sin tu aprobación. Primero se revisan los datos que las apps regeneran solas.", systemImage: "lock.shield")
                    .font(.footnote).foregroundStyle(.secondary).padding(.top, 4)
            }
            .padding(24).frame(maxWidth: 820).frame(maxWidth: .infinity)
        }
        .background(AmbientBackdrop(tint: model.capacity.map { $0.available < LowSpaceMonitor.threshold ? .orange : .accentColor } ?? .gray))
        .animation(reduceMotion ? nil : AppTheme.transition, value: model.scanning)
        .animation(reduceMotion ? nil : AppTheme.transition, value: model.cleaningResult != nil)
    }
    @ViewBuilder private var detailView: some View {
        switch selection ?? .overview {
        case .overview:
            overview.navigationTitle("Limpieza")
        case .consumers:
            ConsumersView(consumers: model.consumers, files: model.largeFiles, loading: model.loadingConsumers, current: model.consumersProgress,
                          blocked: model.needsAccess ? .access : (model.scanning && model.consumers.isEmpty && !model.loadingConsumers ? .busy : nil),
                          grantAccess: { model.permissions() }, rescan: { model.loadConsumers() }, tab: $consumersTab)
                .navigationTitle("Lo que más ocupa")
        case .history:
            HistoryView(samples: model.samples, cleanings: model.cleaningLog).navigationTitle("Historial")
        }
    }
    private var touchBarLayout: TouchBarLayout {
        let available = model.activeSheet == nil && !model.details
        let sections: [SidebarItem] = [.overview, .consumers, .history]
        var elements: [TouchBarElement] = [.segments(.init(
            id: .navigation, labels: [String(localized: "Limpieza"), String(localized: "Lo que más ocupa"), String(localized: "Historial")],
            symbols: ["sparkles", "chart.pie", "clock.arrow.circlepath"],
            selected: sections.firstIndex(of: selection ?? .overview) ?? 0, enabled: available))]
        if model.scanning {
            let operation = model.executing ? "Limpiando" : (model.message.hasPrefix("Restaurando") ? "Restaurando" : "Analizando")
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
            let title = model.needsAccess ? "Abrir Ajustes" : (model.assessment != nil ? "Ver análisis" : (model.stopped ? "Continuar" : "Analizar"))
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
    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section("Espacio") {
                    Label { Text("Limpieza") } icon: { SettingsIcon(symbol: "sparkles", color: .blue) }.tag(SidebarItem.overview)
                    Label { Text("Lo que más ocupa") } icon: { SettingsIcon(symbol: "chart.pie.fill", color: .purple) }.tag(SidebarItem.consumers)
                    Label { Text("Historial") } icon: { SettingsIcon(symbol: "clock.arrow.circlepath", color: .orange) }.tag(SidebarItem.history)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { SidebarStorageFooter(available: model.capacity?.available, total: model.capacity?.total) }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 280)
        } detail: {
            detailView.id(selection ?? .overview)
                .transition(.opacity.combined(with: .offset(y: 10)))
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.28), value: selection)
                .navigationSubtitle(status)
        }
        .frame(minWidth: 680, minHeight: 480)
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
        .onExitCommand { if model.scanning { model.cancel() } }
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
            if PendingActions.scan { PendingActions.scan = false; selection = .overview; model.requestScan() }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("StorageAutopilotStartScan"))) { _ in
            PendingActions.scan = false; selection = .overview; model.requestScan()
        }
        .onDisappear { model.shutdown() }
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
        .onChange(of: model.currentReview?.id) { _, id in if id != nil { Feedback.play(.tap) } }
        .background(
            Color.clear.sheet(isPresented: Binding(get: { !onboardingDone }, set: { if !$0 { onboardingDone = true } })) {
                OnboardingSheet(openSettings: { model.permissions() }, finish: { onboardingDone = true })
            }
        )
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("StorageAutopilotUndoTrash"))) { _ in model.undoTrash() }
        .sheet(item: Binding(get: { model.activeSheet }, set: { _ in })) { sheet in
            switch sheet {
            case .cleaning(let review):
                CleaningReviewSheet(review: review, initialSelection: model.reviewSelections[review.id], keep: { model.keepCurrentReview() },
                                    later: { model.deferCurrentReview(selection: $0) }, approve: { model.approveCurrentReview(selectedIDs: $0) })
                    .frame(width: sheetWidth(ideal: 600)).id(sheet.id)
            case .cleaned(let result):
                CleanedSummarySheet(result: result, close: { model.showCleaned = false })
                    .frame(width: sheetWidth(ideal: 600)).id(sheet.id)
            case .assessment(let assessment):
                StorageAssessmentSheet(assessment: assessment, close: { model.closeAssessment() }, rescan: { model.rescanAssessment() })
                    .frame(width: sheetWidth(ideal: 660)).id(sheet.id)
            }
        }
        #if DEBUG
        .sheet(isPresented: $model.details) { diagnostics }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("StorageAutopilotDebugReport"))) { _ in model.details = true }
        #endif
    }
    private var diagnostics: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack { Text("Análisis local").font(.title2); Spacer(); Button("Listo") { model.details = false }.hoverLift(1.05) }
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
            .foregroundStyle(AppTheme.ink).background(AppTheme.background).tint(AppTheme.control)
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
    func start() {
        guard timer == nil, Bundle.main.bundleIdentifier != nil else { return }
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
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
        content.title = "Poco espacio en tu Mac"
        var body = "Quedan \(gb(available)) libres."
        if safe >= 200_000_000 { body += " Puedo liberar unos \(gb(safe)) de datos que se regeneran" + (total > safe + 200_000_000 ? " (hasta \(gb(total)) si revisas más)." : ".") }
        else if total >= 200_000_000 { body += " Hay hasta \(gb(total)) por revisar contigo." }
        content.body = body + " Nada se borra sin tu aprobación."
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
        for (title, host, symbol) in [(String(localized: "Analizar y limpiar"), "scan", "sparkle.magnifyingglass"),
                                      (String(localized: "Lo que más ocupa"), "consumers", "chart.pie"),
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
        NSApplication.shared.appearance = nil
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
        Window("Espacio", id: "home") { HomeView(model: model) }
            .windowToolbarStyle(.unified)
            .defaultSize(width: 900, height: 620).windowResizability(.contentMinSize)
        .commands {
            SidebarCommands()
            CommandGroup(before: .sidebar) {
                Button("Limpieza") { NotificationCenter.default.post(name: .storageAutopilotSelectSection, object: SidebarItem.overview) }.keyboardShortcut("1")
                Button("Lo que más ocupa") { NotificationCenter.default.post(name: .storageAutopilotSelectSection, object: SidebarItem.consumers) }.keyboardShortcut("2")
                Button("Historial") { NotificationCenter.default.post(name: .storageAutopilotSelectSection, object: SidebarItem.history) }.keyboardShortcut("3")
                Divider()
            }
            LoginItemCommands()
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
        MenuBarExtra(isInserted: $menuBarOn) { MenuBarContent(model: model) } label: { MenuBarLabel(model: model) }
        Settings { SettingsView() }
    }
}
