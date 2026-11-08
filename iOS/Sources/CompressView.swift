import SwiftUI

/// Heavy PNG images (re-saved as HEIC) and heavy videos (re-encoded lighter): same content, much less space.
struct CompressView: View {
    @EnvironmentObject var model: CleanerModel
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: Set<String> = []
    @State private var preset: CompressionPreset = .hd1080
    @State private var confirming = false

    private var images: [ScanItem] { model.compressible.filter { $0.kind != .video } }
    private var videos: [ScanItem] { model.compressible.filter { $0.kind == .video } }
    private var selected: [ScanItem] { model.compressible.filter { chosen.contains($0.id) } }
    private func saving(_ item: ScanItem) -> Int64 { CompressionEstimate.savings(for: item, preset: preset) }
    private var estimatedSaving: Int64 { selected.reduce(0) { $0 + saving($1) } }
    private var allSelected: Bool { !model.compressible.isEmpty && model.compressible.allSatisfy { chosen.contains($0.id) } }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button(allSelected ? "Quitar selección" : "Seleccionar todo") {
                        chosen = allSelected ? [] : Set(model.compressible.map(\.id))
                    }
                    if !videos.isEmpty {
                        Picker("Calidad de vídeo", selection: $preset) {
                            ForEach(CompressionPreset.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }
                } footer: {
                    Text("El contenido sigue en tu fototeca con la misma fecha y lugar; solo pesa menos. Los originales van a «Eliminados recientemente» y se conservan 30 días por si el resultado no te convence. El ahorro mostrado es una estimación; después se mide el real.")
                }
                if !images.isEmpty { section("Capturas y fotos PNG → HEIC", images, footer: "Mismos píxeles, mucho menos peso. La copia en HEIC deja de contar como «captura de pantalla» en Fotos.") }
                if !videos.isEmpty { section("Vídeos pesados", videos, footer: "Solo vídeos que están de verdad en el iPhone, a 1080p o más y con mucha tasa de bits. No aparecen cámara lenta, cinematográficos ni timelapses.") }
            }
            .listStyle(.insetGrouped)
            .safeAreaInset(edge: .bottom) {
                Button { confirming = true } label: {
                    Text(selected.isEmpty ? "Elige elementos" : "Optimizar \(selected.count) · ahorro ~\(Format.bytes(estimatedSaving))")
                        .font(.headline).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .prominentButton().buttonBorderShape(.capsule).controlSize(.large).disabled(selected.isEmpty)
                .padding(.horizontal, 16).padding(.vertical, 10).background(.bar)
            }
            .navigationTitle("Optimizar espacio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } } }
            .confirmationDialog("¿Optimizar \(selected.count) elementos?", isPresented: $confirming, titleVisibility: .visible) {
                Button("Optimizar") { model.compress(selected, preset: preset); dismiss() }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Puede tardar varios minutos y gasta batería. Mantén la app abierta. Después iOS te pedirá confirmar el paso de los originales a «Eliminados recientemente».")
            }
        }
        .presentationDetents([.large])
    }

    private func section(_ title: String, _ items: [ScanItem], footer: String) -> some View {
        Section {
            ForEach(items) { item in
                Button {
                    if chosen.contains(item.id) { chosen.remove(item.id) } else { chosen.insert(item.id) }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: chosen.contains(item.id) ? "checkmark.circle.fill" : "circle")
                            .font(.title3).foregroundStyle(chosen.contains(item.id) ? Color.accentColor : Color.secondary)
                        AssetThumbnail(id: item.id, fallback: item.kind == .video ? "video" : "photo")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).lineLimit(1)
                            Text("\(Format.bytes(item.bytes)) → ~\(Format.bytes(max(0, item.bytes - saving(item)))) · \(item.detail)")
                                .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                        Spacer(minLength: 8)
                        Text("−\(Format.bytes(saving(item)))").font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(.green)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(chosen.contains(item.id) ? [.isSelected, .isButton] : .isButton)
            }
        } header: { Text("\(title) · \(items.count)") } footer: { Text(footer) }
    }
}
