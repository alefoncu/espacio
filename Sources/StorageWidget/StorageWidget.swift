import SwiftUI
import WidgetKit

/// Free space of the Mac's volume, read directly: the widget needs no data from the app.
struct CapacityEntry: TimelineEntry {
    let date: Date
    let available: Int64?
    let total: Int64?
    let volumeName: String
    /// Lo que la app estima que podría liberar sin tocar archivos personales; la app lo escribe en un JSON.
    var recoverable: Int64? = nil

    var freeFraction: Double { guard let available, let total, total > 0 else { return 0 }; return min(1, max(0, Double(available) / Double(total))) }
    var used: Int64? { guard let available, let total else { return nil }; return max(0, total - available) }
    /// Umbral elegido en Ajustes; 10 GB si la app todavía no lo ha escrito.
    var threshold: Int64 = 10_000_000_000
    var low: Bool { (available ?? Int64.max) < threshold }
    var verdict: (text: String, symbol: String) {
        if available == nil { return ("Sin datos", "questionmark.circle") }
        if low { return ("Queda poco espacio", "exclamationmark.triangle.fill") }
        if freeFraction < 0.15 { return ("Espacio justo", "gauge.with.dots.needle.33percent") }
        return ("Espacio holgado", "checkmark.circle.fill")
    }
    var palette: [Color] {
        if available == nil { return [Color.gray, Color.gray.opacity(0.7)] }
        return low ? [Color.orange, Color.red]
                   : [Color.blue, Color.indigo]
    }
    static func bytes(_ value: Int64) -> String { ByteCountFormatter.string(fromByteCount: value, countStyle: .decimal) }
    var figure: (value: String, unit: String) {
        guard let available else { return ("—", "") }
        let parts = Self.bytes(available).split(separator: " ", maxSplits: 1).map(String.init)
        return (parts.first ?? "—", parts.count > 1 ? parts[1] : "")
    }

    /// Lee la sugerencia que escribe la app. El widget está en sandbox: la ruta real del usuario se obtiene con getpwuid
    /// y el acceso de solo lectura a esa carpeta lo concede la excepción de Widget.entitlements.
    static func readShared() -> (recoverable: Int64?, threshold: Int64?) {
        guard let entry = getpwuid(getuid()), let dir = entry.pointee.pw_dir else { return (nil, nil) }
        let url = URL(fileURLWithPath: String(cString: dir)).appendingPathComponent("Library/Application Support/Espacio/widget-suggestion.json")
        struct Payload: Decodable { let updated: Date; let recoverableBytes: Int64; let thresholdBytes: Int64? }
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: url), let payload = try? decoder.decode(Payload.self, from: data) else { return (nil, nil) }
        let fresh = Date().timeIntervalSince(payload.updated) < 24 * 3600 && payload.recoverableBytes >= 200_000_000
        return (fresh ? payload.recoverableBytes : nil, payload.thresholdBytes)
    }
    static func current(date: Date = Date()) -> CapacityEntry {
        var url = URL(fileURLWithPath: "/")
        url.removeAllCachedResourceValues()
        let values = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeNameKey])
        let name = values?.volumeName ?? "Macintosh HD"
        guard let total = values?.volumeTotalCapacity, let free = values?.volumeAvailableCapacity, total > 0, free >= 0, free <= total else {
            return CapacityEntry(date: date, available: nil, total: nil, volumeName: name)
        }
        let shared = readShared()
        var entry = CapacityEntry(date: date, available: Int64(free), total: Int64(total), volumeName: name, recoverable: shared.recoverable)
        entry.threshold = shared.threshold ?? entry.threshold
        return entry
    }
    static let sample = CapacityEntry(date: .now, available: 48_000_000_000, total: 245_000_000_000, volumeName: "Macintosh HD")
}

struct CapacityProvider: TimelineProvider {
    func placeholder(in context: Context) -> CapacityEntry { .sample }
    func getSnapshot(in context: Context, completion: @escaping (CapacityEntry) -> Void) {
        completion(context.isPreview ? .sample : .current())
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<CapacityEntry>) -> Void) {
        let now = Date()
        completion(Timeline(entries: [.current(date: now)], policy: .after(now.addingTimeInterval(15 * 60))))
    }
}

/// Full-colour design adapts to light and dark with semantic colours; the accent only lives in the ring, bar and chip.
/// In tinted (accented / vibrant) rendering the system recolours whatever is marked `widgetAccentable`.
struct WidgetBackground: View {
    let entry: CapacityEntry
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            LinearGradient(colors: [entry.palette[0].opacity(scheme == .dark ? 0.32 : 0.16), entry.palette[1].opacity(scheme == .dark ? 0.10 : 0.04)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}

/// Free-space ring, as in the app: gradient arc over a tinted track.
struct WidgetRing: View {
    let entry: CapacityEntry
    let lineWidth: CGFloat
    let figureSize: CGFloat
    var showCaption = true
    var body: some View {
        ZStack {
            Circle().stroke(entry.palette[0].opacity(0.18), lineWidth: lineWidth)
            Circle().trim(from: 0, to: entry.total == nil ? 0.001 : max(0.001, 1 - entry.freeFraction))
                .stroke(entry.palette[0].gradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
                .rotationEffect(.degrees(-90))
                .widgetAccentable()
            VStack(spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(entry.figure.value).font(.system(size: figureSize, weight: .bold, design: .rounded)).monospacedDigit()
                    Text(entry.figure.unit).font(.system(size: figureSize * 0.45, weight: .semibold)).foregroundStyle(.secondary)
                }.lineLimit(1).minimumScaleFactor(0.5)
                if showCaption { Text("libres").font(.system(size: figureSize * 0.38, weight: .medium)).foregroundStyle(.secondary) }
            }.padding(.horizontal, lineWidth + 4)
        }
        .padding(lineWidth / 2)
    }
}

struct UsageBar: View {
    let entry: CapacityEntry
    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 3) {
                Capsule().fill(LinearGradient(colors: entry.palette, startPoint: .leading, endPoint: .trailing))
                    .frame(width: entry.total == nil ? 0 : max(8, (geometry.size.width - 3) * (1 - entry.freeFraction)))
                    .widgetAccentable()
                Capsule().fill(Color.secondary.opacity(0.25))
            }
        }.frame(height: 9)
    }
}

struct VerdictChip: View {
    let entry: CapacityEntry
    var body: some View {
        Label(entry.verdict.text, systemImage: entry.verdict.symbol)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.primary)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(entry.palette[0].opacity(0.16), in: Capsule())
            .lineLimit(1).minimumScaleFactor(0.8)
            .widgetAccentable()
    }
}

struct Legend: View {
    let color: Color, title: String, value: String
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(title).foregroundStyle(.secondary)
            Text(value).fontWeight(.semibold).monospacedDigit()
        }.font(.system(size: 11)).lineLimit(1).minimumScaleFactor(0.8)
    }
}

struct SmallView: View {
    let entry: CapacityEntry
    var body: some View {
        VStack(spacing: 6) {
            WidgetRing(entry: entry, lineWidth: 10, figureSize: 20).frame(maxWidth: .infinity, maxHeight: .infinity)
            Label(entry.verdict.text, systemImage: entry.verdict.symbol)
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(entry.palette[0]).lineLimit(1).minimumScaleFactor(0.7)
        }
    }
}

struct DetailsView: View {
    let entry: CapacityEntry
    var showSuggestion = false
    private var usedLegend: some View { Legend(color: entry.palette[0], title: "Usado", value: entry.used.map(CapacityEntry.bytes) ?? "—") }
    private var freeLegend: some View { Legend(color: Color.secondary.opacity(0.4), title: "Libre", value: entry.available.map(CapacityEntry.bytes) ?? "—") }
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Image(systemName: "internaldrive.fill").font(.system(size: 16)).symbolRenderingMode(.hierarchical).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 0) {
                    Text(entry.volumeName).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                    Text(entry.total.map { "Capacidad \(CapacityEntry.bytes($0))" } ?? "Sin datos del disco")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            VerdictChip(entry: entry)
            UsageBar(entry: entry)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { usedLegend; freeLegend }
                VStack(alignment: .leading, spacing: 3) { usedLegend; freeLegend }
            }
            if showSuggestion, let recoverable = entry.recoverable {
                Label("Puedo liberar unos \(CapacityEntry.bytes(recoverable))", systemImage: "sparkles")
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            }
        }
    }
}

struct MediumView: View {
    let entry: CapacityEntry
    var body: some View {
        HStack(spacing: 14) {
            WidgetRing(entry: entry, lineWidth: 12, figureSize: 24).frame(width: 112, height: 112)
            DetailsView(entry: entry, showSuggestion: true).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct ActionLink: View {
    let symbol: String, title: String, subtitle: String, tint: Color, destination: String
    var body: some View {
        Link(destination: URL(string: "storageautopilot://\(destination)")!) {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 30, height: 30).background(tint.gradient, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.system(size: 13, weight: .semibold))
                    Text(subtitle).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
}

struct LargeView: View {
    let entry: CapacityEntry
    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 14) {
                WidgetRing(entry: entry, lineWidth: 13, figureSize: 26).frame(width: 116, height: 116)
                DetailsView(entry: entry).frame(maxWidth: .infinity, alignment: .leading)
            }
            VStack(spacing: 8) {
                ActionLink(symbol: "sparkles", title: "Analizar y limpiar", subtitle: entry.recoverable.map { "Puedo liberar unos \(CapacityEntry.bytes($0))" } ?? "Datos que se regeneran solos", tint: .blue, destination: "scan")
                ActionLink(symbol: "chart.pie.fill", title: "Lo que más ocupa", subtitle: "Carpetas, apps y archivos grandes", tint: .purple, destination: "consumers")
                ActionLink(symbol: "clock.arrow.circlepath", title: "Historial", subtitle: "Evolución del espacio libre", tint: .orange, destination: "history")
            }
            Spacer(minLength: 0)
            Label("Nada se elimina sin tu aprobación", systemImage: "lock.shield").font(.system(size: 10.5)).foregroundStyle(.secondary)
        }
    }
}

struct StorageWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: CapacityEntry
    var body: some View {
        Group {
            switch family {
            case .systemSmall: SmallView(entry: entry)
            case .systemMedium: MediumView(entry: entry)
            default: LargeView(entry: entry)
            }
        }
        .widgetURL(URL(string: "storageautopilot://overview"))
        .containerBackground(for: .widget) { WidgetBackground(entry: entry) }
    }
}

struct StorageWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "local.storageautopilot.mac.free-space", provider: CapacityProvider()) { entry in
            StorageWidgetView(entry: entry)
        }
        .configurationDisplayName("Espacio libre")
        .description("El espacio libre de tu Mac de un vistazo, con accesos directos para analizar y limpiar.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

@main struct StorageWidgetBundle: WidgetBundle {
    var body: some Widget { StorageWidget() }
}
