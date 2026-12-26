import AppKit
import SwiftUI

// Hallmark · component: Touch Bar · native macOS controls and system typography.
// Pre-emit critique: philosophy 5, hierarchy 4, execution 4, specificity 5, restraint 5, variety 4.
enum TouchBarID: String {
    case navigation, primary, status, viewMode, selection, selectAll, selectNone, keep, close, rescan
    var identifier: NSTouchBarItem.Identifier { .init("local.espacio.touchbar." + rawValue) }
}

struct TouchBarButton: Equatable {
    enum Emphasis { case standard, primary, destructive }
    var id: TouchBarID
    var title: String
    var symbol: String? = nil
    var enabled = true
    var emphasis: Emphasis = .standard
}

struct TouchBarSegments: Equatable {
    var id: TouchBarID
    var labels: [String]
    var symbols: [String] = []
    var selected: Int
    var enabled = true
}

struct TouchBarStatus: Equatable {
    var text: String
    var symbol: String
    /// nil: information; negative: indeterminate; 0...1: measured progress.
    var progress: Double? = nil
    var accessibilityLabel: String? = nil
}

enum TouchBarElement: Equatable {
    case button(TouchBarButton)
    case segments(TouchBarSegments)
    case status(TouchBarStatus)
    case selection(title: String, buttons: [TouchBarButton])
    var id: TouchBarID {
        switch self {
        case .button(let button): button.id
        case .segments(let segments): segments.id
        case .status: .status
        case .selection: .selection
        }
    }
    var structure: String {
        switch self {
        case .button: "button:" + id.rawValue
        case .segments(let value): "segments:" + id.rawValue + ":\(value.labels.count)"
        case .status: "status"
        case .selection(_, let buttons): "selection:" + buttons.map { $0.id.rawValue }.joined(separator: ",")
        }
    }
}

struct TouchBarLayout: Equatable {
    var name: String
    var elements: [TouchBarElement]
    var principal: TouchBarID = .primary
    var customizable = false
}

/// One native bar per window. View updates change the existing controls, including
/// an open selection popover, instead of repeatedly tearing down the Touch Bar.
@MainActor final class NativeTouchBarController: NSObject, NSTouchBarDelegate {
    private(set) var bar = NSTouchBar()
    private(set) var layout = TouchBarLayout(name: "empty", elements: [])
    private var handler: (TouchBarID, Int) -> Void = { _, _ in }
    private var items: [TouchBarID: NSTouchBarItem] = [:]
    private var segments: [TouchBarID: NSSegmentedControl] = [:]
    private var statusView: NativeTouchBarStatusView?
    private var bindings: [ResponderBinding] = []
    private weak var window: NSWindow?

    @MainActor private final class ResponderBinding {
        weak var responder: NSResponder?
        let previous: NSTouchBar?
        init(_ responder: NSResponder) {
            self.responder = responder
            previous = responder.touchBar
        }
    }

    func update(_ next: TouchBarLayout, action: @escaping (TouchBarID, Int) -> Void) {
        handler = action
        let rebuild = layout.name != next.name || layout.elements.map(\.structure) != next.elements.map(\.structure)
        layout = next
        if rebuild {
            for case let popover as NSPopoverTouchBarItem in items.values { popover.dismissPopover(nil) }
            let previous = bar
            items = [:]; segments = [:]; statusView = nil
            bar = NSTouchBar()
            bar.delegate = self
            // The system supplies spacing and the Control Strip; Escape is untouched.
            bar.defaultItemIdentifiers = next.elements.map { $0.id.identifier }
            bar.principalItemIdentifier = next.principal.identifier
            if next.customizable {
                bar.customizationIdentifier = .init("local.espacio.touchbar." + next.name)
                bar.customizationAllowedItemIdentifiers = bar.defaultItemIdentifiers + [.flexibleSpace, .fixedSpaceSmall]
                bar.customizationRequiredItemIdentifiers = [TouchBarID.primary.identifier]
            }
            for binding in bindings where binding.responder?.touchBar === previous {
                binding.responder?.touchBar = bar
            }
        }
        for element in next.elements {
            _ = bar.item(forIdentifier: element.id.identifier)
            configure(element)
        }
    }

    func install(in view: NSView) {
        guard let nextWindow = view.window else { detach(); return }
        guard window !== nextWindow else { return }
        detach()
        window = nextWindow
        var responders: [NSResponder] = [nextWindow]
        if let controller = nextWindow.contentViewController { responders.append(controller) }
        // SwiftUI hosting responders can otherwise shadow window.touchBar with
        // an empty otherItemsProxy. Use the same bar along the hosting ancestors.
        var ancestor = view.superview
        while let current = ancestor {
            responders.append(current)
            ancestor = current.superview
        }
        var seen: Set<ObjectIdentifier> = []
        bindings = responders.filter { seen.insert(ObjectIdentifier($0)).inserted }.map(ResponderBinding.init)
        for binding in bindings { binding.responder?.touchBar = bar }
    }

    func detach() {
        for binding in bindings where binding.responder?.touchBar === bar {
            binding.responder?.touchBar = binding.previous
        }
        bindings = []; window = nil
    }

    func invalidate() {
        detach()
        handler = { _, _ in }
    }

    func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        guard let id = TouchBarID.all.first(where: { $0.identifier == identifier }) else { return nil }
        if let item = items[id] { return item }
        let element = layout.elements.first { $0.id == id }
        let item: NSTouchBarItem
        switch element {
        case .segments(let value):
            let control = NSSegmentedControl(labels: value.labels, trackingMode: .selectOne, target: self, action: #selector(segmentPressed(_:)))
            control.identifier = .init(id.rawValue)
            control.segmentStyle = .separated
            control.setAccessibilityLabel(id == .navigation ? L("Sección") : L("Vista del almacenamiento"))
            for index in value.labels.indices {
                if value.symbols.indices.contains(index) {
                    control.setLabel("", forSegment: index)
                    control.setImage(symbol(value.symbols[index], label: value.labels[index]), forSegment: index)
                    control.setWidth(44, forSegment: index)
                }
                control.setToolTip(value.labels[index], forSegment: index)
            }
            segments[id] = control
            let custom = NSCustomTouchBarItem(identifier: identifier)
            custom.view = control
            custom.customizationLabel = id == .navigation ? L("Secciones") : L("Vista del almacenamiento")
            item = custom
        case .status:
            let custom = NSCustomTouchBarItem(identifier: identifier)
            let view = NativeTouchBarStatusView()
            statusView = view; custom.view = view
            custom.customizationLabel = L("Estado y espacio libre")
            custom.visibilityPriority = .low
            item = custom
        case .selection(_, let buttons):
            let popover = NSPopoverTouchBarItem(identifier: identifier)
            popover.collapsedRepresentationImage = symbol("checklist", label: L("Selección de archivos"))
            popover.customizationLabel = L("Selección de archivos")
            popover.showsCloseButton = true
            popover.popoverTouchBar = NSTouchBar()
            popover.popoverTouchBar.delegate = self
            popover.popoverTouchBar.defaultItemIdentifiers = buttons.map { $0.id.identifier }
            item = popover
        default:
            // Popover children use the same action routing as the main bar.
            let button = NSButtonTouchBarItem(identifier: identifier, title: "", target: self, action: #selector(buttonPressed(_:)))
            button.visibilityPriority = .high
            item = button
        }
        items[id] = item
        return item
    }

    private func configure(_ element: TouchBarElement) {
        switch element {
        case .button(let value): configureButton(value)
        case .segments(let value):
            segments[value.id]?.selectedSegment = value.selected
            segments[value.id]?.isEnabled = value.enabled
        case .status(let value): statusView?.update(value)
        case .selection(let title, let buttons):
            guard let popover = items[.selection] as? NSPopoverTouchBarItem else { return }
            popover.collapsedRepresentationLabel = title
            for button in buttons {
                _ = popover.popoverTouchBar.item(forIdentifier: button.id.identifier)
                configureButton(button)
            }
        }
    }

    private func configureButton(_ value: TouchBarButton) {
        guard let button = items[value.id] as? NSButtonTouchBarItem else { return }
        button.title = value.title
        button.image = value.symbol.flatMap { symbol($0, label: value.title) }
        button.isEnabled = value.enabled
        button.customizationLabel = value.title
        switch value.emphasis {
        case .standard: button.bezelColor = nil
        case .primary: button.bezelColor = .systemBlue
        case .destructive: button.bezelColor = .systemRed
        }
    }

    private func symbol(_ name: String, label: String) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: label)
    }

    @objc private func buttonPressed(_ sender: Any) {
        // AppKit may send either the item or its backing NSButton.
        let item = (sender as? NSButtonTouchBarItem) ?? items.values.compactMap { $0 as? NSButtonTouchBarItem }.first {
            $0.view === (sender as? NSView)
        }
        guard let item, item.isEnabled,
              let id = TouchBarID.all.first(where: { $0.identifier == item.identifier }), items[id] === item else { return }
        if id == .selectAll || id == .selectNone { (items[.selection] as? NSPopoverTouchBarItem)?.dismissPopover(nil) }
        handler(id, -1)
    }

    @objc private func segmentPressed(_ sender: NSSegmentedControl) {
        guard sender.isEnabled, let raw = sender.identifier?.rawValue, let id = TouchBarID(rawValue: raw),
              segments[id] === sender else { return }
        handler(id, sender.selectedSegment)
    }
}

private extension TouchBarID {
    static var all: [Self] { [.navigation, .primary, .status, .viewMode, .selection, .selectAll, .selectNone, .keep, .close, .rescan] }
}

@MainActor private final class NativeTouchBarStatusView: NSStackView {
    private let icon = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private let progress = NSProgressIndicator()

    init() {
        super.init(frame: .zero)
        orientation = .horizontal; alignment = .centerY; spacing = 8
        label.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        progress.style = .bar; progress.controlSize = .small
        progress.minValue = 0; progress.maxValue = 1
        for view in [icon, label, progress] { addArrangedSubview(view) }
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 18),
            icon.heightAnchor.constraint(equalToConstant: 18),
            progress.widthAnchor.constraint(equalToConstant: 64),
            widthAnchor.constraint(lessThanOrEqualToConstant: 230)
        ])
        setAccessibilityElement(true)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(_ state: TouchBarStatus) {
        icon.image = NSImage(systemSymbolName: state.symbol, accessibilityDescription: nil)
        label.stringValue = state.text
        setAccessibilityLabel(state.accessibilityLabel ?? state.text)
        progress.isHidden = state.progress == nil
        if let fraction = state.progress {
            progress.isIndeterminate = fraction < 0
            if fraction < 0 { progress.startAnimation(nil) }
            else { progress.stopAnimation(nil); progress.doubleValue = min(1, max(0, fraction)) }
        } else { progress.stopAnimation(nil) }
    }
}

struct NativeTouchBar: NSViewRepresentable {
    let layout: TouchBarLayout
    var action: (TouchBarID, Int) -> Void
    func makeNSView(context: Context) -> NativeTouchBarAttachment {
        NativeTouchBarAttachment()
    }
    func updateNSView(_ view: NativeTouchBarAttachment, context: Context) {
        view.controller.update(layout, action: action)
        view.controller.install(in: view)
    }
    static func dismantleNSView(_ view: NativeTouchBarAttachment, coordinator: ()) { view.controller.invalidate() }
}

final class NativeTouchBarAttachment: NSView {
    let controller = NativeTouchBarController()
    override var acceptsFirstResponder: Bool { false }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        controller.install(in: self)
    }
}
