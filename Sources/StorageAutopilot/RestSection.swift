import SwiftUI
import AppKit
import StorageCore

/// When cleaning is not enough: where the rest of the space is and what can be done. Nothing here removes anything.
struct RestSection: View {
    let model: AppModel
    /// Bytes still missing after everything the cleaning offers.
    let missing: Int64
    @State private var open: URL?
    @State private var hidden = HiddenItems.load()

    private var items: [SpaceConsumer] {
        Array(model.consumers.filter { Remedy.worthListing($0.url, bytes: $0.bytes) && !hidden.contains($0.url.path) }.sorted { $0.bytes > $1.bytes }.prefix(6))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Aun marcando todo, te faltarían unos \(roundedGB(missing))").font(.headline).accessibilityAddTraits(.isHeader)
                Text("Esto es lo que más ocupa además. No lo borro yo: te digo cómo recuperarlo.")
                    .font(.callout).foregroundStyle(AppTheme.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if !items.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.url) { index, item in
                        if index > 0 { Divider().padding(.leading, 54) }
                        row(item)
                    }
                }.card()
            }
            if model.loadingConsumers {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Midiendo tus carpetas…").font(.callout).foregroundStyle(AppTheme.secondary) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 10)
        .task { if model.consumers.isEmpty && !model.loadingConsumers { model.loadConsumers() } }
    }

    private func remedy(_ item: SpaceConsumer) -> Remedy {
        var photos = false
        if item.url.lastPathComponent == "Pictures" {
            let inside = (try? FileManager.default.contentsOfDirectory(at: item.url, includingPropertiesForKeys: nil)) ?? []
            photos = inside.contains { $0.pathExtension.lowercased() == "photoslibrary" }
        }
        return Remedy.of(item.url, isApplication: item.isApplication, hasPhotoLibrary: photos)
    }

    private func row(_ item: SpaceConsumer) -> some View {
        let info = remedy(item)
        let expanded = open == item.url
        return VStack(alignment: .leading, spacing: 0) {
            Button { open = expanded ? nil : item.url } label: {
                HStack(spacing: 12) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path)).resizable().frame(width: 28, height: 28).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(distinctTitle(item, among: model.consumers)).lineLimit(1).truncationMode(.middle)
                        Text(L(info.summary)).font(.caption).foregroundStyle(AppTheme.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Text((item.complete ? "" : "≥ ") + fileBytes(item.bytes)).monospacedDigit().fontWeight(.semibold)
                    Text(expanded ? String(localized: "Cerrar") : String(localized: "Ver cómo")).font(.callout.weight(.semibold)).foregroundStyle(AppTheme.brand).frame(width: 74, alignment: .trailing)
                    Image(systemName: "chevron.down").font(.caption.weight(.bold)).foregroundStyle(AppTheme.secondary).rotationEffect(.degrees(expanded ? 0 : -90)).frame(width: 14)
                }
                .padding(.horizontal, 14).frame(minHeight: 52).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text(expanded ? "Ocultar detalle" : "Mostrar detalle"))
            if expanded { detail(item, info) }
        }
        .contextMenu {
            Button("Mostrar en Finder") { FileActions.reveal(item.url) }
            Button("Ocultar de esta lista") { hidden.insert(item.url.path); HiddenItems.save(hidden) }
        }
    }

    private func detail(_ item: SpaceConsumer, _ info: Remedy) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L(info.explanation))
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(info.steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(index + 1).").monospacedDigit().foregroundStyle(AppTheme.secondary)
                        Text(L(step)).textSelection(.enabled)
                    }
                }
            }
            Label(L(info.warning), systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(AppTheme.secondary)
            HStack(spacing: 8) {
                if case .application(let bundleID, let label) = info.opens, let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                    Button(L(label)) { NSWorkspace.shared.open(app) }.buttonStyle(.primaryPill)
                }
                Button("Mostrar en Finder") { FileActions.reveal(item.url) }.buttonStyle(.secondaryPill)
            }.padding(.top, 2)
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.leading, 54).padding(.trailing, 14).padding(.bottom, 14)
    }
}
