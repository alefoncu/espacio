import AppKit
import SwiftUI

/// Isolated AppKit checks: no AppModel, scanning, filesystem mutations or real cleaning.
@main struct TouchBarChecks {
    @MainActor static func main() {
        _ = NSApplication.shared
        let controller = NativeTouchBarController()
        var actions: [(TouchBarID, Int)] = []
        let record: (TouchBarID, Int) -> Void = { actions.append(($0, $1)) }
        var layout = TouchBarLayout(name: "checks", elements: [
            .segments(.init(id: .navigation, labels: ["Limpieza", "Espacio", "Historial"],
                            symbols: ["sparkles", "chart.pie", "clock"], selected: 0)),
            .status(.init(text: "20 GB libres", symbol: "internaldrive")),
            .button(.init(id: .primary, title: "Analizar", symbol: "magnifyingglass", emphasis: .primary))
        ], customizable: true)
        controller.update(layout, action: record)
        let initialBar = controller.bar
        precondition(initialBar.principalItemIdentifier == TouchBarID.primary.identifier)
        precondition(initialBar.customizationRequiredItemIdentifiers.contains(TouchBarID.primary.identifier))
        precondition(initialBar.escapeKeyReplacementItemIdentifier == nil)
        let navigationItem = initialBar.item(forIdentifier: TouchBarID.navigation.identifier) as! NSCustomTouchBarItem
        let navigation = navigationItem.view as! NSSegmentedControl
        let primary = initialBar.item(forIdentifier: TouchBarID.primary.identifier) as! NSButtonTouchBarItem
        precondition(navigation.segmentCount == 3 && navigation.selectedSegment == 0)
        precondition(primary.title == "Analizar" && primary.bezelColor == .systemBlue)
        NSApp.sendAction(primary.action!, to: primary.target, from: primary.view)
        precondition(actions.last?.0 == .primary)
        navigation.selectedSegment = 2
        NSApp.sendAction(navigation.action!, to: navigation.target, from: navigation)
        precondition(actions.last?.0 == .navigation && actions.last?.1 == 2)

        // Repeated state updates retain native item identities and current callbacks.
        layout.elements[0] = .segments(.init(id: .navigation, labels: ["Limpieza", "Espacio", "Historial"],
                                           symbols: ["sparkles", "chart.pie", "clock"], selected: 1))
        layout.elements[1] = .status(.init(text: "Analizando · 42%", symbol: "magnifyingglass", progress: 0.42))
        layout.elements[2] = .button(.init(id: .primary, title: "Detener", enabled: false))
        controller.update(layout, action: record)
        precondition(controller.bar === initialBar)
        precondition(controller.bar.item(forIdentifier: TouchBarID.primary.identifier) === primary)
        precondition(navigation.selectedSegment == 1 && !primary.isEnabled)
        let count = actions.count
        NSApp.sendAction(primary.action!, to: primary.target, from: primary)
        precondition(actions.count == count)

        // Window attachment preserves keyboard focus and restores previous owners.
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 480),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: Text("Touch Bar checks"))
        window.contentView = host
        let attachment = NativeTouchBarAttachment()
        host.addSubview(attachment)
        attachment.controller.detach()
        let previousBar = NSTouchBar()
        let previousHostBar = NSTouchBar()
        window.touchBar = previousBar; host.touchBar = previousHostBar
        let firstResponder = window.firstResponder
        controller.install(in: attachment)
        precondition(window.touchBar === controller.bar && host.touchBar === controller.bar)
        precondition(window.firstResponder === firstResponder)

        // A context change replaces the owned bars in both window and hosting chain.
        let review = TouchBarLayout(name: "review", elements: [
            .button(.init(id: .keep, title: "Conservar")),
            .selection(title: "0 seleccionados", buttons: [
                .init(id: .selectAll, title: "Seleccionar todo"),
                .init(id: .selectNone, title: "Deseleccionar todo", enabled: false)
            ]),
            .status(.init(text: "0 KB", symbol: "doc.on.doc")),
            .button(.init(id: .primary, title: "Eliminar definitivamente", enabled: false, emphasis: .destructive))
        ])
        controller.update(review, action: record)
        precondition(controller.bar !== initialBar && window.touchBar === controller.bar && host.touchBar === controller.bar)
        let popover = controller.bar.item(forIdentifier: TouchBarID.selection.identifier) as! NSPopoverTouchBarItem
        let all = popover.popoverTouchBar.item(forIdentifier: TouchBarID.selectAll.identifier) as! NSButtonTouchBarItem
        let none = popover.popoverTouchBar.item(forIdentifier: TouchBarID.selectNone.identifier) as! NSButtonTouchBarItem
        precondition(popover.showsCloseButton && !none.isEnabled)
        NSApp.sendAction(all.action!, to: all.target, from: all.view)
        precondition(actions.last?.0 == .selectAll)
        let delete = controller.bar.item(forIdentifier: TouchBarID.primary.identifier) as! NSButtonTouchBarItem
        precondition(!delete.isEnabled && delete.bezelColor == .systemRed)
        var selected = review
        selected.elements[1] = .selection(title: "3 seleccionados", buttons: [
            .init(id: .selectAll, title: "Seleccionar todo", enabled: false),
            .init(id: .selectNone, title: "Deseleccionar todo")
        ])
        selected.elements[3] = .button(.init(id: .primary, title: "Eliminar definitivamente", enabled: true, emphasis: .destructive))
        controller.update(selected, action: record)
        precondition(controller.bar.item(forIdentifier: TouchBarID.selection.identifier) === popover)
        precondition(popover.collapsedRepresentationLabel == "3 seleccionados" && none.isEnabled && !all.isEnabled && delete.isEnabled)
        controller.detach()
        precondition(window.touchBar === previousBar && host.touchBar === previousHostBar)

        // Unmounting one owner must not overwrite a newer owner's bar.
        controller.install(in: attachment)
        let newerBar = NSTouchBar()
        window.touchBar = newerBar
        controller.invalidate()
        precondition(window.touchBar === newerBar && host.touchBar === previousHostBar)
        let beforeInvalidation = actions.count
        NSApp.sendAction(delete.action!, to: delete.target, from: delete)
        precondition(actions.count == beforeInvalidation)
        print("PASS: native items, target-actions, selection, in-place updates, focus, ownership and teardown")
    }
}
