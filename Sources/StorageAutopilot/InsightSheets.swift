import SwiftUI
import AppKit
import StorageCore
import Charts

private func bytesText(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }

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

/// Dos carpetas con el mismo nombre se distinguen por la que las contiene.
func distinctTitle(_ item: SpaceConsumer, among items: [SpaceConsumer]) -> String {
    guard items.filter({ $0.title == item.title }).count > 1 else { return item.title }
    return item.title + " · " + FileManager.default.displayName(atPath: item.url.deletingLastPathComponent().path)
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
    struct Listing: Sendable { let tiles: [TreemapTile]; let readable: Bool; let partial: Bool }
    static func children(of folder: URL, maxSeconds: TimeInterval = 12, limit: Int = 14) -> Listing {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey]
        guard let entries = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: []) else { return Listing(tiles: [], readable: false, partial: false) }
        var partial = false
        let deadline = Date().addingTimeInterval(maxSeconds)
        var tiles: [TreemapTile] = []
        for entry in entries {
            if Task.isCancelled || Date() > deadline { partial = true; break }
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
                            if seen > 60_000 || (seen % 2_000 == 0 && Date() > deadline) || Task.isCancelled { stop = true; partial = true; return }
                            size += Int64((try? file.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0)
                        }
                    }
                }
            }
            guard size > 0 else { continue }
            tiles.append(TreemapTile(url: entry, title: entry.lastPathComponent, bytes: size, isApplication: isPackage && entry.pathExtension == "app", drillable: isFolder && !isPackage))
        }
        return Listing(tiles: Array(tiles.sorted { $0.bytes > $1.bytes }.prefix(limit)), readable: true, partial: partial)
    }
}

/// Mapa de tamaños. Pulsar una carpeta abre una hoja con su contenido; las apps y los archivos se muestran en el Finder. Solo lectura.
struct SpaceTreemap: View {
    let items: [SpaceConsumer]
    @State private var browsing: URL?
    @State private var hovered: URL?
    @FocusState private var focused: URL?
    private var detail: String {
        guard let id = hovered ?? focused, let tile = tiles.first(where: { $0.url == id }) else {
            return String(localized: "Pulsa una carpeta para ver qué hay dentro; las apps se muestran en el Finder.")
        }
        let share = Double(tile.bytes) / Double(max(1, tiles.reduce(0) { $0 + $1.bytes }))
        return "\(tile.title) · \(bytesText(tile.bytes)) · \(share.formatted(.percent.precision(.fractionLength(0)))) · \((tile.url.path as NSString).abbreviatingWithTildeInPath)"
    }
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiate
    private var tiles: [TreemapTile] {
        items.prefix(8).map { TreemapTile(url: $0.url, title: distinctTitle($0, among: items), bytes: $0.bytes, isApplication: $0.isApplication, drillable: !$0.isApplication) }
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
                                .fill(item.isApplication ? Color(red: 0.45, green: 0.22, blue: 0.68) : Color(red: 0.04, green: 0.37, blue: 0.80))
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.2), lineWidth: 0.5))
                                .overlay(alignment: .topLeading) {
                                    if r.width > 48 && r.height > 30 {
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
                        .focused($focused, equals: item.url)
                        .onHover { inside in if inside { hovered = item.url } else if hovered == item.url { hovered = nil } }
                        .frame(width: max(0, r.width), height: max(0, r.height))
                        .offset(x: r.minX, y: r.minY)
                        .help("\(item.title) · \(bytesText(item.bytes))")
                        .accessibilityLabel(Text("\(item.title), \(bytesText(item.bytes))"))
                        .accessibilityHint(Text(item.drillable ? "Abre una hoja con el contenido de la carpeta" : "Muestra el elemento en el Finder"))
                        .fileRow(item.url, draggable: false, keys: false)
                    }
                }
            }.frame(height: 220)
            Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).monospacedDigit()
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
    @State private var listing = FolderMeasure.Listing(tiles: [], readable: true, partial: false)
    @State private var loading = true
    private var entries: [TreemapTile] { listing.tiles }
    private var current: URL { stack.last ?? root }
    private var total: Int64 { max(1, entries.reduce(0) { $0 + $1.bytes }) }
    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(symbol: "folder.fill", title: current.lastPathComponent,
                        subtitle: (loading || entries.isEmpty ? "" : (listing.partial ? "≥ " : "") + bytesText(entries.reduce(0) { $0 + $1.bytes }) + " · ") + (current.path as NSString).abbreviatingWithTildeInPath)
                .padding(20)
            if loading {
                VStack(spacing: 10) { ProgressView(); Text("Midiendo «\(current.lastPathComponent)»…").foregroundStyle(.secondary) }
                    .frame(maxWidth: .infinity, minHeight: 200)
            } else if !listing.readable {
                ContentUnavailableView("No puedo leer esta carpeta", systemImage: "lock.fill", description: Text("macOS no permite abrirla. No significa que esté vacía."))
                    .frame(minHeight: 200)
            } else if entries.isEmpty {
                Text("Esta carpeta está vacía.").foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 200)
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
                            SizeText(text: (listing.partial && entry.drillable ? "≥ " : "") + bytesText(entry.bytes))
                                .frame(width: 92, alignment: .trailing)
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                                .opacity(entry.drillable ? 1 : 0).frame(width: 10)
                        }.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("\(entry.title), \(bytesText(entry.bytes))"))
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
                .frame(minHeight: 220, idealHeight: 320, maxHeight: 420)
                if listing.partial {
                    Text("Carpeta muy grande: las cifras con ≥ son un mínimo.").font(.caption).foregroundStyle(.secondary).padding(.top, 8)
                }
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
            listing = found; loading = false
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
    let goToCleaning: () -> Void
    @Binding var tab: ConsumersTab
    @State private var hidden = HiddenItems.load()
    private var visibleConsumers: [SpaceConsumer] { consumers.filter { !hidden.contains($0.url.path) } }
    private var visibleFiles: [LargeFile] { files.filter { !hidden.contains($0.url.path) } }
    private var apps: [SpaceConsumer] { visibleConsumers.filter(\.isApplication) }
    private var data: [SpaceConsumer] { visibleConsumers.filter { !$0.isApplication } }
    private func hide(_ url: URL) { hidden.insert(url.path); HiddenItems.save(hidden) }
    private func row(title: String, size: String, bytes: Int64, largest: Int64, note: String, noteColor: Color = .secondary, url: URL) -> some View {
        let library = ["photoslibrary", "musiclibrary", "imovielibrary", "tvlibrary", "fcpbundle", "pvm", "utm"].contains(url.pathExtension.lowercased())
        let detail = library ? String(localized: "Biblioteca de una app. Gestiónala desde esa app; no la borres a mano.") : L(note)
        return HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 28, height: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(title).lineLimit(1).truncationMode(.middle)
                    if library { Image(systemName: "lock.shield.fill").font(.caption).foregroundStyle(.orange).accessibilityLabel(Text("Protegido")) }
                }
                if !detail.isEmpty {
                    Text(detail).font(.caption).foregroundStyle(library ? .orange : noteColor).lineLimit(2).fixedSize(horizontal: false, vertical: true).help(detail)
                }
            }
            Spacer(minLength: 8)
            Capsule().fill(AppTheme.track.opacity(0.35)).frame(width: 110, height: 5)
                .overlay(alignment: .leading) { Capsule().fill(Color.accentColor).frame(width: max(5, 110 * CGFloat(Double(bytes) / Double(max(1, largest)))), height: 5) }
                .accessibilityHidden(true)
            Text(size).monospacedDigit().frame(width: 92, alignment: .trailing)
            actionButton(url)
            Button { FileActions.reveal(url) } label: { Label("Mostrar en Finder", systemImage: "folder").labelStyle(.iconOnly) }
                .buttonStyle(.borderless).foregroundStyle(.secondary).help("Mostrar en Finder")
        }.padding(.vertical, 2).rowHover()
            .help((url.path as NSString).abbreviatingWithTildeInPath)
            .accessibilityElement(children: .contain)
            .fileRow(url, onHide: { hide(url) })
    }
    /// The one thing that can be done about a row; nothing here removes anything.
    @ViewBuilder private func actionButton(_ url: URL) -> some View {
        Group {
            switch ConsumerAction.of(url, isApplication: url.pathExtension == "app") {
            case .openApplication(let bundleID):
                if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                    Button(String(localized: "Abrir \(FileManager.default.displayName(atPath: app.path).replacingOccurrences(of: ".app", with: ""))")) { NSWorkspace.shared.open(app) }
                }
            case .launch(let target): Button("Abrir") { NSWorkspace.shared.open(target) }
            case .openTrash: Button("Abrir Papelera") { NSWorkspace.shared.open(url) }
            case .goToCleaning: Button("Ir a Limpieza") { goToCleaning() }
            case .none: EmptyView()
            }
        }.controlSize(.small).lineLimit(1).frame(width: 118, alignment: .trailing)
    }
    private func consumerRow(_ item: SpaceConsumer, largest: Int64) -> some View {
        row(title: distinctTitle(item, among: consumers), size: (item.complete ? "" : "≥ ") + bytesText(item.bytes), bytes: item.bytes, largest: largest, note: item.note,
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
                        Picker("Vista", selection: $tab) { ForEach(ConsumersTab.allCases) { Text(LocalizedStringKey($0.rawValue)).tag($0) } }
                            .pickerStyle(.segmented).labelsHidden()
                    } footer: {
                        Text("Solo información: desde aquí no se borra nada.").font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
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
                            ForEach(data.prefix(12)) { item in consumerRow(item, largest: data.map(\.bytes).max() ?? 1) }
                            if !loading && data.isEmpty { Text("No he encontrado carpetas grandes en las ubicaciones habituales.").foregroundStyle(.secondary) }
                        }
                    case .apps:
                        Section("Aplicaciones") {
                            ForEach(apps.sorted { $0.bytes > $1.bytes }.prefix(15)) { item in consumerRow(item, largest: apps.map(\.bytes).max() ?? 1) }
                            if !loading && apps.isEmpty { Text("No hay aplicaciones grandes en /Applications.").foregroundStyle(.secondary) }
                        }
                    case .files:
                        Section("Archivos de más de 500 MB") {
                            ForEach(visibleFiles) { file in
                                row(title: file.url.lastPathComponent, size: bytesText(file.bytes), bytes: file.bytes, largest: visibleFiles.map(\.bytes).max() ?? 1,
                                    note: file.modified.map { String(localized: "Modificado el \($0.formatted(date: .abbreviated, time: .omitted))") } ?? "",
                                    url: file.url)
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

/// One day of free-space readings. Days without readings stay empty: the chart never invents them.
struct FreeSpaceDay: Identifiable {
    let day: Date
    let low: Double
    let high: Double
    let last: Double
    let segment: Int
    var id: Date { day }
    static func series(_ samples: [FreeSpaceSample], since: Date, calendar: Calendar = .current) -> [FreeSpaceDay] {
        let grouped = Dictionary(grouping: samples.filter { $0.date >= since }) { calendar.startOfDay(for: $0.date) }
        var result: [FreeSpaceDay] = []
        var segment = 0
        for day in grouped.keys.sorted() {
            let readings = grouped[day]!.sorted { $0.date < $1.date }.map { Double($0.available) / 1e9 }
            if let previous = result.last, calendar.dateComponents([.day], from: previous.day, to: day).day ?? 0 > 1 { segment += 1 }
            result.append(FreeSpaceDay(day: day, low: readings.min()!, high: readings.max()!, last: readings.last!, segment: segment))
        }
        return result
    }
}

/// Free space day by day plus every cleaning, so the user can see what worked and what filled the disk again.
struct HistoryView: View {
    let samples: [FreeSpaceSample]
    let cleanings: [CleaningLogEntry]
    let growth: [GrowthFinding]
    @State private var days = 30
    @State private var selectedDate: Date?
    @State private var showAll = false
    private var recovered: Int64 { cleanings.reduce(0) { $0 + max(0, $1.measuredBytes) } }
    private var thisMonth: Int64 {
        let start = Calendar.current.dateInterval(of: .month, for: Date())?.start ?? Date()
        return cleanings.filter { $0.date >= start }.reduce(0) { $0 + max(0, $1.measuredBytes) }
    }
    private var since: Date { Calendar.current.date(byAdding: .day, value: -(days - 1), to: Calendar.current.startOfDay(for: Date()))! }
    private var thresholdGB: Double { Double(LowSpaceMonitor.threshold) / 1e9 }

    private func figure(_ title: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(size: 24, weight: .bold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }

    private func chart(_ series: [FreeSpaceDay]) -> some View {
        Chart {
            ForEach(series) { d in
                BarMark(x: .value("Día", d.day, unit: .day), yStart: .value("Mínimo", d.low), yEnd: .value("Máximo", d.high), width: .ratio(0.45))
                    .foregroundStyle(Color.accentColor.opacity(0.28))
                    .accessibilityHidden(true)
                LineMark(x: .value("Día", d.day, unit: .day), y: .value("GB libres", d.last), series: .value("Tramo", d.segment))
                    .foregroundStyle(Color.accentColor).lineStyle(StrokeStyle(lineWidth: 2))
                PointMark(x: .value("Día", d.day, unit: .day), y: .value("GB libres", d.last))
                    .foregroundStyle(Color.accentColor).symbolSize(28)
                    .accessibilityLabel(Text(d.day.formatted(date: .long, time: .omitted)))
                    .accessibilityValue(Text("\(d.last.formatted(.number.precision(.fractionLength(1)))) GB libres"))
            }
            RuleMark(y: .value("Umbral", thresholdGB)).foregroundStyle(.orange).lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 4]))
            if let selectedDate, let d = series.first(where: { Calendar.current.isDate($0.day, inSameDayAs: selectedDate) }) {
                RuleMark(x: .value("Día", d.day, unit: .day)).foregroundStyle(.secondary.opacity(0.4))
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        Text("\(d.day.formatted(date: .abbreviated, time: .omitted)) · \(d.last.formatted(.number.precision(.fractionLength(1)))) GB")
                            .font(.caption.weight(.semibold)).monospacedDigit()
                            .padding(6).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                    }
            }
        }
        .chartXScale(domain: since...Date())
        .chartXSelection(value: $selectedDate)
        .chartYScale(domain: .automatic(includesZero: true))
        .frame(height: 220).padding(.top, 18)
    }

    var body: some View {
        let series = FreeSpaceDay.series(samples, since: since)
        let listed = Array(cleanings.reversed())
        Form {
            Section {
                HStack(spacing: 16) {
                    figure("recuperado en total", fileBytes(recovered))
                    figure("este mes", thisMonth > 0 ? fileBytes(thisMonth) : "—")
                    figure("limpiezas", cleanings.count.formatted())
                }.padding(.vertical, 4)
            }
            Section {
                Picker("Periodo", selection: $days) {
                    Text("7 días").tag(7); Text("30 días").tag(30); Text("120 días").tag(120)
                }.pickerStyle(.segmented).labelsHidden()
                if series.isEmpty { Text("Todavía no hay lecturas en este periodo.").foregroundStyle(.secondary) }
                else { chart(series) }
            } header: { Text("GB libres") } footer: {
                Text("Cada punto es la última lectura del día; la barra, el mínimo y el máximo. Los días sin la app abierta quedan en blanco. La línea naranja marca el aviso de \(Int(thresholdGB)) GB.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }
            Section {
                ForEach(growth.prefix(5)) { item in
                    LabeledContent(L(item.category.rawValue)) { Text("+" + fileBytes(item.growthBytes)).monospacedDigit() }
                }
                if growth.isEmpty { Text("Nada destacable entre los dos últimos análisis completos, o todavía no hay dos.").foregroundStyle(.secondary) }
            } header: { Text("Qué ha crecido") } footer: {
                if let days = growth.first?.days {
                    Text("Comparado con el análisis de hace \(max(1, Int(days.rounded()))) días.").font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Section("Limpiezas") {
                ForEach(showAll ? listed : Array(listed.prefix(8))) { entry in
                    DisclosureGroup {
                        ForEach(Array(entry.items.enumerated()), id: \.offset) { _, item in
                            LabeledContent(L(item.title), value: fileBytes(item.bytes)).font(.callout)
                        }
                    } label: {
                        LabeledContent(entry.date.formatted(date: .abbreviated, time: .shortened)) {
                            if entry.measuredBytes > 0 { Text(fileBytes(entry.measuredBytes)).fontWeight(.semibold).monospacedDigit() }
                            else { Text("Sin cambio") }
                        }
                    }
                }
                if listed.count > 8 { Button(showAll ? String(localized: "Ver menos") : String(localized: "Ver las \(listed.count)")) { showAll.toggle() }.buttonStyle(.link) }
                if cleanings.isEmpty { Text("Todavía no has hecho ninguna limpieza.").foregroundStyle(.secondary) }
            }
        }.formStyle(.grouped)
    }
}
