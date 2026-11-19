import Foundation
import Darwin

public struct NeverTouchEngine: Sendable {
    public init() {}
    private static let systemRoots = ["/System", "/bin", "/sbin", "/usr", "/private", "/var", "/tmp", "/library/keychains", "/volumes"].map { $0.lowercased() }
    private static let sensitiveRelative = ["Library/Developer/Xcode/Archives", "Library/Application Support/Bitwarden", "Library/Application Support/1Password", "Library/Application Support/MobileSync/Backup", "Library/Application Support/Steam/userdata", "Library/Application Support/Minecraft/saves", "Library/Saved Application State", "Library/Keychains", "Library/Mail", "Library/Messages", "Library/Accounts", "Library/Safari", "Library/Photos", ".ssh", ".gnupg"].map { $0.precomposedStringWithCanonicalMapping.lowercased() }
    public func reason(for url: URL, home: URL) -> String? {
        let p = PathPolicy.standardizedPath(url).precomposedStringWithCanonicalMapping.lowercased()
        let h = PathPolicy.standardizedPath(home).precomposedStringWithCanonicalMapping.lowercased()
        for root in Self.systemRoots {
            if p == root || p.hasPrefix(root + "/") { return "Ubicación del sistema o volumen excluido" }
        }
        if p.hasPrefix("/users/") && p != h && !p.hasPrefix(h + "/") { return "Datos de otro usuario" }
        let rawHome = home.path.precomposedStringWithCanonicalMapping.lowercased()
        for relative in Self.sensitiveRelative {
            let root = rawHome + "/" + relative
            if p == root || p.hasPrefix(root + "/") { return "Datos sensibles administrados por el usuario o macOS" }
        }
        let protectedExtensions: Set<String> = ["photoslibrary", "photolibrary", "fcpbundle", "logicx", "pvm", "vmwarevm", "qcow2", "vmdk", "sparsebundle", "wallet", "kdbx", "sqlite", "sqlite3", "db", "mdb", "vdi", "vhd", "vhdx", "utm", "sparseimage", "backupbundle", "pages", "key", "numbers", "keychain-db", "git", "xcodeproj", "xcworkspace"]
        if url.pathComponents.contains(where: { part in
            [".git", ".svn", ".hg", "node_modules", ".venv", "venv"].contains(part.lowercased()) || protectedExtensions.contains((part as NSString).pathExtension.lowercased())
        }) { return "Biblioteca, proyecto, base de datos, máquina virtual o credenciales protegidos" }
        let originals: Set<String> = ["swift", "py", "ipynb", "rs", "go", "c", "h", "cpp", "m", "mm", "java", "ts", "tsx", "js", "jsx", "raw", "cr2", "cr3", "nef", "arw", "dng", "wav", "aiff", "braw", "r3d", "mov", "mp4", "mkv", "flac", "psd", "ai", "prproj", "aep", "drp", "blend"]
        if originals.contains(url.pathExtension.lowercased()) { return "Medios o trabajo creativo: conservar el original" }
        return nil
    }
}
public struct RuleEngine: Sendable {
    public init() {}
    public func classify(_ input: StorageCandidate, home: URL) -> StorageCandidate {
        var c = input
        if c.projectContext != nil || ["node_modules", ".venv", ".git", "venv"].contains(c.name) {
            c.recommendedAction = .protected; c.risk = .critical; c.importance = .critical
            c.decisionReason = "Proyecto o dependencias intencionales: protegido."
            c.ruleIdentifier = "NEVER_TOUCH_PROJECT_V2"
        } else if let reason = NeverTouchEngine().reason(for: c.url, home: home) {
            c.recommendedAction = .protected; c.risk = .critical; c.importance = .critical
            c.ruleIdentifier = "NEVER_TOUCH_V2"; c.evidence.append("NEVER_TOUCH_V2"); c.decisionReason = reason
        } else if c.isSymlink {
            c.recommendedAction = .deferAction; c.decisionReason = "Enlace simbólico: no se sigue ni se modifica."
        } else if c.isLocked || c.volumeIsReadOnly == true {
            c.recommendedAction = .deferAction; c.decisionReason = "Archivo bloqueado o volumen de solo lectura."
        } else if c.isAlias || !c.isFile && !c.isDirectory {
            c.recommendedAction = .keep; c.decisionReason = "Alias o recurso especial: no se modifica."
        } else if c.isCloud {
            c.recommendedAction = .keep; c.decisionReason = "Estado remoto sin verificar; no se materializa ni elimina."
        } else if c.category == .installers && c.isFile {
            c.confidence = .medium; c.risk = .low; c.recommendedAction = .askUser
            c.alternativeActions = [.keep, .moveToTrash]
            c.decisionReason = "Instalador en Descargas; versión, procedencia y uso no verificados."
        } else if c.category == .trash {
            c.recommendedAction = .askUser; c.risk = .high; c.recoverability = .irreversible
            c.decisionReason = "Vaciar la Papelera es irreversible y requiere una decisión separada."
        } else if c.category == .caches || c.category == .developer {
            c.confidence = .low; c.recommendedAction = .deferAction
            c.evidence.append("LOCATION_SIGNAL_ONLY"); c.alternativeActions = [.keep, .deferAction]
            c.decisionReason = "Ubicación conocida; falta verificar propietario, actividad y regenerabilidad."
        }
        return c
    }
}
public struct ShadowDecision: Sendable { public let candidateID: UUID; public let outcome: String; public let bytes: Int64 }
public struct ShadowEngine: Sendable {
    public init() {}
    public func simulate(_ report: ScanReport) -> [ShadowDecision] {
        report.candidates.map { c in
            let outcome: String
            switch c.recommendedAction {
            case .protected: outcome = "PROTECTED"
            case .askUser: outcome = "WOULD_ASK"
            case .deferAction, .retryLater: outcome = "WOULD_DEFER"
            case .moveToTrash: outcome = "WOULD_TRASH"
            case .evictLocalCloudCopy: outcome = "WOULD_EVICT"
            case .archiveToICloud, .archiveToSupportedCloud: outcome = "WOULD_ARCHIVE"
            case .deleteRegenerable, .deleteVerifiedJunk, .deleteExactRedundantCopy, .removeBuildCache, .removeObsoleteInstaller, .emptyTrash: outcome = "WOULD_DELETE"
            default: outcome = "WOULD_KEEP"
            }
            return ShadowDecision(candidateID: c.id, outcome: outcome, bytes: 0)
        }
    }
}
public enum ExecutionError: Error { case mutationsDisabled, changedResource }
public struct DryRunExecutor: Sendable {
    public init() {}
    public func validate(_ candidate: StorageCandidate) throws {
        guard let expected = candidate.fingerprint, !PathPolicy.hasSymlinkAncestor(candidate.url),
              try FileFingerprint.read(candidate.url) == expected,
              candidate.url.resolvingSymlinksInPath() == candidate.canonicalURL else { throw ExecutionError.changedResource }
    }
    public func execute(_ candidate: StorageCandidate) throws { throw ExecutionError.mutationsDisabled }
}

public enum ProjectBoundaryState: Sendable, Equatable { case clear, project(URL), unknown }
public struct ProjectBoundary: Sendable {
    public init() {}
    private static let markers = [".git", ".hg", ".svn", "Package.swift", "package.json", "pyproject.toml", "Cargo.toml"]
    public func directory(_ url: URL) -> ProjectBoundaryState {
        for marker in Self.markers {
            do { _ = try FileFingerprint.read(url.appendingPathComponent(marker, isDirectory: false)); return .project(url) }
            catch {
                let error = error as NSError
                guard error.domain == NSPOSIXErrorDomain && [Int(ENOENT), Int(ENOTDIR)].contains(error.code) else { return .unknown }
            }
        }
        return .clear
    }
    /// Check metadata only, including ancestors that a targeted scan would otherwise miss.
    public func ancestors(of directory: URL, home: URL) -> ProjectBoundaryState {
        guard PathPolicy.contains(home, directory), !PathPolicy.hasSymlinkAncestor(directory) else { return .unknown }
        var current = directory
        for _ in 0..<256 {
            let state = self.directory(current)
            if state != .clear { return state }
            if current.path == home.path { return .clear }
            let parent = current.deletingLastPathComponent()
            guard parent.path != current.path, PathPolicy.contains(home, parent) else { return .unknown }
            current = parent
        }
        return .unknown
    }
}
