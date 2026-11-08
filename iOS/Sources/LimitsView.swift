import SwiftUI

/// Honest scope: what an iPhone app is allowed to clean.
struct LimitsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            List {
                Section("Lo que sí hace") {
                    row("square.on.square", .blue, "Copias exactas", "Compara el contenido completo (SHA-256) de fotos y vídeos del iPhone.")
                    row("camera.viewfinder", .orange, "Capturas de pantalla", "Las lista para que elijas; los favoritos no aparecen.")
                    row("video.fill", .purple, "Vídeos pesados", "Ordenados por tamaño; nunca se marcan solos.")
                    row("folder.fill", .teal, "Carpetas de Archivos", "Archivos grandes de la carpeta que tú elijas.")
                }
                Section("Lo que iOS no permite") {
                    row("lock.shield.fill", .gray, "Cachés de otras apps y Datos del sistema", "Cada app vive aislada: ninguna puede borrar los datos de otra ni los del sistema.")
                    row("trash.fill", .gray, "Vaciar «Eliminados recientemente»", "Lo mueves tú desde Fotos; hasta entonces el espacio no vuelve.")
                }
                Section {
                    Button("Abrir Ajustes de esta app") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
                } footer: {
                    Text("Para descargar apps sin perder sus datos o revisar Datos del sistema, usa Ajustes › General › Almacenamiento del iPhone.")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Qué puede hacer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } } }
        }
        .presentationDetents([.large])
    }

    private func row(_ symbol: String, _ color: Color, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            SettingsIcon(symbol: symbol, color: color)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium))
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
