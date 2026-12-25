import SwiftUI
import AppKit
import StorageCore

/// The Cleaning screen is one window that changes with the state of the work: no chain of sheets.
enum HomeState: Equatable { case access, working, done, results, failed, stopped, nothing, idle }

/// How much care an item needs before removing it. This is what the results are grouped by.
enum RiskGroup: Int, CaseIterable, Identifiable {
    case regenerates, decide, personal, trash
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .regenerates: String(localized: "Se regenera solo")
        case .decide: String(localized: "Ocupa más, pero decides tú")
        case .personal: String(localized: "Tus descargas")
        case .trash: String(localized: "No se puede deshacer")
        }
    }
    var note: String {
        switch self {
        case .regenerates: String(localized: "Las apps lo vuelven a crear cuando lo necesitan.")
        case .decide: String(localized: "Recuperarlo cuesta tiempo o descargas. Nada viene marcado.")
        case .personal: String(localized: "Van a la Papelera y puedes deshacerlo. No liberan espacio hasta vaciarla.")
        case .trash: String(localized: "Se borra para siempre. Revisa la Papelera antes.")
        }
    }
    var symbol: String {
        switch self {
        case .regenerates: "arrow.triangle.2.circlepath"
        case .decide: "hand.raised"
        case .personal: "arrow.down.doc"
        case .trash: "exclamationmark.triangle.fill"
        }
    }
}

struct ResultItem: Identifiable {
    let candidate: StorageCandidate
    let kind: ReviewedCleaningKind
    var id: UUID { candidate.id }
    var bytes: Int64 { max(0, candidate.allocatedSize ?? 0) }
    var irreversible: Bool { candidate.recoverability == .irreversible }
    var group: RiskGroup {
        if irreversible { return .trash }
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
}

func fileBytes(_ value: Int64) -> String { ByteCountFormatter.string(fromByteCount: value, countStyle: .decimal) }

// MARK: - Disk gauge

/// One ring, one meaning: the coloured part is what is used. The figure inside is what is left.
struct DiskRing: View {
    let fraction: Double
    let color: Color
    var lineWidth: CGFloat = 16
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        ZStack {
            Circle().stroke(AppTheme.track.opacity(0.45), lineWidth: lineWidth)
            Circle().trim(from: 0, to: max(0.002, min(1, fraction)))
                .stroke(color.gradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
                .rotationEffect(.degrees(-90))
        }
        .padding(lineWidth / 2)
        .animation(reduceMotion ? nil : .smooth(duration: 0.6), value: fraction)
        .accessibilityHidden(true)
    }
}

/// Disk status shared by the screens: fill, colour and verdict in words.
struct DiskStatus {
    let available: Int64?
    let total: Int64?
    var freeFraction: Double { min(1, max(0, Double(available ?? 0) / Double(max(1, total ?? 1)))) }
    var low: Bool { (available ?? Int64.max) < LowSpaceMonitor.threshold }
    var tight: Bool { total != nil && freeFraction < 0.15 }
    var color: Color { total == nil ? .gray : (low ? .red : (tight ? .orange : .accentColor)) }
    var verdict: (text: String, symbol: String) {
        if low { return (String(localized: "Queda poco espacio"), "exclamationmark.triangle.fill") }
        if tight { return (String(localized: "Tu disco va justo"), "exclamationmark.circle.fill") }
        return (String(localized: "Tienes espacio de sobra"), "checkmark.circle.fill")
    }
    /// Bytes to free to get back to a comfortable 15 %.
    var wanted: Int64? {
        guard let available, let total, tight || low else { return nil }
        return max(0, Int64(Double(total) * 0.15) - available)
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
            default: hero
            }
        }
        .animation(reduceMotion ? nil : AppTheme.transition, value: model.homeState)
    }

    private var disk: DiskStatus { DiskStatus(available: model.capacity?.available, total: model.capacity?.total) }

    private var hero: some View {
        ScrollView {
            VStack(spacing: 22) {
                gauge
                VStack(spacing: 8) {
                    title
                    Text(explanation).font(.callout).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 440)
                }
                if model.homeState == .working && !model.executing && model.foundSoFar > 0 {
                    Label(String(localized: "Ya he encontrado \(fileBytes(model.foundSoFar)) que se regenera solo"), systemImage: "checkmark.circle")
                        .font(.callout.weight(.medium)).foregroundStyle(.green).monospacedDigit()
                }
                actions
                ProblemDetail(model: model)
                if model.homeState == .idle, let last = model.cleaningLog.last { lastCleaning(last) }
                Label("Nada se borra sin tu permiso.", systemImage: "lock.shield")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding(32).frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center)
    }

    private var gauge: some View {
        ZStack {
            if model.homeState == .working {
                DiskRing(fraction: model.progress, color: .accentColor)
                VStack(spacing: 2) {
                    Text(model.progress > 0 ? min(1, model.progress).formatted(.percent.precision(.fractionLength(0))) : "…")
                        .font(.system(size: 44, weight: .bold, design: .rounded)).monospacedDigit()
                        .contentTransition(.numericText())
                    Text(model.executing ? "limpiando" : "analizando").font(.callout).foregroundStyle(.secondary)
                }
            } else {
                DiskRing(fraction: model.capacity == nil ? 0 : 1 - disk.freeFraction, color: disk.color)
                VStack(spacing: 2) {
                    Text(model.capacity.map { fileBytes($0.available) } ?? "—")
                        .font(.system(size: 40, weight: .bold, design: .rounded)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.5)
                    Text(model.capacity.map { String(localized: "libres de \(fileBytes($0.total))") } ?? String(localized: "Consultando el disco…"))
                        .font(.callout).foregroundStyle(.secondary)
                }.padding(.horizontal, 28)
            }
        }
        .frame(width: 232, height: 232)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(model.homeState == .working ? String(localized: "Progreso") : String(localized: "Espacio en disco")))
        .accessibilityValue(Text(model.homeState == .working
            ? min(1, model.progress).formatted(.percent.precision(.fractionLength(0)))
            : model.capacity.map { String(localized: "\(fileBytes($0.available)) libres de \(fileBytes($0.total))") } ?? ""))
    }

    @ViewBuilder private var title: some View {
        switch model.homeState {
        case .access: heading(String(localized: "Falta un permiso"), "lock.fill", .orange)
        case .working: heading(model.executing ? String(localized: "Limpiando") : String(localized: "Analizando tu Mac"), nil, .primary)
        case .failed: heading(String(localized: "Proceso interrumpido"), "exclamationmark.triangle.fill", .orange)
        case .stopped: heading(String(localized: "Análisis detenido"), "pause.circle.fill", .secondary)
        case .nothing:
            if model.report?.truncated == true { heading(String(localized: "Análisis incompleto"), "exclamationmark.circle.fill", .orange) }
            else { heading(String(localized: "No hay nada seguro que limpiar"), "checkmark.circle.fill", .secondary) }
        default:
            if model.capacity != nil { heading(disk.verdict.text, disk.verdict.symbol, disk.tight || disk.low ? disk.color : .green) }
        }
    }

    private func heading(_ text: String, _ symbol: String?, _ color: Color) -> some View {
        HStack(spacing: 8) {
            if let symbol { Image(systemName: symbol).foregroundStyle(color).accessibilityHidden(true) }
            Text(text)
        }.font(.title2.weight(.semibold)).multilineTextAlignment(.center)
    }

    private var explanation: String {
        switch model.homeState {
        case .access:
            return model.message.isEmpty ? String(localized: "Para mirar el disco completo, activa Espacio en Ajustes del Sistema › Privacidad y seguridad › Acceso total al disco. Después vuelve aquí.") : model.message
        case .working:
            if !model.executing, let directory = model.currentDirectory { return ScanLocationName.name(for: directory) }
            return model.message
        case .failed, .stopped: return model.message
        case .nothing:
            if let report = model.report, report.truncated { return (report.truncationReason ?? .other).explanation.capitalizedFirst + "." }
            return model.message
        default:
            if !model.message.isEmpty { return model.message }
            if let wanted = disk.wanted, wanted > 0 { return String(localized: "Te vendría bien liberar unos \(fileBytes(wanted)). Analiza para ver qué se puede quitar sin riesgo.") }
            return String(localized: "Analiza para ver qué se puede quitar y qué pasa si lo quitas.")
        }
    }

    @ViewBuilder private var actions: some View {
        VStack(spacing: 10) {
            switch model.homeState {
            case .working:
                VStack(spacing: 6) {
                    Text(model.executing ? String(localized: "\(model.examined) de \(model.executionTotal) elementos") : String(localized: "\(model.examined.formatted()) elementos revisados"))
                    Text(remaining ?? " ")
                }.font(.caption).foregroundStyle(.secondary).monospacedDigit()
                Button("Detener") { model.cancel() }
                    .secondaryButton().controlSize(.large).keyboardShortcut(.cancelAction)
                    .help("Detiene el proceso y conserva lo pendiente")
            case .access:
                primary(String(localized: "Abrir Ajustes…")) { model.permissions() }
            case .failed:
                primary(String(localized: "Reintentar")) { model.scan() }
            case .stopped:
                primary(String(localized: "Analizar de nuevo")) { model.scan() }
            case .nothing:
                primary(String(localized: "Analizar de nuevo")) { model.scan() }
                HStack(spacing: 16) {
                    Button("Ver lo que más ocupa") { openConsumers() }
                    if model.assessment != nil { Button("Ver informe") { model.showAssessment() } }
                }.buttonStyle(.link)
            default:
                primary(String(localized: "Analizar mi Mac")) { model.scan() }
            }
        }
    }

    private func primary(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).frame(minWidth: 220) }
            .prominentButton().controlSize(.extraLarge).buttonBorderShape(.capsule)
            .keyboardShortcut(.defaultAction).disabled(model.checkingAccess)
    }

    private func lastCleaning(_ entry: CleaningLogEntry) -> some View {
        Button(action: openHistory) {
            HStack(spacing: 8) {
                Image(systemName: "clock.arrow.circlepath")
                Text(entry.measuredBytes > 0
                     ? String(localized: "Última limpieza: \(fileBytes(entry.measuredBytes)), \(entry.date.formatted(.relative(presentation: .named)))")
                     : String(localized: "Última limpieza \(entry.date.formatted(.relative(presentation: .named)))"))
                Image(systemName: "chevron.right").font(.caption2)
            }.font(.callout)
        }
        .buttonStyle(.plain).foregroundStyle(.secondary)
        .accessibilityHint(Text("Abre el historial"))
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
                if let url = model.problemURL { Button("Mostrar en Finder") { FileActions.reveal(url) } }
                if let detail = model.errorDetail {
                    DisclosureGroup("Detalle técnico") {
                        Text(detail).font(.caption.monospaced()).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    }.font(.caption).foregroundStyle(.secondary)
                }
            }.frame(maxWidth: 440)
        }
    }
}

// MARK: - Results

struct ResultsView: View {
    let model: AppModel

    var body: some View {
        let items = model.resultItems
        let safe = items.filter { $0.group == .regenerates }.reduce(Int64(0)) { $0 + $1.bytes }
        let more = items.filter { $0.group == .decide || $0.group == .trash }.reduce(Int64(0)) { $0 + $1.bytes }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(safe > 0 ? String(localized: "Puedes liberar \(fileBytes(safe))") : String(localized: "Hay cosas para revisar"))
                        .font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit()
                    Text(subtitle(safe: safe, more: more)).font(.callout).foregroundStyle(.secondary)
                }
                .padding(.bottom, 2)
                if let notice = model.notice { banner(notice, symbol: "arrow.clockwise.circle.fill", color: .accentColor) }
                if let report = model.report, report.truncated {
                    banner(String(localized: "Análisis incompleto: \((report.truncationReason ?? .other).explanation). Puede haber más."), symbol: "exclamationmark.circle.fill", color: .orange,
                           action: (String(localized: "Repetir análisis"), { model.scan() }))
                }
                ForEach(RiskGroup.allCases) { group in
                    let rows = items.filter { $0.group == group }.sorted { $0.bytes > $1.bytes }
                    if !rows.isEmpty { ResultGroupCard(model: model, group: group, rows: rows) }
                }
                if model.assessment != nil {
                    Button { model.showAssessment() } label: { Label("Qué más ocupa sitio (informe completo)", systemImage: "list.bullet.rectangle") }
                        .buttonStyle(.link).padding(.leading, 4)
                }
            }
            .padding(24).frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { footer(items) }
        .confirmationDialog(String(localized: "¿Borrar para siempre \(fileBytes(model.pickedIrreversibleBytes)) de la Papelera?"),
                            isPresented: Binding(get: { model.confirmingIrreversible }, set: { model.confirmingIrreversible = $0 }), titleVisibility: .visible) {
            Button("Borrar para siempre y liberar el resto", role: .destructive) { model.liberate() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Lo que hay en la Papelera no se podrá recuperar.")
        }
    }

    private func subtitle(safe: Int64, more: Int64) -> String {
        if safe == 0 { return String(localized: "No hay nada que se regenere solo. Marca únicamente lo que no necesites.") }
        if more > 0 { return String(localized: "Ya viene marcado y se regenera solo. Hay \(fileBytes(more)) más si decides tú.") }
        return String(localized: "Ya viene marcado y se regenera solo.")
    }

    private func banner(_ text: String, symbol: String, color: Color, action: (String, () -> Void)? = nil) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(color)
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let action { Button(action.0, action: action.1) }
        }
        .padding(12).background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func footer(_ items: [ResultItem]) -> some View {
        let chosen = items.filter { model.picked.contains($0.id) }
        let frees = chosen.filter { $0.group != .personal }.reduce(Int64(0)) { $0 + $1.bytes }
        let onlyTrashMoves = !chosen.isEmpty && chosen.allSatisfy { $0.group == .personal }
        return VStack(spacing: 0) {
            Divider()
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(chosen.isEmpty ? String(localized: "Nada marcado") : String(localized: "\(chosen.count) marcados · \(fileBytes(chosen.reduce(0) { $0 + $1.bytes }))"))
                        .font(.callout.weight(.medium)).monospacedDigit()
                    if let until = model.validUntil {
                        TimelineView(.periodic(from: .now, by: 5)) { context in
                            Text(context.date < until ? String(localized: "Lista comprobada; vale hasta las \(until.formatted(date: .omitted, time: .shortened))")
                                                      : String(localized: "La lista ha caducado; al continuar la compruebo de nuevo"))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer()
                Button("No borrar nada") { model.discardResults() }.secondaryButton().controlSize(.large).keyboardShortcut(.cancelAction)
                Button {
                    model.requestLiberate()
                } label: {
                    Text(onlyTrashMoves ? String(localized: "Mover a la Papelera") : String(localized: "Liberar \(fileBytes(frees))")).frame(minWidth: 130).monospacedDigit()
                }
                .prominentButton().controlSize(.large).keyboardShortcut(.defaultAction).disabled(chosen.isEmpty || model.executionBlocked)
            }
            .padding(.horizontal, 24).padding(.vertical, 14).frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .background(.bar)
    }
}

struct ResultGroupCard: View {
    let model: AppModel
    let group: RiskGroup
    let rows: [ResultItem]
    @State private var expanded: Bool?
    @State private var showAll = false
    private var isOpen: Bool { expanded ?? true }
    private var total: Int64 { rows.reduce(0) { $0 + $1.bytes } }
    private var chosen: Int { rows.filter { model.picked.contains($0.id) }.count }
    private var tint: Color { group == .trash ? AppTheme.destructive : (group == .regenerates ? .green : .secondary) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: group.symbol).foregroundStyle(tint).frame(width: 20).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(group.title).font(.headline)
                    Text(group.note).font(.caption).foregroundStyle(group == .trash ? AppTheme.destructive : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                // Selecting everything at once is only offered where a mistake can be undone or rebuilt.
                if group != .trash && rows.count > 1 {
                    Button(chosen == rows.count ? "Ninguno" : "Todos") {
                        let ids = Set(rows.map(\.id))
                        if chosen == rows.count { model.picked.subtract(ids) } else { model.picked.formUnion(ids) }
                    }.buttonStyle(.link)
                }
                Text(fileBytes(total)).font(.headline).monospacedDigit().frame(minWidth: 72, alignment: .trailing)
                Button { expanded = !isOpen } label: {
                    Image(systemName: "chevron.down").rotationEffect(.degrees(isOpen ? 0 : -90)).frame(width: 20, height: 20).contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(.secondary)
                .accessibilityLabel(Text(isOpen ? "Ocultar detalle" : "Mostrar detalle"))
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            if isOpen {
                ForEach(showAll ? rows : Array(rows.prefix(8))) { item in
                    Divider().padding(.leading, 44)
                    ResultRow(model: model, item: item)
                }
                if rows.count > 8 {
                    Divider()
                    Button(showAll ? String(localized: "Ver menos") : String(localized: "Ver los \(rows.count)")) { showAll.toggle() }
                        .buttonStyle(.link).padding(8)
                }
            }
        }
        .card()
    }
}

struct ResultRow: View {
    let model: AppModel
    let item: ResultItem
    @State private var info = false
    var body: some View {
        HStack(spacing: 10) {
            Toggle(isOn: Binding(get: { model.picked.contains(item.id) }, set: { on in
                if on { model.picked.insert(item.id) } else { model.picked.remove(item.id) }
            })) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title).lineLimit(1).truncationMode(.middle)
                        Text(item.summary).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Text(fileBytes(item.bytes)).monospacedDigit()
                }.contentShape(Rectangle())
            }
            .toggleStyle(.checkbox)
            .accessibilityLabel(Text("\(item.title), \(fileBytes(item.bytes)). \(item.summary)"))
            Button { info.toggle() } label: { Image(systemName: "info.circle") }
                .buttonStyle(.borderless).foregroundStyle(.secondary).accessibilityLabel(Text("Más información"))
                .popover(isPresented: $info, arrowEdge: .trailing) { detail }
        }
        .padding(.horizontal, 14).padding(.vertical, 7)
        .help(item.summary)
        .fileRow(item.candidate.url, draggable: false, keys: false)
    }
    private var detail: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(item.title).font(.headline)
            Text(item.kind == .regenerable ? item.summary : L(item.candidate.decisionReason)).fixedSize(horizontal: false, vertical: true)
            Text((item.candidate.url.path as NSString).abbreviatingWithTildeInPath)
                .font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            ForEach(item.candidate.warnings, id: \.self) { Text(L($0)).font(.caption).foregroundStyle(.orange) }
            HStack {
                Button("Mostrar en Finder") { FileActions.reveal(item.candidate.url) }
                Button("Vista previa") { QuickLookCenter.shared.toggle(item.candidate.url) }
            }
        }
        .padding(16).frame(width: 340, alignment: .leading)
    }
}

// MARK: - Done

struct DoneView: View {
    let model: AppModel
    let openHistory: () -> Void
    @State private var confirmEmpty = false
    var body: some View {
        if let result = model.cleaningResult { content(result) }
    }
    private func content(_ result: CleaningExecutionResult) -> some View {
        let freed = result.measurement.actualFreedBytes
        let trashed = result.measurement.movedToTrashBytes
        let trash = model.trashReview
        let items = result.cleaned.sorted { $0.bytes > $1.bytes }
        return ScrollView {
            VStack(spacing: 18) {
                Image(systemName: model.failed ? "exclamationmark.triangle.fill" : (freed > 0 || trashed > 0 ? "checkmark.circle.fill" : "info.circle.fill"))
                    .font(.system(size: 56)).symbolRenderingMode(.hierarchical)
                    .foregroundStyle(model.failed ? .orange : (freed > 0 || trashed > 0 ? .green : .secondary))
                    .accessibilityHidden(true)
                VStack(spacing: 4) {
                    Text(headline(freed: freed, trashed: trashed)).font(.system(size: 32, weight: .bold, design: .rounded)).monospacedDigit()
                        .multilineTextAlignment(.center)
                    if let capacity = model.capacity {
                        Text("Ahora tienes \(fileBytes(capacity.available)) libres.").font(.title3).foregroundStyle(.secondary)
                    }
                }
                if freed == 0 && trashed == 0 && result.completed > 0 {
                    note(String(localized: "macOS todavía no refleja espacio nuevo. Puede tardar unos minutos o quedar retenido en instantáneas."))
                }
                if result.deferred > 0 || model.failed {
                    note(model.message)
                }
                ProblemDetail(model: model)
                if trash != nil {
                    VStack(spacing: 8) {
                        Text("Lo que has movido sigue en la Papelera y todavía ocupa sitio.").font(.callout).multilineTextAlignment(.center)
                        HStack {
                            Button("Deshacer") { model.undoTrash() }.secondaryButton()
                            Button("Borrarlo para siempre…", role: .destructive) { confirmEmpty = true }
                        }.controlSize(.large)
                    }
                    .padding(14).frame(maxWidth: .infinity).card()
                }
                if !items.isEmpty {
                    DisclosureGroup("Qué se ha limpiado (\(items.count))") {
                        VStack(spacing: 6) {
                            ForEach(items) { item in
                                HStack { Text(L(item.title)).lineLimit(1); Spacer(); Text(fileBytes(item.bytes)).monospacedDigit().foregroundStyle(.secondary) }
                                    .help(L(item.detail))
                            }
                        }.padding(.top, 8)
                    }
                    .padding(14).card()
                }
                HStack(spacing: 12) {
                    Button("Ver historial") { openHistory() }.secondaryButton()
                    if !model.reviews.isEmpty {
                        Button("Revisar lo que queda") { model.reviewRemaining() }.secondaryButton()
                    }
                    Button { model.finishDone() } label: { Text("Listo").frame(minWidth: 100) }
                        .prominentButton().keyboardShortcut(.defaultAction)
                }.controlSize(.large)
            }
            .padding(32).frame(maxWidth: 520).frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center)
        .confirmationDialog("¿Borrar para siempre lo que acabas de mover a la Papelera?", isPresented: $confirmEmpty, titleVisibility: .visible) {
            Button("Borrar para siempre", role: .destructive) { model.emptyReviewedTrash() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Solo se borran los archivos de este lote. El resto de tu Papelera se conserva. No se puede deshacer.")
        }
    }
    private func headline(freed: Int64, trashed: Int64) -> String {
        if freed > 0 { return String(localized: "Has ganado \(fileBytes(freed))") }
        if trashed > 0 { return String(localized: "\(fileBytes(trashed)) en la Papelera") }
        return String(localized: "No se ha ganado espacio")
    }
    private func note(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }
}
