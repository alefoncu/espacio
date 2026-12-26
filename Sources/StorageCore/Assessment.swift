import Foundation

public enum FindingKind: String, Codable, CaseIterable, Sendable {
    case duplicates = "Duplicados exactos"
    case temporary = "Temporales para verificar"
    case oldInstallers = "Instaladores antiguos"
    case oldDownloads = "Descargas para revisar"
    case inactive = "Sin actividad reciente observada"
    case large = "Grandes consumidores de espacio"
    case oldLogs = "Registros antiguos"
}
public struct StorageFinding: Identifiable, Sendable {
    public let id: String
    public let kind: FindingKind
    public let candidates: [StorageCandidate]
    public let reason: String
    public let recommendation: String
    public let protected: Bool
    public var allocatedBytes: Int64 { candidates.reduce(0) { SafeArithmetic.add($0, max(0, $1.allocatedSize ?? 0)) } }
}
public struct StorageAssessment: Identifiable, Sendable {
    public let id = UUID()
    public let findings: [StorageFinding]
    public let examined: Int
    public let issues: Int
    public let excludedHierarchies: Int
    public let scanLimited: Bool
    public let recommendationsLimited: Bool
    public let hashBytes: Int64
    public let categoryBytes: [Category: Int64]
    public let duplicatesLimited: Bool
    public var coverageDescription: String {
        var text = String(localized: "\(examined.formatted()) elementos examinados.")
        if scanLimited { text += " " + String(localized: "El recorrido quedó limitado o interrumpido; falta completar la cobertura.") }
        if issues > 0 { text += " " + String(localized: "\(issues) incidencias de acceso o lectura; no se han contabilizado como carpetas vacías.") }
        if excludedHierarchies > 0 { text += " " + String(localized: "\(excludedHierarchies) unidades protegidas, paquetes, nube o volúmenes excluidos del recorrido individual.") }
        if recommendationsLimited { text += " " + String(localized: "Se conservan los hallazgos prioritarios; esta lista no es un inventario exhaustivo de archivos.") }
        if duplicatesLimited { text += " " + String(localized: "La comprobación de duplicados quedó acotada por recursos, presupuesto o errores; no acredita ausencia de otras copias.") }
        return text
    }
}
/// Read-only opportunities. No finding creates execution permission or proves junk.
public struct StorageAssessmentEngine: Sendable {
    public init() {}
    public func analyze(_ report: ScanReport, capacity: Capacity, home: URL, now: Date = Date(), largeThreshold: Int64? = nil, installedApplications: [ApplicationRecord] = []) -> StorageAssessment {
        var findings: [StorageFinding] = []
        let lookup = Dictionary(report.candidates.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for group in report.duplicateGroups {
            let items = group.candidateIDs.compactMap { lookup[$0] }
            guard items.count == group.candidateIDs.count, items.count > 1 else { continue }
            findings.append(StorageFinding(id: group.id, kind: .duplicates, candidates: items,
                reason: "Contenido completo idéntico comprobado mediante SHA-256. Se señala una copia para conservar; los bloques APFS exclusivos son desconocidos.",
                recommendation: "Revisa el contexto de cada copia. Dos proyectos o copias de seguridad pueden necesitar el mismo contenido. No se elimina ninguna automáticamente.", protected: items.contains { $0.recommendedAction == .protected || $0.projectContext != nil }))
        }
        let installedNames = Set(installedApplications.map { Self.normalizedName($0.url.deletingPathExtension().lastPathComponent) })
        let threshold = largeThreshold ?? max(256 * 1_048_576, min(1_073_741_824, capacity.total / 500))
        for c in report.candidates {
            if Task.isCancelled { break }
            guard !c.isSymlink, !c.isAlias, (!c.isCloud || c.isMaterialized == true), !c.isHardLink, c.recommendedAction != .ignore,
                  c.isFile || c.isDirectory && (c.isPackage || c.projectContext != nil || c.ruleIdentifier == "XCODE_PRESERVATION_V1"),
                  let allocated = c.allocatedSize, allocated > 0 else { continue }
            let protected = c.recommendedAction == .protected || c.recommendedAction == .keepLocal || c.recommendedAction == .pinLocal || c.isCloud || c.projectContext != nil || NeverTouchEngine().reason(for: c.url, home: home) != nil
            func add(_ kind: FindingKind, _ reason: String, _ recommendation: String) {
                findings.append(StorageFinding(id: kind.rawValue + ":" + c.id.uuidString, kind: kind, candidates: [c], reason: reason, recommendation: recommendation, protected: protected))
            }
            if allocated >= threshold {
                add(.large, "Ocupa mucho espacio asignado. El tamaño lógico puede ser distinto y los bloques exclusivos APFS no están acreditados. " + c.warnings.joined(separator: " "), protected ? "Conservar. Es una unidad protegida; gestiona su tamaño mediante la aplicación correspondiente." : "Revisa si conviene mantenerlo, archivarlo o usar un mecanismo compatible para retirar su copia local. El tamaño no demuestra que sea basura.")
            }
            if c.category == .temporary, allocated >= 1_048_576, protected,
               let modified = c.modificationDate, now.timeIntervalSince(modified) >= 7 * 86_400 {
                add(.temporary, "Temporal del usuario sin modificación reciente. Ser temporal no prueba que esté abandonado; la actividad y el propietario de aplicación no están verificados.", "Conservar o gestionar mediante la aplicación propietaria. Esta ubicación no tiene un ejecutor de borrado autorizado.")
            }
            guard c.isFile, !protected, PathPolicy.contains(home, c.url), !c.isHidden,
                  !c.name.hasPrefix("~$"), c.recommendedAction != .ignore,
                  c.recommendedAction != .keepLocal, c.recommendedAction != .pinLocal else { continue }
            let modified = c.modificationDate
            func old(_ date: Date?, days: Double) -> Bool {
                guard let date, date.timeIntervalSince1970 > 0, date <= now else { return false }
                return now.timeIntervalSince(date) >= days * 86_400
            }
            let downloads = PathPolicy.contains(home.appendingPathComponent("Downloads"), c.url)
            if allocated >= 1_048_576 && old(modified, days: 7) && (c.category == .temporary || ["tmp", "partial", "crdownload", "download", "part"].contains(c.fileExtension.lowercased())) {
                add(.temporary, "Formato o ubicación temporal y más de siete días sin modificación. Actividad y abandono todavía no acreditados.", "Verificar con la aplicación propietaria antes de limpiar; conservar o aplazar si sigue activo. No se borra por extensión.")
            }
            if downloads && ["dmg", "pkg", "xip"].contains(c.fileExtension.lowercased()) && old(modified, days: 90) {
                let installed = Self.installerMatches(c.url.deletingPathExtension().lastPathComponent, installedNames)
                add(.oldInstallers, installed ? "Instalador en Descargas sin modificar durante al menos 90 días y hay una aplicación con nombre coincidente ya instalada. La versión instalada no está comparada." : "Instalador en Descargas sin modificar durante al menos 90 días. No se ha probado que una versión instalada lo sustituya.", "Revisar si todavía necesitas este instalador. Su antigüedad no acredita obsolescencia ni autoriza eliminación.")
            } else if downloads && allocated >= 1_048_576 && old(modified, days: 180) {
                add(.oldDownloads, "Descarga sin modificar durante al menos seis meses. Su utilidad personal es desconocida.", "Revisar, conservar o sugerir archivo. No se considera innecesaria únicamente por estar en Descargas.")
            }
            let personal = c.category == .personal || downloads
            if personal && allocated >= 1_048_576 && old(modified, days: 180) && old(c.lastAccessDate, days: 180) {
                add(.inactive, "Las fechas disponibles no muestran modificación ni acceso en al menos seis meses. La fecha de acceso no es un historial fiable de aperturas humanas.", "Considerar revisión o archivo si ya no se usa. No se elimina automáticamente por falta de actividad.")
            }
            if c.category == .logs && old(modified, days: 30) && allocated >= 1_048_576 {
                add(.oldLogs, "Registro sin modificar durante al menos 30 días; puede tener utilidad diagnóstica.", "Verificar propietario, rotación y actividad antes de proponer limpieza.")
            }
        }
        // Each category has an independent budget so large caches cannot hide other findings.
        var selected: [StorageFinding] = []
        var limited = report.candidatesTruncated
        for kind in FindingKind.allCases {
            let group = findings.filter { $0.kind == kind }.sorted { $0.allocatedBytes == $1.allocatedBytes ? $0.id < $1.id : $0.allocatedBytes > $1.allocatedBytes }
            selected += group.prefix(30); limited = limited || group.count > 30
        }
        return StorageAssessment(findings: selected, examined: report.examined, issues: max(report.issueCount, report.issues.count), excludedHierarchies: report.omittedHierarchies, scanLimited: report.truncated || report.cancelled, recommendationsLimited: limited, hashBytes: report.hashBytes, categoryBytes: report.categoryBytes, duplicatesLimited: report.duplicateAnalysisLimited)
    }
    static func normalizedName(_ name: String) -> String {
        name.lowercased().filter { $0.isLetter }
    }
    /// Match an installer file name ("Firefox 120.0.dmg") to an installed app ("Firefox.app").
    static func installerMatches(_ installerStem: String, _ installedNames: Set<String>) -> Bool {
        let stem = installerStem.lowercased().prefix { !$0.isNumber }
        let normalized = normalizedName(String(stem))
        return normalized.count >= 3 && installedNames.contains { $0 == normalized || ($0.count >= 4 && normalized.hasPrefix($0)) }
    }
}
