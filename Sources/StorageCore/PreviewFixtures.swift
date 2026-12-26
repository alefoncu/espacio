#if DEBUG
import Foundation

/// Invented data to look at screens that would otherwise need a real cleaning. Never compiled into the installed app,
/// and the app refuses to execute anything while showing it.
public enum PreviewFixtures {
    public static func capacity(free: Int64) -> Capacity { Capacity(total: 245_000_000_000, available: free, important: nil, opportunistic: nil) }
    private static func item(_ path: String, _ title: String, _ reason: String, _ bytes: Int64, preselected: Bool = false, irreversible: Bool = false) -> StorageCandidate {
        let url = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(path)
        var c = StorageCandidate(id: UUID(), url: url, canonicalURL: url, resourceIdentifier: nil, volumeIdentifier: nil, logicalSize: bytes, allocatedSize: bytes, isDirectory: true, isPackage: false, isSymlink: false, linkCount: nil, isCloud: false, category: .caches)
        c.subcategory = title; c.decisionReason = reason; c.recoverability = irreversible ? .irreversible : .regenerable
        if preselected { c.evidence = ["PRESELECTED"] }
        return c
    }
    public static func reviews() -> [CleaningReview] {
        let smart = CleaningReview(id: UUID(), kind: .regenerable, candidates: [
            item("Library/Caches/com.spotify.client", "Caché de Spotify", "La música que escuches se volverá a descargar.", 612_000_000, preselected: true),
            item("Library/Caches/Google", "Caché de Chrome", "Las páginas cargarán algo más despacio la primera vez.", 284_000_000, preselected: true),
            item("Library/Developer/Xcode/DerivedData", "Compilaciones de Xcode", "Xcode las vuelve a generar al compilar.", 231_000_000, preselected: true),
            item(".colima", "Imágenes de Docker sin usar", "Habrá que volver a descargarlas.", 3_760_000_000),
            item(".Trash", "Vaciar la Papelera", "Elimina definitivamente lo que ya está en la Papelera.", 1_190_000_000, irreversible: true),
        ], created: Date())
        let downloads = CleaningReview(id: UUID(), kind: .downloads, candidates: [
            item("Downloads/presentacion-final.zip", "", "", 148_000_000),
        ], created: Date())
        return [smart, downloads]
    }
    public static func result() -> CleaningExecutionResult {
        var r = CleaningExecutionResult(measurement: RecoveryMeasurement(expectedRecoveredBytes: nil, beforeFreeBytes: 15_300_000_000, afterFreeBytes: 16_390_000_000, movedToTrashBytes: 0))
        r.completed = 3
        r.cleaned = [CleanedItem(title: "Caché de Spotify", bytes: 612_000_000, detail: ""), CleanedItem(title: "Caché de Chrome", bytes: 284_000_000, detail: ""), CleanedItem(title: "Compilaciones de Xcode", bytes: 231_000_000, detail: "")]
        return r
    }
    private static func home(_ path: String) -> URL { URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(path) }
    public static func consumers() -> [SpaceConsumer] {
        func c(_ url: URL, _ title: String, _ bytes: Int64, app: Bool = false, months: Int? = nil, complete: Bool = true) -> SpaceConsumer {
            let used = months.map { Calendar.current.date(byAdding: .month, value: -$0, to: Date())! }
            return SpaceConsumer(url: url, title: title, bytes: bytes, note: LargestConsumersEngine.note(url, kind: app ? "application" : (url.path.contains("Application Support") ? "support" : (url.path.contains("Containers") ? "container" : (url.path.contains("Developer") ? "developer" : "home"))), lastUsed: used), complete: complete, isApplication: app, lastUsed: used)
        }
        return [
            c(home("Library/Application Support/Claude"), "Claude", 21_400_000_000),
            c(URL(fileURLWithPath: "/Applications/Xcode.app"), "Xcode", 12_600_000_000, app: true, months: 0),
            c(home("Library/Developer/CoreSimulator"), "Xcode y simuladores · CoreSimulator", 11_900_000_000, complete: false),
            c(home("Pictures"), "Pictures", 9_800_000_000),
            c(home("Documents"), "Documents", 8_100_000_000),
            c(home("Library/Containers/net.whatsapp.WhatsApp"), "WhatsApp", 6_300_000_000),
            c(home("Downloads"), "Downloads", 5_200_000_000),
            c(home(".colima"), ".colima", 4_900_000_000),
            c(URL(fileURLWithPath: "/System/Applications/Mail.app"), "GarageBand", 2_900_000_000, app: true, months: 14),
            c(URL(fileURLWithPath: "/System/Applications/Chess.app"), "iMovie", 2_700_000_000, app: true, months: 7),
            c(URL(fileURLWithPath: "/Applications/Safari.app"), "Google Chrome", 1_400_000_000, app: true, months: 0),
            c(home(".Trash"), ".Trash", 1_190_000_000),
        ]
    }
    public static func largeFiles() -> [LargeFile] {
        [LargeFile(url: home("Movies/Vacaciones 2025.mov"), bytes: 4_300_000_000, modified: Date().addingTimeInterval(-200 * 86_400)),
         LargeFile(url: home("Downloads/instalador-studio.dmg"), bytes: 1_800_000_000, modified: Date().addingTimeInterval(-90 * 86_400)),
         LargeFile(url: home("Documents/Proyecto/render-final.mp4"), bytes: 920_000_000, modified: Date().addingTimeInterval(-12 * 86_400))]
    }
    public static func samples() -> [FreeSpaceSample] {
        let values: [Double] = [31, 29.5, 27, 26, 24.5, 21, 19, 18, 16.5, 12, 9.4, 8.1, 22, 21.4, 20, 19.2, 18.5, 17, 15.3, 16.4]
        return values.enumerated().compactMap { index, gb in
            if index == 4 || index == 5 { return nil }
            return FreeSpaceSample(date: Date().addingTimeInterval(Double(index - values.count + 1) * 86_400 - 3600), available: Int64(gb * 1e9), total: 245_000_000_000)
        }
    }
    public static func cleanings() -> [CleaningLogEntry] {
        func entry(_ days: Double, _ bytes: Int64, _ items: [(String, Int64)]) -> CleaningLogEntry {
            CleaningLogEntry(id: UUID(), date: Date().addingTimeInterval(-days * 86_400), measuredBytes: bytes, items: items.map { .init(title: $0.0, bytes: $0.1) })
        }
        return [entry(31, 3_100_000_000, [("Caché de npm", 2_100_000_000), ("Caché de pip", 1_000_000_000)]),
                entry(8, 13_900_000_000, [("Simuladores de Xcode", 9_800_000_000), ("Compilaciones de Xcode", 4_100_000_000)]),
                entry(3, 0, [("Caché de Chrome", 120_000_000)]),
                entry(0.2, 1_240_000_000, [("Caché de Spotify", 612_000_000), ("Caché de Chrome", 397_000_000), ("Compilaciones de Xcode", 231_000_000)])]
    }
    public static func growth() -> [GrowthFinding] {
        [GrowthFinding(category: .developer, growthBytes: 6_400_000_000, days: 9, reason: ""),
         GrowthFinding(category: .applicationSupport, growthBytes: 2_100_000_000, days: 9, reason: ""),
         GrowthFinding(category: .downloads, growthBytes: 640_000_000, days: 9, reason: "")]
    }
    public static func assessment() -> StorageAssessment {
        func candidate(_ path: String, _ bytes: Int64) -> StorageCandidate { item(path, "", "", bytes) }
        func finding(_ id: String, _ kind: FindingKind, _ paths: [(String, Int64)], protected: Bool = false) -> StorageFinding {
            StorageFinding(id: id, kind: kind, candidates: paths.map { candidate($0.0, $0.1) }, reason: "Ocupa mucho espacio asignado.", recommendation: "Revisa si conviene mantenerlo.", protected: protected)
        }
        return StorageAssessment(findings: [
            finding("d1", .duplicates, [("Downloads/fotos-viaje.zip", 640_000_000), ("Desktop/fotos-viaje.zip", 640_000_000)]),
            finding("i1", .oldInstallers, [("Downloads/instalador-studio.dmg", 1_800_000_000)]),
            finding("o1", .oldDownloads, [("Downloads/dataset-2024.csv", 410_000_000)]),
            finding("l1", .large, [("Library/Application Support/Claude/vm_bundles", 14_000_000_000)], protected: true),
            finding("l2", .large, [("Movies/Vacaciones 2025.mov", 4_300_000_000)]),
        ], examined: 186_432, issues: 3, excludedHierarchies: 544, scanLimited: false, recommendationsLimited: false, hashBytes: 0,
           categoryBytes: [.applicationSupport: 38_000_000_000, .applications: 29_000_000_000, .developer: 22_000_000_000, .personal: 18_000_000_000, .containers: 9_000_000_000, .downloads: 5_200_000_000, .caches: 3_100_000_000, .logs: 400_000_000], duplicatesLimited: false)
    }
}
#endif
