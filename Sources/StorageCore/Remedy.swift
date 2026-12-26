import Foundation

/// What a person can do about something the app never removes on its own. Text only: nothing here touches files.
/// Every step was checked against the tool or its documentation; where there is no supported way, it says so.
public struct Remedy: Equatable, Sendable {
    public enum Opens: Equatable, Sendable { case application(bundleID: String, label: String), none }
    public let summary: String
    public let explanation: String
    public let steps: [String]
    /// What is lost or what to watch out for.
    public let warning: String
    public let opens: Opens

    public static func of(_ url: URL, isApplication: Bool, hasPhotoLibrary: Bool = false) -> Remedy {
        let name = url.lastPathComponent.lowercased()
        let parent = url.deletingLastPathComponent().lastPathComponent
        if isApplication {
            if name == "xcode.app" {
                return Remedy(summary: "La app. Se puede volver a instalar", explanation: "Xcode se vuelve a descargar desde la App Store cuando lo necesites.",
                              steps: ["Cierra Xcode.", "Arrástralo a la Papelera y vacíala."],
                              warning: "Sin él no podrás compilar apps, y volver a instalarlo son varios GB.", opens: .none)
            }
            return Remedy(summary: "Aplicación", explanation: "Si ya no la usas, puedes desinstalarla.",
                          steps: ["Cierra la app.", "Arrástrala a la Papelera y vacíala."],
                          warning: "Para recuperarla tendrás que instalarla de nuevo; si es de pago, guarda la licencia.", opens: .none)
        }
        if parent == "Application Support" && name == "claude" {
            return Remedy(summary: "Su máquina virtual y sus datos", explanation: "La mayor parte suele ser la máquina virtual que Claude usa para trabajar con tus archivos.",
                          steps: ["No hay una forma oficial de reducirla.", "Hay quien borra la carpeta «vm_bundles» con Claude cerrado; Claude la vuelve a descargar (unos 10 GB) cuando la necesita."],
                          warning: "Puedes perder datos de esas sesiones. Espacio no lo hace ni lo recomienda sin copia.",
                          opens: .application(bundleID: "com.anthropic.claudefordesktop", label: "Abrir Claude"))
        }
        if name == ".claude" {
            return Remedy(summary: "Conversaciones guardadas de Claude Code", explanation: "Casi todo suelen ser conversaciones anteriores. Claude Code puede borrar solo las antiguas.",
                          steps: ["Abre el archivo ~/.claude/settings.json.", "Para las de Terminal (30 días si no pones nada): \"cleanupPeriodDays\": 14", "Para las de la app de Claude, que se guardan sin límite: \"desktopSessionCleanupPeriodDays\": 14"],
                          warning: "No podrás retomar las borradas. No borres la carpeta a mano: ahí está también la memoria de tus proyectos.", opens: .none)
        }
        if name == ".colima" {
            return Remedy(summary: "Máquina virtual de Docker. Incluye las imágenes de la limpieza", explanation: "Al limpiar las imágenes sin usar, Espacio ya devuelve ese sitio a macOS. Para liberar más, quita contenedores que no uses.",
                          steps: ["En Terminal, mira los contenedores: docker ps -a", "Borra los que ya no uses: docker rm NOMBRE", "Vuelve a buscar espacio: sus imágenes aparecerán para limpiar."],
                          warning: "«colima delete --data» lo libera todo, pero borra también tus bases de datos y volúmenes.",
                          opens: .application(bundleID: "com.apple.Terminal", label: "Abrir Terminal"))
        }
        if name == "pictures" && hasPhotoLibrary {
            return Remedy(summary: "Tus fotos y vídeos", explanation: "Fotos puede guardar los originales en iCloud y dejar en el Mac versiones ligeras.",
                          steps: ["Abre Fotos › Ajustes › iCloud.", "Activa «Fotos en iCloud».", "Elige «Optimizar almacenamiento del Mac»."],
                          warning: "Necesitas sitio suficiente en iCloud. No pierdes fotos y el espacio se libera poco a poco.",
                          opens: .application(bundleID: "com.apple.Photos", label: "Abrir Fotos"))
        }
        if name == "coresimulator" {
            return Remedy(summary: "Simuladores de iOS y sus datos", explanation: "Los simuladores de versiones que ya no tienes instaladas se pueden quitar.",
                          steps: ["En Terminal: xcrun simctl delete unavailable"],
                          warning: "Se borran los datos que hubiera dentro de esos simuladores.",
                          opens: .application(bundleID: "com.apple.Terminal", label: "Abrir Terminal"))
        }
        if parent == "Containers" && name.contains(".") {
            return Remedy(summary: "Datos de esa app", explanation: "Mensajes, descargas o medios que guarda la propia app.",
                          steps: ["Abre la app.", "Busca en sus ajustes la opción de almacenamiento y borra lo que no necesites."],
                          warning: "No borres la carpeta a mano: perderías los datos de la app.",
                          opens: .application(bundleID: url.lastPathComponent, label: "Abrir la app"))
        }
        if parent == "Application Support" {
            return Remedy(summary: "Datos de esa app", explanation: "Bibliotecas, descargas y ajustes que guarda la propia app.",
                          steps: ["Abre la app.", "Busca en sus ajustes la opción de almacenamiento y borra lo que no necesites."],
                          warning: "No borres la carpeta a mano: perderías los datos de la app.", opens: .none)
        }
        if name.hasPrefix(".") || parent == "Developer" {
            return Remedy(summary: "Datos de una herramienta de desarrollo", explanation: "La crea una herramienta que has instalado.",
                          steps: ["Mira en Finder qué herramienta es.", "Usa su propio comando de limpieza, si lo tiene."],
                          warning: "Borrarla a mano puede romper esa herramienta.", opens: .none)
        }
        return Remedy(summary: "Tus archivos", explanation: "Solo tú sabes qué sobra aquí.",
                      steps: ["Ábrela en Finder y ordena por tamaño.", "Pasa a un disco externo o a iCloud lo que no necesites en el Mac."],
                      warning: "Comprueba que la copia se abre antes de borrar el original.", opens: .none)
    }

    /// Big things worth listing: not what the cleaning already offers, and not too small to matter.
    public static func worthListing(_ url: URL, bytes: Int64) -> Bool {
        bytes >= 2_000_000_000 && url.lastPathComponent.lowercased() != ".trash" && url.deletingLastPathComponent().lastPathComponent != "Caches"
    }
}
