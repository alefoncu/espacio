import SwiftUI
import AppKit
import StorageCore

/// The menu bar panel: the same answer as the home screen, at a glance, with its one button.
struct MenuBarPanel: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @Environment(\.dismiss) private var dismiss

    private var disk: DiskStatus { DiskStatus(available: model.capacity?.available, total: model.capacity?.total) }
    /// What is ticked right now and would free space at once.
    private var freeable: Int64 {
        model.resultItems.filter { model.picked.contains($0.id) && $0.group != .personal }.reduce(0) { $0 + $1.bytes }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                StatusChip(text: disk.verdict.text, symbol: disk.verdict.symbol, color: disk.color)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Figure(text: model.capacity.map { fileBytes($0.available) } ?? "—", size: 34)
                    if let capacity = model.capacity {
                        Text("libres de \(fileBytes(capacity.total))").font(.callout).foregroundStyle(AppTheme.secondary).lineLimit(1)
                    }
                }
            }
            .accessibilityElement(children: .combine)
            if let capacity = model.capacity {
                DiskMeter(used: disk.usedFraction, freeable: Double(freeable) / Double(max(1, capacity.total)), height: 14)
            }
            if model.scanning { working } else { advice; action }
            Divider()
            VStack(spacing: 0) {
                row("Abrir Espacio", "macwindow") { open(.overview) }
                row("Tu disco", "chart.pie") { open(.consumers) }
                row("Historial", "clock.arrow.circlepath") { open(.history) }
                row("Ajustes…", "gearshape") { dismiss(); openSettings(); NSApp.activate(ignoringOtherApps: true) }
                row("Salir de Espacio", "power", shortcut: "q") { NSApp.terminate(nil) }
            }
            .padding(.horizontal, -6)
        }
        .padding(16)
        .frame(width: 300)
        .background(AppTheme.background)
        .tint(AppTheme.brand)
        .onAppear { model.refresh(); model.loadLog() }
    }

    private var working: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(model.executing ? String(localized: "Liberando espacio") : String(localized: "Buscando espacio…")).font(.callout.weight(.semibold))
                Spacer()
                if model.progress > 0 { Text(min(1, model.progress).formatted(.percent.precision(.fractionLength(0)))).font(.callout).monospacedDigit().foregroundStyle(AppTheme.secondary) }
            }
            if model.progress > 0 { ProgressView(value: min(1, model.progress)).tint(AppTheme.brand) }
            else { ProgressView().progressViewStyle(.linear).tint(AppTheme.brand) }
            Button { model.cancel() } label: { Text("Detener").frame(maxWidth: .infinity) }.buttonStyle(.secondaryPill)
        }
    }

    @ViewBuilder private var advice: some View {
        VStack(alignment: .leading, spacing: 3) {
            if freeable > 0 {
                Text("Puedes liberar ahora \(fileBytes(freeable)).").font(.callout.weight(.semibold)).foregroundStyle(AppTheme.mint)
            }
            if let wanted = disk.wanted {
                Text("Para ir holgado te faltan unos \(roundedGB(wanted)).").font(.callout)
            }
            if let last = model.cleaningLog.last, last.measuredBytes > 0 {
                Text("Última limpieza: \(fileBytes(last.measuredBytes)), \(last.date.formatted(.relative(presentation: .named))).")
                    .font(.caption).foregroundStyle(AppTheme.secondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var action: some View {
        Button {
            open(.overview)
            if model.needsAccess { model.permissions() } else { model.requestScan() }
        } label: {
            Text(model.needsAccess && model.accessChecked ? String(localized: "Abrir Ajustes…")
                 : (model.reviews.isEmpty ? String(localized: "Buscar espacio") : String(localized: "Ver lo encontrado")))
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.primaryPill)
    }

    private func row(_ title: LocalizedStringKey, _ symbol: String, shortcut: KeyEquivalent? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol).frame(width: 18).foregroundStyle(AppTheme.secondary)
                Text(title)
                Spacer(minLength: 0)
                if let shortcut { Text("⌘" + String(shortcut.character).uppercased()).font(.caption).foregroundStyle(AppTheme.secondary) }
            }
            .padding(.horizontal, 6).frame(height: 28)
            .rowHover()
        }
        .buttonStyle(.plain)
        .keyboardShortcut(shortcut.map { KeyboardShortcut($0) })
    }

    private func open(_ section: SidebarItem) {
        dismiss()
        openWindow(id: "home")
        NSApp.activate(ignoringOtherApps: true)
        // A window that was closed needs a moment before it can be told where to go.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            NotificationCenter.default.post(name: .storageAutopilotSelectSection, object: section)
        }
    }
}
