import SwiftUI
import AppKit
import StorageCore

/// The Cleaning screen is one window that changes with the state of the work: no chain of sheets.
enum HomeState: Equatable { case access, working, done, results, failed, stopped, blocked, nothing, idle }

/// What the running task is doing; each one is told with its own words.
enum Operation { case analyzing, checking, cleaning, restoring }

/// How much care an item needs before removing it. This is what the results are grouped by.
enum RiskGroup: Int, CaseIterable, Identifiable {
    case regenerates, decide, personal, lost
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .regenerates: String(localized: "Seguro: se vuelve a crear solo")
        case .decide: String(localized: "Cuesta recuperarlo")
        case .personal: String(localized: "Tus descargas")
        case .lost: String(localized: "Se pierde para siempre")
        }
    }
    var note: String {
        switch self {
        case .regenerates: String(localized: "Las apps lo vuelven a crear cuando lo necesitan.")
        case .decide: String(localized: "Habrá que volver a descargarlo o generarlo.")
        case .personal: String(localized: "Van a la Papelera y puedes deshacerlo. No liberan espacio hasta vaciarla.")
        case .lost: String(localized: "No se puede deshacer. Revisa cada elemento antes de marcarlo.")
        }
    }
    var color: Color {
        switch self {
        case .regenerates: AppTheme.mint
        case .decide: AppTheme.amber
        case .personal: AppTheme.brand
        case .lost: AppTheme.destructive
        }
    }
}

struct ResultItem: Identifiable {
    let candidate: StorageCandidate
    let kind: ReviewedCleaningKind
    var id: UUID { candidate.id }
    var bytes: Int64 { max(0, candidate.allocatedSize ?? 0) }
    var irreversible: Bool { candidate.recoverability == .irreversible }
    /// The Trash, and simulators that hold apps and data: nothing brings their contents back.
    var lostForever: Bool { irreversible || candidate.ruleIdentifier == RegenerableRule.simulatorWithData.rawValue }
    var group: RiskGroup {
        if lostForever { return .lost }
        if kind == .installers || kind == .downloads { return .personal }
        return AppModel.preselects(candidate, kind: kind) ? .regenerates : .decide
    }
    var title: String { kind == .regenerable ? L(candidate.subcategory ?? candidate.name) : candidate.name }
    /// One short line: the consequence of removing it.
    var summary: String {
        switch kind {
        case .regenerable: L(candidate.decisionReason)
        case .npmCache: String(localized: "Paquete descargado; npm lo vuelve a bajar si hace falta.")
        case .compilerObjects: String(localized: "Objeto de compilación antiguo de Xcode.")
        case .installers: String(localized: "Instalador en Descargas.")
        case .downloads:
            candidate.modificationDate.map { String(localized: "En Descargas · modificado \($0.formatted(.relative(presentation: .named)))") } ?? String(localized: "En Descargas")
        case .reviewedTrash: String(localized: "Ya está en la Papelera.")
        }
    }
    var symbol: String {
        switch kind {
        case .installers: "shippingbox"
        case .downloads: "arrow.down.doc"
        case .compilerObjects: "hammer"
        case .npmCache: "shippingbox"
        case .reviewedTrash: "trash"
        case .regenerable:
            switch candidate.ruleIdentifier.flatMap(RegenerableRule.init(rawValue:)) {
            case .trash: "trash"
            case .simulatorWithData, .unavailableSimulator: "iphone"
            case .derivedData, .deviceSupport, .developerCache: "hammer"
            default: "internaldrive"
            }
        }
    }
}

func fileBytes(_ value: Int64) -> String { ByteCountFormatter.string(fromByteCount: value, countStyle: .decimal) }
/// Targets are advice, not measurements: no false precision.
func roundedGB(_ value: Int64) -> String { "\(max(1, Int((Double(value) / 1e9).rounded()))) GB" }

// MARK: - Disk status

/// Disk status shared by the screens: fill, colour and verdict in words.
struct DiskStatus {
    let available: Int64?
    let total: Int64?
    var freeFraction: Double { min(1, max(0, Double(available ?? 0) / Double(max(1, total ?? 1)))) }
    var usedFraction: Double { total == nil ? 0 : 1 - freeFraction }
    var low: Bool { (available ?? Int64.max) < LowSpaceMonitor.threshold }
    var tight: Bool { total != nil && freeFraction < 0.15 }
    var color: Color { total == nil ? AppTheme.secondary : (low ? AppTheme.destructive : (tight ? AppTheme.amber : AppTheme.mint)) }
    var verdict: (text: String, symbol: String) {
        if total == nil { return (String(localized: "Consultando el disco…"), "hourglass") }
        if low { return (String(localized: "Queda poco espacio"), "exclamationmark.triangle.fill") }
        if tight { return (String(localized: "Vas justo de espacio"), "exclamationmark.circle.fill") }
        return (String(localized: "Vas bien de espacio"), "checkmark.circle.fill")
    }
    /// Bytes to free to get back to a comfortable 15 %.
    var wanted: Int64? {
        guard let available, let total, tight || low else { return nil }
        let missing = Int64(Double(total) * 0.15) - available
        return missing > 0 ? missing : nil
    }
    func wanted(afterFreeing bytes: Int64) -> Int64? {
        guard let missing = wanted, missing > bytes else { return nil }
        return missing - bytes
    }
}

// MARK: - Screen

struct HomeScreen: View {
    let model: AppModel
    let openHistory: () -> Void
    let openConsumers: () -> Void
    let remaining: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            switch model.homeState {
            case .results: ResultsView(model: model)
            case .done: DoneView(model: model, openHistory: openHistory)
            case .idle: idle
            case .access: access
            case .working: working
            case .failed, .stopped, .blocked, .nothing: state
            }
        }
        .animation(reduceMotion ? nil : AppTheme.transition, value: model.homeState)
    }

    private var disk: DiskStatus { DiskStatus(available: model.capacity?.available, total: model.capacity?.total) }

    // MARK: Idle

    private var idle: some View {
        Screen(spacing: 32) {
            VStack(spacing: 10) {
                StatusChip(text: disk.verdict.text, symbol: disk.verdict.symbol, color: disk.color)
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Figure(text: model.capacity.map { fileBytes($0.available) } ?? "—", size: 60)
                    if let capacity = model.capacity {
                        Text("libres de \(fileBytes(capacity.total))").font(.title3).foregroundStyle(AppTheme.secondary)
                    }
                }
                Text(idleAdvice).font(.body).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            if let capacity = model.capacity {
                DiskMeter(used: disk.usedFraction, height: 28, legend: [
                    (String(localized: "Ocupado \(fileBytes(max(0, capacity.total - capacity.available)))"), AppTheme.used, false),
                    (String(localized: "Libre \(fileBytes(capacity.available))"), AppTheme.brand, true)])
            }
            tiles
            ProblemDetail(model: model)
        } footer: {
            if model.hasHiddenResults {
                ActionBar(note: String(localized: "Tengo tu última búsqueda guardada.")) {
                    Button("Buscar otra vez") { model.scan() }.buttonStyle(.secondaryPill)
                    Button("Ver lo encontrado") { model.showResults() }.buttonStyle(.pill(.primary, minWidth: 180)).keyboardShortcut(.defaultAction)
                }
            } else {
                ActionBar(note: String(localized: "Primero miro. No se borra nada sin tu permiso.")) {
                    Button("Buscar espacio") { model.scan() }.buttonStyle(.pill(.primary, minWidth: 180))
                        .keyboardShortcut(.defaultAction).disabled(model.checkingAccess)
                }
            }
        }
    }

    private var idleAdvice: String {
        if !model.message.isEmpty { return model.message }
        if let wanted = disk.wanted { return String(localized: "Para ir holgado te faltan unos \(roundedGB(wanted)).") }
        return String(localized: "Puedes revisar cuando quieras qué se puede quitar.")
    }

    private var tiles: some View {
        HStack(alignment: .top, spacing: 12) {
            if let last = model.cleaningLog.last {
                tile(String(localized: "Última limpieza"), last.measuredBytes > 0 ? fileBytes(last.measuredBytes) : "—",
                     last.date.formatted(.relative(presentation: .named)), action: openHistory)
            }
            if let growth = model.growth.first {
                tile(String(localized: "Ha crecido en \(max(1, Int(growth.days.rounded()))) días"), "+" + fileBytes(growth.growthBytes),
                     L(growth.category.rawValue), action: openHistory)
            }
            if let biggest = model.consumers.first {
                tile(String(localized: "Lo que más ocupa"), fileBytes(biggest.bytes), biggest.title, action: openConsumers)
            } else {
                tile(String(localized: "Lo que más ocupa"), String(localized: "Ver"), String(localized: "Carpetas, apps y archivos"), action: openConsumers)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func tile(_ head: String, _ value: String, _ sub: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(head).font(.caption.weight(.semibold)).foregroundStyle(AppTheme.secondary).lineLimit(1)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(AppTheme.secondary).accessibilityHidden(true)
                }
                Text(value).font(.system(size: 22, weight: .bold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                Text(sub).font(.caption).foregroundStyle(AppTheme.secondary).lineLimit(1).truncationMode(.middle)
            }
            .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .card()
    }

    // MARK: Access

    private var access: some View {
        Screen(spacing: 24) {
            VStack(spacing: 8) {
                Text("Dame permiso para mirar tu disco").font(.title.weight(.bold)).multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text("Sin él no veo casi nada de lo que ocupa. Mirar no borra.").foregroundStyle(AppTheme.secondary).multilineTextAlignment(.center)
            }
            VStack(alignment: .leading, spacing: 16) {
                step(1, String(localized: "Abre Ajustes"), String(localized: "El botón te lleva a «Acceso total al disco»."))
                step(2, String(localized: "Activa Espacio"), String(localized: "Si macOS pide salir y volver a abrir, acepta."))
                step(3, String(localized: "Vuelve aquí"), String(localized: "Me doy cuenta solo."))
            }
            .padding(20).frame(maxWidth: 440, alignment: .leading).card()
            if !model.message.isEmpty { Text(model.message).font(.callout).foregroundStyle(AppTheme.secondary).multilineTextAlignment(.center) }
        } footer: {
            ActionBar(note: String(localized: "Nada sale de tu Mac.")) {
                Button("Abrir Ajustes…") { model.permissions() }.buttonStyle(.pill(.primary, minWidth: 180)).keyboardShortcut(.defaultAction)
            }
        }
    }

    private func step(_ number: Int, _ title: String, _ text: String) -> some View {
        HStack(spacing: 14) {
            Text("\(number)").font(.system(size: 14, weight: .bold, design: .rounded)).foregroundStyle(AppTheme.brand)
                .frame(width: 28, height: 28).background(AppTheme.brand.opacity(0.14), in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.body.weight(.semibold))
                Text(text).font(.callout).foregroundStyle(AppTheme.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Working

    private var working: some View {
        Screen(spacing: 28) {
            VStack(spacing: 6) {
                switch model.operation {
                case .analyzing:
                    Text("Buscando espacio…").font(.title.weight(.bold))
                    Text("Suele tardar menos de un minuto.").foregroundStyle(AppTheme.secondary)
                case .checking: Text("Comprobando la lista").font(.title.weight(.bold))
                case .cleaning:
                    Text("Liberando espacio").font(.title.weight(.bold))
                    Text("No cierres Espacio.").foregroundStyle(AppTheme.secondary)
                case .restoring: Text("Devolviendo tus archivos").font(.title.weight(.bold))
                }
            }
            .multilineTextAlignment(.center).accessibilityElement(children: .combine)
            VStack(spacing: 8) {
                if model.progress > 0 {
                    ProgressView(value: min(1, model.progress)).progressViewStyle(.linear).tint(AppTheme.brand)
                } else {
                    ProgressView().progressViewStyle(.linear).tint(AppTheme.brand)
                }
                HStack(spacing: 12) {
                    Text(workingDetail).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 8)
                    Text(workingFigures).monospacedDigit().lineLimit(1).layoutPriority(1)
                }
                .font(.callout).foregroundStyle(AppTheme.secondary)
            }
            .accessibilityElement(children: .combine)
        } footer: {
            ActionBar(note: model.operation == .cleaning ? String(localized: "Si detienes, lo que no he tocado sigue igual.") : String(localized: "Solo estoy mirando: no se toca nada.")) {
                Button("Detener") { model.cancel() }.buttonStyle(.secondaryPill).keyboardShortcut(.cancelAction)
                    .help("Detiene el proceso y conserva lo pendiente")
            }
        }
    }

    private var workingDetail: String {
        if model.operation == .analyzing, let directory = model.currentDirectory { return ScanLocationName.name(for: directory) }
        return model.message
    }
    private var workingFigures: String {
        if model.operation == .cleaning { return String(localized: "\(model.examined) de \(model.executionTotal) elementos") }
        var parts: [String] = []
        if model.progress > 0 { parts.append(min(1, model.progress).formatted(.percent.precision(.fractionLength(0)))) }
        if let remaining { parts.append(remaining) }
        else if model.examined > 0 { parts.append(String(localized: "\(model.examined.formatted()) elementos revisados")) }
        return parts.joined(separator: " · ")
    }

    // MARK: Interrupted, stopped, blocked, nothing

    private var state: some View {
        let info = stateInfo
        return Screen(spacing: 20) {
            Image(systemName: info.symbol).font(.system(size: 30, weight: .semibold)).foregroundStyle(info.color)
                .frame(width: 72, height: 72).background(info.color.opacity(0.14), in: Circle())
                .accessibilityHidden(true)
            VStack(spacing: 8) {
                Text(info.title).font(.title.weight(.bold)).accessibilityAddTraits(.isHeader)
                Text(info.text).foregroundStyle(AppTheme.secondary).frame(maxWidth: 420).fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
            ProblemDetail(model: model)
            if model.homeState == .nothing, let missing = disk.wanted {
                RestSection(model: model, missing: missing)
            }
            if let capacity = model.capacity {
                DiskMeter(used: disk.usedFraction, height: 12, legend: [(String(localized: "\(fileBytes(capacity.available)) libres de \(fileBytes(capacity.total))"), AppTheme.brand, true)])
                    .frame(maxWidth: 360).padding(.top, 8)
            }
        } footer: {
            ActionBar(note: String(localized: "No se borra nada sin tu permiso.")) {
                switch model.homeState {
                case .blocked: EmptyView()
                case .nothing:
                    if model.assessment != nil { Button("Ver hallazgos") { model.showAssessment() }.buttonStyle(.secondaryPill) }
                    Button("Ver lo que más ocupa") { openConsumers() }.buttonStyle(.secondaryPill)
                    Button("Buscar otra vez") { model.scan() }.buttonStyle(.primaryPill).keyboardShortcut(.defaultAction)
                default:
                    Button(model.homeState == .failed ? String(localized: "Reintentar") : String(localized: "Buscar otra vez")) { model.scan() }
                        .buttonStyle(.pill(.primary, minWidth: 180)).keyboardShortcut(.defaultAction)
                }
            }
        }
    }

    private var stateInfo: (symbol: String, color: Color, title: String, text: String) {
        switch model.homeState {
        case .failed: return ("exclamationmark.triangle.fill", AppTheme.amber, String(localized: "No he podido terminar"), model.message)
        case .stopped: return ("pause.fill", AppTheme.secondary, String(localized: "Has detenido la búsqueda"), String(localized: "No se ha borrado nada. Puedes empezar otra vez cuando quieras."))
        case .blocked: return ("lock.fill", AppTheme.amber, String(localized: "Limpieza en pausa"), model.message)
        default:
            if let report = model.report, report.truncated {
                return ("exclamationmark.circle.fill", AppTheme.amber, String(localized: "No he podido mirarlo todo"), (report.truncationReason ?? .other).explanation.capitalizedFirst + ".")
            }
            return ("checkmark", AppTheme.mint, String(localized: "No hay nada que borrar con seguridad"),
                    String(localized: "Lo que ocupa son apps y archivos que solo tú puedes decidir si sobran."))
        }
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

/// The way out of a problem: see the file, and the technical text only if asked for.
struct ProblemDetail: View {
    let model: AppModel
    var body: some View {
        if !model.scanning && (model.errorDetail != nil || model.problemURL != nil) {
            VStack(spacing: 8) {
                if let url = model.problemURL { Button("Mostrar en Finder") { FileActions.reveal(url) }.buttonStyle(.secondaryPill) }
                if let detail = model.errorDetail {
                    DisclosureGroup("Detalle técnico") {
                        Text(detail).font(.caption.monospaced()).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    }.font(.caption).foregroundStyle(AppTheme.secondary)
                }
            }.frame(maxWidth: 440)
        }
    }
}
