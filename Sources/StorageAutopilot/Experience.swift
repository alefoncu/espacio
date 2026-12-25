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
    let openSettings: () -> Void
    let finish: () -> Void
    @State private var step = 0
    private struct Page { let symbol: String; let color: Color; let title: LocalizedStringKey; let text: LocalizedStringKey }
    private let pages: [Page] = [
        .init(symbol: "magnifyingglass", color: .blue, title: "Qué mira Espacio",
              text: "Busca primero los datos que las apps regeneran solas (cachés y restos) y después lo que más ocupa. Todo se analiza en tu Mac: no hay subidas ni telemetría."),
        .init(symbol: "lock.shield.fill", color: .green, title: "Qué no toca nunca sin ti",
              text: "Nada se elimina sin tu aprobación. Tus archivos personales solo se mueven a la Papelera si tú lo decides, y puedes deshacerlo con ⌘Z."),
        .init(symbol: "lock.open.fill", color: .orange, title: "Un permiso, tu decisión",
              text: "Para analizar el disco completo, macOS pide activar Espacio en Ajustes › Privacidad y seguridad › Acceso total al disco. Espacio solo abre esa pantalla; el permiso lo das tú.")
    ]
    var body: some View {
        let page = pages[step]
        VStack(spacing: 18) {
            ZStack {
                Circle().fill(page.color.gradient).frame(width: 76, height: 76)
                Image(systemName: page.symbol).font(.system(size: 32, weight: .semibold)).foregroundStyle(.white)
            }.accessibilityHidden(true)
            Text(page.title).font(.title.weight(.semibold))
            Text(page.text).font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 420)
            HStack(spacing: 6) {
                ForEach(pages.indices, id: \.self) { i in
                    Circle().fill(i == step ? Color.accentColor : Color.secondary.opacity(0.3)).frame(width: 7, height: 7)
                }
            }.accessibilityElement().accessibilityLabel(Text("Paso \(step + 1) de \(pages.count)"))
            HStack {
                Button("Omitir") { finish() }.buttonStyle(.link)
                Spacer()
                if step == pages.count - 1 {
                    Button("Abrir Ajustes…") { openSettings() }
                }
                Button(step == pages.count - 1 ? "Empezar" : "Continuar") {
                    if step == pages.count - 1 { finish() } else { withAnimation(AppTheme.transition) { step += 1 } }
                }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent).controlSize(.large)
            }
        }
        .padding(28).frame(width: 520)
        .interactiveDismissDisabled()
    }
}

// MARK: - Barra de menús

struct MenuBarContent: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow
    private func gb(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .decimal) }
    var body: some View {
        if let available = model.capacity?.available {
            Text("\(gb(available)) libres")
        }
        if model.scanning {
            Text(model.executing ? "Limpiando… \(min(1, model.progress).formatted(.percent.precision(.fractionLength(0))))"
                                 : "Analizando… \(min(1, model.progress).formatted(.percent.precision(.fractionLength(0))))")
            Button("Detener") { model.cancel() }
        } else {
            Button("Analizar y limpiar") { show(); model.requestScan() }
        }
        Divider()
        Button("Abrir Espacio") { show() }
        Button("Lo que más ocupa") { show(); NotificationCenter.default.post(name: .storageAutopilotSelectSection, object: SidebarItem.consumers) }
        Button("Historial") { show(); NotificationCenter.default.post(name: .storageAutopilotSelectSection, object: SidebarItem.history) }
        Divider()
        SettingsLink { Text("Ajustes…") }
        Button("Salir de Espacio") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
    private func show() {
        openWindow(id: "home")
        NSApp.activate(ignoringOtherApps: true)
    }
}

struct MenuBarLabel: View {
    let model: AppModel
    var body: some View {
        if model.scanning {
            Label(min(1, model.progress).formatted(.percent.precision(.fractionLength(0))), systemImage: "sparkles")
        } else if let available = model.capacity?.available {
            Label(ByteCountFormatter.string(fromByteCount: available, countStyle: .decimal), systemImage: available < Prefs.thresholdBytes ? "exclamationmark.triangle.fill" : "internaldrive")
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
