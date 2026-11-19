import SwiftUI
import AppKit
import StorageCore

/// Findings never invoke the cleaning executor. A recommendation is not consent.
struct StorageAssessmentSheet: View {
    let assessment: StorageAssessment
    let close: () -> Void
    let rescan: () -> Void
    @State private var revealError = ""
    private func bytes(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }
    private func reveal(_ finding: StorageFinding) {
        let valid = finding.candidates.filter { (try? FileFingerprint.read($0.url)) == $0.fingerprint && !PathPolicy.hasSymlinkAncestor($0.url) }
        guard valid.count == finding.candidates.count else { revealError = "Algún elemento ha cambiado desde el análisis. Vuelve a analizar antes de revisarlo."; return }
        NSWorkspace.shared.activateFileViewerSelecting(valid.map(\.url))
    }
    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(symbol: "sparkle.magnifyingglass", title: "Entendiendo tu almacenamiento",
                        subtitle: "Estas recomendaciones conservan tus archivos. Ser grande, antiguo o temporal no demuestra que un archivo sea basura.")
                .padding(20)
            Form {
                Section {
                    Text(assessment.coverageDescription).font(.callout).foregroundStyle(.secondary)
                    DisclosureGroup("Distribución del almacenamiento analizado") {
                        ForEach(assessment.categoryBytes.keys.sorted(by: { (assessment.categoryBytes[$0] ?? 0) > (assessment.categoryBytes[$1] ?? 0) }), id: \.self) { category in
                            LabeledContent(category.rawValue, value: bytes(assessment.categoryBytes[category] ?? 0))
                        }
                        Text("Clasificación propia, basada en la cobertura disponible. Los bloques compartidos APFS y las unidades medidas parcialmente impiden equipararla al uso total del disco.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if assessment.findings.isEmpty {
                    Section { Text("No se han encontrado recomendaciones en la cobertura disponible. Las limitaciones del análisis aparecen arriba.") }
                }
                ForEach(FindingKind.allCases, id: \.self) { kind in
                    let group = assessment.findings.filter { $0.kind == kind }
                    if !group.isEmpty {
                        Section("\(kind.rawValue) · \(group.count)") {
                            ForEach(group) { finding in
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(alignment: .firstTextBaseline) {
                                        Text(finding.candidates.first?.name ?? "Elemento").font(.headline).lineLimit(2)
                                        if finding.protected { Image(systemName: "lock.shield.fill").foregroundStyle(.secondary).help("Protegido") }
                                        Spacer()
                                        SizeText(text: bytes(finding.allocatedBytes))
                                    }
                                    if finding.kind == .duplicates { Text("\(finding.candidates.count) copias · ninguna eliminación automática").font(.caption).foregroundStyle(.secondary) }
                                    Text(L(finding.reason)).font(.callout).foregroundStyle(.secondary)
                                    Text(L(finding.recommendation))
                                    HStack {
                                        DisclosureGroup("Ubicación\(finding.candidates.count > 1 ? "es" : "")") {
                                            ForEach(finding.candidates) { c in
                                                Text(c.url.path + (c.canonicalCopyID == c.id ? " · copia para conservar" : ""))
                                                    .font(.caption.monospaced()).textSelection(.enabled)
                                            }
                                        }.font(.callout)
                                    }
                                    Button("Mostrar en Finder") { reveal(finding) }.buttonStyle(.link).font(.callout).hoverLift(1.03)
                                }.padding(.vertical, 4)
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .frame(minHeight: 220, idealHeight: 400, maxHeight: 560)
            if !revealError.isEmpty {
                Label(revealError, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(AppTheme.destructive)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.top, 8)
            }
            Divider()
            HStack(spacing: 12) {
                Button("Analizar de nuevo") { rescan() }.hoverLift(1.03)
                Spacer()
                Button("Continuar") { close() }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).hoverLift(1.04, glow: .accentColor)
            }.padding(16)
        }
        .frame(maxWidth: .infinity)
        .interactiveDismissDisabled()
        .background(NativeTouchBar(layout: .init(name: "assessment", elements: [
            .button(.init(id: .rescan, title: "Reanalizar", symbol: "arrow.clockwise")),
            .status(.init(text: "\(assessment.findings.count) recomendaciones", symbol: "list.bullet.clipboard")),
            .button(.init(id: .close, title: "Continuar", symbol: "checkmark", emphasis: .primary))
        ], principal: .close)) { id, _ in
            if id == .close { close() }
            if id == .rescan { rescan() }
        }.frame(width: 0, height: 0))
    }
}
