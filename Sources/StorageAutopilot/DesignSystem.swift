import SwiftUI
import AppKit
import StorageCore

// Native macOS: semantic system colours, the user's accent colour, SF Pro text styles and standard controls.
enum AppTheme {
    static let background = Color(nsColor: .windowBackgroundColor)
    static let surface = Color(nsColor: .controlBackgroundColor)
    static let ink = Color.primary
    static let secondary = Color.secondary
    static let rule = Color(nsColor: .separatorColor)
    static let accent = Color.accentColor
    static let control = Color.accentColor
    static let destructive = Color.red
    static let track = Color(nsColor: .quaternaryLabelColor)
    static let onAccent = Color.white
    static let title = Font.title2.weight(.semibold)
    static let body = Font.body
    static let caption = Font.callout
    // One motion vocabulary: quick feedback, content changes, and entrances.
    static let feedback = Animation.snappy(duration: 0.22)
    static let transition = Animation.smooth(duration: 0.3)
    static let entrance = Animation.spring(duration: 0.5, bounce: 0.1)
}

/// Grouped content box, like the rounded groups in System Settings.
struct CardSurface: ViewModifier {
    var selected = false
    func body(content: Content) -> some View {
        content.background(selected ? AnyShapeStyle(Color.accentColor.opacity(0.08)) : AnyShapeStyle(.background.secondary),
                           in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(selected ? Color.accentColor.opacity(0.5) : AppTheme.rule.opacity(0.6), lineWidth: 0.5))
    }
}
extension View { func card(selected: Bool = false) -> some View { modifier(CardSurface(selected: selected)) } }

/// Byte size aligned to the trailing edge of a row.
struct SizeText: View {
    let text: String
    var body: some View {
        Text(text).font(.body).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
    }
}

/// Icon + title + explanation at the top of every sheet.
struct SheetHeader: View {
    let symbol: String
    let title: String
    var subtitle: String? = nil
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.system(size: 28)).foregroundStyle(Color.accentColor)
                .symbolRenderingMode(.hierarchical)
                .frame(width: 36, height: 36).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(LocalizedStringKey(title)).font(AppTheme.title)
                if let subtitle {
                    Text(LocalizedStringKey(subtitle)).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

/// Standard sheet backdrop.
struct SheetBackground: View {
    var body: some View { AppTheme.background.ignoresSafeArea() }
}

/// Coloured rounded-square glyph, as in the System Settings sidebar.
struct SettingsIcon: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 20
    var body: some View {
        Image(systemName: symbol).font(.system(size: size * 0.55, weight: .semibold)).foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Widget-like surface: Liquid Glass on macOS 26+, soft fill with a hairline edge before.
struct WidgetSurface: ViewModifier {
    var tint: Color? = nil
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @ViewBuilder func body(content: Content) -> some View {
        if reduceTransparency || contrast == .increased {
            // Reducir transparencia o Aumentar contraste: superficie opaca con borde bien visible.
            content
                .background {
                    RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(nsColor: .controlBackgroundColor))
                    if let tint { RoundedRectangle(cornerRadius: 18, style: .continuous).fill(tint.opacity(0.12)) }
                }
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.primary.opacity(contrast == .increased ? 0.65 : 0.25), lineWidth: contrast == .increased ? 1.5 : 1))
        } else if #available(macOS 26, *) {
            content.glassEffect(.regular.tint(tint?.opacity(0.22)), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        } else {
            content
                .background {
                    RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.background.secondary)
                    if let tint {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(LinearGradient(colors: [tint.opacity(0.22), tint.opacity(0.04)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    }
                }
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.16), AppTheme.rule.opacity(0.35)], startPoint: .top, endPoint: .bottom), lineWidth: 0.75))
                .shadow(color: .black.opacity(0.10), radius: 10, y: 4)
        }
    }
}
extension View { func widget(tint: Color? = nil) -> some View { modifier(WidgetSurface(tint: tint)) } }

/// Coloured glass (or gradient before macOS 26) with a continuous corner radius.
struct ColorGlass: ViewModifier {
    let color: Color
    var radius: CGFloat = 22
    var interactive = false
    var hovering = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @ViewBuilder func body(content: Content) -> some View {
        if reduceTransparency || contrast == .increased {
            // Color opaco y algo más oscuro para que el texto blanco conserve el contraste.
            content
                .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(color.gradient).brightness(-0.12))
                .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(.white.opacity(contrast == .increased ? 0.9 : 0.4), lineWidth: contrast == .increased ? 1.5 : 1))
        } else if #available(macOS 26, *) {
            content.glassEffect(interactive ? .regular.tint(color.opacity(0.85)).interactive() : .regular.tint(color.opacity(0.85)),
                                in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        } else {
            content
                .background {
                    RoundedRectangle(cornerRadius: radius, style: .continuous).fill(color.gradient)
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(LinearGradient(colors: [.white.opacity(0.22), .clear], startPoint: .top, endPoint: .center))
                }
                .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(.white.opacity(0.22), lineWidth: 0.75))
                .shadow(color: color.opacity(hovering ? 0.45 : 0.25), radius: hovering ? 14 : 8, y: hovering ? 7 : 4)
        }
    }
}
struct GlassCapsule: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @ViewBuilder func body(content: Content) -> some View {
        if reduceTransparency || contrast == .increased {
            content.background(Color.black.opacity(0.35), in: Capsule()).overlay(Capsule().strokeBorder(.white.opacity(0.8), lineWidth: 1))
        } else if #available(macOS 26, *) { content.glassEffect(.regular, in: Capsule()) }
        else { content.background(.white.opacity(0.2), in: Capsule()).overlay(Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 0.5)) }
    }
}
extension View {
    func colorGlass(_ color: Color, radius: CGFloat = 22, interactive: Bool = false, hovering: Bool = false) -> some View {
        modifier(ColorGlass(color: color, radius: radius, interactive: interactive, hovering: hovering))
    }
    /// Small translucent label background (capsule).
    func glassCapsule() -> some View { modifier(GlassCapsule()) }
    /// Prominent button: glass on macOS 26+, bordered-prominent before.
    @ViewBuilder func prominentButton() -> some View {
        if #available(macOS 26, *) { self.buttonStyle(.glassProminent) } else { self.buttonStyle(.borderedProminent) }
    }
    @ViewBuilder func secondaryButton() -> some View {
        if #available(macOS 26, *) { self.buttonStyle(.glass) } else { self.buttonStyle(.bordered) }
    }
}

/// Activity-style ring: the share of the disk that is still free.
struct FreeSpaceRing: View {
    let fraction: Double
    let color: Color
    var track: Color? = nil
    var lineWidth: CGFloat = 18
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = 0.0
    var body: some View {
        ZStack {
            Circle().stroke(track ?? color.opacity(0.16), lineWidth: lineWidth)
            Circle().trim(from: 0, to: max(0.001, min(1, shown)))
                .stroke(AngularGradient(colors: [color.opacity(0.7), color], center: .center, startAngle: .degrees(0), endAngle: .degrees(max(1, shown * 360))),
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

/// Disk hero: vivid gradient card (like Fitness / Weather) with the free-space ring, volume details and a used/free bar.
struct StorageMeter: View {
    let available: Int64?
    let total: Int64?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var freeFraction: Double { min(1, max(0, Double(available ?? 0) / Double(max(1, total ?? 1)))) }
    private func bytes(_ value: Int64) -> String { ByteCountFormatter.string(fromByteCount: value, countStyle: .decimal) }
    private var used: Int64? { available.flatMap { free in total.map { max(0, $0 - free) } } }
    private var low: Bool { (available ?? Int64.max) < LowSpaceMonitor.threshold }
    private var palette: [Color] {
        if total == nil { return [Color.gray, Color.gray.opacity(0.7)] }
        return low ? [Color.orange, Color.red]
                   : [Color.blue, Color.indigo]
    }
    private var verdict: (text: String, symbol: String) {
        if low { return (String(localized: "Queda poco espacio"), "exclamationmark.triangle.fill") }
        if freeFraction < 0.15 { return (String(localized: "Espacio justo"), "gauge.with.dots.needle.33percent") }
        return (String(localized: "Espacio holgado"), "checkmark.circle.fill")
    }
    private var volumeName: String { FileManager.default.displayName(atPath: "/") }
    private var figure: (value: String, unit: String) {
        guard let available else { return ("—", "") }
        let parts = bytes(available).split(separator: " ", maxSplits: 1).map(String.init)
        return (parts.first ?? "—", parts.count > 1 ? parts[1] : "")
    }
    private let soft = Color.white.opacity(0.75)
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 24) { ring.frame(width: 160, height: 160); details }
            VStack(alignment: .leading, spacing: 20) { ring.frame(width: 160, height: 160).frame(maxWidth: .infinity); details }
        }
        .foregroundStyle(.white)
        .padding(22)
        .background {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(LinearGradient(colors: palette, startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .colorGlass(palette[0], radius: 26)
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous)
            .fill(RadialGradient(colors: [.white.opacity(0.22), .clear], center: .topLeading, startRadius: 0, endRadius: 380)).allowsHitTesting(false))
        .animation(reduceMotion ? nil : AppTheme.transition, value: available)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Espacio libre en \(volumeName)"))
        .accessibilityValue(Text(spoken))
    }
    /// Una sola frase para VoiceOver: el anillo y la barra son gráficos y no se leen por separado.
    private var spoken: String {
        guard let available, let total else { return String(localized: "Consultando el disco") }
        let percent = freeFraction.formatted(.percent.precision(.fractionLength(0)))
        return String(localized: "\(bytes(available)) libres de \(bytes(total)), el \(percent). \(verdict.text)")
    }
    private var ring: some View {
        ZStack {
            FreeSpaceRing(fraction: total == nil ? 0 : freeFraction, color: .white, track: .white.opacity(0.22))
            VStack(spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(figure.value).font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit()
                        .contentTransition(.numericText())
                    Text(figure.unit).font(.system(size: 17, weight: .semibold)).foregroundStyle(soft)
                }.lineLimit(1).minimumScaleFactor(0.6)
                Text("libres").font(.subheadline.weight(.medium)).foregroundStyle(soft)
            }.padding(.horizontal, 22)
        }
    }
    private var details: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: "/")).resizable().frame(width: 44, height: 44)
                    .shadow(color: .black.opacity(0.25), radius: 4, y: 2).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(volumeName).font(.title2.weight(.semibold))
                    Text(total.map { String(localized: "Capacidad \(bytes($0))") } ?? String(localized: "Consultando el disco…")).font(.callout).foregroundStyle(soft)
                }
                Spacer(minLength: 0)
            }
            if total != nil {
                Label(verdict.text, systemImage: verdict.symbol)  // símbolo + texto: no depende solo del color
                    .font(.callout.weight(.semibold))
                    .padding(.horizontal, 11).padding(.vertical, 5)
                    .glassCapsule()
            }
            GeometryReader { geometry in
                HStack(spacing: 3) {
                    Capsule().fill(.white)
                        .frame(width: total == nil ? 0 : max(8, (geometry.size.width - 3) * (1 - freeFraction)))
                    Capsule().fill(.white.opacity(0.25))
                }
            }.frame(height: 10).accessibilityHidden(true)
            HStack(spacing: 16) {
                legend(.white, "Usado", used.map(bytes) ?? "—")
                legend(.white.opacity(0.35), "Disponible", available.map(bytes) ?? "—")
                Spacer(minLength: 0)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func legend(_ color: Color, _ title: String, _ value: String) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(LocalizedStringKey(title)).foregroundStyle(soft)
            Text(value).fontWeight(.semibold).monospacedDigit()
        }.font(.caption)
    }
}

/// Large colour tile with a white glyph, like a Shortcuts card.
struct ShortcutTile: View {
    let symbol: String
    let color: Color
    let title: String
    let subtitle: String
    let action: () -> Void
    @State private var hovering = false
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Image(systemName: symbol).font(.system(size: 26, weight: .semibold)).symbolRenderingMode(.hierarchical)
                        .shadow(color: .black.opacity(0.18), radius: 3, y: 1.5)
                    Spacer()
                    Image(systemName: "arrow.up.right").font(.footnote.weight(.bold)).foregroundStyle(.white.opacity(0.7))
                        .offset(x: hovering ? 2 : 0, y: hovering ? -2 : 0)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(LocalizedStringKey(title)).font(.headline)
                    Text(LocalizedStringKey(subtitle)).font(.caption).foregroundStyle(.white.opacity(0.8)).lineLimit(2).multilineTextAlignment(.leading)
                }
            }
            .foregroundStyle(.white)
            .padding(16).frame(maxWidth: .infinity, minHeight: 104, alignment: .leading)
            .colorGlass(color, radius: 20, interactive: true, hovering: hovering)
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(Text(LocalizedStringKey(title))).accessibilityHint(Text(LocalizedStringKey(subtitle)))
        .onHover { hovering = $0 }
        .scaleEffect(hovering ? 1.015 : 1)
        .animation(AppTheme.feedback, value: hovering)
    }
}

/// Big rounded figure with a caption, as in Fitness summaries.
struct StatTile: View {
    let title: String
    let value: String
    let note: String
    let color: Color
    var symbol: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).foregroundStyle(color).symbolRenderingMode(.hierarchical) }
                Text(LocalizedStringKey(title)).foregroundStyle(.secondary)
            }.font(.subheadline.weight(.semibold))
            Text(value).font(.system(size: 26, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(LocalizedStringKey(note)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .widget()
        .hoverLift(1.02)
        .accessibilityElement(children: .combine)
    }
}

/// Soft colour fields behind the content, so the glass above has something to refract.
struct AmbientBackdrop: View {
    let tint: Color
    var body: some View {
        ZStack {
            AppTheme.background
            RadialGradient(colors: [tint.opacity(0.22), .clear], center: .topLeading, startRadius: 0, endRadius: 560)
            RadialGradient(colors: [tint.opacity(0.08), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 460)
        }.ignoresSafeArea().animation(.easeInOut(duration: 0.6), value: tint)
    }
}

/// Compact disk summary pinned to the bottom of the sidebar.
struct SidebarStorageFooter: View {
    let available: Int64?
    let total: Int64?
    private var freeFraction: Double { min(1, max(0, Double(available ?? 0) / Double(max(1, total ?? 1)))) }
    private var low: Bool { (available ?? Int64.max) < LowSpaceMonitor.threshold }
    private var tone: Color { low ? .orange : .accentColor }
    var body: some View {
        if let available, total != nil {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    SettingsIcon(symbol: "internaldrive.fill", color: .gray, size: 18)
                    Text(FileManager.default.displayName(atPath: "/")).fontWeight(.semibold)
                    Spacer(minLength: 0)
                    // Con poco espacio, un símbolo además del color naranja (Diferenciar sin color).
                    if low { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                }.font(.caption)
                ProgressView(value: 1 - freeFraction).tint(tone)
                Text("\(ByteCountFormatter.string(fromByteCount: available, countStyle: .decimal)) libres")
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .widget()
            .padding(10)
            .accessibilityElement(children: .combine)
        }
    }
}

/// Plain button that dips slightly while pressed, as Apple's tiles do.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .brightness(configuration.isPressed ? -0.04 : 0)
            .animation(AppTheme.feedback, value: configuration.isPressed)
    }
}

/// Fades and lifts content into place, staggered by `delay`. Skipped with Reduce Motion.
struct AppearEffect: ViewModifier {
    let delay: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    func body(content: Content) -> some View {
        content
            .opacity(shown || reduceMotion ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 10)
            .onAppear { withAnimation(AppTheme.entrance.delay(delay)) { shown = true } }
    }
}
extension View { func appear(_ delay: Double = 0) -> some View { modifier(AppearEffect(delay: delay)) } }

/// Hover feedback for any control: a springy lift, optional glow, and a brightness nudge. Skipped with Reduce Motion.
struct HoverLift: ViewModifier {
    let scale: CGFloat
    var glow: Color? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false
    func body(content: Content) -> some View {
        let active = hovering && enabled
        content
            .scaleEffect(active && !reduceMotion ? scale : 1)
            .brightness(active ? 0.04 : 0)
            .shadow(color: (glow ?? .clear).opacity(active ? 0.4 : 0), radius: active ? 12 : 0, y: active ? 4 : 0)
            .onHover { hovering = $0 }
            .animation(reduceMotion ? nil : AppTheme.feedback, value: active)
    }
}

/// Soft rounded highlight behind a list row under the pointer.
struct RowHover: ViewModifier {
    @State private var hovering = false
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.accentColor.opacity(hovering ? 0.10 : 0)).padding(.horizontal, -6).padding(.vertical, -2))
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .animation(AppTheme.feedback, value: hovering)
    }
}
extension View {
    func hoverLift(_ scale: CGFloat = 1.04, glow: Color? = nil) -> some View { modifier(HoverLift(scale: scale, glow: glow)) }
    func rowHover() -> some View { modifier(RowHover()) }
}

/// A small burst of sparkles when something good finishes. Purely a reward; skipped with Reduce Motion.
struct SparkleBurst: View {
    let trigger: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var t: CGFloat = 0
    private let colors: [Color] = [.yellow, .mint, .white, .green]
    private var pulse: CGFloat { CGFloat(sin(Double(t) * Double.pi)) }
    var body: some View {
        ZStack {
            ForEach(0..<9, id: \.self) { i in
                let angle = Double(i) / 9 * 2 * Double.pi + 0.3
                let reach = CGFloat(34 + (i % 3) * 12)
                Image(systemName: "sparkle").font(.system(size: CGFloat(9 + (i % 3) * 3), weight: .bold))
                    .foregroundStyle(colors[i % colors.count])
                    .offset(x: cos(angle) * reach * t, y: sin(angle) * reach * t)
                    .scaleEffect(0.6 + 0.6 * pulse)
                    .opacity(Double(pulse))
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
        .onChange(of: trigger) { _, on in
            guard on, !reduceMotion else { return }
            t = 0
            withAnimation(.easeOut(duration: 0.9)) { t = 1 }
        }
    }
}
