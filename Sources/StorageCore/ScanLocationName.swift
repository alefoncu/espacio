import Foundation

/// User-facing scan areas, derived from path components without exposing full paths.
public enum ScanLocationName {
    public static func name(for directory: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> String {
        let parts = directory.standardizedFileURL.pathComponents
        let homeParts = home.standardizedFileURL.pathComponents
        let inHome = parts.starts(with: homeParts)
        let relative = inHome ? Array(parts.dropFirst(homeParts.count)) : parts
        if relative.isEmpty { return String(localized: "Carpeta personal") }
        if relative.contains(".npm") { return String(localized: "Caché de npm") }
        if relative.contains("DerivedData") { return String(localized: "Compilaciones de Xcode") }
        if relative.contains("CoreSimulator") { return String(localized: "Simuladores de Xcode") }
        if relative.contains("Caches") { return String(localized: "Caché de aplicaciones") }
        if relative.contains("Logs") { return String(localized: "Registros de aplicaciones") }
        if relative.contains("Group Containers") || relative.contains("Containers") { return String(localized: "Datos de aplicaciones") }
        if relative.contains("Application Support") { return String(localized: "Recursos de aplicaciones") }
        if relative.contains("Mobile Documents") || relative.contains("CloudStorage") { return String(localized: "Archivos en la nube") }
        let names = ["Downloads": "Descargas", "Desktop": "Escritorio", "Documents": "Documentos", "Pictures": "Fotos e imágenes", "Movies": "Vídeos", "Music": "Música", "Applications": "Aplicaciones", "Library": "Biblioteca del usuario", ".Trash": "Papelera"]
        if inHome, let first = relative.first, let name = names[first] { return String(localized: String.LocalizationValue(name)) }
        if parts.contains("Applications") { return String(localized: "Aplicaciones") }
        if parts.contains("Library") { return String(localized: "Biblioteca del sistema") }
        if parts.contains("Volumes") { return String(localized: "Discos y volúmenes") }
        // Unrecognized names can be identifiers or hidden internals: use a stable area name.
        return inHome ? String(localized: "Archivos personales") : String(localized: "Archivos del disco")
    }
}
