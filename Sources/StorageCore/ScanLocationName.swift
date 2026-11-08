import Foundation

/// User-facing scan areas, derived from path components without exposing full paths.
public enum ScanLocationName {
    public static func name(for directory: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> String {
        let parts = directory.standardizedFileURL.pathComponents
        let homeParts = home.standardizedFileURL.pathComponents
        let inHome = parts.starts(with: homeParts)
        let relative = inHome ? Array(parts.dropFirst(homeParts.count)) : parts
        if relative.isEmpty { return "Carpeta personal" }
        if relative.contains(".npm") { return "Caché de npm" }
        if relative.contains("DerivedData") { return "Compilaciones de Xcode" }
        if relative.contains("CoreSimulator") { return "Simuladores de Xcode" }
        if relative.contains("Caches") { return "Caché de aplicaciones" }
        if relative.contains("Logs") { return "Registros de aplicaciones" }
        if relative.contains("Group Containers") || relative.contains("Containers") { return "Datos de aplicaciones" }
        if relative.contains("Application Support") { return "Recursos de aplicaciones" }
        if relative.contains("Mobile Documents") || relative.contains("CloudStorage") { return "Archivos en la nube" }
        let names = ["Downloads": "Descargas", "Desktop": "Escritorio", "Documents": "Documentos", "Pictures": "Fotos e imágenes", "Movies": "Vídeos", "Music": "Música", "Applications": "Aplicaciones", "Library": "Biblioteca del usuario", ".Trash": "Papelera"]
        if inHome, let first = relative.first, let name = names[first] { return name }
        if parts.contains("Applications") { return "Aplicaciones" }
        if parts.contains("Library") { return "Biblioteca del sistema" }
        if parts.contains("Volumes") { return "Discos y volúmenes" }
        // Unrecognized names can be identifiers or hidden internals: use a stable area name.
        return inHome ? "Archivos personales" : "Archivos del disco"
    }
}
