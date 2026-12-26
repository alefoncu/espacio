import SwiftUI
import AppKit
import QuickLookUI
import ServiceManagement
import WidgetKit
import StorageCore

// MARK: - Preferencias

/// Claves de UserDefaults compartidas entre la ventana, Ajustes y la barra de menús.
enum Prefs {
    static let haptics = "feedbackHaptics"
    static let sound = "feedbackSound"
    static let dockBadge = "dockBadge"
    static let menuBar = "menuBarExtra"
    static let thresholdGB = "lowSpaceThresholdGB"
    static let onboardingDone = "onboardingDone"
    static let hiddenItems = "hiddenListItems"

    static func bool(_ key: String, default value: Bool) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? value
    }
    static var thresholdBytes: Int64 {
        let gb = UserDefaults.standard.object(forKey: thresholdGB) as? Int ?? 10
        return Int64(max(1, gb)) * 1_000_000_000
    }
}

// MARK: - Respuesta háptica y sonora

/// Háptica del trackpad y un sonido breve; ambos se pueden desactivar en Ajustes.
@MainActor enum Feedback {
    enum Kind { case tap, success, warning }
    private static var lastSound = Date.distantPast
    static func play(_ kind: Kind) {
        if Prefs.bool(Prefs.haptics, default: true) {
            NSHapticFeedbackManager.defaultPerformer.perform(kind == .tap ? .alignment : .levelChange, performanceTime: .now)
        }
        guard kind == .success, Prefs.bool(Prefs.sound, default: true), Date().timeIntervalSince(lastSound) > 2 else { return }
        lastSound = Date()
        if let sound = NSSound(named: NSSound.Name("Glass")) { sound.volume = 0.5; sound.play() }
    }
}

// MARK: - Dock

/// Icono del Dock con barra de progreso y, con poco espacio, la cifra libre en la insignia.
final class DockProgressView: NSView {
    var fraction: Double = 0
    override func draw(_ dirtyRect: NSRect) {
        NSApp.applicationIconImage.draw(in: bounds)
        let track = NSRect(x: bounds.width * 0.1, y: bounds.height * 0.07, width: bounds.width * 0.8, height: bounds.height * 0.1)
        NSColor.black.withAlphaComponent(0.45).setFill()
        NSBezierPath(roundedRect: track, xRadius: track.height / 2, yRadius: track.height / 2).fill()
        var filled = track
        filled.size.width = max(track.height, track.width * CGFloat(min(1, max(0, fraction))))
        NSColor.controlAccentColor.setFill()
        NSBezierPath(roundedRect: filled, xRadius: track.height / 2, yRadius: track.height / 2).fill()
    }
}

@MainActor enum DockStatus {
    private static let view = DockProgressView(frame: NSRect(x: 0, y: 0, width: 128, height: 128))
    static func update(scanning: Bool, progress: Double, available: Int64?) {
        let tile = NSApp.dockTile
        if Prefs.bool(Prefs.dockBadge, default: true), let available, available < Prefs.thresholdBytes {
            tile.badgeLabel = ByteCountFormatter.string(fromByteCount: available, countStyle: .decimal).replacingOccurrences(of: " ", with: "")
        } else { tile.badgeLabel = nil }
        if scanning {
            view.fraction = progress > 0 ? progress : 0.03
            tile.contentView = view
        } else { tile.contentView = nil }
        tile.display()
    }
}

// MARK: - Vista previa y acciones sobre archivos

/// Quick Look (barra espaciadora), como en el Finder.
@MainActor final class QuickLookCenter: NSObject, @preconcurrency QLPreviewPanelDataSource {
    static let shared = QuickLookCenter()
    private var items: [NSURL] = []
    func toggle(_ url: URL) {
        guard let panel = QLPreviewPanel.shared() else { return }
        if panel.isVisible, items.first == url as NSURL { panel.orderOut(nil); return }
        items = [url as NSURL]
        panel.dataSource = self
        panel.reloadData()
        panel.makeKeyAndOrderFront(nil)
    }
    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { items.count }
    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! { items[index] }
}

@MainActor enum FileActions {
    static func reveal(_ url: URL) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    static func copyPath(_ url: URL) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.path, forType: .string)
    }
    static func openInTerminal(_ url: URL) {
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
        let folder = exists && isDirectory.boolValue ? url : url.deletingLastPathComponent()
        guard let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else { return }
        NSWorkspace.shared.open([folder], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration())
    }
}

/// Elementos que el usuario ha ocultado de las listas de «Lo que más ocupa». Solo afecta a la vista, nunca a los archivos.
enum HiddenItems {
    static func load() -> Set<String> { Set(UserDefaults.standard.stringArray(forKey: Prefs.hiddenItems) ?? []) }
    static func save(_ paths: Set<String>) { UserDefaults.standard.set(Array(paths).sorted(), forKey: Prefs.hiddenItems) }
}

/// Menú contextual, atajos de teclado, arrastre y acciones de accesibilidad para una fila que representa un archivo.
struct FileRowBehavior: ViewModifier {
    let url: URL
    var draggable = true
    var keys = true
    var onHide: (() -> Void)? = nil
    func body(content: Content) -> some View {
        content
            .contextMenu {
                Button("Vista previa", systemImage: "eye") { QuickLookCenter.shared.toggle(url) }
                Button("Mostrar en Finder", systemImage: "magnifyingglass") { FileActions.reveal(url) }
                Button("Copiar ruta", systemImage: "doc.on.doc") { FileActions.copyPath(url) }
                Button("Abrir en Terminal", systemImage: "terminal") { FileActions.openInTerminal(url) }
                if let onHide {
                    Divider()
                    Button("Ocultar de esta lista", systemImage: "eye.slash", action: onHide)
                }
            }
            .accessibilityAction(named: Text("Vista previa")) { QuickLookCenter.shared.toggle(url) }
            .accessibilityAction(named: Text("Mostrar en Finder")) { FileActions.reveal(url) }
            .accessibilityAction(named: Text("Copiar ruta")) { FileActions.copyPath(url) }
            .modifier(OptionalDrag(url: url, enabled: draggable))
            .modifier(OptionalKeys(url: url, enabled: keys))
    }
}
private struct OptionalDrag: ViewModifier {
    let url: URL
    let enabled: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if enabled { content.draggable(url) } else { content }
    }
}
/// Teclado en la fila: foco visible, barra espaciadora para la vista previa e Intro para mostrar en el Finder.
private struct OptionalKeys: ViewModifier {
    let url: URL
    let enabled: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if enabled {
            content.focusable()
                .onKeyPress(.space) { QuickLookCenter.shared.toggle(url); return .handled }
                .onKeyPress(.return) { FileActions.reveal(url); return .handled }
        } else { content }
    }
}
extension View {
    func fileRow(_ url: URL, draggable: Bool = true, keys: Bool = true, onHide: (() -> Void)? = nil) -> some View {
        modifier(FileRowBehavior(url: url, draggable: draggable, keys: keys, onHide: onHide))
    }
}

// MARK: - Ajustes (⌘,)

struct SettingsView: View {
    @AppStorage(Prefs.haptics) private var haptics = true
    @AppStorage(Prefs.sound) private var sound = true
    @AppStorage(Prefs.dockBadge) private var dockBadge = true
    @AppStorage(Prefs.menuBar) private var menuBar = false
    @AppStorage(Prefs.thresholdGB) private var threshold = 10
    @AppStorage(Prefs.onboardingDone) private var onboardingDone = false
    @State private var loginEnabled = SMAppService.mainApp.status == .enabled
    @State private var hiddenCount = HiddenItems.load().count
    var body: some View {
        Form {
            Section {
                Toggle("Abrir al iniciar sesión", isOn: Binding(get: { loginEnabled }, set: { value in
                    do { if value { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch {}
                    loginEnabled = SMAppService.mainApp.status == .enabled
                }))
                Picker("Avisar cuando queden menos de", selection: $threshold) {
                    ForEach([5, 10, 20, 50], id: \.self) { Text("\($0) GB").tag($0) }
                }.onChange(of: threshold) { _, _ in WidgetSuggestion.refresh(force: true) }
            } header: { Text("General") } footer: {
                Text("Los avisos de poco espacio funcionan mientras la app está abierta o se abre al iniciar sesión.")
                    .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }
            Section("Respuesta") {
                Toggle("Háptica del trackpad", isOn: $haptics)
                Toggle("Sonido al terminar una limpieza", isOn: $sound)
                Toggle("Cifra de espacio libre en el Dock si queda poco", isOn: $dockBadge)
                Toggle("Mostrar espacio libre en la barra de menús", isOn: $menuBar)
            }
            Section {
                LabeledContent("Elementos ocultos en las listas", value: hiddenCount.formatted())
                Button("Mostrar de nuevo los elementos ocultos") { HiddenItems.save([]); hiddenCount = 0 }.disabled(hiddenCount == 0)
                Button("Ver la introducción otra vez") { onboardingDone = false }
            } header: { Text("Listas e introducción") } footer: {
                Text("Ocultar un elemento solo lo quita de la lista; no toca ningún archivo.")
                    .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .formStyle(.grouped)
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Introducción (primer uso)

struct OnboardingSheet: View {
    let finish: () -> Void
    var body: some View {
        VStack(spacing: 22) {
            VStack(spacing: 6) {
                Text("Recupera espacio sin sustos").font(.title.weight(.bold)).accessibilityAddTraits(.isHeader)
                Text("Tres cosas antes de empezar.").foregroundStyle(AppTheme.secondary)
            }
            VStack(alignment: .leading, spacing: 18) {
                row("magnifyingglass", "Primero miro", "Busco lo que las apps vuelven a crear solas y lo que más ocupa.")
                row("lock.shield", "Tú decides", "No se borra nada sin tu permiso. Lo que no se puede recuperar te lo aviso aparte.")
                row("laptopcomputer", "Todo se queda en tu Mac", "Sin subidas ni telemetría.")
            }
            Button("Empezar") { finish() }.buttonStyle(.pill(.primary, minWidth: 200)).keyboardShortcut(.defaultAction)
        }
        .padding(32).frame(width: 460)
        .background(AppTheme.surface)
        .interactiveDismissDisabled()
    }
    private func row(_ symbol: String, _ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.system(size: 16, weight: .semibold)).foregroundStyle(AppTheme.brand)
                .frame(width: 34, height: 34).background(AppTheme.brand.opacity(0.14), in: Circle()).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.semibold))
                Text(text).font(.callout).foregroundStyle(AppTheme.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Barra de menús

struct MenuBarLabel: View {
    let model: AppModel
    var body: some View {
        if model.scanning {
            Label(model.progress > 0 ? min(1, model.progress).formatted(.percent.precision(.fractionLength(0))) : "…", systemImage: "sparkles")
        } else if let available = model.capacity?.available {
            Label("\((Double(available) / 1e9).formatted(.number.precision(.fractionLength(available < 10_000_000_000 ? 1 : 0)))) GB", systemImage: available < Prefs.thresholdBytes ? "exclamationmark.triangle.fill" : "internaldrive")
        } else {
            Label("Espacio", systemImage: "internaldrive")
        }
    }
}

// MARK: - Sugerencia para el widget

/// Escribe un único número (lo que se podría liberar de datos que se regeneran) para el widget.
/// Es una estimación de solo lectura; no contiene nombres de archivos ni se envía a ningún sitio.
@MainActor enum WidgetSuggestion {
    struct Payload: Codable { let updated: Date; let recoverableBytes: Int64; let thresholdBytes: Int64 }
    private static var lastRun = Date.distantPast
    static func refresh(force: Bool = false) {
        guard force || Date().timeIntervalSince(lastRun) > 1800 else { return }
        lastRun = Date()
        Task.detached(priority: .utility) {
            let offered = SmartCleaningEngine().discover()
            let safe = offered.filter { $0.evidence.contains("PRESELECTED") }.reduce(Int64(0)) { $0 + ($1.allocatedSize ?? 0) }
            guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return }
            let folder = base.appendingPathComponent("Espacio", isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
            if let data = try? encoder.encode(Payload(updated: Date(), recoverableBytes: safe, thresholdBytes: Prefs.thresholdBytes)) {
                try? data.write(to: folder.appendingPathComponent("widget-suggestion.json"), options: .atomic)
            }
            await MainActor.run { WidgetCenter.shared.reloadAllTimelines() }
        }
    }
}

// MARK: - Textos del motor

/// Los textos que genera StorageCore están en español. Si hay traducción en Localizable.strings (clave = texto original) se usa;
/// si no (por ejemplo, frases con cifras), se muestra el original.
func L(_ text: String) -> String { Bundle.main.localizedString(forKey: text, value: text, table: nil) }
