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
}
#endif
