import ActivityKit
import UIKit

/// Keeps one Live Activity in sync with the cleaning phase. Silently does nothing if the user disabled Live Activities.
@MainActor
final class LiveActivityController {
    private var activity: Activity<ScanActivityAttributes>?

    func sync(_ phase: CleanerModel.Phase, available: Int64, reviewCount: Int, reviewBytes: Int64, result: CleanResult?) {
        switch phase {
        case .working(let progress):
            push(.init(stage: .scanning, step: progress.title, detail: progress.detail.isEmpty ? "Todo ocurre en tu iPhone." : progress.detail,
                       available: available, fraction: progress.fraction))
        case .review:
            push(.init(stage: .review, step: "\(reviewCount) elementos para revisar", detail: "Hasta \(Format.bytes(reviewBytes)). Tú eliges qué se va.", available: available))
        case .done:
            let moved = result.map { Format.bytes($0.movedBytes) } ?? ""
            end(.init(stage: .done, step: "Limpieza hecha", detail: "\(moved) movidos a Eliminados recientemente.", available: available), after: 120)
        case .kept(let count):
            end(.init(stage: .done, step: "Todo se queda como está", detail: "\(count) elementos conservados.", available: available), after: 15)
        case .nothing:
            end(.init(stage: .done, step: "Nada que limpiar", detail: "No hay copias, capturas ni vídeos que revisar.", available: available), after: 30)
        case .idle:
            end(nil, after: 0)
        }
    }

    private func push(_ state: ScanActivityAttributes.ContentState) {
        let content = ActivityContent(state: state, staleDate: nil)
        if let activity {
            Task { await activity.update(content) }
        } else if ActivityAuthorizationInfo().areActivitiesEnabled {
            activity = try? Activity.request(attributes: ScanActivityAttributes(deviceName: UIDevice.current.model), content: content, pushType: nil)
        }
    }

    private func end(_ state: ScanActivityAttributes.ContentState?, after seconds: TimeInterval) {
        guard let current = activity else { return }
        activity = nil
        Task {
            let content = state.map { ActivityContent(state: $0, staleDate: nil) }
            await current.end(content, dismissalPolicy: seconds == 0 ? .immediate : .after(.now.addingTimeInterval(seconds)))
        }
    }
}
