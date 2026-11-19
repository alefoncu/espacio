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
                            Text(L(item.title)).lineLimit(2)
                            Text(L(item.detail)).font(.caption).foregroundStyle(.secondary)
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

/// Un rectángulo del mapa: una carpeta, una app o un archivo.
struct TreemapTile: Identifiable, Sendable {
    // Identidad estable (la ruta): con un UUID nuevo en cada render, SwiftUI recreaba todas las piezas a cada actualización.
    var id: URL { url }
    let url: URL
    let title: String
    let bytes: Int64
    let isApplication: Bool
    let drillable: Bool
}

/// Mide en solo lectura lo que hay dentro de una carpeta (un nivel), con límites de tiempo y de elementos.
enum FolderMeasure {
    static func children(of folder: URL, maxSeconds: TimeInterval = 12, limit: Int = 14) -> [TreemapTile] {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey]
        guard let entries = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: []) else { return [] }
        let deadline = Date().addingTimeInterval(maxSeconds)
        var tiles: [TreemapTile] = []
        for entry in entries {
            if Task.isCancelled || Date() > deadline { break }
            guard let values = try? entry.resourceValues(forKeys: Set(keys)), values.isSymbolicLink != true else { continue }
            var size = Int64(values.totalFileAllocatedSize ?? 0)
            let isFolder = values.isDirectory == true
            let isPackage = values.isPackage == true
            if isFolder {
                size = 0
                var seen = 0
                if let walker = fm.enumerator(at: entry, includingPropertiesForKeys: [.totalFileAllocatedSizeKey], options: [], errorHandler: { _, _ in true }) {
                    var stop = false
                    // Un autoreleasepool por archivo: en un hilo de Task no se vacían solos y, en carpetas enormes,
                    // acumulaban gigas de memoria (sospechoso del cierre de la app).
                    while !stop, let file = walker.nextObject() as? URL {
                        autoreleasepool {
                            seen += 1
                            if seen > 60_000 || (seen % 2_000 == 0 && Date() > deadline) || Task.isCancelled { stop = true; return }
                            size += Int64((try? file.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0)
                        }
                    }
                }
            }
            guard size > 0 else { continue }
            tiles.append(TreemapTile(url: entry, title: entry.lastPathComponent, bytes: size, isApplication: isPackage && entry.pathExtension == "app", drillable: isFolder && !isPackage))
        }
        return Array(tiles.sorted { $0.bytes > $1.bytes }.prefix(limit))
    }
}

/// Mapa de tamaños. Pulsar una carpeta abre una hoja con su contenido; las apps y los archivos se muestran en el Finder. Solo lectura.
struct SpaceTreemap: View {
    let items: [SpaceConsumer]
    @State private var browsing: URL?
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiate
    private var tiles: [TreemapTile] {
        items.prefix(14).map { TreemapTile(url: $0.url, title: $0.title, bytes: $0.bytes, isApplication: $0.isApplication, drillable: !$0.isApplication) }
    }
    private func open(_ tile: TreemapTile) {
        if tile.drillable { browsing = tile.url; return }
        FileActions.reveal(tile.url)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                let tiles = tiles
                let rects = treemapRects(tiles.map { Double($0.bytes) }, in: CGRect(origin: .zero, size: geo.size))
                ZStack(alignment: .topLeading) {
                    ForEach(Array(tiles.enumerated()), id: \.element.id) { index, item in
                        let r = rects[index].insetBy(dx: 1.5, dy: 1.5)
                        Button { open(item) } label: {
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
                                .overlay(alignment: .bottomTrailing) {
                                    // Diferenciar sin color: apps y carpetas llevan además un símbolo.
                                    if differentiate && r.width > 40 && r.height > 30 {
                                        Image(systemName: item.isApplication ? "app.fill" : "folder.fill")
                                            .font(.caption).foregroundStyle(.white.opacity(0.9)).padding(5)
                                    }
                                }
                                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .frame(width: max(0, r.width), height: max(0, r.height))
                        .hoverLift(1.03)
                        .offset(x: r.minX, y: r.minY)
                        .help("\(item.title) · \(bytesText(item.bytes))")
                        .accessibilityLabel(Text("\(item.title), \(bytesText(item.bytes))"))
                        .accessibilityHint(Text(item.drillable ? "Abre una hoja con el contenido de la carpeta" : "Muestra el elemento en el Finder"))
                        .fileRow(item.url, draggable: false, keys: false)
                    }
                }
            }.frame(height: 220)
            Text("Pulsa una carpeta para ver qué hay dentro; las apps se muestran en el Finder.").font(.caption).foregroundStyle(.secondary)
        }
        .sheet(item: $browsing) { url in
            FolderBrowserSheet(root: url) { browsing = nil }
        }
    }
}
extension URL: @retroactive Identifiable { public var id: String { absoluteString } }

/// Contenido de una carpeta, un nivel cada vez, con lista sencilla. Solo lectura: nunca borra ni mueve nada.
struct FolderBrowserSheet: View {
    let root: URL
    let close: () -> Void
    @State private var stack: [URL] = []
    @State private var entries: [TreemapTile] = []
    @State private var loading = true
    private var current: URL { stack.last ?? root }
    private var total: Int64 { max(1, entries.reduce(0) { $0 + $1.bytes }) }
    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(symbol: "folder.fill", title: current.lastPathComponent, subtitle: current.path)
                .padding(20)
            if loading {
                VStack(spacing: 10) { ProgressView(); Text("Midiendo «\(current.lastPathComponent)»…").foregroundStyle(.secondary) }
                    .frame(maxWidth: .infinity, minHeight: 200)
            } else if entries.isEmpty {
                Text("Está vacía o no se puede leer.").foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 200)
            } else {
                List(entries) { entry in
                    Button {
                        if entry.drillable { stack.append(entry.url) } else { FileActions.reveal(entry.url) }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: entry.drillable ? "folder.fill" : (entry.isApplication ? "app.fill" : "doc.fill"))
                                .foregroundStyle(entry.isApplication ? Color.purple : Color.accentColor).frame(width: 20)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(entry.title).lineLimit(1)
                                ProgressView(value: Double(entry.bytes), total: Double(total)).tint(entry.isApplication ? .purple : .accentColor)
                            }
                            Spacer(minLength: 8)
                            SizeText(text: bytesText(entry.bytes))
                            if entry.drillable { Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary) }
                        }.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("\(entry.title), \(bytesText(entry.bytes))"))
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
                .frame(minHeight: 220, idealHeight: 320, maxHeight: 420)
            }
            Divider()
            HStack(spacing: 12) {
                if stack.count > 0 { Button("Atrás") { stack.removeLast() } }
                Button("Mostrar en Finder") { FileActions.reveal(current) }
                Spacer()
                Text("Solo lectura").font(.caption).foregroundStyle(.secondary)
                Button("Cerrar") { close() }.keyboardShortcut(.defaultAction)
            }.padding(16)
        }
        .frame(width: 560)
        .task(id: current) {
            loading = true
            let url = current
            let found = await Task.detached(priority: .userInitiated) { FolderMeasure.children(of: url, limit: 40) }.value
            guard url == current else { return }
            entries = found; loading = false
        }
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
    @State private var hidden = HiddenItems.load()
    private var visibleConsumers: [SpaceConsumer] { consumers.filter { !hidden.contains($0.url.path) } }
    private var visibleFiles: [LargeFile] { files.filter { !hidden.contains($0.url.path) } }
    private var apps: [SpaceConsumer] { visibleConsumers.filter(\.isApplication) }
    private var data: [SpaceConsumer] { visibleConsumers.filter { !$0.isApplication } }
    private func hide(_ url: URL) { hidden.insert(url.path); HiddenItems.save(hidden) }
    private func row(title: String, size: String, note: String, noteColor: Color = .secondary, url: URL) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 32, height: 32).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).lineLimit(2)
                Text(L(note)).font(.caption).foregroundStyle(noteColor).fixedSize(horizontal: false, vertical: true)
                Text(url.path).font(.caption2).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
            }
            Spacer(minLength: 8)
            SizeText(text: size)
            Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: { Label("Mostrar en Finder", systemImage: "magnifyingglass.circle.fill").labelStyle(.iconOnly) }
                .buttonStyle(.borderless).foregroundStyle(.secondary).hoverLift(1.15).help("Mostrar en Finder")
        }.padding(.vertical, 3).rowHover()
            .accessibilityElement(children: .combine)
            .fileRow(url, onHide: { hide(url) })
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
                        Picker("Vista", selection: $tab.animation(.smooth(duration: 0.35))) { ForEach(ConsumersTab.allCases) { Text(LocalizedStringKey($0.rawValue)).tag($0) } }
                            .pickerStyle(.segmented).labelsHidden()
                        Text("Solo es información: nada de esta lista se borra desde aquí. Para quitar algo, usa Finder o la propia app.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Group {
                    switch tab {
                    case .map:
                        if !visibleConsumers.isEmpty {
                            Section {
                                SpaceTreemap(items: visibleConsumers).padding(.vertical, 4)
                                HStack(spacing: 14) {
                                    Label("Aplicaciones", systemImage: "app.fill").foregroundStyle(.purple)
                                    Label("Datos y carpetas", systemImage: "folder.fill").foregroundStyle(Color.accentColor)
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
                            ForEach(Array(visibleFiles.enumerated()), id: \.element.id) { i, file in
                                row(title: file.url.lastPathComponent, size: bytesText(file.bytes),
                                    note: (file.modified.map { "Modificado el \($0.formatted(date: .abbreviated, time: .omitted)). " } ?? "") + "Archivo tuyo: decide tú si lo conservas.",
                                    url: file.url).appear(Double(min(i, 8)) * 0.03)
                            }
                            if loading && visibleFiles.isEmpty { HStack { ProgressView().controlSize(.small); Text("Buscando archivos grandes…").foregroundStyle(.secondary) } }
                            if !loading && visibleFiles.isEmpty { Text("No hay archivos de más de 500 MB en Descargas, Películas, Documentos, Escritorio, Imágenes ni Música.").foregroundStyle(.secondary) }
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var reveal = false
    @State private var selectedDate: Date?
    private var recovered: Int64 { cleanings.reduce(0) { $0 + $1.measuredBytes } }
    private var thresholdGB: Double { Double(LowSpaceMonitor.threshold) / 1e9 }
    /// El color sigue el estado actual del disco, como la tarjeta principal.
    private var tone: Color { (samples.last?.available ?? Int64.max) < LowSpaceMonitor.threshold ? .orange : .accentColor }
    private func nearest(to date: Date) -> FreeSpaceSample? { samples.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) } }

    /// Resumen del mes en tono de progreso: lo recuperado y cómo ha evolucionado el espacio, sin culpar.
    private var month: (recovered: Int64, count: Int, previous: Int64, change: Int64?) {
        let calendar = Calendar.current
        let start = calendar.dateInterval(of: .month, for: Date())?.start ?? Date()
        let previousStart = calendar.date(byAdding: .month, value: -1, to: start) ?? start
        let thisMonth = cleanings.filter { $0.date >= start }
        let lastMonth = cleanings.filter { $0.date >= previousStart && $0.date < start }
        let monthSamples = samples.filter { $0.date >= start }.sorted { $0.date < $1.date }
        let change = (monthSamples.first != nil && monthSamples.count >= 2) ? monthSamples.last.map { $0.available } .flatMap { last in monthSamples.first.map { last - $0.available } } : nil
        return (thisMonth.reduce(0) { $0 + max(0, $1.measuredBytes) }, thisMonth.count, lastMonth.reduce(0) { $0 + max(0, $1.measuredBytes) }, change)
    }
    private var trendChart: some View {
        Chart {
            ForEach(samples) { sample in
                AreaMark(x: .value("Fecha", sample.date), y: .value("GB libres", Double(sample.available) / 1e9))
                    .foregroundStyle(LinearGradient(colors: [tone.opacity(0.32), tone.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("Fecha", sample.date), y: .value("GB libres", Double(sample.available) / 1e9))
                    .foregroundStyle(tone).lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round)).interpolationMethod(.monotone)
            }
            RuleMark(y: .value("Umbral", thresholdGB))
                .foregroundStyle(.orange.opacity(0.8)).lineStyle(StrokeStyle(lineWidth: 1, dash: [6, 4]))
                .annotation(position: .top, alignment: .trailing) { Text("Aviso a \(Int(thresholdGB)) GB").font(.caption2).foregroundStyle(.orange) }
            if let last = samples.last {
                PointMark(x: .value("Fecha", last.date), y: .value("GB libres", Double(last.available) / 1e9)).foregroundStyle(tone).symbolSize(70)
            }
            ForEach(cleanings) { c in
                RuleMark(x: .value("Limpieza", c.date)).foregroundStyle(.secondary.opacity(0.6)).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            if let selectedDate, let sample = nearest(to: selectedDate) {
                RuleMark(x: .value("Fecha", sample.date)).foregroundStyle(.secondary.opacity(0.5))
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(sample.date.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(.secondary)
                            Text(bytesText(sample.available) + " libres").font(.caption.weight(.semibold)).monospacedDigit()
                        }.padding(6).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
            }
        }
        .chartXSelection(value: $selectedDate)
        .chartYScale(domain: .automatic(includesZero: false)).chartYAxisLabel("GB libres")
        .frame(height: 280).padding(.vertical, 6)
        // Se dibuja de izquierda a derecha al entrar; Reducir movimiento lo muestra ya completo.
        .mask(alignment: .leading) { Rectangle().scaleEffect(x: reveal ? 1 : 0.001, anchor: .leading) }
        .onAppear {
            if reduceMotion { reveal = true } else { withAnimation(.easeOut(duration: 1.1)) { reveal = true } }
        }
        .accessibilityLabel(Text("Gráfica del espacio libre"))
        .accessibilityValue(Text(samples.last.map { "\(bytesText($0.available)) libres ahora" } ?? ""))
    }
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
                if samples.count >= 2 { trendChart }
                else {
                    Text("Aún no hay datos suficientes para la gráfica. Se irán guardando mientras la app esté abierta.").foregroundStyle(.secondary)
                }
            } header: { Text("Espacio libre") } footer: {
                Text("Las líneas discontinuas verticales marcan una limpieza; la horizontal naranja, el umbral de aviso. Pasa el cursor por la curva para ver cada momento. Se registra mientras la app está abierta (cada 5 minutos).")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section {
                let summary = month
                LabeledContent("Recuperado este mes") {
                    Text(summary.recovered > 0 ? "+" + bytesText(summary.recovered) : "—").foregroundStyle(summary.recovered > 0 ? .green : .secondary).fontWeight(.semibold).monospacedDigit()
                }
                LabeledContent("Limpiezas este mes", value: summary.count.formatted())
                if summary.previous > 0 { LabeledContent("El mes pasado recuperaste", value: bytesText(summary.previous)) }
                if let change = summary.change {
                    LabeledContent("Espacio libre desde que empezó el mes") {
                        Text((change >= 0 ? "+" : "−") + bytesText(abs(change))).monospacedDigit()
                    }
                }
            } header: { Text("Tu mes") } footer: {
                Text(month.recovered > 0 ? "Buen ritmo: cada limpieza deja a tu Mac con más margen." : "Cuando limpies, aquí verás cuánto espacio has recuperado. El uso diario del Mac es normal y consume espacio libre.")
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
