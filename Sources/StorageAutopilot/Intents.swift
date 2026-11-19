import AppIntents
import AppKit
import StorageCore

/// Atajos y Spotlight: acciones de solo lectura o que abren la app. Ninguna elimina nada.
struct FreeSpaceIntent: AppIntent {
    static let title: LocalizedStringResource = "Consultar el espacio libre"
    static let description = IntentDescription("Dice cuánto espacio libre queda en tu Mac.")
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let capacity = try StorageTopologyEngine().capacity()
        let free = ByteCountFormatter.string(fromByteCount: capacity.available, countStyle: .decimal)
        let total = ByteCountFormatter.string(fromByteCount: capacity.total, countStyle: .decimal)
        let text = "\(free) libres de \(total)"
        return .result(value: text, dialog: IntentDialog(stringLiteral: text))
    }
}

struct StartScanIntent: AppIntent {
    static let title: LocalizedStringResource = "Analizar y limpiar"
    static let description = IntentDescription("Abre Espacio y empieza a analizar. Nada se elimina sin tu aprobación.")
    static let openAppWhenRun = true
    func perform() async throws -> some IntentResult {
        if let url = URL(string: "storageautopilot://scan") { await MainActor.run { _ = NSWorkspace.shared.open(url) } }
        return .result()
    }
}

struct OpenConsumersIntent: AppIntent {
    static let title: LocalizedStringResource = "Ver lo que más ocupa"
    static let description = IntentDescription("Abre Espacio en la lista de carpetas, apps y archivos grandes.")
    static let openAppWhenRun = true
    func perform() async throws -> some IntentResult {
        if let url = URL(string: "storageautopilot://consumers") { await MainActor.run { _ = NSWorkspace.shared.open(url) } }
        return .result()
    }
}

struct OpenHistoryIntent: AppIntent {
    static let title: LocalizedStringResource = "Ver el historial de espacio"
    static let description = IntentDescription("Abre Espacio en el historial de espacio libre y limpiezas.")
    static let openAppWhenRun = true
    func perform() async throws -> some IntentResult {
        if let url = URL(string: "storageautopilot://history") { await MainActor.run { _ = NSWorkspace.shared.open(url) } }
        return .result()
    }
}

struct EspacioShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: FreeSpaceIntent(), phrases: ["¿Cuánto espacio libre tengo en \(.applicationName)?", "Espacio libre en \(.applicationName)"],
                    shortTitle: "Espacio libre", systemImageName: "internaldrive")
        AppShortcut(intent: StartScanIntent(), phrases: ["Analizar con \(.applicationName)", "Limpiar con \(.applicationName)"],
                    shortTitle: "Analizar y limpiar", systemImageName: "sparkles")
        AppShortcut(intent: OpenConsumersIntent(), phrases: ["Qué ocupa más en \(.applicationName)"],
                    shortTitle: "Lo que más ocupa", systemImageName: "chart.pie")
        AppShortcut(intent: OpenHistoryIntent(), phrases: ["Historial de \(.applicationName)"],
                    shortTitle: "Historial", systemImageName: "clock.arrow.circlepath")
    }
}
