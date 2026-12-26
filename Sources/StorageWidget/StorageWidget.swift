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
        if freeFraction < 0.15 { return ("Vas justo de espacio", "exclamationmark.circle.fill") }
        return ("Vas bien de espacio", "checkmark.circle.fill")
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

/// The same colours as the app: occupied, what can be given back, and free.
struct WidgetPalette {
    let dark: Bool
    private func color(_ light: UInt32, _ darkValue: UInt32) -> Color {
        let v = dark ? darkValue : light
        return Color(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
    var background: Color { color(0xFFFFFF, 0x1C1F26) }
    var brand: Color { color(0x2F55D4, 0x8AA2FF) }
    var onBrand: Color { color(0xFFFFFF, 0x10131A) }
    var mint: Color { color(0x0B7A5C, 0x4FD6AE) }
    var amber: Color { color(0x8F5300, 0xFFB454) }
    var red: Color { color(0xC0232C, 0xFF7A7A) }
    var used: Color { color(0xB9BEC9, 0x4A505E) }
    var secondary: Color { color(0x5C6270, 0xA7AEBC) }
    func status(_ entry: CapacityEntry) -> Color {
        if entry.available == nil { return secondary }
        if entry.low { return red }
        return entry.freeFraction < 0.15 ? amber : mint
    }
}

/// In tinted (accented / vibrant) rendering the system recolours whatever is marked `widgetAccentable`.
struct WidgetBackground: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View { WidgetPalette(dark: scheme == .dark).background }
}

/// The disk in one bar, as in the app.
struct WidgetMeter: View {
    let entry: CapacityEntry
    var height: CGFloat = 14
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let palette = WidgetPalette(dark: scheme == .dark)
        GeometryReader { geo in
            let total = geo.size.width
            let freeable = Double(entry.recoverable ?? 0) / Double(max(1, entry.total ?? 1))
            let mint = freeable > 0 ? max(3, total * min(1, freeable)) : 0
            let free = max(height / 2, total * (entry.total == nil ? 1 : entry.freeFraction))
            let grey = max(0, total - free - mint - (mint > 0 ? 4 : 2))
            HStack(spacing: 2) {
                Rectangle().fill(palette.used).frame(width: grey).widgetAccentable()
                if mint > 0 { Rectangle().fill(palette.mint).frame(width: mint) }
                UnevenRoundedRectangle(bottomTrailingRadius: 5, topTrailingRadius: 5, style: .continuous).strokeBorder(palette.brand, lineWidth: 2)
            }
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
        .frame(height: height)
    }
}

struct FreeFigure: View {
    let entry: CapacityEntry
    var size: CGFloat
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(entry.figure.value).font(.system(size: size, weight: .bold, design: .rounded)).monospacedDigit()
            Text(entry.figure.unit + " libres").font(.system(size: max(11, size * 0.42), weight: .semibold))
                .foregroundStyle(WidgetPalette(dark: scheme == .dark).secondary)
        }.lineLimit(1).minimumScaleFactor(0.6)
    }
}

struct VerdictLabel: View {
    let entry: CapacityEntry
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Label(entry.verdict.text, systemImage: entry.verdict.symbol)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(WidgetPalette(dark: scheme == .dark).status(entry))
            .lineLimit(1).minimumScaleFactor(0.7)
    }
}

/// Figure, verdict and meter: the same block in the three sizes.
struct SummaryView: View {
    let entry: CapacityEntry
    var figureSize: CGFloat = 34
    var showSuggestion = false
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let palette = WidgetPalette(dark: scheme == .dark)
        VStack(alignment: .leading, spacing: 7) {
            VerdictLabel(entry: entry)
            FreeFigure(entry: entry, size: figureSize)
            Text(entry.total.map { "de \(CapacityEntry.bytes($0))" } ?? "Sin datos del disco")
                .font(.system(size: 11)).foregroundStyle(palette.secondary)
            WidgetMeter(entry: entry)
            if showSuggestion, let recoverable = entry.recoverable {
                Text("Puedes recuperar unos \(CapacityEntry.bytes(recoverable))")
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(palette.mint).lineLimit(1).minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SmallView: View {
    let entry: CapacityEntry
    var body: some View { SummaryView(entry: entry, figureSize: 28).frame(maxHeight: .infinity, alignment: .center) }
}

struct MediumView: View {
    let entry: CapacityEntry
    var body: some View { SummaryView(entry: entry, figureSize: 34, showSuggestion: true).frame(maxHeight: .infinity, alignment: .center) }
}

struct ActionLink: View {
    let symbol: String, title: String, destination: String
    var prominent = false
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let palette = WidgetPalette(dark: scheme == .dark)
        Link(destination: URL(string: "storageautopilot://\(destination)")!) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
                Text(title).font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(prominent ? palette.onBrand : palette.brand)
            .frame(maxWidth: .infinity, minHeight: 34)
            .background(prominent ? palette.brand : palette.brand.opacity(0.14), in: Capsule())
        }
    }
}

struct LargeView: View {
    let entry: CapacityEntry
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SummaryView(entry: entry, figureSize: 44, showSuggestion: true)
            Spacer(minLength: 0)
            ActionLink(symbol: "magnifyingglass", title: "Buscar espacio", destination: "scan", prominent: true)
            HStack(spacing: 8) {
                ActionLink(symbol: "chart.pie.fill", title: "Tu disco", destination: "consumers")
                ActionLink(symbol: "clock.arrow.circlepath", title: "Historial", destination: "history")
            }
            Label("Nada se elimina sin tu aprobación", systemImage: "lock.shield").font(.system(size: 10.5))
                .foregroundStyle(WidgetPalette(dark: scheme == .dark).secondary).frame(maxWidth: .infinity)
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
        .containerBackground(for: .widget) { WidgetBackground() }
    }
}

struct StorageWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "local.storageautopilot.mac.free-space", provider: CapacityProvider()) { entry in
            StorageWidgetView(entry: entry)
        }
        .configurationDisplayName("Espacio libre")
        .description("El espacio libre de tu Mac de un vistazo, con accesos directos para buscar espacio.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

@main struct StorageWidgetBundle: WidgetBundle {
    var body: some Widget { StorageWidget() }
}
