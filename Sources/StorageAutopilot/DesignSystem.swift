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

extension View {
    /// Prominent button: glass on macOS 26+, bordered-prominent before.
    @ViewBuilder func prominentButton() -> some View {
        if #available(macOS 26, *) { self.buttonStyle(.glassProminent) } else { self.buttonStyle(.borderedProminent) }
    }
    @ViewBuilder func secondaryButton() -> some View {
        if #available(macOS 26, *) { self.buttonStyle(.glass) } else { self.buttonStyle(.bordered) }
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

