import SwiftUI
import Photos

@main
struct StorageAutopilotApp: App {
    @StateObject private var model = CleanerModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .onChange(of: scenePhase) { _, phase in if phase == .active { model.refreshDisk() } }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var model: CleanerModel
    @State private var tab = 0
    var body: some View {
        content
        .onOpenURL { url in
            switch url.host {
            case "consumers": tab = 1
            case "history": tab = 2
            case "review":
                tab = 0
                if model.phase == .review { model.reviewMode = .photos; model.showReview = true }
            default:
                tab = 0
                if !model.isWorking { model.startClean() }
            }
        }
    }

    @ViewBuilder private var content: some View {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "widgetGallery") { WidgetGallery() } else { tabs }
        #else
        tabs
        #endif
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            HomeView().tabItem { Label("Limpieza", systemImage: "sparkles") }.tag(0)
            ConsumersView().tabItem { Label("Lo que más ocupa", systemImage: "chart.pie.fill") }.tag(1)
            HistoryView().tabItem { Label("Historial", systemImage: "clock.arrow.circlepath") }.tag(2)
        }
        .sheet(isPresented: $model.showReview, onDismiss: { model.dismissReview() }) {
            ReviewView().environmentObject(model)
        }
        .sheet(isPresented: $model.showCompress) {
            CompressView().environmentObject(model)
        }
        .task {
            if UserDefaults.standard.bool(forKey: "diagnose") {
                if PHPhotoLibrary.authorizationStatus(for: .readWrite) == .notDetermined { _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite) }
                await LibraryDiagnostics.run()
                exit(0)
            }
        }
        .onAppear {
            model.refreshDisk()
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "autoClean") { model.startClean() }
            #endif
        }
    }
}

#if DEBUG
/// Debug-only: renders the widget and Live Activity views at their real sizes (the simulator cannot place widgets from the command line).
struct WidgetGallery: View {
    private let samples: [(String, DiskInfo)] = [
        ("Holgado", DiskInfo(total: 256_000_000_000, available: 142_000_000_000)),
        ("Poco espacio", DiskInfo(total: 256_000_000_000, available: 3_400_000_000))
    ]
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Live Activity").font(.headline)
                ScanLockScreenView(state: .init(stage: .scanning, step: "Comprobando espacio real", detail: "9 100 de 14 500 archivos", available: 15_870_000_000, fraction: 0.62))
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                ScanLockScreenView(state: .init(stage: .review, step: "12 elementos para revisar", detail: "Hasta 1,4 GB. Tú eliges qué se va.", available: 15_870_000_000))
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                ForEach(samples, id: \.0) { name, disk in
                    Text(name).font(.headline)
                    HStack(spacing: 14) {
                        FreeSpaceView(disk: disk, style: .small).padding(16).frame(width: 158, height: 158)
                            .background(WidgetTone.background(disk), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                        FreeSpaceView(disk: disk, style: .circular).frame(width: 76, height: 76)
                            .background(.black, in: Circle()).environment(\.colorScheme, .dark)
                    }
                    FreeSpaceView(disk: disk, style: .medium).padding(16).frame(width: 338, height: 158)
                        .background(WidgetTone.background(disk), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                    FreeSpaceView(disk: disk, style: .rectangular).padding(10).frame(width: 170, height: 76, alignment: .leading)
                        .background(.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 16, style: .continuous)).environment(\.colorScheme, .dark)
                }
            }.padding()
        }
    }
}
#endif
