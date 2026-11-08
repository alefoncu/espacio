import ActivityKit
import SwiftUI

/// Live Activity shown on the Lock Screen and in the Dynamic Island while LIMPIAR runs.
struct ScanActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        enum Stage: String, Codable { case scanning, review, done }
        var stage: Stage
        var step: String
        var detail: String
        var available: Int64
        /// 0…1 while scanning; nil when the work has no measurable length.
        var fraction: Double? = nil
    }
    var deviceName: String
}

extension ScanActivityAttributes.ContentState {
    var symbol: String {
        switch stage {
        case .scanning: "magnifyingglass"
        case .review: "checklist"
        case .done: "checkmark.seal.fill"
        }
    }
    var tint: Color { stage == .done ? .green : .blue }
}

/// Lock Screen / banner presentation.
struct ScanLockScreenView: View {
    let state: ScanActivityAttributes.ContentState
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: state.symbol).font(.title).foregroundStyle(state.tint)
                .symbolEffect(.pulse, isActive: state.stage == .scanning)
                .frame(width: 40)
            VStack(alignment: .leading, spacing: 4) {
                Text(state.step).font(.headline).lineLimit(2)
                Text(state.detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                if state.stage == .scanning { ScanProgressBar(fraction: state.fraction).tint(state.tint) }
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 0) {
                Text(Format.bytes(state.available)).font(.system(.title3, design: .rounded, weight: .bold)).monospacedDigit()
                Text("libres").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(16)
    }
}

/// Determinate bar with the percentage; indeterminate only when there is nothing to measure.
struct ScanProgressBar: View {
    let fraction: Double?
    var body: some View {
        if let fraction {
            HStack(spacing: 8) {
                ProgressView(value: min(max(fraction, 0), 1)).progressViewStyle(.linear)
                Text(fraction, format: .percent.precision(.fractionLength(0))).font(.caption.weight(.semibold)).monospacedDigit()
            }
        } else {
            ProgressView().progressViewStyle(.linear)
        }
    }
}
