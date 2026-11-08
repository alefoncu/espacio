import SwiftUI
import AppKit
import StorageCore
import Charts

private func bytesText(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }

/// What the last cleaning removed, item by item, next to the change macOS actually measured.
struct CleanedSummarySheet: View {
    let result: CleaningExecutionResult
    let close: () -> Void
    private var items: [CleanedItem] { result.cleaned.sorted { $0.bytes > $1.bytes } }
    private var listed: Int64 { result.cleaned.reduce(0) { $0 + $1.bytes } }
    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                SheetHeader(symbol: "checkmark.seal.fill", title: "Qué se ha limpiado",
                            subtitle: "\(bytesText(result.measurement.actualFreedBytes)) de aumento neto medido en tu disco.")
                Text("\(result.completed) elementos eliminados · \(bytesText(listed)) según cada herramienta · \(result.deferred) conservados. La cifra medida es la que cuenta: APFS puede tardar en devolver bloques o conservarlos en instantáneas.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }.padding(20)
            List {
                ForEach(items) { item in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).lineLimit(2)
                            Text(item.detail).font(.caption).foregroundStyle(.secondary)
                                .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                        }
                        Spacer()
                        SizeText(text: bytesText(item.bytes))
                    }.padding(.vertical, 2)
                }
                if items.isEmpty { Text("Esta limpieza no ha eliminado nada con detalle por elemento.").foregroundStyle(.secondary) }
                ForEach(Array(result.notes.enumerated()), id: \.offset) { _, note in
                    Label(note, systemImage: "shield").font(.callout).foregroundStyle(.secondary)
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))
            .frame(minHeight: 140, idealHeight: 300, maxHeight: 420)
            Divider()
            HStack { Spacer(); Button("OK") { close() }.keyboardShortcut(.defaultAction).hoverLift(1.03) }.padding(16)
        }
        .background(NativeTouchBar(layout: .init(name: "cleaned", elements: [
            .status(.init(text: bytesText(result.measurement.actualFreedBytes) + " recuperados", symbol: "checkmark.circle")),
            .button(.init(id: .close, title: "Listo", symbol: "checkmark", emphasis: .primary))
        ], principal: .close)) { id, _ in if id == .close { close() } }.frame(width: 0, height: 0))
    }
}

enum ConsumersTab: String, CaseIterable, Identifiable {
    case map = "Carpetas", apps = "Aplicaciones", files = "Archivos grandes"
    var id: String { rawValue }
}

/// Slice-and-dice treemap: recursively splits the rectangle in two balanced halves along its longer side.
func treemapRects(_ weights: [Double], in rect: CGRect) -> [CGRect] {
    guard !weights.isEmpty else { return [] }
    if weights.count == 1 { return [rect] }
    let total = weights.reduce(0, +)
    guard total > 0 else { return Array(repeating: .zero, count: weights.count) }
    var running = 0.0, split = 1
    for (index, weight) in weights.enumerated() {
        running += weight
        if running >= total / 2 { split = max(1, min(weights.count - 1, index + 1)); break }
    }
    let first = weights[..<split].reduce(0, +) / total
    let a: CGRect, b: CGRect
    if rect.width >= rect.height {
        a = CGRect(x: rect.minX, y: rect.minY, width: rect.width * first, height: rect.height)
        b = CGRect(x: a.maxX, y: rect.minY, width: rect.width - a.width, height: rect.height)
    } else {
        a = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height * first)
        b = CGRect(x: rect.minX, y: a.maxY, width: rect.width, height: rect.height - a.height)
    }
    return treemapRects(Array(weights[..<split]), in: a) + treemapRects(Array(weights[split...]), in: b)
}

struct SpaceTreemap: View {
    let items: [SpaceConsumer]
    var body: some View {
        GeometryReader { geo in
            let tiles = Array(items.prefix(14))
            let rects = treemapRects(tiles.map { Double($0.bytes) }, in: CGRect(origin: .zero, size: geo.size))
            ZStack(alignment: .topLeading) {
                ForEach(Array(tiles.enumerated()), id: \.element.id) { index, item in
                    let r = rects[index].insetBy(dx: 1.5, dy: 1.5)
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill((item.isApplication ? Color.purple : Color.accentColor).gradient.opacity(max(0.5, 1 - Double(index) * 0.045)))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.2), lineWidth: 0.5))
                        .overlay(alignment: .topLeading) {
                            if r.width > 70 && r.height > 36 {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.title).font(.caption.weight(.semibold)).lineLimit(1)
                                    Text(bytesText(item.bytes)).font(.caption2).monospacedDigit().opacity(0.9)
                                }.foregroundStyle(AppTheme.onAccent).padding(6)
                            }
                        }
                        .frame(width: max(0, r.width), height: max(0, r.height))
                        .hoverLift(1.03)
                        .offset(x: r.minX, y: r.minY)
                        .help("\(item.title) · \(bytesText(item.bytes))")
                        .appear(Double(index) * 0.035)
                }
            }
        }.frame(height: 220)
    }
}

enum ConsumersBlock { case access, busy }

/// Read-only. Includes data the app will never delete, with the reason and where to manage it.
struct ConsumersView: View {
    let consumers: [SpaceConsumer]
    let files: [LargeFile]
    let loading: Bool
    let current: String
    let blocked: ConsumersBlock?
    let grantAccess: () -> Void
    let rescan: () -> Void
    @Binding var tab: ConsumersTab
    private var apps: [SpaceConsumer] { consumers.filter(\.isApplication) }
    private var data: [SpaceConsumer] { consumers.filter { !$0.isApplication } }
    private func row(title: String, size: String, note: String, noteColor: Color = .secondary, url: URL) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 32, height: 32).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).lineLimit(2)
                Text(note).font(.caption).foregroundStyle(noteColor).fixedSize(horizontal: false, vertical: true)
                Text(url.path).font(.caption2).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
            }
            Spacer(minLength: 8)
            SizeText(text: size)
            Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: { Label("Mostrar en Finder", systemImage: "magnifyingglass.circle.fill").labelStyle(.iconOnly) }
                .buttonStyle(.borderless).foregroundStyle(.secondary).hoverLift(1.15).help("Mostrar en Finder")
        }.padding(.vertical, 3).rowHover()
            .contextMenu { Button("Mostrar en Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) } }
    }
    private func consumerRow(_ item: SpaceConsumer) -> some View {
        row(title: item.title, size: (item.complete ? "" : "≥ ") + bytesText(item.bytes), note: item.note,
            noteColor: item.unusedMonths != nil ? .orange : .secondary, url: item.url)
    }
    var body: some View {
        Group {
            if let blocked, consumers.isEmpty {
                switch blocked {
                case .access:
                    ContentUnavailableView {
                        Label("Se necesita Acceso total al disco", systemImage: "lock.fill")
                    } description: {
                        Text("Para medir tus carpetas, activa Espacio en Ajustes del Sistema.")
                    } actions: { Button("Abrir Ajustes…") { grantAccess() }.hoverLift(1.03) }
                case .busy:
                    ContentUnavailableView("Disponible al terminar la limpieza", systemImage: "hourglass",
                                           description: Text("La medición empezará cuando acabe el proceso en curso."))
                }
            } else if loading && consumers.isEmpty {
                VStack(spacing: 10) {
                    ProgressView()
                    Text(current.isEmpty ? "Midiendo tu disco…" : "Midiendo: \(current)").foregroundStyle(.secondary).lineLimit(1)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Form {
                    Section {
                        Picker("Vista", selection: $tab.animation(.smooth(duration: 0.35))) { ForEach(ConsumersTab.allCases) { Text($0.rawValue).tag($0) } }
                            .pickerStyle(.segmented).labelsHidden()
                        Text("Solo es información: nada de esta lista se borra desde aquí. Para quitar algo, usa Finder o la propia app.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Group {
                    switch tab {
                    case .map:
                        if !consumers.isEmpty {
                            Section {
                                SpaceTreemap(items: consumers).padding(.vertical, 4)
                                HStack(spacing: 14) {
                                    Label("Aplicaciones", systemImage: "square.fill").foregroundStyle(.purple)
                                    Label("Datos y carpetas", systemImage: "square.fill").foregroundStyle(Color.accentColor)
                                }.font(.caption)
                            }
                        }
                        Section("Carpetas") {
                            ForEach(Array(data.prefix(12).enumerated()), id: \.element.id) { i, item in consumerRow(item).appear(Double(min(i, 8)) * 0.03) }
                            if !loading && data.isEmpty { Text("No he encontrado carpetas grandes en las ubicaciones habituales.").foregroundStyle(.secondary) }
                        }
                    case .apps:
                        Section("Aplicaciones") {
                            ForEach(Array(apps.sorted { $0.bytes > $1.bytes }.prefix(15).enumerated()), id: \.element.id) { i, item in consumerRow(item).appear(Double(min(i, 8)) * 0.03) }
                            if !loading && apps.isEmpty { Text("No hay aplicaciones grandes en /Applications.").foregroundStyle(.secondary) }
                        }
                    case .files:
                        Section("Archivos de más de 500 MB") {
                            ForEach(Array(files.enumerated()), id: \.element.id) { i, file in
                                row(title: file.url.lastPathComponent, size: bytesText(file.bytes),
                                    note: (file.modified.map { "Modificado el \($0.formatted(date: .abbreviated, time: .omitted)). " } ?? "") + "Archivo tuyo: decide tú si lo conservas.",
                                    url: file.url).appear(Double(min(i, 8)) * 0.03)
                            }
                            if loading && files.isEmpty { HStack { ProgressView().controlSize(.small); Text("Buscando archivos grandes…").foregroundStyle(.secondary) } }
                            if !loading && files.isEmpty { Text("No hay archivos de más de 500 MB en Descargas, Películas, Documentos, Escritorio, Imágenes ni Música.").foregroundStyle(.secondary) }
                        }
                    }
                    }.transition(.opacity.combined(with: .offset(y: 8)))
                }.formStyle(.grouped)
                    .animation(.smooth(duration: 0.35), value: tab)
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if loading { ProgressView().controlSize(.small).help(current.isEmpty ? "Midiendo…" : "Midiendo: \(current)") }
                else { Button { rescan() } label: { Label("Medir de nuevo", systemImage: "arrow.clockwise") }.disabled(blocked != nil).hoverLift(1.1).help("Medir de nuevo") }
            }
        }
    }
}

/// Free space over time plus every cleaning, so the user can see what worked and what filled the disk again.
struct HistoryView: View {
    let samples: [FreeSpaceSample]
    let cleanings: [CleaningLogEntry]
    private var recovered: Int64 { cleanings.reduce(0) { $0 + $1.measuredBytes } }
    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    StatTile(title: "Espacio recuperado", value: recovered > 0 ? bytesText(recovered) : "0 GB",
                             note: "en total", color: .green, symbol: "arrow.down.circle.fill")
                    StatTile(title: "Limpiezas", value: cleanings.count.formatted(),
                             note: cleanings.last.map { "Última " + $0.date.formatted(.relative(presentation: .named)) } ?? "Ninguna todavía",
                             color: .orange, symbol: "sparkles")
                }
                .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            }
            Section {
                if samples.count >= 2 {
                    Chart {
                        ForEach(samples) { sample in
                            AreaMark(x: .value("Fecha", sample.date), y: .value("GB libres", Double(sample.available) / 1e9))
                                .foregroundStyle(LinearGradient(colors: [Color.accentColor.opacity(0.3), Color.accentColor.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                                .interpolationMethod(.monotone)
                            LineMark(x: .value("Fecha", sample.date), y: .value("GB libres", Double(sample.available) / 1e9))
                                .foregroundStyle(Color.accentColor).lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round)).interpolationMethod(.monotone)
                        }
                        if let last = samples.last {
                            PointMark(x: .value("Fecha", last.date), y: .value("GB libres", Double(last.available) / 1e9))
                                .foregroundStyle(Color.accentColor).symbolSize(60)
                        }
                        ForEach(cleanings) { c in
                            RuleMark(x: .value("Limpieza", c.date)).foregroundStyle(.secondary.opacity(0.6)).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        }
                    }.chartYScale(domain: .automatic(includesZero: false)).chartYAxisLabel("GB libres").frame(height: 180).padding(.vertical, 6)
                } else {
                    Text("Aún no hay datos suficientes para la gráfica. Se irán guardando mientras la app esté abierta.").foregroundStyle(.secondary)
                }
            } header: { Text("Espacio libre") } footer: {
                Text("Las líneas discontinuas marcan una limpieza. La curva se registra mientras la app está abierta (cada 5 minutos).")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("Limpiezas") {
                ForEach(cleanings.reversed()) { entry in
                    DisclosureGroup {
                        ForEach(Array(entry.items.enumerated()), id: \.offset) { _, item in
                            LabeledContent(item.title, value: bytesText(item.bytes)).font(.callout)
                        }
                    } label: {
                        LabeledContent(entry.date.formatted(date: .abbreviated, time: .shortened)) {
                            Text("+" + bytesText(entry.measuredBytes)).foregroundStyle(.green).fontWeight(.semibold).monospacedDigit()
                        }
                    }
                }
                if cleanings.isEmpty { Text("Todavía no has hecho ninguna limpieza con esta versión.").foregroundStyle(.secondary) }
            }
        }.formStyle(.grouped)
    }
}
