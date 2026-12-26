import SwiftUI
import AppKit
import StorageCore

// MARK: - Results

struct ResultsView: View {
    let model: AppModel
    @State private var open: Set<RiskGroup> = []
    @State private var touched = false

    private var disk: DiskStatus { DiskStatus(available: model.capacity?.available, total: model.capacity?.total) }

    var body: some View {
        let items = model.resultItems
        let chosen = items.filter { model.picked.contains($0.id) }
        // One source of truth for every figure on the screen: what is ticked right now.
        let frees = chosen.filter { $0.group != .personal }.reduce(Int64(0)) { $0 + $1.bytes }
        let trashed = chosen.filter { $0.group == .personal }.reduce(Int64(0)) { $0 + $1.bytes }
        Screen(centred: false, spacing: 12) {
            header(items: items, frees: frees, trashed: trashed)
            if !model.message.isEmpty { banner(model.message, symbol: "info.circle.fill", color: AppTheme.brand) }
            if let notice = model.notice { banner(notice, symbol: "arrow.clockwise.circle.fill", color: AppTheme.brand) }
            if let report = model.report, report.truncated {
                banner(String(localized: "No he podido mirarlo todo: \((report.truncationReason ?? .other).explanation). Puede haber más."), symbol: "exclamationmark.circle.fill", color: AppTheme.amber,
                       action: (String(localized: "Buscar otra vez"), { model.scan() }))
            }
            if model.quickScan {
                banner(String(localized: "Queda muy poco espacio: he dejado para después las copias duplicadas y qué ha crecido."), symbol: "bolt.circle.fill", color: AppTheme.amber,
                       action: (String(localized: "Mirarlo ahora"), { model.scan(thorough: true) }))
            }
            ForEach(RiskGroup.allCases) { group in
                let rows = items.filter { $0.group == group }.sorted { $0.bytes > $1.bytes }
                if !rows.isEmpty {
                    ResultGroupCard(model: model, group: group, rows: rows, isOpen: isOpen(group, items: items)) {
                        if !touched { open = Set(RiskGroup.allCases.filter { isOpen($0, items: items) }); touched = true }
                        if open.contains(group) { open.remove(group) } else { open.insert(group) }
                    }
                }
            }
            if let missing = disk.wanted(afterFreeing: items.filter { $0.group != .personal }.reduce(0) { $0 + $1.bytes }) {
                RestSection(model: model, missing: missing)
            }
            if model.deepening {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Sigo mirando copias duplicadas y qué ha crecido. No hace falta esperar.").font(.caption).foregroundStyle(AppTheme.secondary) }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if model.assessment != nil {
                Button { model.showAssessment() } label: { Label("Copias duplicadas y otros hallazgos", systemImage: "list.bullet.rectangle") }
                    .buttonStyle(.link).padding(.top, 4)
            }
        } footer: {
            // Re-read now and then so an outdated list is announced without touching anything.
            TimelineView(.periodic(from: .now, by: 5)) { context in
                footer(chosen: chosen, frees: frees, trashed: trashed, expired: model.validUntil.map { context.date >= $0 } ?? false)
            }.fixedSize(horizontal: false, vertical: true)
        }
        .confirmationDialog(String(localized: "¿Borrar para siempre \(fileBytes(lostBytes(chosen)))?"),
                            isPresented: Binding(get: { model.confirmingIrreversible }, set: { model.confirmingIrreversible = $0 }), titleVisibility: .visible) {
            Button(String(localized: "Borrar y liberar \(fileBytes(frees))"), role: .destructive) { model.liberate() }
            if frees > lostBytes(chosen) {
                Button(String(localized: "Conservar eso y liberar \(fileBytes(frees - lostBytes(chosen)))")) { model.liberateKeepingLost() }
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text(lostDescription(chosen))
        }
    }

    /// The safe group starts open; when there is nothing safe, the first group does.
    private func isOpen(_ group: RiskGroup, items: [ResultItem]) -> Bool {
        if touched { return open.contains(group) }
        return group == RiskGroup.allCases.first { g in items.contains { $0.group == g } }
    }

    private func lostBytes(_ chosen: [ResultItem]) -> Int64 { chosen.filter(\.lostForever).reduce(0) { $0 + $1.bytes } }

    /// What disappears, by name, so nobody approves a total without knowing what is inside.
    private func lostDescription(_ chosen: [ResultItem]) -> String {
        var lines = chosen.filter(\.lostForever).prefix(6).map { "• \($0.title) · \(fileBytes($0.bytes))" }
        if let trash = chosen.first(where: { $0.candidate.ruleIdentifier == RegenerableRule.trash.rawValue }) {
            let contents = (try? FileManager.default.contentsOfDirectory(at: trash.candidate.url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
            if !contents.isEmpty {
                let names = contents.prefix(3).map { "«\($0.lastPathComponent)»" }.joined(separator: ", ")
                lines.append(String(localized: "En la Papelera hay \(contents.count) elementos, entre ellos \(names)."))
            }
        }
        lines.append(String(localized: "Esto no se puede deshacer."))
        return lines.joined(separator: "\n")
    }

    private func header(items: [ResultItem], frees: Int64, trashed: Int64) -> some View {
        let total = Double(max(1, model.capacity?.total ?? 1))
        let after = (model.capacity?.available ?? 0) + frees
        // With nothing ticked, or only crumbs, the screen says what there is to look at instead of a tiny figure.
        let nothing = frees + trashed < 50_000_000
        let toReview = items.reduce(Int64(0)) { $0 + $1.bytes }
        return VStack(spacing: 14) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(nothing ? String(localized: "Hay para revisar") : String(localized: "Puedes liberar ahora"))
                        .font(.callout.weight(.semibold)).foregroundStyle(AppTheme.secondary)
                    Figure(text: fileBytes(nothing ? toReview : frees), size: 48)
                }
                Spacer(minLength: 16)
                if model.capacity != nil {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(nothing ? String(localized: "Libres ahora") : String(localized: "Tendrás libres")).font(.caption).foregroundStyle(AppTheme.secondary)
                        Text(fileBytes(after)).font(.system(size: 24, weight: .bold, design: .rounded)).monospacedDigit().contentTransition(.numericText())
                        Text(goal(frees)).font(.caption).foregroundStyle(AppTheme.secondary)
                    }
                }
            }
            .accessibilityElement(children: .combine)
            DiskMeter(used: disk.usedFraction, freeable: nothing ? 0 : Double(frees) / total, height: 16)
        }
        .padding(.bottom, 4)
        .animation(AppTheme.transition, value: frees)
    }

    private func goal(_ frees: Int64) -> String {
        if disk.wanted == nil { return String(localized: "vas holgado") }
        if let missing = disk.wanted(afterFreeing: frees) { return String(localized: "para ir holgado faltan \(roundedGB(missing))") }
        return String(localized: "con esto vas holgado")
    }

    private func banner(_ text: String, symbol: String, color: Color, action: (String, () -> Void)? = nil) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(color)
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let action { Button(action.0, action: action.1).buttonStyle(.secondaryPill) }
        }
        .padding(12).frame(maxWidth: .infinity)
        .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func footer(chosen: [ResultItem], frees: Int64, trashed: Int64, expired: Bool) -> some View {
        let onlyTrashMoves = !chosen.isEmpty && chosen.allSatisfy { $0.group == .personal }
        let note = chosen.isEmpty ? String(localized: "Nada marcado")
            : (chosen.count == 1 ? String(localized: "1 elemento marcado") : String(localized: "\(chosen.count) elementos marcados"))
        let detail: String = if expired { String(localized: "La lista ha caducado; al continuar la compruebo de nuevo.") }
            else if chosen.isEmpty { String(localized: "Marca algo para continuar.") }
            else if onlyTrashMoves { String(localized: "Van a la Papelera; puedes deshacerlo.") }
            else if trashed > 0 { String(localized: "Además, \(fileBytes(trashed)) a la Papelera.") }
            else { String(localized: "Se borran; no pasan por la Papelera.") }
        return ActionBar(note: note, symbol: "checklist", detail: detail) {
            Button("Ahora no") { model.postponeResults() }.buttonStyle(.secondaryPill)
                .help("Vuelve al inicio y conserva la lista")
            Button(chosen.isEmpty ? String(localized: "Liberar") : (onlyTrashMoves ? String(localized: "Mover a la Papelera") : String(localized: "Liberar \(fileBytes(frees))"))) { model.requestLiberate() }
                .buttonStyle(.pill(lostBytes(chosen) > 0 ? .destructive : .primary, minWidth: 150))
                .keyboardShortcut(.defaultAction).disabled(chosen.isEmpty || model.executionBlocked)
        }
    }
}

struct ResultGroupCard: View {
    let model: AppModel
    let group: RiskGroup
    let rows: [ResultItem]
    let isOpen: Bool
    let toggle: () -> Void
    @State private var showAll = false
    private var total: Int64 { rows.reduce(0) { $0 + $1.bytes } }
    private var chosen: Int { rows.filter { model.picked.contains($0.id) }.count }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                // Selecting everything at once is only offered where a mistake can be undone or rebuilt.
                if group != .lost {
                    Button {
                        let ids = Set(rows.map(\.id))
                        if chosen == rows.count { model.picked.subtract(ids) } else { model.picked.formUnion(ids) }
                    } label: {
                        Image(systemName: chosen == 0 ? "square" : (chosen == rows.count ? "checkmark.square.fill" : "minus.square.fill"))
                            .font(.system(size: 18)).foregroundStyle(chosen == 0 ? AppTheme.secondary : AppTheme.brand)
                            .frame(width: 24, height: 28).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Marcar todo: \(group.title)"))
                    .accessibilityValue(Text("\(chosen) de \(rows.count)"))
                } else {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(AppTheme.destructive)
                        .frame(width: 24).accessibilityHidden(true)
                }
                Button(action: toggle) {
                    HStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 3).fill(group.color).frame(width: 4, height: 30).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(group.title).font(.headline)
                            Text(status).font(.caption).foregroundStyle(AppTheme.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        Text(fileBytes(total)).font(.system(size: 16, weight: .bold, design: .rounded)).monospacedDigit()
                        Image(systemName: "chevron.down").font(.caption.weight(.bold)).rotationEffect(.degrees(isOpen ? 0 : -90))
                            .foregroundStyle(AppTheme.secondary).frame(width: 20)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(Text(isOpen ? "Ocultar detalle" : "Mostrar detalle"))
                .accessibilityAddTraits(.isHeader)
            }
            .padding(.horizontal, 14).frame(minHeight: 56)
            if isOpen {
                Text(group.note).font(.caption).foregroundStyle(group == .lost ? AppTheme.destructive : AppTheme.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.bottom, 8)
                ForEach(showAll ? rows : Array(rows.prefix(8))) { item in
                    Divider().padding(.leading, 50)
                    ResultRow(model: model, item: item)
                }
                if rows.count > 8 {
                    Divider()
                    Button(showAll ? String(localized: "Ver menos") : String(localized: "Ver los \(rows.count)")) { showAll.toggle() }
                        .buttonStyle(.link).padding(10)
                }
            }
        }
        .card(tint: group == .lost && chosen > 0 ? AppTheme.destructive : nil)
    }

    private var status: String {
        if chosen == 0 { return String(localized: "Nada marcado · \(rows.count) para revisar") }
        return String(localized: "\(chosen) de \(rows.count) marcados")
    }
}

struct ResultRow: View {
    let model: AppModel
    let item: ResultItem
    @State private var info = false

    private var appIcon: NSImage? {
        for bundle in item.candidate.relatedApplications {
            if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) { return NSWorkspace.shared.icon(forFile: app.path) }
        }
        return nil
    }
    private var selected: Binding<Bool> {
        Binding(get: { model.picked.contains(item.id) }, set: { on in
            if on { model.picked.insert(item.id) } else { model.picked.remove(item.id) }
        })
    }

    var body: some View {
        HStack(spacing: 12) {
            Toggle(isOn: selected) { EmptyView() }
                .toggleStyle(.checkbox).labelsHidden().frame(width: 24)
                .accessibilityLabel(Text("\(item.title), \(fileBytes(item.bytes)). \(item.summary)"))
            Button { selected.wrappedValue.toggle() } label: {
                HStack(spacing: 12) {
                    Group {
                        if let appIcon { Image(nsImage: appIcon).resizable() }
                        else {
                            Image(systemName: item.symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(item.group.color)
                                .frame(width: 28, height: 28).background(item.group.color.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                    }
                    .frame(width: 28, height: 28)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title).lineLimit(1).truncationMode(.middle)
                        Text(item.summary).font(.caption).foregroundStyle(AppTheme.secondary).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Text(fileBytes(item.bytes)).monospacedDigit()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)
            Button { info.toggle() } label: { Image(systemName: "info.circle").frame(width: 28, height: 28).contentShape(Rectangle()) }
                .buttonStyle(.borderless).foregroundStyle(AppTheme.secondary).accessibilityLabel(Text("Más información"))
                .popover(isPresented: $info, arrowEdge: .trailing) { detail }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .help(item.summary)
        .fileRow(item.candidate.url, draggable: false, keys: false)
    }
    private var detail: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(item.title).font(.headline)
            Text(item.kind == .regenerable ? item.summary : L(item.candidate.decisionReason)).fixedSize(horizontal: false, vertical: true)
            Text((item.candidate.url.path as NSString).abbreviatingWithTildeInPath)
                .font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            ForEach(item.candidate.warnings, id: \.self) { Text(L($0)).font(.caption).foregroundStyle(AppTheme.amber) }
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
    @State private var showAll = false
    var body: some View {
        if let result = model.cleaningResult { content(result) }
    }
    private func content(_ result: CleaningExecutionResult) -> some View {
        let freed = max(0, result.measurement.actualFreedBytes)
        let trashed = result.measurement.movedToTrashBytes
        let trash = model.trashReview
        let items = result.cleaned.sorted { $0.bytes > $1.bytes }
        let good = freed > 0 || trashed > 0
        let color = model.failed ? AppTheme.amber : (good ? AppTheme.mint : AppTheme.secondary)
        let disk = DiskStatus(available: model.capacity?.available, total: model.capacity?.total)
        return Screen(spacing: 24) {
            VStack(spacing: 8) {
                Image(systemName: model.failed ? "exclamationmark" : (good ? "checkmark" : "info"))
                    .font(.system(size: 28, weight: .bold)).foregroundStyle(color)
                    .frame(width: 64, height: 64).background(color.opacity(0.14), in: Circle())
                    .accessibilityHidden(true)
                if freed > 0 {
                    Text("Has liberado").font(.title3.weight(.semibold)).foregroundStyle(AppTheme.secondary)
                    Figure(text: fileBytes(freed), size: 60)
                } else if trashed > 0 {
                    Text("En la Papelera").font(.title3.weight(.semibold)).foregroundStyle(AppTheme.secondary)
                    Figure(text: fileBytes(trashed), size: 60)
                } else {
                    Text("macOS aún no muestra espacio nuevo").font(.title2.weight(.bold)).multilineTextAlignment(.center)
                }
                if let capacity = model.capacity {
                    Text("Ahora tienes \(fileBytes(capacity.available)) libres.").font(.body).monospacedDigit()
                }
            }
            .accessibilityElement(children: .combine)
            if let capacity = model.capacity {
                DiskMeter(used: disk.usedFraction + Double(freed) / Double(max(1, capacity.total)), freeable: Double(freed) / Double(max(1, capacity.total)), legend: [
                    (String(localized: "Ocupado"), AppTheme.used, false),
                    (String(localized: "Recién liberado"), AppTheme.mint, false),
                    (String(localized: "Libre"), AppTheme.brand, true)])
            }
            if freed == 0 && trashed == 0 && result.completed > 0 {
                note(String(localized: "Puede tardar unos minutos o quedar retenido en instantáneas."))
            }
            if result.deferred > 0 || model.failed { note(model.message) }
            ProblemDetail(model: model)
            if trash != nil {
                HStack(spacing: 12) {
                    Text("Lo que has movido sigue en la Papelera y todavía ocupa sitio.").font(.callout).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button("Deshacer") { model.undoTrash() }.buttonStyle(.secondaryPill)
                    Button("Borrar para siempre…") { confirmEmpty = true }.buttonStyle(.secondaryPill)
                }
                .padding(14).card()
            }
            if !items.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array((showAll ? items : Array(items.prefix(4))).enumerated()), id: \.element.id) { index, item in
                        if index > 0 { Divider() }
                        HStack { Text(L(item.title)).lineLimit(1).truncationMode(.middle); Spacer(); Text(fileBytes(item.bytes)).monospacedDigit().foregroundStyle(AppTheme.secondary) }
                            .frame(minHeight: 34).help(L(item.detail))
                    }
                    if items.count > 4 {
                        Divider()
                        Button(showAll ? String(localized: "Ver menos") : String(localized: "Ver los \(items.count)")) { showAll.toggle() }
                            .buttonStyle(.link).frame(minHeight: 34)
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 4).card()
            }
        } footer: {
            ActionBar(note: goal(disk), symbol: disk.wanted == nil ? "checkmark.circle" : "target") {
                Button("Historial") { openHistory() }.buttonStyle(.secondaryPill)
                if !model.reviews.isEmpty { Button("Ver lo que queda") { model.reviewRemaining() }.buttonStyle(.secondaryPill) }
                Button("Listo") { model.finishDone() }.buttonStyle(.pill(.primary, minWidth: 120)).keyboardShortcut(.defaultAction)
            }
        }
        .confirmationDialog("¿Borrar para siempre lo que acabas de mover a la Papelera?", isPresented: $confirmEmpty, titleVisibility: .visible) {
            Button("Borrar para siempre", role: .destructive) { model.emptyReviewedTrash() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Solo se borran los archivos de este lote. El resto de tu Papelera se conserva. No se puede deshacer.")
        }
    }
    private func goal(_ disk: DiskStatus) -> String {
        if let missing = disk.wanted { return String(localized: "Aún faltan unos \(roundedGB(missing)) para ir holgado.") }
        return String(localized: "Ya vas holgado.")
    }
    private func note(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(AppTheme.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }
}
