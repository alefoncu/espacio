import SwiftUI
import AppKit

// «Aire»: the disk is told with three materials — occupied, what can be given back, and free — with the same
// colours in every screen and in the widget. One button shape, one card, one place for the main action.
enum AppTheme {
    private static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua])
            let value = isDark == .darkAqua || isDark == .accessibilityHighContrastDarkAqua ? dark : light
            return NSColor(srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255, blue: CGFloat(value & 0xFF) / 255, alpha: 1)
        })
    }
    static let background = dynamic(0xF6F7F9, 0x17191E)
    static let surface = dynamic(0xFFFFFF, 0x21242B)
    static let brand = dynamic(0x2F55D4, 0x8AA2FF)
    static let onBrand = dynamic(0xFFFFFF, 0x10131A)
    static let mint = dynamic(0x0B7A5C, 0x4FD6AE)
    static let amber = dynamic(0x8F5300, 0xFFB454)
    static let destructive = dynamic(0xC0232C, 0xFF7A7A)
    static let used = dynamic(0xB9BEC9, 0x4A505E)
    static let ink = dynamic(0x171A21, 0xF2F4F8)
    static let secondary = dynamic(0x5C6270, 0xA7AEBC)
    static let rule = Color.primary.opacity(0.09)

    static let title = Font.title2.weight(.semibold)
    // One motion vocabulary: quick feedback and content changes.
    static let feedback = Animation.snappy(duration: 0.22)
    static let transition = Animation.smooth(duration: 0.3)

    /// Width of the reading column in every screen.
    static let column: CGFloat = 640
}

// MARK: - Buttons

struct PillButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, destructive }
    var kind: Kind = .primary
    var minWidth: CGFloat? = nil
    func makeBody(configuration: Configuration) -> some View { Pill(configuration: configuration, kind: kind, minWidth: minWidth) }

    private struct Pill: View {
        let configuration: Configuration
        let kind: Kind
        let minWidth: CGFloat?
        @Environment(\.isEnabled) private var enabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.colorSchemeContrast) private var contrast
        @State private var hovering = false
        private var fill: Color {
            switch kind {
            case .primary: AppTheme.brand
            case .secondary: AppTheme.surface
            case .destructive: AppTheme.destructive
            }
        }
        private var foreground: Color { kind == .secondary ? AppTheme.ink : AppTheme.onBrand }
        var body: some View {
            configuration.label
                .font(.system(size: 14, weight: .semibold)).monospacedDigit().lineLimit(1)
                .foregroundStyle(enabled ? foreground : AppTheme.secondary)
                .padding(.horizontal, 20)
                .frame(minWidth: minWidth, minHeight: 36)
                .background(Capsule().fill(enabled ? fill : AppTheme.used.opacity(0.4)))
                .overlay(Capsule().strokeBorder(kind == .secondary ? Color.primary.opacity(contrast == .increased ? 0.6 : 0.16) : .clear, lineWidth: 1))
                .brightness(configuration.isPressed ? -0.08 : (hovering && enabled ? 0.05 : 0))
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
                .contentShape(Capsule())
                .onHover { hovering = $0 }
                .animation(reduceMotion ? nil : AppTheme.feedback, value: configuration.isPressed)
        }
    }
}

extension ButtonStyle where Self == PillButtonStyle {
    static var primaryPill: PillButtonStyle { PillButtonStyle(kind: .primary) }
    static var secondaryPill: PillButtonStyle { PillButtonStyle(kind: .secondary) }
    static var destructivePill: PillButtonStyle { PillButtonStyle(kind: .destructive) }
    static func pill(_ kind: PillButtonStyle.Kind, minWidth: CGFloat) -> PillButtonStyle { PillButtonStyle(kind: kind, minWidth: minWidth) }
}

// MARK: - Surfaces

struct CardSurface: ViewModifier {
    var tint: Color? = nil
    @Environment(\.colorSchemeContrast) private var contrast
    func body(content: Content) -> some View {
        content
            .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(tint?.opacity(0.55) ?? (contrast == .increased ? Color.primary.opacity(0.5) : AppTheme.rule), lineWidth: 1))
    }
}
extension View { func card(tint: Color? = nil) -> some View { modifier(CardSurface(tint: tint)) } }

/// The one place for the main action: a bar pinned to the bottom of every screen.
struct ActionBar<Buttons: View>: View {
    let note: String
    var symbol = "lock.shield"
    var detail: String? = nil
    @ViewBuilder var buttons: Buttons
    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(AppTheme.rule).frame(height: 1)
            HStack(spacing: 12) {
                Image(systemName: symbol).foregroundStyle(AppTheme.secondary).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(note).font(.callout).foregroundStyle(AppTheme.secondary).monospacedDigit()
                    if let detail { Text(detail).font(.caption).foregroundStyle(AppTheme.secondary) }
                }.fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                buttons.fixedSize()
            }
            .padding(.horizontal, 20).frame(minHeight: 68)
        }
        .background(AppTheme.surface)
    }
}

/// A screen: a centred column that scrolls when it has to, and the action bar underneath.
struct Screen<Content: View, Footer: View>: View {
    var centred = true
    var spacing: CGFloat = 24
    @ViewBuilder var content: Content
    @ViewBuilder var footer: Footer
    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: spacing) { content }
                    .frame(maxWidth: AppTheme.column)
                    .padding(.horizontal, 32).padding(.vertical, 24)
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: centred ? .center : .top)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { footer }
        .background(AppTheme.background)
    }
}

// MARK: - Data

/// Big rounded figure, the protagonist of each screen.
struct Figure: View {
    let text: String
    var size: CGFloat = 56
    var color: Color = AppTheme.ink
    var body: some View {
        Text(text).font(.system(size: size, weight: .bold, design: .rounded)).monospacedDigit()
            .foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.5).contentTransition(.numericText())
    }
}

/// Verdict in words, with the colour only as a support.
struct StatusChip: View {
    let text: String
    let symbol: String
    let color: Color
    var body: some View {
        Label(text, systemImage: symbol)
            .font(.system(size: 13, weight: .semibold)).foregroundStyle(color)
            .padding(.horizontal, 12).padding(.vertical, 5)
            .background(color.opacity(0.14), in: Capsule())
    }
}

/// The disk in one bar. `used` and `freeable` are fractions of the whole disk; `freeable` is part of what is used.
struct DiskMeter: View {
    let used: Double
    var freeable: Double = 0
    var height: CGFloat = 24
    var legend: [(label: String, color: Color, hollow: Bool)] = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func percent(_ value: Double) -> String { min(1, max(0, value)).formatted(.percent.precision(.fractionLength(0))) }

    var body: some View {
        VStack(spacing: 10) {
            GeometryReader { geo in
                let total = geo.size.width
                // Never thinner than it can be seen: one or two gigabytes of a large disk would be a hairline.
                let mint = freeable > 0 ? max(10, total * min(1, freeable)) : 0
                let free = max(height / 2, total * max(0, 1 - used))
                let grey = max(0, total - mint - free - (mint > 0 ? 4 : 2))
                HStack(spacing: 2) {
                    Rectangle().fill(AppTheme.used).frame(width: grey)
                    if mint > 0 { Rectangle().fill(AppTheme.mint).frame(width: mint) }
                    UnevenRoundedRectangle(bottomTrailingRadius: 8, topTrailingRadius: 8, style: .continuous)
                        .strokeBorder(AppTheme.brand, lineWidth: 2)
                }
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .frame(height: height)
            .animation(reduceMotion ? nil : .smooth(duration: 0.6), value: used)
            .animation(reduceMotion ? nil : .smooth(duration: 0.4), value: freeable)
            if !legend.isEmpty {
                HStack(spacing: 18) {
                    ForEach(legend, id: \.label) { item in
                        HStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(item.hollow ? Color.clear : item.color)
                                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(item.color, lineWidth: item.hollow ? 2 : 0))
                                .frame(width: 10, height: 10)
                            Text(item.label).font(.caption).foregroundStyle(AppTheme.secondary).monospacedDigit()
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Espacio en disco"))
        .accessibilityValue(legend.isEmpty
            ? Text("Ocupado \(percent(used)), liberable \(percent(freeable))")
            : Text(legend.map(\.label).joined(separator: ", ")))
    }
}

/// Byte size aligned to the trailing edge of a row.
struct SizeText: View {
    let text: String
    var body: some View {
        Text(text).font(.body).monospacedDigit().foregroundStyle(AppTheme.ink).lineLimit(1)
    }
}

/// Icon + title + explanation at the top of every sheet.
struct SheetHeader: View {
    let symbol: String
    let title: String
    var subtitle: String? = nil
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.system(size: 28)).foregroundStyle(AppTheme.brand)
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

/// Soft rounded highlight behind a list row under the pointer.
struct RowHover: ViewModifier {
    @State private var hovering = false
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(hovering ? 0.05 : 0)).padding(.horizontal, -6).padding(.vertical, -2))
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .animation(AppTheme.feedback, value: hovering)
    }
}
extension View { func rowHover() -> some View { modifier(RowHover()) } }
