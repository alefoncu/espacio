import SwiftUI
import StorageCore

struct CleaningReviewSheet: View {
    let review: CleaningReview
    var initialSelection: Set<UUID>? = nil
    let keep: () -> Void
    let later: (Set<UUID>) -> Void
    let approve: (Set<UUID>) -> Void
    @State private var selected: Set<UUID> = []
    private func bytes(_ value: Int64) -> String { ByteCountFormatter.string(fromByteCount: value, countStyle: .file) }
    private var selectedBytes: Int64 { review.candidates.filter { selected.contains($0.id) }.reduce(0) { $0 + max(0, $1.allocatedSize ?? 0) } }
    private var symbol: String {
        if review.kind == .regenerable { return "arrow.triangle.2.circlepath.circle.fill" }
        return review.movesToTrash ? "trash.circle.fill" : "exclamationmark.triangle.fill"
    }
    private func binding(_ id: UUID) -> Binding<Bool> {
        Binding(get: { selected.contains(id) }, set: { enabled in if enabled { selected.insert(id) } else { selected.remove(id) } })
    }
    private var warning: String {
        review.kind == .regenerable ? "Eliminación directa, sin pasar por la Papelera. Las apps lo reconstruyen cuando lo necesitan."
            : review.movesToTrash ? "Mover a la Papelera todavía no libera espacio. Después podrás decidir si eliminas definitivamente este lote."
            : "La eliminación es irreversible. Se medirá el cambio neto real; APFS e instantáneas pueden reducirlo."
    }
    private func toggleSelection() {
        selected = selected.count == review.candidates.count ? [] : Set(review.candidates.map(\.id))
    }
    // The on-screen and native Touch Bar actions use the same selected IDs.
    @ViewBuilder private var approvalButton: some View {
        if review.movesToTrash {
            Button("Mover a la Papelera") { approve(selected) }
                .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(selected.isEmpty)
                .hoverLift(1.04, glow: .accentColor)
        } else if review.kind == .regenerable {
            Button("Liberar \(bytes(selectedBytes))") { approve(selected) }
                .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(selected.isEmpty)
                .hoverLift(1.04, glow: .accentColor)
        } else {
            Button(review.kind == .npmCache ? "Limpiar caché" : "Eliminar definitivamente", role: .destructive) { approve(selected) }
                .buttonStyle(.borderedProminent).tint(.red).disabled(selected.isEmpty).hoverLift(1.04, glow: .red)
        }
    }
    private var reviewTouchBar: TouchBarLayout {
        var elements: [TouchBarElement] = [.button(.init(id: .keep, title: "Conservar"))]
        if review.kind != .npmCache {
            elements.append(.selection(title: "\(selected.count) seleccionados", buttons: [
                .init(id: .selectAll, title: "Seleccionar todo", symbol: "checkmark.circle.fill", enabled: selected.count != review.candidates.count),
                .init(id: .selectNone, title: "Deseleccionar todo", symbol: "circle", enabled: !selected.isEmpty)
            ]))
        }
        elements.append(.status(.init(text: bytes(selectedBytes), symbol: "doc.on.doc",
                                     accessibilityLabel: "\(selected.count) elementos, \(bytes(selectedBytes)) seleccionados")))
        let title = review.movesToTrash ? "A la Papelera" : (review.kind == .regenerable ? "Liberar espacio" : (review.kind == .npmCache ? "Limpiar caché" : "Eliminar definitivamente"))
        elements.append(.button(.init(id: .primary, title: title, symbol: review.movesToTrash ? "trash" : (review.kind == .regenerable ? "sparkles" : "trash.fill"),
                                     enabled: !selected.isEmpty, emphasis: review.movesToTrash || review.kind == .regenerable ? .primary : .destructive)))
        return .init(name: "review.\(review.kind)", elements: elements)
    }
    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(symbol: symbol, title: L(review.title), subtitle: L(review.explanation)).padding(20)
            if review.kind == .npmCache {
                Form {
                    LabeledContent("\(review.candidates.count) descargas antiguas verificadas", value: bytes(review.allocatedBytes))
                }.formStyle(.grouped).frame(height: 90).scrollDisabled(true)
            } else {
                HStack {
                    Text("\(selected.count) de \(review.candidates.count) seleccionados · \(bytes(selectedBytes))")
                        .font(.callout).foregroundStyle(.secondary).monospacedDigit()
                        .contentTransition(.numericText()).animation(AppTheme.transition, value: selected)
                    Spacer()
                    Button(selected.count == review.candidates.count ? "Deseleccionar todo" : "Seleccionar todo") {
                        toggleSelection()
                    }.buttonStyle(.link).font(.callout).hoverLift(1.03)
                }.padding(.horizontal, 20).padding(.bottom, 8)
                List {
                    ForEach(review.candidates) { c in
                        Toggle(isOn: binding(c.id)) {
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(review.kind == .regenerable ? L(c.subcategory ?? c.name) : c.name).lineLimit(2)
                                    if review.kind == .regenerable {
                                        Text(L(c.decisionReason)).font(.caption)
                                            .foregroundStyle(c.recoverability == .irreversible ? AppTheme.destructive : .secondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    Text(c.url.path).font(.caption2).foregroundStyle(.tertiary)
                                        .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                                }
                                Spacer(minLength: 4)
                                SizeText(text: bytes(c.allocatedSize ?? 0))
                            }
                        }.toggleStyle(.checkbox).padding(.vertical, 3).rowHover()
                            .fileRow(c.url, draggable: false, keys: false)
                            .onKeyPress(characters: ["y"], phases: .down) { press in
                                guard press.modifiers.contains(.command) else { return .ignored }
                                QuickLookCenter.shared.toggle(c.url); return .handled
                            }
                            .accessibilityLabel(Text("\(review.kind == .regenerable ? (c.subcategory ?? c.name) : c.name), \(bytes(c.allocatedSize ?? 0))"))
                    }
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
                .frame(minHeight: 140, idealHeight: 280, maxHeight: 420)
            }
            Label(warning, systemImage: review.movesToTrash || review.kind == .regenerable ? "info.circle" : "exclamationmark.triangle")
                .font(.callout).foregroundStyle(review.movesToTrash || review.kind == .regenerable ? AnyShapeStyle(.secondary) : AnyShapeStyle(AppTheme.destructive))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.vertical, 12)
            Divider()
            HStack(spacing: 12) {
                Spacer()
                Button("Revisar más tarde") { later(selected) }.hoverLift(1.03)
                    .help("Cierra esta hoja y guarda tu selección; podrás retomarla desde la pantalla principal")
                Button("Conservar") { keep() }.keyboardShortcut(.cancelAction).hoverLift(1.03)
                approvalButton
            }.padding(16)
        }
        .frame(maxWidth: .infinity)
        .interactiveDismissDisabled()
        .background(NativeTouchBar(layout: reviewTouchBar) { id, _ in
            switch id {
            case .keep: keep()
            case .selectAll: selected = Set(review.candidates.map(\.id))
            case .selectNone: selected = []
            case .primary: if !selected.isEmpty { approve(selected) }
            default: break
            }
        }.frame(width: 0, height: 0))
        .onAppear {
            if let initialSelection { selected = initialSelection; return }
            if review.kind == .npmCache { selected = Set(review.candidates.map(\.id)) }
            if review.kind == .regenerable { selected = Set(review.candidates.filter { $0.evidence.contains("PRESELECTED") }.map(\.id)) }
        }
    }
}
