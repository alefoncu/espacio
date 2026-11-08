import SwiftUI
import UniformTypeIdentifiers

struct HomeView: View {
    @EnvironmentObject var model: CleanerModel
    @Environment(\.openURL) private var openURL
    @State private var pickingFolder = false
    @State private var showLimits = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    StorageHero(disk: model.disk)
                    cleanCard
                    if let notice = model.notice {
                        Label(notice, systemImage: "info.circle.fill")
                            .font(.footnote).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(14).neutralCard(radius: 18)
                    }
                    if !model.pendingOriginals.isEmpty { pendingCard }
                    if model.awaitingEmptyBytes > 0 { emptyTrashCard }
                    if let result = model.result { resultCard(result) }
                    if !model.compressible.isEmpty { compressCard }
                    HStack(spacing: 12) {
                        toolCard("Carpeta de Archivos", "Busca archivos grandes en una carpeta que elijas.", "folder.fill", .teal) { pickingFolder = true }
                        toolCard("Qué puede hacer", "Lo que iOS permite limpiar y lo que no.", "info.circle.fill", .purple) { showLimits = true }
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 24)
            }
            .background(AmbientBackdrop(color: StorageTone.palette(for: model.disk)[0]))
            .navigationTitle("Espacio")
            .navigationBarTitleDisplayMode(.large)
            .refreshable { model.refreshDisk() }
        }
        .fileImporter(isPresented: $pickingFolder, allowedContentTypes: [.folder]) { outcome in
            if case .success(let url) = outcome { model.scanFolder(url) }
        }
        .sheet(isPresented: $showLimits) { LimitsView() }
    }

    // MARK: Main card

    private var cleanCard: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 42)).symbolRenderingMode(.hierarchical)
                .foregroundStyle(model.photoAccessDenied ? Color.orange : Color.accentColor)
                .symbolEffect(.pulse, isActive: model.isWorking)
                .contentTransition(.symbolEffect(.replace))
            Text(headline).font(.title3.weight(.semibold)).multilineTextAlignment(.center)
            if let progress = model.progress {
                ScanProgressBar(fraction: progress.fraction).tint(.accentColor).padding(.horizontal, 4)
                if !progress.detail.isEmpty { Text(progress.detail).font(.footnote).foregroundStyle(.secondary).monospacedDigit() }
            }
            Text(subline).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button { model.primaryAction() } label: {
                Text(buttonTitle).font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .prominentButton().buttonBorderShape(.capsule).controlSize(.large)
            .tint(model.isWorking ? .red : .accentColor)
            .sensoryFeedback(.impact(weight: .medium), trigger: phaseKind)
            .padding(.top, 4)
            if model.photoAccessDenied {
                Button("Abrir Ajustes") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
                    .secondaryButton().buttonBorderShape(.capsule)
            }
        }
        .padding(20).frame(maxWidth: .infinity).neutralCard(radius: 28)
        .animation(Theme.transition, value: model.phase)
    }

    /// Coarse phase so the haptic fires on transitions, not on every progress message.
    private var phaseKind: Int {
        switch model.phase { case .idle: 0; case .working: 1; case .review: 2; case .done: 3; case .nothing: 4; case .kept: 5 }
    }

    private var symbol: String {
        switch model.phase {
        case .working: "magnifyingglass"
        case .review: "checklist"
        case .done: "checkmark.seal.fill"
        case .nothing: "hand.thumbsup.fill"
        case .kept: "hand.raised.fill"
        case .idle: model.photoAccessDenied ? "lock.shield" : "sparkles"
        }
    }
    private var headline: String {
        switch model.phase {
        case .working(let progress): progress.title
        case .review: "\(model.groups.reduce(0) { $0 + $1.items.count }) elementos para revisar"
        case .done: "Hecho"
        case .nothing: "Nada que limpiar con seguridad"
        case .kept: "Todo se queda como está"
        case .idle: "Listo para limpiar"
        }
    }
    private var subline: String {
        switch model.phase {
        case .working: "Todo ocurre en tu iPhone. No se sube nada."
        case .review: "Hasta \(Format.bytes(model.reviewableBytes)) entre copias, fotos parecidas, capturas y vídeos pesados.\(model.compressible.isEmpty ? "" : " Además puedes comprimir vídeos (~\(Format.bytes(model.compressionPotential))).") Tú eliges qué se va."
        case .done: "Los elementos están en «Eliminados recientemente» 30 días. El espacio vuelve cuando lo vacíes."
        case .nothing: "No encontré copias exactas, capturas ni vídeos pesados que valga la pena revisar."
        case .kept(let count): "No se ha movido nada. Esos \(count) elementos no se volverán a sugerir; puedes restaurarlos en Historial."
        case .idle: "Busca copias exactas, fotos parecidas, capturas y vídeos pesados, y propone comprimir vídeos. Nada se elimina sin tu revisión."
        }
    }
    private var buttonTitle: String {
        switch model.phase {
        case .working: "DETENER"
        case .review: "REVISAR"
        case .done, .nothing, .kept: "ANALIZAR DE NUEVO"
        case .idle: "LIMPIAR"
        }
    }

    // MARK: Cards

    private var compressCard: some View {
        Button { model.showCompress = true } label: {
            HStack(spacing: 14) {
                Image(systemName: "arrow.down.right.and.arrow.up.left.video.fill").font(.title).frame(width: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Optimizar fotos y vídeos").font(.headline)
                    Text("\(model.compressible.count) elementos (capturas PNG y vídeos pesados) · ahorro estimado ~\(Format.bytes(model.compressionPotential)) sin perder nada")
                        .font(.footnote).opacity(0.9).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.bold)).opacity(0.8)
            }
            .foregroundStyle(.white)
            .padding(16).frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.pink.gradient))
            .colorGlass(.pink, radius: 24, interactive: true)
        }
        .buttonStyle(.plain)
        .disabled(model.isWorking)
    }

    /// Photos keeps moved items for 30 days and an app cannot empty that album: this is where most people lose the space they thought they freed.
    private var emptyTrashCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Falta un paso para recuperar el espacio", systemImage: "trash.fill").font(.headline).foregroundStyle(.orange)
            Text("\(Format.bytes(model.awaitingEmptyBytes)) siguen ocupando sitio en «Eliminados recientemente». En Fotos: Álbumes › Eliminados recientemente › Seleccionar › Eliminar todo.")
                .font(.footnote).foregroundStyle(.secondary)
            HStack(spacing: 10) {
                Button { if let url = URL(string: "photos-redirect://") { openURL(url) } } label: { Text("Abrir Fotos").font(.headline).frame(maxWidth: .infinity) }
                    .prominentButton().buttonBorderShape(.capsule).tint(.orange)
                Button { model.markEmptied() } label: { Text("Ya lo vacié").font(.headline).frame(maxWidth: .infinity) }
                    .secondaryButton().buttonBorderShape(.capsule)
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).neutralCard(radius: 24)
    }

    private var pendingCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Originales pendientes", systemImage: "exclamationmark.triangle.fill").font(.headline).foregroundStyle(.orange)
            Text("Ya hay \(model.pendingOriginals.count) \(model.pendingOriginals.count == 1 ? "copia optimizada guardada" : "copias optimizadas guardadas"), pero los originales (\(Format.bytes(model.pendingOriginals.reduce(0) { $0 + $1.originalBytes }))) siguen ahí. Hasta que los muevas a «Eliminados recientemente» no se libera espacio.")
                .font(.footnote).foregroundStyle(.secondary)
            Button { model.startFinishPending() } label: { Text("Mover originales").font(.headline).frame(maxWidth: .infinity) }
                .prominentButton().buttonBorderShape(.capsule).tint(.orange).disabled(model.isWorking)
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).neutralCard(radius: 24)
    }

    private func resultCard(_ result: CleanResult) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Última limpieza", systemImage: "checkmark.seal.fill").font(.headline).foregroundStyle(.green)
            HStack(alignment: .firstTextBaseline) {
                Text(Format.bytes(result.movedBytes)).font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit()
                Text("movidos a Eliminados recientemente").font(.subheadline).foregroundStyle(.secondary)
            }
            if let saved = result.savedBytes {
                Label("Ahorro neto tras comprimir: \(Format.bytes(saved))", systemImage: "arrow.down.circle.fill").font(.subheadline.weight(.semibold)).foregroundStyle(.green)
            }
            ForEach(result.lines, id: \.label) { line in
                HStack { Text("\(line.label) · \(line.count)"); Spacer(); Text(Format.bytes(line.bytes)).monospacedDigit().foregroundStyle(.secondary) }
                    .font(.subheadline)
            }
            Divider()
            Text("Cambio medido ahora en el espacio libre: \(result.measuredChange >= 0 ? "+" : "−")\(Format.bytes(abs(result.measuredChange))). Vacía «Eliminados recientemente» en Fotos para recuperar el resto.")
                .font(.footnote).foregroundStyle(.secondary)
            if result.failures > 0 {
                Text("\(result.failures) elementos no se pudieron mover y se conservan.").font(.footnote).foregroundStyle(.orange)
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).neutralCard(radius: 24)
    }

    private func toolCard(_ title: String, _ subtitle: String, _ symbol: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: symbol).font(.title2)
                Spacer(minLength: 0)
                Text(title).font(.headline).multilineTextAlignment(.leading)
                Text(subtitle).font(.caption).opacity(0.85).multilineTextAlignment(.leading)
            }
            .foregroundStyle(.white)
            .padding(16).frame(maxWidth: .infinity, minHeight: 150, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(color.gradient))
            .colorGlass(color, radius: 24, interactive: true)
        }
        .buttonStyle(.plain)
        .disabled(model.isWorking)
    }
}
