import Foundation
import Darwin

public struct AccessSnapshot: Sendable {
    public let capabilities: [Capability]
    public let privacyState: AccessState
    public let canStartCompleteAnalysis: Bool
}
public struct AccessCapabilityEngine: Sendable {
    public init() {}
    public func verify(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [Capability] { snapshot(home: home).capabilities }
    public func snapshot(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> AccessSnapshot {
        let paths = [("canReadHome", ""), ("canReadUserLibrary", "Library"), ("canReadApplicationSupport", "Library/Application Support"), ("canReadContainers", "Library/Containers"), ("canReadGroupContainers", "Library/Group Containers"), ("canReadDeveloperData", "Library/Developer"), ("canReadProtectedMetadata.Mail", "Library/Mail"), ("canReadProtectedMetadata.Messages", "Library/Messages"), ("canReadProtectedMetadata.Safari", "Library/Safari"), ("canAccessICloudMetadata", "Library/Mobile Documents"), ("canAccessFileProvider", "Library/CloudStorage")]
        let capabilities = paths.map { name, path in
            probe(home.appendingPathComponent(path), name: name)
        } + [Capability(name: "canReadOtherRelevantUserLocations", state: .systemProtected, detail: "Otros usuarios: solo información y protección"), Capability(name: "canTrash", state: .unknown, detail: "Bloqueado por la etapa Shadow"), Capability(name: "canDelete", state: .unknown, detail: "No hay autorización de ejecución validada"), Capability(name: "canMove", state: .unknown, detail: "No se prueban escrituras en archivos personales"), Capability(name: "canCoordinate", state: .unknown, detail: "NSFileCoordinator se verifica por operación, no globalmente"), Capability(name: "canEvictICloudItem", state: .unknown, detail: "Depende del estado verificado de cada archivo"), Capability(name: "canEvictProviderItem", state: .providerRestricted, detail: "Depende de las capacidades públicas de cada dominio"), Capability(name: "canUsePrivilegedHelper", state: .adminRequired, detail: "Helper no instalado; no se requiere para el análisis")]
        let privacy = capabilities.filter { $0.name.hasPrefix("canReadProtectedMetadata") }
        let evidence = privacy.filter { $0.state == .complete }.count
        let denied = privacy.contains { $0.state == .denied }
        let state: AccessState = denied ? (evidence > 0 ? .partial : .denied) : evidence >= 2 ? .complete : .unknown
        let required = capabilities.filter { ["canReadHome", "canReadUserLibrary", "canReadApplicationSupport", "canReadContainers", "canReadGroupContainers"].contains($0.name) }
        return AccessSnapshot(capabilities: capabilities, privacyState: state, canStartCompleteAnalysis: state == .complete && required.allSatisfy { $0.state == .complete })
    }
    private func probe(_ url: URL, name: String) -> Capability {
        // A directory read is a real capability probe. No sensitive database is opened.
        errno = 0
        let directory = url.withUnsafeFileSystemRepresentation { ptr in ptr.flatMap { opendir($0) } }
        guard let directory else { return failure(name: name, code: errno) }
        defer { closedir(directory) }
        errno = 0
        _ = readdir(directory)
        if errno != 0 { return failure(name: name, code: errno) }
        return Capability(name: name, state: .complete, detail: "Lectura real verificada en esta sesión")
    }
    private func failure(name: String, code: Int32) -> Capability {
        let state: AccessState = code == EACCES || code == EPERM ? .denied : .unknown
        return Capability(name: name, state: state, detail: NSError(domain: NSPOSIXErrorDomain, code: Int(code)).localizedDescription)
    }
}
public struct StorageTopologyEngine: Sendable {
    public init() {}
    public func capacity(at input: URL = FileManager.default.homeDirectoryForCurrentUser) throws -> Capacity {
        var url = URL(fileURLWithPath: input.path)
        url.removeAllCachedResourceValues()
        let v = try url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityForOpportunisticUsageKey])
        guard let total = v.volumeTotalCapacity, let free = v.volumeAvailableCapacity, total > 0, free >= 0, free <= total else { throw CocoaError(.fileReadUnknown) }
        return Capacity(total: Int64(total), available: Int64(free), important: v.volumeAvailableCapacityForImportantUsage, opportunistic: v.volumeAvailableCapacityForOpportunisticUsage)
    }
    public func mountedVolumes() -> [URL] {
        FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: [.volumeIsLocalKey, .volumeIsReadOnlyKey, .volumeIsRemovableKey], options: [.skipHiddenVolumes]) ?? []
    }
    public func analysisRoots(home: URL, deep: Bool) -> [URL] {
        // Yield useful contexts before a broad traversal consumes the emergency budget.
        let priority = ["Downloads", "Documents", "Desktop", "Movies", "Pictures", "Music", "Library/Caches", "Library/Logs", "Library/Developer/Xcode/DerivedData", "Downloads", ".Trash", "Library/Developer/CoreSimulator", "Library/Application Support", "Library/Containers", "Library/Group Containers", ".ollama/models", ".cache", "Library/CloudStorage", "Library/Mobile Documents"].map { home.appendingPathComponent($0) }.filter { url in
            do { _ = try FileFingerprint.read(url); return true }
            catch {
                let error = error as NSError
                // Absence is optional. A denied or unknown location stays in the scan report.
                return !(error.domain == NSPOSIXErrorDomain && error.code == Int(ENOENT))
            }
        }
        if deep {
            // Accessible Data namespaces, no external mounts or sealed System traversal.
            return priority + [home] + [PathPolicy.userTemporaryDirectory()].compactMap { $0 } + [URL(fileURLWithPath: "/Users"), URL(fileURLWithPath: "/Applications"), URL(fileURLWithPath: "/Library"), URL(fileURLWithPath: "/opt")]
        }
        return priority + [home, URL(fileURLWithPath: "/Applications"), URL(fileURLWithPath: "/Library")]
    }
}
