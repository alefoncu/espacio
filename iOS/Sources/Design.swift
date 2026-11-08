import SwiftUI
import Photos

// Native iOS: semantic system colours, SF text styles, grouped backgrounds, Liquid Glass on iOS 26+.
enum Theme {
    static let feedback = Animation.snappy(duration: 0.22)
    static let transition = Animation.smooth(duration: 0.3)
}

extension View {
    /// Coloured glass on iOS 26+, soft gradient with a hairline edge before.
    @ViewBuilder func colorGlass(_ color: Color, radius: CGFloat = 28, interactive: Bool = false) -> some View {
        if #available(iOS 26, *) {
            self.glassEffect(interactive ? .regular.tint(color.opacity(0.85)).interactive() : .regular.tint(color.opacity(0.85)),
                             in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        } else {
            self.background {
                RoundedRectangle(cornerRadius: radius, style: .continuous).fill(color.gradient)
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(LinearGradient(colors: [.white.opacity(0.22), .clear], startPoint: .top, endPoint: .center))
            }
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(.white.opacity(0.22), lineWidth: 0.75))
            .shadow(color: color.opacity(0.25), radius: 8, y: 4)
        }
    }

    /// Neutral card: glass on iOS 26+, secondary grouped fill before.
    @ViewBuilder func neutralCard(radius: CGFloat = 24) -> some View {
        if #available(iOS 26, *) {
            self.glassEffect(.regular, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        } else {
            self.background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        }
    }

    @ViewBuilder func glassCapsule() -> some View {
        if #available(iOS 26, *) { self.glassEffect(.regular, in: Capsule()) }
        else { self.background(.white.opacity(0.2), in: Capsule()).overlay(Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 0.5)) }
    }

    @ViewBuilder func prominentButton() -> some View {
        if #available(iOS 26, *) { self.buttonStyle(.glassProminent) } else { self.buttonStyle(.borderedProminent) }
    }
    @ViewBuilder func secondaryButton() -> some View {
        if #available(iOS 26, *) { self.buttonStyle(.glass) } else { self.buttonStyle(.bordered) }
    }
}

/// Colour field behind the scroll view, like the soft backdrops of Apple's own apps.
struct AmbientBackdrop: View {
    let color: Color
    var body: some View {
        ZStack {
            Color(.systemGroupedBackground)
            RadialGradient(colors: [color.opacity(0.28), .clear], center: .topLeading, startRadius: 0, endRadius: 460)
            RadialGradient(colors: [color.opacity(0.12), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 380)
        }
        .ignoresSafeArea()
        .animation(Theme.transition, value: color)
    }
}

/// Activity-style ring: the share of the storage that is still free.
struct FreeSpaceRing: View {
    let fraction: Double
    var lineWidth: CGFloat = 18
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = 0.0
    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.22), lineWidth: lineWidth)
            Circle().trim(from: 0, to: max(0.001, min(1, shown)))
                .stroke(AngularGradient(colors: [.white.opacity(0.7), .white], center: .center, startAngle: .degrees(0), endAngle: .degrees(max(1, shown * 360))),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: .black.opacity(0.22), radius: 5, y: 2)
        }
        .padding(lineWidth / 2)
        .onAppear { withAnimation(reduceMotion ? nil : .spring(duration: 0.9, bounce: 0.12).delay(0.15)) { shown = fraction } }
        .onChange(of: fraction) { _, value in withAnimation(reduceMotion ? nil : .spring(duration: 0.7, bounce: 0.1)) { shown = value } }
        .accessibilityHidden(true)
    }
}

enum StorageTone {
    static func palette(for disk: DiskInfo?) -> [Color] {
        guard let disk else { return [.gray, .gray.opacity(0.7)] }
        return disk.available < DiskInfo.lowThreshold ? [.orange, .red] : [.blue, .indigo]
    }
}

/// Disk hero: vivid gradient card with the free-space ring, a verdict and a used / free bar.
struct StorageHero: View {
    let disk: DiskInfo?
    private var palette: [Color] { StorageTone.palette(for: disk) }
    private var low: Bool { (disk?.available ?? .max) < DiskInfo.lowThreshold }
    private var verdict: (String, String) {
        guard let disk else { return ("Consultando…", "hourglass") }
        if low { return ("Queda poco espacio", "exclamationmark.triangle.fill") }
        if disk.freeFraction < 0.15 { return ("Espacio justo", "gauge.with.dots.needle.33percent") }
        return ("Espacio holgado", "checkmark.circle.fill")
    }
    private var figure: (String, String) {
        guard let disk else { return ("—", "") }
        let parts = Format.bytes(disk.available).components(separatedBy: .whitespaces)
        return (parts.first ?? "—", parts.dropFirst().joined(separator: " "))
    }
    private let soft = Color.white.opacity(0.75)
    @ScaledMetric(relativeTo: .largeTitle) private var figureSize = 32

    var body: some View {
        VStack(spacing: 16) {
            ZStack {
                FreeSpaceRing(fraction: disk?.freeFraction ?? 0, lineWidth: 15)
                VStack(spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(figure.0).font(.system(size: figureSize, weight: .bold, design: .rounded)).monospacedDigit().contentTransition(.numericText())
                        Text(figure.1).font(.system(size: 15, weight: .semibold)).foregroundStyle(soft)
                    }.lineLimit(1).minimumScaleFactor(0.6)
                    Text("libres").font(.subheadline.weight(.medium)).foregroundStyle(soft)
                }.padding(.horizontal, 22)
            }
            .frame(width: 148, height: 148)

            VStack(spacing: 12) {
                Label(verdict.0, systemImage: verdict.1)
                    .font(.callout.weight(.semibold))
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .glassCapsule()
                GeometryReader { proxy in
                    HStack(spacing: 3) {
                        Capsule().fill(.white).frame(width: disk == nil ? 0 : max(8, (proxy.size.width - 3) * (1 - (disk?.freeFraction ?? 0))))
                        Capsule().fill(.white.opacity(0.25))
                    }
                }.frame(height: 10).accessibilityHidden(true)
                HStack {
                    legend(.white, "Usado", disk.map { Format.bytes($0.used) } ?? "—")
                    Spacer()
                    legend(.white.opacity(0.35), "Disponible", disk.map { Format.bytes($0.available) } ?? "—")
                }
            }
            Text(UIDevice.current.model + (disk.map { " · \(Format.bytes($0.total))" } ?? ""))
                .font(.footnote).foregroundStyle(soft)
        }
        .foregroundStyle(.white)
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 30, style: .continuous).fill(LinearGradient(colors: palette, startPoint: .topLeading, endPoint: .bottomTrailing)))
        .colorGlass(palette[0], radius: 30)
        .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous)
            .fill(RadialGradient(colors: [.white.opacity(0.22), .clear], center: .topLeading, startRadius: 0, endRadius: 360)).allowsHitTesting(false))
        .animation(Theme.transition, value: disk)
        .accessibilityElement(children: .combine)
    }

    private func legend(_ color: Color, _ title: String, _ value: String) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.caption).foregroundStyle(soft)
                Text(value).font(.subheadline.weight(.semibold)).monospacedDigit()
            }
        }
    }
}

/// Coloured rounded-square glyph, as in Settings.
struct SettingsIcon: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 30
    var body: some View {
        Image(systemName: symbol).font(.system(size: size * 0.55, weight: .semibold)).foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Square thumbnail for a Photos asset, loaded on demand from the local library only.
struct AssetThumbnail: View {
    let id: String
    var size: CGFloat = 48
    var fallback = "photo"
    @Environment(\.displayScale) private var scale
    @State private var image: UIImage?
    var body: some View {
        ZStack {
            Rectangle().fill(Color(.tertiarySystemFill))
            if let image { Image(uiImage: image).resizable().scaledToFill() }
            else { Image(systemName: fallback).foregroundStyle(.secondary) }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.2, style: .continuous))
        .accessibilityHidden(true)
        .task(id: id) { image = await Self.load(id: id, side: size * scale) }
    }

    private static func load(id: String, side: CGFloat) async -> UIImage? {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { return nil }
        return await withCheckedContinuation { continuation in
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.resizeMode = .fast
            options.isNetworkAccessAllowed = false
            PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: side, height: side), contentMode: .aspectFill, options: options) { image, _ in
                continuation.resume(returning: image)
            }
        }
    }
}
