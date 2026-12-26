import Foundation

/// Read-only ranking of what occupies the disk, including data this app will never offer to delete.
public struct SpaceConsumer: Identifiable, Sendable {
    public let id = UUID()
    public let url: URL
    public let title: String
    public let bytes: Int64
    public let note: String
    public let complete: Bool
    public let isApplication: Bool
    public let lastUsed: Date?
    /// Whole months since the app was last opened, only when Spotlight knows and it is long enough to matter.
    public var unusedMonths: Int? {
        guard isApplication, let lastUsed else { return nil }
        let months = Calendar.current.dateComponents([.month], from: lastUsed, to: Date()).month ?? 0
        return months >= 3 ? months : nil
    }
}

public struct LargeFile: Identifiable, Sendable {
    public let id = UUID()
    public let url: URL
    public let bytes: Int64
    public let modified: Date?
}

public struct LargestConsumersEngine: Sendable {
    public let home: URL
    let applicationsRoot: URL
    public init() { self.init(home: FileManager.default.homeDirectoryForCurrentUser, applicationsRoot: URL(fileURLWithPath: "/Applications")) }
    init(home: URL, applicationsRoot: URL) { self.home = home; self.applicationsRoot = applicationsRoot }

    /// Directories whose children are ranked individually. "Library" is not listed itself so nothing is counted twice.
    func roots() -> [(url: URL, kind: String)] {
        [(home, "home"), (home.appendingPathComponent("Library/Application Support"), "support"), (home.appendingPathComponent("Library/Containers"), "container"),
         (home.appendingPathComponent("Library/Developer"), "developer"), (home.appendingPathComponent("Library/Caches"), "cache"), (applicationsRoot, "application")]
    }

    public func scan(top: Int = 24, minimumBytes: Int64 = 200 * 1_048_576, progress: @escaping @Sendable (String) -> Void = { _ in }, update: @escaping @Sendable ([SpaceConsumer]) -> Void = { _ in }) async -> [SpaceConsumer] {
        let fm = FileManager.default
        var entries: [(URL, String)] = []
        for (root, kind) in roots() {
            let children = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isSymbolicLinkKey], options: [])) ?? []
            for child in children {
                if kind == "home", child.lastPathComponent == "Library" || child.lastPathComponent == "Applications" { continue }
                if (try? child.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true { continue }
                entries.append((child, kind))
            }
        }
        var measured: [SpaceConsumer] = []
        await withTaskGroup(of: SpaceConsumer?.self) { group in
            var iterator = entries.makeIterator()
            var running = 0
            func next() -> Bool {
                guard let (url, kind) = iterator.next() else { return false }
                group.addTask {
                    if Task.isCancelled { return nil }
                    progress(url.lastPathComponent)
                    let m = SmartCleaningEngine.measure(url, limit: 400_000)
                    guard m.bytes >= minimumBytes else { return nil }
                    let isApp = kind == "application"
                    let used = isApp ? Self.lastUsedDate(url) : nil
                    return SpaceConsumer(url: url, title: Self.title(url, kind: kind), bytes: m.bytes, note: Self.note(url, kind: kind, lastUsed: used), complete: m.complete, isApplication: isApp, lastUsed: used)
                }
                return true
            }
            while running < 4, next() { running += 1 }
            while let result = await group.next() {
                if let result { measured.append(result); update(Array(measured.sorted { $0.bytes > $1.bytes }.prefix(top))) }
                if next() {} else { running -= 1 }
            }
        }
        return Array(measured.sorted { $0.bytes > $1.bytes }.prefix(top))
    }

    static func title(_ url: URL, kind: String) -> String {
        let name = url.lastPathComponent
        switch kind {
        case "container": return SmartCleaningEngine.friendlyName(name)
        case "application": return name.replacingOccurrences(of: ".app", with: "")
        case "support": return name
        case "developer": return String(localized: "Xcode y simuladores · \(name)")
        case "cache": return String(localized: "Caché · \(SmartCleaningEngine.friendlyName(name))")
        default: return name
        }
    }

    /// Spotlight's own record of the last time a person opened the app; nil when it has none.
    static func lastUsedDate(_ url: URL) -> Date? {
        guard let item = MDItemCreateWithURL(nil, url as CFURL) else { return nil }
        return MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
    }

    static func note(_ url: URL, kind: String, lastUsed: Date? = nil) -> String {
        if kind == "application" {
            guard let lastUsed else { return "" }
            let months = Calendar.current.dateComponents([.month], from: lastUsed, to: Date()).month ?? 0
            let when = months >= 3 ? String(localized: "No la abres desde hace \(months) meses.") : String(localized: "Abierta recientemente.")
            return when + (months >= 3 ? " " + String(localized: "Si ya no la usas, desinstálala arrastrándola a la Papelera.") : "")
        }
        let name = url.lastPathComponent.lowercased()
        if name == "claude" && kind == "support" { return String(localized: "Entorno y máquina virtual de Claude. Se gestiona desde la app de Claude; Espacio nunca lo borra.") }
        if name == ".colima" { return String(localized: "Máquina virtual de Docker (Colima). La limpieza ofrece borrar solo imágenes sin usar.") }
        if name == ".trash" { return String(localized: "Papelera. La limpieza puede vaciarla con tu confirmación.") }
        if name == "coresimulator" { return String(localized: "Simuladores de iOS y sus datos. La limpieza ofrece borrar los que ocupan más, con tu confirmación.") }
        if name == "xcode" { return String(localized: "Compilaciones, símbolos y archivos de Xcode. Lo regenerable se ofrece en la limpieza; los archivos de distribución se conservan.") }
        if name == "downloads" { return String(localized: "Descargas. Revísalas a mano o desde la limpieza; nada se borra sin tu selección.") }
        if name == "movies" || name == "pictures" || name == "music" || name == "documents" || name == "desktop" { return String(localized: "Tus archivos personales. Espacio no los borra por su cuenta.") }
        switch kind {
        case "container": return String(localized: "Documentos y datos de esa app (mensajes, medios, bases de datos). Libera espacio desde los ajustes de la propia app.")
        case "support": return String(localized: "Datos de la app (ajustes, bibliotecas, descargas). Revisa si la propia app permite borrar lo que no uses.")
        case "cache": return String(localized: "Caché de la app. La limpieza la ofrece cuando la app está cerrada.")
        case "developer": return String(localized: "Datos de herramientas de desarrollo.")
        default: return name.hasPrefix(".") ? String(localized: "Datos de una herramienta de línea de comandos o desarrollo.") : String(localized: "Carpeta de tu usuario. Revísala en Finder.")
        }
    }
}

/// Read-only list of the largest personal files. Never opens contents.
public struct LargeFilesEngine: Sendable {
    public let home: URL
    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) { self.home = home }
    public func scan(minimumBytes: Int64 = 500 * 1_048_576, top: Int = 20, limit: Int = 400_000) -> [LargeFile] {
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .totalFileAllocatedSizeKey, .contentModificationDateKey, .isPackageKey]
        var found: [LargeFile] = []
        var examined = 0
        for name in ["Downloads", "Movies", "Documents", "Desktop", "Pictures", "Music"] {
            let root = home.appendingPathComponent(name)
            guard let e = fm.enumerator(at: root, includingPropertiesForKeys: Array(keys), options: [.skipsPackageDescendants], errorHandler: { _, _ in true }) else { continue }
            for case let url as URL in e {
                examined += 1
                if examined >= limit || Task.isCancelled { break }
                guard let v = try? url.resourceValues(forKeys: keys) else { continue }
                // A package is one unit for the user (a library, an app): measure it whole, never list its insides.
                if v.isPackage == true { let m = SmartCleaningEngine.measure(url, limit: 100_000); if m.bytes >= minimumBytes { found.append(LargeFile(url: url, bytes: m.bytes, modified: m.newest)) }; continue }
                guard v.isRegularFile == true, let size = v.totalFileAllocatedSize, Int64(size) >= minimumBytes else { continue }
                found.append(LargeFile(url: url, bytes: Int64(size), modified: v.contentModificationDate))
            }
        }
        return Array(found.sorted { $0.bytes > $1.bytes }.prefix(top))
    }
}
