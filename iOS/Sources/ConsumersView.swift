import SwiftUI

/// Read-only: what the Photos library holds on this iPhone. Nothing here deletes anything.
struct ConsumersView: View {
    @EnvironmentObject var model: CleanerModel

    var body: some View {
        NavigationStack {
            Group {
                if let overview = model.overview {
                    List {
                        Section {
                            let used = max(model.disk?.used ?? overview.total, overview.total)
                            category("Fotos", "photo.fill", .blue, overview.photoBytes, overview.photoCount, used)
                            category("Capturas", "camera.viewfinder", .orange, overview.screenshotBytes, overview.screenshotCount, used)
                            category("Vídeos", "video.fill", .purple, overview.videoBytes, overview.videoCount, used)
                            if let disk = model.disk {
                                other(max(0, disk.used - overview.total), used)
                            }
                        } header: { Text("Lo que ocupa espacio en este iPhone") } footer: {
                            Text("Solo cuenta lo que está de verdad en el dispositivo. «Apps, sistema y otros» es lo que queda del espacio usado al restar las fotos y vídeos: iOS no deja a una app ver el detalle.")
                        }
                        Section {
                            HStack(spacing: 12) {
                                SettingsIcon(symbol: "icloud.fill", color: .cyan)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack { Text("Solo en iCloud"); Spacer(); Text(Format.bytes(overview.cloudBytes)).monospacedDigit().foregroundStyle(.secondary) }
                                    Text(overview.cloudCount == 0 ? "Todo lo que tienes está descargado en el iPhone." : "\(overview.cloudCount) elementos · no ocupan espacio aquí")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .accessibilityElement(children: .combine)
                        } header: { Text("En iCloud") } footer: {
                            Text(overview.cloudCount == 0
                                 ? "Si usas iCloud Fotos, «Optimizar almacenamiento del iPhone» (Ajustes › Fotos) deja aquí solo las miniaturas y libera espacio."
                                 : "Estos originales no se proponen para borrar: no liberarían nada y se borrarían también de iCloud.")
                        }
                        Section {
                            ForEach(overview.largest) { item in
                                HStack(spacing: 12) {
                                    AssetThumbnail(id: item.id, fallback: item.kind == .video ? "video" : "photo")
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.title).lineLimit(1)
                                        HStack(spacing: 4) {
                                            if item.inCloud { Image(systemName: "icloud") }
                                            Text(item.detail).lineLimit(1)
                                        }.font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(Format.bytes(item.bytes)).monospacedDigit().foregroundStyle(item.inCloud ? .tertiary : .secondary)
                                }
                                .accessibilityElement(children: .combine)
                            }
                        } header: { Text("Lo más pesado") } footer: {
                            Text("\(overview.examined) elementos examinados\(overview.unverifiedLocality > 0 ? "; \(overview.unverifiedLocality) archivos pequeños no se comprobaron uno a uno" : "").")
                        }
                    }
                    .listStyle(.insetGrouped)
                } else {
                    ContentUnavailableView {
                        Label("Sin análisis todavía", systemImage: "chart.pie")
                    } description: {
                        Text("Pulsa LIMPIAR en la primera pestaña. Después verás aquí qué ocupan tus fotos, capturas y vídeos.")
                    }
                }
            }
            .navigationTitle("Lo que más ocupa")
        }
    }

    private func other(_ bytes: Int64, _ total: Int64) -> some View {
        HStack(spacing: 12) {
            SettingsIcon(symbol: "square.stack.3d.up.fill", color: .gray)
            VStack(alignment: .leading, spacing: 4) {
                HStack { Text("Apps, sistema y otros"); Spacer(); Text(Format.bytes(bytes)).monospacedDigit().foregroundStyle(.secondary) }
                ProgressView(value: Double(bytes), total: Double(max(total, 1))).tint(.gray)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func category(_ title: String, _ symbol: String, _ color: Color, _ bytes: Int64, _ count: Int, _ total: Int64) -> some View {
        HStack(spacing: 12) {
            SettingsIcon(symbol: symbol, color: color)
            VStack(alignment: .leading, spacing: 4) {
                HStack { Text(title); Spacer(); Text(Format.bytes(bytes)).monospacedDigit().foregroundStyle(.secondary) }
                ProgressView(value: Double(bytes), total: Double(max(total, 1))).tint(color)
                Text("\(count) elementos").font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
