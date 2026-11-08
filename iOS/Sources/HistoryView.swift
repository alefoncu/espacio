import SwiftUI
import Charts

struct HistoryView: View {
    @EnvironmentObject var model: CleanerModel

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if model.history.samples.count < 2 {
                        Text("Se irá dibujando con el uso: se anota el espacio libre cada vez que abres la app.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        Chart(model.history.samples) { sample in
                            AreaMark(x: .value("Fecha", sample.date), y: .value("GB libres", Double(sample.available) / 1e9))
                                .foregroundStyle(LinearGradient(colors: [.blue.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom))
                            LineMark(x: .value("Fecha", sample.date), y: .value("GB libres", Double(sample.available) / 1e9))
                                .foregroundStyle(.blue).interpolationMethod(.monotone)
                        }
                        .chartYAxisLabel("GB libres")
                        .frame(height: 170)
                    }
                } header: { Text("Espacio libre") }

                Section {
                    LabeledContent("Conservados", value: "\(model.kept.ids.count)")
                    if !model.kept.ids.isEmpty {
                        Button("Volver a sugerirlos") { model.resetKept() }
                    }
                } header: { Text("Elementos que has decidido conservar") } footer: {
                    Text("Con «Conservar todo» marcas lo revisado para que no se vuelva a proponer. Nunca se borra nada por esto.")
                }

                Section("Limpiezas") {
                    if model.history.cleanings.isEmpty {
                        Text("Aún no has limpiado nada.").foregroundStyle(.secondary)
                    }
                    ForEach(model.history.cleanings) { cleaning in
                        DisclosureGroup {
                            ForEach(cleaning.lines, id: \.label) { line in
                                LabeledContent("\(line.label) · \(line.count)", value: Format.bytes(line.bytes))
                            }
                            LabeledContent("Cambio medido", value: "\(cleaning.measuredChange >= 0 ? "+" : "−")\(Format.bytes(abs(cleaning.measuredChange)))")
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(cleaning.date.formatted(date: .abbreviated, time: .shortened))
                                Text("\(cleaning.itemCount) elementos · \(Format.bytes(cleaning.movedBytes)) movidos").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Historial")
        }
    }
}
