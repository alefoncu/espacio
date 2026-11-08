import SwiftUI

struct ReviewView: View {
    @EnvironmentObject var model: CleanerModel
    @Environment(\.dismiss) private var dismiss
    @State private var confirming = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label {
                        Text("Nada está seleccionado. Marca lo que quieras quitar o pulsa «Conservar todo» para no borrar nada. iOS te pedirá confirmación antes de mover algo a «Eliminados recientemente».")
                            .font(.subheadline).foregroundStyle(.secondary)
                    } icon: { Image(systemName: "hand.tap.fill").foregroundStyle(.tint) }
                }
                if model.reviewMode == .photos, (model.overview?.cloudCount ?? 0) > 0 {
                    Section {
                        Label {
                            Text("Tienes fotos que viven solo en iCloud, así que iCloud Fotos está activo: borrar una foto aquí también la borra de iCloud y de tus otros dispositivos.")
                                .font(.footnote).foregroundStyle(.secondary)
                        } icon: { Image(systemName: "icloud.fill").foregroundStyle(.blue) }
                    }
                }
                ForEach(model.currentGroups) { group in
                    Section {
                        ForEach(group.items) { item in ItemRow(item: item, selected: model.selection.contains(item.id)) { model.toggle(item) } }
                    } header: {
                        HStack {
                            Label(group.title, systemImage: group.symbol).font(.subheadline.weight(.semibold)).textCase(nil)
                            Spacer()
                            let all = group.items.allSatisfy { model.selection.contains($0.id) }
                            Button(all ? "Ninguno" : "Todos") { model.setAll(group, selected: !all) }.font(.subheadline).textCase(nil)
                        }
                    } footer: { Text("\(group.items.count) elementos · \(Format.bytes(group.bytes)). \(group.footer)") }
                }
            }
            .listStyle(.insetGrouped)
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 12) {
                    Button { model.keepAll() } label: { Text("Conservar todo").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6) }
                        .secondaryButton().buttonBorderShape(.capsule).controlSize(.large)
                    Button(role: .destructive) { confirming = true } label: {
                        Text(model.selection.isEmpty ? "Elige elementos" : "Mover \(model.selectedItems.count) · \(Format.bytes(model.selectedBytes))")
                            .font(.headline).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .prominentButton().tint(.red).buttonBorderShape(.capsule).controlSize(.large).disabled(model.selectedItems.isEmpty)
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(.bar)
            }
            .navigationTitle("Revisión")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } }
            }
            .confirmationDialog("¿Mover \(model.selectedItems.count) elementos (\(Format.bytes(model.selectedBytes)))?", isPresented: $confirming, titleVisibility: .visible) {
                Button("Mover a Eliminados recientemente", role: .destructive) { model.applySelection() }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Se conservan 30 días en «Eliminados recientemente». El espacio solo se libera al vaciarlo.")
            }
        }
        .presentationDetents([.large])
    }
}

private struct ItemRow: View {
    let item: ScanItem
    let selected: Bool
    let toggle: () -> Void
    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 12) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3).foregroundStyle(selected ? Color.accentColor : Color.secondary)
                if item.isAsset { AssetThumbnail(id: item.id, fallback: item.kind == .video ? "video" : "photo") }
                else { SettingsIcon(symbol: "doc.fill", color: .gray, size: 48) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(.body).lineLimit(1)
                    Text(item.detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer(minLength: 8)
                Text(Format.bytes(item.bytes)).font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: selected)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
    }
}
