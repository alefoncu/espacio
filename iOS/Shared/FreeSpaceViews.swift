import SwiftUI
import WidgetKit

/// Palette shared by the app hero and the widgets: blue-indigo, orange-red when little space remains.
enum WidgetTone {
    static func palette(_ disk: DiskInfo?) -> [Color] {
        guard let disk else { return [.gray, .gray.opacity(0.7)] }
        return disk.available < DiskInfo.lowThreshold ? [.orange, .red] : [.blue, .indigo]
    }
    static func background(_ disk: DiskInfo?) -> LinearGradient {
        LinearGradient(colors: palette(disk), startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    static func verdict(_ disk: DiskInfo?) -> (String, String) {
        guard let disk else { return ("Consultando…", "hourglass") }
        if disk.available < DiskInfo.lowThreshold { return ("Queda poco espacio", "exclamationmark.triangle.fill") }
        if disk.freeFraction < 0.15 { return ("Espacio justo", "gauge.with.dots.needle.33percent") }
        return ("Espacio holgado", "checkmark.circle.fill")
    }
}

struct StaticRing: View {
    let fraction: Double
    var lineWidth: CGFloat = 10
    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.25), lineWidth: lineWidth)
            Circle().trim(from: 0, to: max(0.012, min(1, fraction)))
                .stroke(.white, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }.padding(lineWidth / 2)
    }
}

/// One view for every widget family; `style` mirrors WidgetFamily so the gallery can render it outside a widget.
struct FreeSpaceView: View {
    enum Style { case small, medium, large, circular, rectangular, inline }
    let disk: DiskInfo?
    let style: Style

    private var figure: (String, String) {
        guard let disk else { return ("—", "") }
        let parts = Format.bytes(disk.available).components(separatedBy: .whitespaces)
        return (parts.first ?? "—", parts.dropFirst().joined(separator: " "))
    }

    var body: some View {
        switch style {
        case .small: small
        case .medium: medium
        case .large: large
        case .circular: circular
        case .rectangular: rectangular
        case .inline: Label("\(Format.bytes(disk?.available ?? 0)) libres", systemImage: "internaldrive")
        }
    }

    private var ring: some View {
        ZStack {
            StaticRing(fraction: disk?.freeFraction ?? 0, lineWidth: 11)
            VStack(spacing: -2) {
                Text(figure.0).font(.system(size: 28, weight: .bold, design: .rounded)).monospacedDigit().minimumScaleFactor(0.5)
                Text(figure.1.isEmpty ? "libres" : "\(figure.1) libres").font(.caption2.weight(.medium)).opacity(0.8)
            }.padding(.horizontal, 14).lineLimit(1)
        }
    }

    private var small: some View { ring.foregroundStyle(.white) }

    private var medium: some View {
        HStack(spacing: 16) {
            ring.frame(width: 118, height: 118)
            details
        }.foregroundStyle(.white)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(WidgetTone.verdict(disk).0, systemImage: WidgetTone.verdict(disk).1).font(.subheadline.weight(.semibold))
            bar
            HStack {
                VStack(alignment: .leading, spacing: 0) { Text("Usado").font(.caption2).opacity(0.75); Text(Format.bytes(disk?.used ?? 0)).font(.footnote.weight(.semibold)).monospacedDigit() }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 0) { Text("Total").font(.caption2).opacity(0.75); Text(Format.bytes(disk?.total ?? 0)).font(.footnote.weight(.semibold)).monospacedDigit() }
            }
        }
    }

    private var bar: some View {
        GeometryReader { proxy in
            HStack(spacing: 3) {
                Capsule().fill(.white).frame(width: max(8, (proxy.size.width - 3) * (1 - (disk?.freeFraction ?? 0))))
                Capsule().fill(.white.opacity(0.25))
            }
        }.frame(height: 9)
    }

    private var large: some View {
        VStack(spacing: 14) {
            HStack(spacing: 16) { ring.frame(width: 130, height: 130); details }
            VStack(spacing: 8) {
                shortcut("sparkles", "Analizar y limpiar", "clean")
                shortcut("chart.pie.fill", "Lo que más ocupa", "consumers")
                shortcut("clock.arrow.circlepath", "Historial", "history")
            }
        }.foregroundStyle(.white)
    }

    private func shortcut(_ symbol: String, _ title: String, _ host: String) -> some View {
        Link(destination: URL(string: "storageautopilot://\(host)")!) {
            HStack { Image(systemName: symbol).frame(width: 24); Text(title).font(.subheadline.weight(.semibold)); Spacer(); Image(systemName: "chevron.right").font(.caption.weight(.bold)).opacity(0.7) }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private var circular: some View {
        Gauge(value: disk?.freeFraction ?? 0) {
            Image(systemName: "internaldrive")
        } currentValueLabel: {
            Text(Format.bytes(disk?.available ?? 0).components(separatedBy: .whitespaces).first ?? "—").minimumScaleFactor(0.5)
        }.gaugeStyle(.accessoryCircular)
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 3) {
            Label("Espacio libre", systemImage: "internaldrive").font(.headline).widgetAccentable()
            Text("\(Format.bytes(disk?.available ?? 0)) de \(Format.bytes(disk?.total ?? 0))").font(.caption)
            ProgressView(value: disk?.freeFraction ?? 0).progressViewStyle(.linear)
        }
    }
}
