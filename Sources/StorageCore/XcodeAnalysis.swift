import Foundation

/// Semantic classification only. Paths identify a context, never permission to delete it.
public struct XcodeStorageAnalyzer: Sendable {
    public init() {}
    public func analyze(_ input: StorageCandidate, home: URL) -> StorageCandidate {
        var c = input
        // Cheap rejection: Xcode and CoreSimulator both live under ~/Library/Developer.
        guard PathPolicy.standardizedPath(c.url).hasPrefix(PathPolicy.standardizedPath(home) + "/Library/Developer/") else { return c }
        let xcode = home.appendingPathComponent("Library/Developer/Xcode", isDirectory: true)
        let simulator = home.appendingPathComponent("Library/Developer/CoreSimulator", isDirectory: true)
        guard PathPolicy.contains(xcode, c.url) || PathPolicy.contains(simulator, c.url) else { return c }
        c.category = .developer
        let relative = c.url.pathComponents.dropFirst(xcode.pathComponents.count)
        let parts = Array(relative)
        var protect = false
        let meaning: String
        let reason: String
        if PathPolicy.contains(simulator, c.url) {
            let components = Array(c.url.pathComponents.dropFirst(simulator.pathComponents.count))
            if components.first == "Devices" {
                meaning = "Dispositivos de Simulator"
                reason = "Pueden contener aplicaciones y datos de pruebas. Gestionar desde Xcode; no borrar su estructura interna."
                protect = true
            } else if components.contains("Runtimes") || c.fileExtension == "simruntime" {
                meaning = "Runtimes de Simulator"
                reason = "Componente administrado por Xcode; no eliminar archivos internos."
                protect = true
            } else {
                meaning = "Datos administrados por CoreSimulator"
                reason = "Estado y propietario no verificados; se aplaza la optimización."
            }
        } else if parts.first == "Archives" || parts.contains("ArchiveIntermediates") || c.fileExtension == "xcarchive" {
            meaning = "Archivos de distribución y símbolos"
            reason = "Conservar binarios y símbolos de las versiones distribuidas."
            protect = true
        } else if parts.first == "iOS DeviceSupport" || parts.first == "DeviceSupport" {
            meaning = "Compatibilidad con dispositivos"
            reason = "Puede ser necesario para depurar dispositivos. Versiones y uso pendientes de verificar."
        } else if parts.first == "DerivedData" {
            // Match structure beneath DerivedData, not substrings in a project name.
            let context = Array(parts.dropFirst(2))
            if context.first == "SourcePackages" {
                meaning = "Dependencias y repositorios de SwiftPM"
                reason = "Las dependencias pueden contener cambios locales y ser necesarias sin conexión."
                protect = true
            } else if parts.dropFirst().first?.hasPrefix("ModuleCache") == true {
                meaning = "Caché de módulos de Xcode"
                reason = "Posible caché; formato, actividad y versión deben verificarse antes de modificar."
            } else if context.first == "Index.noindex" || context.first == "Index" {
                meaning = "Índices de Xcode"
                reason = "Índice contextual; no se autoriza borrar por ubicación ni mientras esté en uso."
            } else if context.starts(with: ["Build", "Products"]) {
                meaning = "Productos de compilación"
                reason = "Puede ser la única copia de un binario o símbolos. Se conserva hasta verificar su contexto."
            } else if context.starts(with: ["Build", "Intermediates.noindex"]) {
                meaning = "Intermedios de compilación"
                reason = "Solo objetos Mach-O antiguos, inactivos y revalidados pueden entrar en una revisión explícita; no se borra la carpeta."
            } else {
                meaning = "DerivedData sin tipo verificado"
                reason = "Datos de desarrollo sin evidencia suficiente para modificar."
            }
        } else {
            meaning = "Otros datos de Xcode"
            reason = "Tipo o versión no reconocidos; conservar."
        }
        c.subcategory = meaning
        c.evidence.append("XCODE_SEMANTIC_CONTEXT_V1")
        if !c.relatedApplications.contains("com.apple.dt.Xcode") { c.relatedApplications.append("com.apple.dt.Xcode") }
        if protect || c.recommendedAction == .protected {
            c.recommendedAction = .protected; c.risk = .critical; c.importance = .critical
            c.ruleIdentifier = "XCODE_PRESERVATION_V1"
        } else if [.keep, .deferAction].contains(c.recommendedAction) {
            c.recommendedAction = .deferAction
        }
        // Preserve higher-priority explanations for cloud, symlinks, locks and projects.
        if !c.isCloud && !c.isSymlink && !c.isAlias && !c.isLocked && c.projectContext == nil { c.decisionReason = reason }
        c.estimatedRecoverableBytes = 0; c.expectedRecovery = nil
        return c
    }
}
