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
    private var categories: [(name: String, bytes: Int64)] {
        let sorted = assessment.categoryBytes.sorted { $0.value > $1.value }.filter { $0.value > 0 }
        var result = sorted.prefix(6).map { (name: L($0.key.rawValue), bytes: $0.value) }
        let rest = sorted.dropFirst(6).reduce(Int64(0)) { $0 + $1.value }
        if rest > 0 { result.append((name: String(localized: "Resto"), bytes: rest)) }
        return result
    }
    private func findingRow(_ finding: StorageFinding) -> some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 6) {
                Text(L(finding.reason)).foregroundStyle(.secondary)
                Text(L(finding.recommendation))
                ForEach(finding.candidates) { c in
                    Text((c.url.path as NSString).abbreviatingWithTildeInPath + (c.canonicalCopyID == c.id ? String(localized: " · copia para conservar") : ""))
                        .font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                }
                Button("Mostrar en Finder") { reveal(finding) }.buttonStyle(.link)
            }
            .font(.callout).fixedSize(horizontal: false, vertical: true).padding(.vertical, 4)
        } label: {
            HStack(spacing: 8) {
                Text(finding.candidates.first?.name ?? String(localized: "Elemento")).lineLimit(1).truncationMode(.middle)
                if finding.kind == .duplicates { Text("\(finding.candidates.count) copias").font(.caption).foregroundStyle(.secondary) }
                if finding.protected { Image(systemName: "lock.shield.fill").foregroundStyle(.secondary).accessibilityLabel(Text("Protegido")) }
                Spacer()
                SizeText(text: bytes(finding.allocatedBytes))
            }
        }
    }
    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(symbol: "sparkle.magnifyingglass", title: "Qué ocupa sitio",
                        subtitle: "Solo para que lo sepas. Desde aquí no se borra nada.")
                .padding(20)
            Form {
                Section {
                    let list = categories
                    let largest = list.map(\.bytes).max() ?? 1
                    ForEach(list, id: \.name) { category in
                        HStack(spacing: 10) {
                            Text(category.name).lineLimit(1).frame(width: 180, alignment: .leading)
                            GeometryReader { geo in
                                Capsule().fill(Color.accentColor).frame(width: max(4, geo.size.width * CGFloat(Double(category.bytes) / Double(max(1, largest)))), height: 8)
                                    .frame(maxHeight: .infinity, alignment: .center)
                            }.frame(height: 14).accessibilityHidden(true)
                            SizeText(text: bytes(category.bytes)).frame(width: 90, alignment: .trailing)
                        }.accessibilityElement(children: .combine)
                    }
                    DisclosureGroup("Hasta dónde he podido mirar") {
                        Text(assessment.coverageDescription + " " + String(localized: "La clasificación es propia y no equivale exactamente al uso total del disco."))
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }.font(.callout)
                }
                if assessment.findings.isEmpty {
                    Section { Text("No hay nada más que destacar en lo que he podido mirar.") }
                }
                ForEach(FindingKind.allCases, id: \.self) { kind in
                    let group = assessment.findings.filter { $0.kind == kind }.sorted { $0.allocatedBytes > $1.allocatedBytes }
                    if !group.isEmpty {
                        Section("\(L(kind.rawValue)) · \(group.count)") {
                            ForEach(group.prefix(8)) { findingRow($0) }
                            if group.count > 8 {
                                DisclosureGroup("Ver \(group.count - 8) más") { ForEach(group.dropFirst(8)) { findingRow($0) } }
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .frame(minHeight: 220, idealHeight: 420, maxHeight: 560)
            if !revealError.isEmpty {
                Label(revealError, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(AppTheme.destructive)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.top, 8)
            }
            Divider()
            HStack(spacing: 12) {
                Button("Analizar de nuevo") { rescan() }.hoverLift(1.03)
                Spacer()
                Button("Cerrar") { close() }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }.padding(16)
        }
        .frame(maxWidth: .infinity)
        .onExitCommand { close() }
        .background(NativeTouchBar(layout: .init(name: "assessment", elements: [
            .button(.init(id: .rescan, title: "Reanalizar", symbol: "arrow.clockwise")),
            .status(.init(text: "\(assessment.findings.count) recomendaciones", symbol: "list.bullet.clipboard")),
            .button(.init(id: .close, title: "Cerrar", symbol: "checkmark", emphasis: .primary))
        ], principal: .close)) { id, _ in
            if id == .close { close() }
            if id == .rescan { rescan() }
        }.frame(width: 0, height: 0))
    }
}
