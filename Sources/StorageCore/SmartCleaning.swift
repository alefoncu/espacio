import Foundation
import Darwin
import AppKit

/// Narrow, declarative rules for data that its owner documents as rebuildable
/// (caches, build products, simulator devices whose runtime is gone, old logs).
/// Each rule names the exact locations it covers; nothing is inferred from size or age alone.
public enum RegenerableRule: String, Codable, Sendable, CaseIterable {
    case appCache = "REGENERABLE_APP_CACHE_V1"
    case containerCache = "REGENERABLE_CONTAINER_CACHE_V1"
    case browserEngineCache = "REGENERABLE_CHROMIUM_CACHE_V1"
    case developerCache = "REGENERABLE_DEVELOPER_CACHE_V1"
    case derivedData = "XCODE_DERIVED_DATA_V1"
    case deviceSupport = "XCODE_DEVICE_SUPPORT_V1"
    case unavailableSimulator = "SIMCTL_UNAVAILABLE_DEVICE_V1"
    case simulatorWithData = "SIMCTL_DEVICE_WITH_DATA_V1"
    case dockerImages = "DOCKER_UNUSED_IMAGES_V1"
    case oldLogs = "OLD_USER_LOGS_V1"
    case firmware = "IPSW_FIRMWARE_V1"
    case trash = "USER_TRASH_V1"
}

/// Applications and processes that are running right now. Data that may belong to one of them is left alone.
public struct RunningApplications: Sendable {
    let bundleIDs: [String]
    let names: Set<String>
    let words: Set<String>
    public init(bundleIDs: [String], names: [String]) {
        self.bundleIDs = bundleIDs.map { $0.lowercased() }
        self.names = Set(names.map(Self.normalized).filter { $0.count >= 3 })
        self.words = Set((names + bundleIDs.flatMap { $0.split(separator: ".").dropFirst().map(String.init) }).flatMap(Self.words))
    }
    public static func current() -> Self {
        let apps = NSWorkspace.shared.runningApplications
        // Helpers and command-line tools (node, dart, embedded app services) are not all NSRunningApplications.
        return Self(bundleIDs: apps.compactMap(\.bundleIdentifier), names: apps.compactMap(\.localizedName) + apps.compactMap { $0.executableURL?.lastPathComponent } + processNames())
    }
    static func processNames() -> [String] {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
        var size = 0
        guard sysctl(&mib, 4, nil, &size, nil, 0) == 0, size > 0 else { return [] }
        let stride = MemoryLayout<kinfo_proc>.stride
        var processes = [kinfo_proc](repeating: kinfo_proc(), count: size / stride + 32)
        size = processes.count * stride
        guard sysctl(&mib, 4, &processes, &size, nil, 0) == 0 else { return [] }
        return processes.prefix(size / stride).map { process in
            withUnsafeBytes(of: process.kp_proc.p_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        }.filter { !$0.isEmpty }
    }
    static func normalized(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }
    // Words that say nothing about ownership.
    private static let genericWords: Set<String> = ["cache", "caches", "service", "services", "helper", "agent", "client", "desktop", "macos", "data", "support", "update", "updater", "runtime", "runtimes", "renderer", "plugin", "plugins", "server", "daemon", "launcher", "framework", "app", "apps", "web", "code", "shared", "local", "storage", "nodejs", "user", "users", "temp", "tools", "core", "system", "store", "files"]
    static func words(_ s: String) -> [String] {
        s.lowercased().split { !($0.isLetter || $0.isNumber) }.map(String.init).filter { $0.count >= 4 && !genericWords.contains($0) }
    }
    /// Conservative: a short or ambiguous name counts as owned, and any shared distinctive word counts as a match.
    public func owns(_ token: String) -> Bool {
        let lower = token.lowercased()
        for id in bundleIDs where lower == id || lower.hasPrefix(id + ".") || id.hasPrefix(lower + ".") { return true }
        let n = Self.normalized(token)
        guard n.count >= 3 else { return true }
        if names.contains(n) { return true }
        let tokenWords = lower.hasPrefix("com.") || lower.hasPrefix("org.") || lower.hasPrefix("net.") || lower.hasPrefix("io.") ? Self.words(String(lower.split(separator: ".").dropFirst(2).joined(separator: "."))) : Self.words(token)
        return tokenWords.contains { words.contains($0) }
    }
}

struct TreeMeasurement { var bytes: Int64 = 0; var files = 0; var newest: Date?; var complete = true }

public struct CleanedItem: Sendable, Identifiable {
    public let id = UUID()
    public let title: String
    public let bytes: Int64
    public let detail: String
}

public struct SmartCleaningResult: Sendable {
    public var cleaned: [CleanedItem] = []
    public var completed = 0
    public var deferred = 0
    public var removedBytes: Int64 = 0
    public var notes: [String] = []
}

public struct SmartCleaningEngine: Sendable {
    public let home: URL
    let store: BoundedLocalStore
    let running: @Sendable () -> RunningApplications
    let simulatorTool: @Sendable ([String]) throws -> Data
    /// First argument names the tool ("docker" or "colima"); the rest are its arguments.
    let containerTool: @Sendable ([String]) throws -> Data
    /// Writes newer than this are treated as activity; the owner may still be using the data.
    static let quietPeriod: TimeInterval = 15 * 60
    static let minimumBytes: Int64 = 1_048_576
    public init() {
        self.init(home: FileManager.default.homeDirectoryForCurrentUser, store: BoundedLocalStore(), running: { RunningApplications.current() }, simulatorTool: { try Self.runSimctl($0) }, containerTool: { try Self.runContainerTool($0) })
    }
    init(home: URL, store: BoundedLocalStore, running: @escaping @Sendable () -> RunningApplications, simulatorTool: @escaping @Sendable ([String]) throws -> Data, containerTool: @escaping @Sendable ([String]) throws -> Data = { _ in throw CleaningExecutionError.unsafeResource }) {
        self.home = home; self.store = store; self.running = running; self.simulatorTool = simulatorTool; self.containerTool = containerTool
    }

    // Apple daemons keep these open permanently or use them as identity stores.
    private static let appleCacheNames: Set<String> = ["animoji", "audiounitcache", "cloudkit", "conversationcache", "familycircle", "familycircled", "gamekit", "geoservices", "passkit", "sharedimagecache", "trickplay", "arfilecache", "lsmimagecache", "phtphenotype", "jetpackcache", "metadata", "tvappbag", "ssu", "featuresconfig", "gippseudonymousid", "menkaureenabled", "temporaryitems", "storageautopilot", "localstorageautopilotmac"]
    private static let chromiumCacheNames = ["Cache", "Code Cache", "GPUCache", "DawnCache", "DawnGraphiteCache", "DawnWebGPUCache", "GrShaderCache", "ShaderCache", "CachedData", "CachedExtensionVSIXs", "Service Worker/CacheStorage"]
    // Intentional downloads (models, runtimes the user picked) are not caches even under ~/.cache.
    private static let protectedXDGNames: Set<String> = ["huggingface", "lmstudio", "torch", "ollama", "whisper", "pypoetry"]

    // MARK: Discovery

    public func review(now: Date = Date(), currentDirectory: @Sendable (URL) -> Void = { _ in }) -> CleaningReview? {
        let items = discover(now: now, currentDirectory: currentDirectory)
        return items.isEmpty ? nil : CleaningReview(id: UUID(), kind: .regenerable, candidates: items, created: Date())
    }

    public func discover(now: Date = Date(), currentDirectory: @Sendable (URL) -> Void = { _ in }) -> [StorageCandidate] {
        let apps = running()
        var items: [StorageCandidate] = []
        let fm = FileManager.default
        func children(_ relative: String) -> [URL] {
            let url = home.appendingPathComponent(relative)
            return (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [])) ?? []
        }
        func offer(_ url: URL, rule: RegenerableRule, title: String, reason: String, owners: [String], wholeDirectory: Bool, preselected: Bool = true, allowRecent: Bool = false) {
            if Task.isCancelled { return }
            guard owners.allSatisfy({ !apps.owns($0) }) else { return }
            currentDirectory(url)
            guard var c = try? MetadataReader().read(url), c.isDirectory, Self.safeRoot(c, home: home) else { return }
            let size = Self.measure(url)
            guard size.bytes >= Self.minimumBytes else { return }
            var recent = false
            if let newest = size.newest, now.timeIntervalSince(newest) < Self.quietPeriod {
                // A developer tool wrote here moments ago. It is still only a cache, so the user may decide; never preselected.
                guard allowRecent else { return }
                recent = true
            }
            c.allocatedSize = size.bytes
            c.category = rule == .trash ? .trash : rule == .derivedData || rule == .deviceSupport || rule == .unavailableSimulator || rule == .developerCache ? .developer : .caches
            c.subcategory = title; c.decisionReason = reason
            c.ruleIdentifier = rule.rawValue; c.relatedApplications = owners
            c.confidence = .verified; c.risk = rule == .trash ? .high : .minimal; c.importance = rule == .trash ? .normal : .disposable
            c.recoverability = rule == .trash ? .irreversible : .regenerable
            c.recommendedAction = rule == .trash ? .emptyTrash : .deleteRegenerable
            c.evidence += [wholeDirectory ? "MODE_WHOLE" : "MODE_CONTENTS", "OWNER_NOT_RUNNING"] + (allowRecent ? [] : ["NO_WRITES_15_MIN"]) + (preselected && !recent ? ["PRESELECTED"] : []) + (recent ? ["ALLOW_RECENT"] : [])
            if recent { c.decisionReason = String(localized: String.LocalizationValue(c.decisionReason)) + " " + String(localized: "Se ha escrito hace poco: si tu editor o herramienta la está usando, ciérralo antes.") }
            if !size.complete { c.warnings.append("Medición parcial: el tamaño real puede ser mayor.") }
            items.append(c)
        }

        // 1. Per-application caches. Apple documents Library/Caches as data the app can recreate.
        for url in children("Library/Caches") {
            let name = url.lastPathComponent
            guard !name.lowercased().hasPrefix("com.apple."), !Self.appleCacheNames.contains(RunningApplications.normalized(name)) else { continue }
            offer(url, rule: .appCache, title: String(localized: "Caché de \(Self.friendlyName(name))"), reason: String(localized: "Caché de aplicación. Se regenera sola cuando la app la necesite."), owners: [name], wholeDirectory: false)
        }
        // 2. Sandboxed applications keep their cache inside their container.
        for container in children("Library/Containers") {
            let id = container.lastPathComponent
            guard !id.lowercased().hasPrefix("com.apple.") else { continue }
            offer(container.appendingPathComponent("Data/Library/Caches"), rule: .containerCache, title: String(localized: "Caché de \(Self.friendlyName(id))"), reason: String(localized: "Caché dentro del contenedor de la app. Sus documentos y ajustes se conservan."), owners: [id], wholeDirectory: false)
        }
        // 3. Chromium/Electron engine caches (Slack, Teams, VS Code, Discord…), recreated on next launch.
        for app in children("Library/Application Support") where !app.lastPathComponent.lowercased().hasPrefix("com.apple.") {
            var parents = [app]
            parents += ((try? fm.contentsOfDirectory(at: app, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []).prefix(40)
            for parent in parents {
                for cacheName in Self.chromiumCacheNames {
                    let owners = parent == app ? [app.lastPathComponent] : [app.lastPathComponent, parent.lastPathComponent]
                    offer(parent.appendingPathComponent(cacheName), rule: .browserEngineCache, title: String(localized: "Caché web de \(Self.friendlyName(parent.lastPathComponent.first?.isLetter == true ? parent.lastPathComponent : app.lastPathComponent))"), reason: String(localized: "Caché del motor web de la app (\(cacheName)). Se reconstruye al abrirla."), owners: owners, wholeDirectory: true)
                }
            }
        }
        // 4. Package-manager and toolchain caches with a documented clean command.
        let developer: [(String, String, [String])] = [
            (".npm/_cacache", "Caché de npm", ["npm"]),
            (".npm/_npx", "Paquetes temporales de npx", ["npm", "npx"]),
            (".dartServer", "Caché del analizador de Dart/Flutter", ["dart", "flutter"]),
            (".gradle/caches", "Caché de Gradle", ["gradle", "java"]),
            (".cargo/registry/cache", "Descargas de Cargo", ["cargo"]),
            (".cargo/registry/src", "Fuentes descomprimidas de Cargo", ["cargo"]),
            ("Library/Developer/CoreSimulator/Caches", "Caché de simuladores", ["com.apple.iphonesimulator", "com.apple.dt.Xcode"]),
            ("Library/Developer/Xcode/Products", "Productos de compilación de Xcode", ["com.apple.dt.Xcode"]),
            ("Library/Developer/Xcode/DocumentationCache", "Caché de documentación de Xcode", ["com.apple.dt.Xcode"]),
            (".pub-cache/hosted", "Paquetes descargados de Dart/Flutter (pub)", ["dart", "flutter"]),
            (".pub-cache/git", "Paquetes Git de Dart/Flutter (pub)", ["dart", "flutter"]),
            (".expo/expo-go", "Expo Go descargado", ["expo", "node"]),
            (".expo/versions-cache", "Caché de versiones de Expo", ["expo", "node"]),
            (".expo/native-modules-cache", "Caché de módulos nativos de Expo", ["expo", "node"]),
            (".expo/ios-simulator-app-cache", "Caché de apps del simulador de Expo", ["expo", "node"]),
            (".android/cache", "Caché del SDK de Android", ["studio", "adb"]),
            (".cocoapods/repos/trunk", "Especificaciones de CocoaPods", ["pod", "com.apple.dt.Xcode"]),
            (".bun/install/cache", "Caché de Bun", ["bun"]),
            (".yarn/berry/cache", "Caché global de Yarn", ["yarn", "node"]),
            (".cargo/git", "Repositorios descargados de Cargo", ["cargo", "rustc"]),
            (".rustup/downloads", "Descargas de rustup", ["rustup", "cargo"]),
            ("miniconda3/pkgs", "Paquetes descargados de Conda", ["conda", "python"]),
            ("anaconda3/pkgs", "Paquetes descargados de Conda", ["conda", "python"]),
            (".conda/pkgs", "Paquetes descargados de Conda", ["conda", "python"]),
            ("Library/Unity/cache", "Caché de Unity", ["com.unity3d.unityhub", "unity"]),
            ("Library/Application Support/Adobe/Common/Media Cache Files", "Archivos de caché de medios de Adobe", ["premiere", "after effects", "media encoder", "audition"]),
            ("Library/Application Support/Adobe/Common/Media Cache", "Base de caché de medios de Adobe", ["premiere", "after effects", "media encoder", "audition"]),
            (".m2/repository", "Dependencias descargadas de Maven", ["mvn", "java", "idea"]),
            (".nuget/packages", "Paquetes descargados de NuGet", ["dotnet", "nuget"])
        ]
        // Large re-downloads that break offline builds: offered, but the user must tick them.
        let manualOnly: Set<String> = [".m2/repository", ".nuget/packages", "miniconda3/pkgs", "anaconda3/pkgs", ".conda/pkgs"]
        for (path, title, owners) in developer {
            offer(home.appendingPathComponent(path), rule: .developerCache, title: String(localized: String.LocalizationValue(title)), reason: String(localized: "Caché de herramientas de desarrollo. Se vuelve a descargar o generar cuando haga falta (puede requerir Internet)."), owners: owners, wholeDirectory: true, preselected: !manualOnly.contains(path), allowRecent: true)
        }
        for url in children(".cache") where !Self.protectedXDGNames.contains(RunningApplications.normalized(url.lastPathComponent)) {
            offer(url, rule: .developerCache, title: String(localized: "Caché de \(Self.friendlyName(url.lastPathComponent))"), reason: String(localized: "Caché de línea de comandos (~/.cache). Se regenera al usarse."), owners: [url.lastPathComponent], wholeDirectory: true, allowRecent: true)
        }
        // 5. Xcode build products and device symbols.
        for project in children("Library/Developer/Xcode/DerivedData") {
            let name = project.lastPathComponent.split(separator: "-").dropLast().joined(separator: "-")
            offer(project, rule: .derivedData, title: String(localized: "DerivedData de \(name.isEmpty ? project.lastPathComponent : name)"), reason: String(localized: "Índices y productos de compilación de Xcode. Se regeneran en la próxima compilación."), owners: ["com.apple.dt.Xcode"], wholeDirectory: true)
        }
        for platform in ["iOS", "watchOS", "tvOS", "visionOS", "macOS"] {
            let versions = children("Library/Developer/Xcode/\(platform) DeviceSupport").sorted { $0.lastPathComponent.compare($1.lastPathComponent, options: .numeric) == .orderedAscending }
            // Keep the newest symbols; older ones are copied again if that device version reconnects.
            for version in versions.dropLast() {
                offer(version, rule: .deviceSupport, title: String(localized: "Símbolos de \(platform) \(version.lastPathComponent)"), reason: String(localized: "Símbolos de depuración de una versión anterior. Xcode los vuelve a copiar si conectas un dispositivo con esa versión."), owners: ["com.apple.dt.Xcode"], wholeDirectory: true)
            }
        }
        // 5b. Docker images that no container uses (Colima/Docker CLI), only on explicit approval.
        items += dockerImages()
        // 6. Simulator devices whose runtime is no longer installed cannot boot again.
        items += unavailableSimulators(apps: apps)
        items += simulatorsWithData(apps: apps)
        // 7. Old logs and downloaded firmware.
        if let logs = oldLogs(now: now) { items.append(logs) }
        for folder in ["Library/iTunes/iPhone Software Updates", "Library/iTunes/iPad Software Updates"] {
            offer(home.appendingPathComponent(folder), rule: .firmware, title: String(localized: "Firmware descargado (\(folder.contains("iPad") ? "iPad" : "iPhone"))"), reason: String(localized: "Archivos .ipsw de actualización. Finder los vuelve a descargar si los necesita."), owners: ["com.apple.finder.restore"], wholeDirectory: false)
        }
        // 8. Trash: irreversible, never preselected.
        offer(home.appendingPathComponent(".Trash"), rule: .trash, title: String(localized: "Vaciar la Papelera"), reason: String(localized: "Elimina definitivamente lo que ya está en la Papelera. No se puede deshacer."), owners: [], wholeDirectory: false, preselected: false)

        // Nested matches (e.g. a container cache inside another root) are counted once.
        var unique: [StorageCandidate] = []
        for c in items.sorted(by: { $0.url.path.count < $1.url.path.count }) where !unique.contains(where: { PathPolicy.contains($0.url, c.url) }) { unique.append(c) }
        return Array(unique.sorted { ($0.allocatedSize ?? 0) > ($1.allocatedSize ?? 0) }.prefix(250))
    }

    private func unavailableSimulators(apps: RunningApplications) -> [StorageCandidate] {
        guard !apps.owns("com.apple.iphonesimulator"), let devices = try? listUnavailableSimulators() else { return [] }
        return devices.compactMap { device in
            let url = home.appendingPathComponent("Library/Developer/CoreSimulator/Devices").appendingPathComponent(device.udid)
            guard var c = try? MetadataReader().read(url), c.isDirectory, Self.safeRoot(c, home: home) else { return nil }
            let bytes = device.reportedBytes > 0 ? device.reportedBytes : Self.measure(url).bytes
            guard bytes >= Self.minimumBytes else { return nil }
            c.allocatedSize = bytes; c.category = .developer
            c.subcategory = "Simulador \(device.name) (\(device.runtime))"
            c.decisionReason = "Su sistema iOS ya no está instalado, así que no puede volver a arrancar. Se elimina con la herramienta oficial de Xcode (simctl)."
            c.ruleIdentifier = RegenerableRule.unavailableSimulator.rawValue; c.contentHash = device.udid
            c.confidence = .verified; c.risk = .minimal; c.importance = .disposable; c.recoverability = .regenerable
            c.recommendedAction = .deleteRegenerable
            c.evidence += ["MODE_SIMCTL", "SIMCTL_REPORTS_UNAVAILABLE", "PRESELECTED"]
            return c
        }
    }

    /// Images that no container (running or stopped) references. Volumes and containers are never touched.
    private func dockerImages() -> [StorageCandidate] {
        let root = home.appendingPathComponent(".colima")
        guard let bytes = try? dockerReclaimableImageBytes(), bytes >= 200 * 1_048_576,
              var c = try? MetadataReader().read(root), c.isDirectory, Self.safeRoot(c, home: home) else { return [] }
        c.allocatedSize = bytes; c.category = .developer
        c.subcategory = "Imágenes de Docker sin usar"
        c.decisionReason = "Imágenes que ningún contenedor utiliza (Colima). Los contenedores, volúmenes y datos se conservan, pero estas imágenes se volverán a descargar o construir cuando las necesites (puede requerir Internet). No viene marcado."
        c.ruleIdentifier = RegenerableRule.dockerImages.rawValue
        c.confidence = .verified; c.risk = .low; c.importance = .normal; c.recoverability = .regenerable
        c.recommendedAction = .deleteRegenerable
        c.evidence += ["MODE_DOCKER", "DOCKER_REPORTS_RECLAIMABLE"]
        return [c]
    }

    func dockerReclaimableImageBytes() throws -> Int64 {
        let data = try containerTool(["docker", "system", "df", "--format", "{{json .}}"])
        for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
            guard let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any], obj["Type"] as? String == "Images",
                  let text = obj["Reclaimable"] as? String else { continue }
            return Self.parseDockerSize(text) ?? 0
        }
        return 0
    }

    /// Docker prints decimal sizes such as "6.09GB (69%)" or "Total reclaimed space: 1.5kB".
    static func parseDockerSize(_ text: String) -> Int64? {
        guard let match = text.range(of: #"([0-9]+(?:\.[0-9]+)?)\s*([kKMGT]?B)"#, options: .regularExpression) else { return nil }
        let token = String(text[match])
        let digits = token.prefix { $0.isNumber || $0 == "." }
        guard let value = Double(digits) else { return nil }
        let unit = token.dropFirst(digits.count).trimmingCharacters(in: .whitespaces).uppercased()
        let factor: Double = ["B": 1, "KB": 1e3, "MB": 1e6, "GB": 1e9, "TB": 1e12][unit] ?? 1
        return Int64(min(value * factor, Double(Int64.max / 2)))
    }

    nonisolated(unsafe) static var trimPauseSeconds: UInt32 = 4

    private func pruneDockerImages(_ c: StorageCandidate) throws -> Int64 {
        let reclaimable = try dockerReclaimableImageBytes()
        guard reclaimable > 0 else { throw ExecutionError.changedResource }
        let output = (try? containerTool(["docker", "image", "prune", "-a", "-f"])) ?? Data()
        guard !output.isEmpty else { throw CleaningExecutionError.unsafeResource }
        let freed = String(decoding: output, as: UTF8.self).components(separatedBy: "Total reclaimed space:").last.flatMap(Self.parseDockerSize) ?? reclaimable
        // The VM disk is sparse: the guest must discard freed blocks for macOS to get the space back. Docker deletes
        // layers asynchronously after prune returns, so a single early fstrim recovers almost nothing; repeat until it stops finding more.
        var trimmed: Int64 = 0
        for pass in 0..<5 {
            if Task.isCancelled { break }
            if Self.trimPauseSeconds > 0 { sleep(Self.trimPauseSeconds) }
            let out = (try? containerTool(["colima", "ssh", "--", "sudo", "fstrim", "-v", "/var/lib/docker"])).map { String(decoding: $0, as: UTF8.self) } ?? ""
            let pass_ = out.range(of: #"\(([0-9]+) bytes\)"#, options: .regularExpression).flatMap { Int64(out[$0].filter(\.isNumber)) } ?? 0
            trimmed = SafeArithmetic.add(trimmed, pass_)
            if trimmed >= freed * 9 / 10 || (pass > 0 && pass_ < 50 * 1_048_576) { break }
        }
        return trimmed > 0 ? trimmed : freed
    }

    /// Working simulators that hold installed apps and their data. Often the largest item on a developer's Mac, but the
    /// data is the user's own: offered unselected, deleted only through simctl, recreated in Xcode in seconds.
    private func simulatorsWithData(apps: RunningApplications) -> [StorageCandidate] {
        guard !apps.owns("com.apple.iphonesimulator"), let devices = try? listSimulators(available: true) else { return [] }
        return devices.compactMap { device in
            let url = home.appendingPathComponent("Library/Developer/CoreSimulator/Devices").appendingPathComponent(device.udid)
            guard device.reportedBytes >= 200 * 1_048_576, var c = try? MetadataReader().read(url), c.isDirectory, Self.safeRoot(c, home: home) else { return nil }
            c.allocatedSize = device.reportedBytes; c.category = .developer
            c.subcategory = "Simulador «\(device.name)» (\(device.runtime))"
            c.decisionReason = "Contiene apps instaladas y sus datos de prueba. Al borrarlo se pierden; el dispositivo se puede volver a crear desde Xcode. No viene marcado."
            c.ruleIdentifier = RegenerableRule.simulatorWithData.rawValue; c.contentHash = device.udid
            c.confidence = .verified; c.risk = .low; c.importance = .normal; c.recoverability = .regenerable
            c.recommendedAction = .deleteRegenerable
            c.evidence += ["MODE_SIMCTL", "MODE_SIMCTL_DATA", "SIMCTL_REPORTS_SHUTDOWN"]
            return c
        }
    }

    struct SimulatorDevice { let udid: String; let name: String; let runtime: String; let reportedBytes: Int64 }
    func listUnavailableSimulators() throws -> [SimulatorDevice] { try listSimulators(available: false) }
    func listSimulators(available: Bool) throws -> [SimulatorDevice] {
        let data = try simulatorTool(["list", "-j", "devices", available ? "available" : "unavailable"])
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any], let groups = root["devices"] as? [String: [[String: Any]]] else { return [] }
        return groups.flatMap { runtime, devices in
            devices.compactMap { d -> SimulatorDevice? in
                guard d["isAvailable"] as? Bool == available, (d["state"] as? String) == "Shutdown",
                      let udid = d["udid"] as? String, UUID(uuidString: udid) != nil else { return nil }
                let version = runtime.components(separatedBy: "SimRuntime.").last?.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: " (\\d+) (\\d+)$", with: " $1.$2", options: .regularExpression) ?? runtime
                let reported = (d["dataPathSize"] as? NSNumber)?.int64Value ?? 0
                return SimulatorDevice(udid: udid, name: d["name"] as? String ?? "sin nombre", runtime: version, reportedBytes: reported)
            }
        }
    }

    private func oldLogs(now: Date) -> StorageCandidate? {
        let root = home.appendingPathComponent("Library/Logs")
        guard var c = try? MetadataReader().read(root), c.isDirectory, Self.safeRoot(c, home: home) else { return nil }
        let files = Self.oldLogFiles(root, now: now)
        let bytes = files.reduce(Int64(0)) { SafeArithmetic.add($0, $1.bytes) }
        guard bytes >= Self.minimumBytes else { return nil }
        c.allocatedSize = bytes; c.category = .logs
        c.subcategory = "Registros antiguos (\(files.count.formatted()) archivos)"
        c.decisionReason = "Registros de más de 30 días. Solo sirven para diagnosticar problemas pasados."
        c.ruleIdentifier = RegenerableRule.oldLogs.rawValue
        c.confidence = .verified; c.risk = .minimal; c.importance = .disposable; c.recoverability = .regenerable
        c.recommendedAction = .deleteRegenerable
        c.evidence += ["MODE_OLD_FILES", "UNMODIFIED_30_DAYS", "PRESELECTED"]
        return c
    }

    static func oldLogFiles(_ root: URL, now: Date) -> [(url: URL, bytes: Int64)] {
        guard let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey, .totalFileAllocatedSizeKey], options: [], errorHandler: { _, _ in true }) else { return [] }
        var result: [(URL, Int64)] = []
        for case let url as URL in e {
            if result.count >= 50_000 || Task.isCancelled { break }
            guard let v = try? url.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey, .totalFileAllocatedSizeKey]),
                  v.isRegularFile == true, let modified = v.contentModificationDate,
                  now.timeIntervalSince(modified) >= 30 * 86_400 else { continue }
            result.append((url, Int64(v.totalFileAllocatedSize ?? 0)))
        }
        return result
    }

    // MARK: Safety

    static func safeRoot(_ c: StorageCandidate, home: URL) -> Bool {
        guard !c.isSymlink, !c.isCloud, !c.isLocked, c.owner == getuid(), c.volumeIsLocal != false, c.volumeIsReadOnly != true,
              PathPolicy.contains(home, c.url), c.url.standardizedFileURL.path != home.standardizedFileURL.path,
              !PathPolicy.hasSymlinkAncestor(c.url), NeverTouchEngine().reason(for: c.url, home: home) == nil,
              let device = c.fingerprint?.device, device == (try? FileFingerprint.read(home))?.device else { return false }
        // Never inside a project tree (node_modules/.git are already NeverTouch).
        return ProjectBoundary().ancestors(of: c.url, home: home) == .clear
    }

    static func measure(_ root: URL, limit: Int = 400_000) -> TreeMeasurement {
        var m = TreeMeasurement()
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .contentModificationDateKey, .isRegularFileKey]
        guard let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in true }) else { return m }
        // Metadata only. Memory pressure on a full disk is the reason to clean, so it slows this down instead of stopping it.
        var nextCheck: TimeInterval = 0
        for case let url as URL in e {
            if m.files >= limit || Task.isCancelled { m.complete = false; break }
            let now = ProcessInfo.processInfo.systemUptime
            if now >= nextCheck {
                nextCheck = now + 0.5
                if ProcessInfo.processInfo.thermalState == .critical { Thread.sleep(forTimeInterval: 0.02) }
            }
            guard let v = try? url.resourceValues(forKeys: Set(keys)) else { continue }
            // Only file writes count as activity; directory dates change when entries are created or pruned.
            if v.isRegularFile == true, let date = v.contentModificationDate, date > (m.newest ?? .distantPast) { m.newest = date }
            if v.isRegularFile == true { m.files += 1; m.bytes = SafeArithmetic.add(m.bytes, Int64(v.totalFileAllocatedSize ?? 0)) }
        }
        return m
    }

    static func friendlyName(_ raw: String) -> String {
        let parts = raw.split(separator: ".")
        if parts.count >= 3, ["com", "org", "net", "io", "app", "dev", "desktop", "us", "co"].contains(parts[0].lowercased()) {
            let tail = parts.dropFirst(2).filter { !["mac", "macos", "desktop", "client", "app"].contains($0.lowercased()) }
            let name = tail.first.map(String.init) ?? String(parts[1])
            return name.prefix(1).uppercased() + name.dropFirst()
        }
        if parts.count == 2, parts[0].lowercased() == "desktop" { return String(parts[1]) }
        return raw
    }

    // MARK: Execution

    public func execute(_ review: CleaningReview, progress: @escaping @Sendable (Int, Int) -> Void = { _, _ in }) async -> SmartCleaningResult {
        var result = SmartCleaningResult()
        let quarantineRoot = store.directory.appendingPathComponent("RegenerableQuarantine")
        purgeQuarantine()
        for (index, c) in review.candidates.enumerated() {
            if Task.isCancelled { result.notes.append(String(localized: "Operaciones restantes canceladas; lo ya limpiado se mantiene.")); break }
            defer { progress(index + 1, review.candidates.count) }
            guard let raw = c.ruleIdentifier, let rule = RegenerableRule(rawValue: raw) else { result.deferred += 1; continue }
            let apps = running()
            do {
                // The resource must be the same directory that was reviewed, still owned and outside any project.
                let fresh = try MetadataReader().read(c.url)
                guard let expected = c.fingerprint, let now = fresh.fingerprint, now.device == expected.device, now.inode == expected.inode,
                      fresh.isDirectory, Self.safeRoot(fresh, home: home), c.relatedApplications.allSatisfy({ !apps.owns($0) }) else { throw ExecutionError.changedResource }
                let freed: Int64
                if c.evidence.contains("MODE_DOCKER") {
                    freed = try pruneDockerImages(c)
                } else if c.evidence.contains("MODE_SIMCTL") {
                    freed = try deleteSimulator(c, apps: apps)
                } else if c.evidence.contains("MODE_OLD_FILES") {
                    freed = Self.removeOldLogs(c.url, now: Date())
                } else {
                    if !c.evidence.contains("ALLOW_RECENT"), let newest = Self.measure(c.url, limit: 50_000).newest, Date().timeIntervalSince(newest) < Self.quietPeriod { throw CleaningExecutionError.activeOrUnknown }
                    freed = try detach(c.url, whole: c.evidence.contains("MODE_WHOLE"), into: quarantineRoot.appendingPathComponent(UUID().uuidString), onlyExtension: rule == .firmware ? "ipsw" : nil, addedBefore: rule == .trash ? review.created : nil)
                }
                result.completed += 1; result.removedBytes = SafeArithmetic.add(result.removedBytes, freed)
                result.cleaned.append(CleanedItem(title: c.subcategory ?? c.name, bytes: freed, detail: c.url.path))
            } catch {
                result.deferred += 1
                if result.notes.count < 8 { result.notes.append(String(localized: "\(c.subcategory ?? c.name): conservado porque está en uso o ha cambiado.")) }
            }
        }
        purgeQuarantine()
        return result
    }

    private func deleteSimulator(_ c: StorageCandidate, apps: RunningApplications) throws -> Int64 {
        guard let udid = c.contentHash, !apps.owns("com.apple.iphonesimulator"),
              try listSimulators(available: c.evidence.contains("MODE_SIMCTL_DATA")).contains(where: { $0.udid == udid }) else { throw ExecutionError.changedResource }
        let bytes = c.allocatedSize ?? 0
        _ = try simulatorTool(["delete", udid])
        return bytes
    }

    static func removeOldLogs(_ root: URL, now: Date) -> Int64 {
        var freed: Int64 = 0
        for file in oldLogFiles(root, now: now) {
            guard let f = try? FileFingerprint.read(file.url), f.owner == getuid(), f.mode & UInt16(S_IFMT) == UInt16(S_IFREG),
                  f.flags & UInt32(UF_IMMUTABLE | SF_IMMUTABLE | UF_APPEND | SF_APPEND) == 0, !PathPolicy.hasSymlinkAncestor(file.url) else { continue }
            if unlink(file.url.path) == 0 { freed = SafeArithmetic.add(freed, file.bytes) }
        }
        return freed
    }

    /// Atomically renames the data into a private quarantine on the same volume, then deletes it there.
    /// The app never sees a half-deleted cache, and a crash leaves only regenerable data to purge.
    private func detach(_ url: URL, whole: Bool, into quarantine: URL, onlyExtension: String?, addedBefore: Date? = nil) throws -> Int64 {
        try FileManager.default.createDirectory(at: quarantine, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard let q = try? FileFingerprint.read(quarantine), q.device == (try FileFingerprint.read(url)).device, q.owner == getuid(),
              !PathPolicy.hasSymlinkAncestor(quarantine) else { throw CleaningExecutionError.unsafeResource }
        var moved: [URL] = []
        if whole { moved = [url] }
        else {
            moved = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [])
            if let ext = onlyExtension { moved = moved.filter { $0.pathExtension.lowercased() == ext } }
            // Emptying the Trash approves what was there when it was reviewed, never what arrived afterwards.
            if let limit = addedBefore { moved = moved.filter { Self.wasPresent($0, at: limit) } }
        }
        var freed: Int64 = 0
        for (i, item) in moved.enumerated() {
            if Task.isCancelled { break }
            guard let f = try? FileFingerprint.read(item), f.owner == getuid(), f.flags & UInt32(UF_IMMUTABLE | SF_IMMUTABLE | UF_APPEND | SF_APPEND) == 0 else { continue }
            let size = f.mode & UInt16(S_IFMT) == UInt16(S_IFDIR) ? Self.measure(item).bytes : f.blocks * 512
            let destination = quarantine.appendingPathComponent("\(i)-" + item.lastPathComponent)
            guard renamex_np(item.path, destination.path, UInt32(RENAME_EXCL)) == 0 else { continue }
            freed = SafeArithmetic.add(freed, size)
        }
        Self.removeTree(quarantine)
        return freed
    }

    static func wasPresent(_ url: URL, at date: Date) -> Bool {
        var fresh = url
        fresh.removeAllCachedResourceValues()
        if let added = try? fresh.resourceValues(forKeys: [.addedToDirectoryDateKey]).addedToDirectoryDate { return added <= date }
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return false }
        return Date(timeIntervalSince1970: Double(info.st_ctimespec.tv_sec) + Double(info.st_ctimespec.tv_nsec) / 1e9) <= date
    }

    /// Leftovers only ever contain data that was already detached from a regenerable location.
    public func purgeQuarantine() {
        let root = store.directory.appendingPathComponent("RegenerableQuarantine")
        guard let f = try? FileFingerprint.read(root), f.owner == getuid(), f.mode & UInt16(S_IFMT) == UInt16(S_IFDIR),
              !PathPolicy.hasSymlinkAncestor(root) else { return }
        for item in (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: [])) ?? [] {
            Self.removeTree(item)
        }
    }

    /// Cached app bundles and package stores are often read-only (mode 555); removeItem fails on them silently and
    /// the space is never returned. Only directories owned by the user inside the private quarantine are made writable.
    static func removeTree(_ root: URL) {
        let fm = FileManager.default
        var directories = [root]
        if let e = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: [], errorHandler: { _, _ in true }) {
            for case let url as URL in e {
                guard let v = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]), v.isDirectory == true, v.isSymbolicLink != true else { continue }
                directories.append(url)
            }
        }
        for dir in directories {
            var st = stat()
            if lstat(dir.path, &st) == 0, st.st_uid == getuid(), st.st_mode & S_IFMT == S_IFDIR { chmod(dir.path, 0o700) }
        }
        try? fm.removeItem(at: root)
    }

    /// Runs docker or colima from their fixed install locations; a GUI app has no shell PATH.
    static func runContainerTool(_ arguments: [String]) throws -> Data {
        guard let name = arguments.first else { throw CleaningExecutionError.unsafeResource }
        let locations: [String: [String]] = ["docker": ["/opt/homebrew/bin/docker", "/usr/local/bin/docker"], "colima": ["/opt/homebrew/bin/colima", "/usr/local/bin/colima"]]
        guard let path = locations[name]?.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else { throw CleaningExecutionError.unsafeResource }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = Array(arguments.dropFirst())
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        process.environment = environment
        let output = Pipe()
        process.standardOutput = output; process.standardError = FileHandle.nullDevice; process.standardInput = FileHandle.nullDevice
        let buffer = LockedData()
        output.fileHandleForReading.readabilityHandler = { handle in let chunk = handle.availableData; if !chunk.isEmpty { buffer.append(chunk) } }
        defer { output.fileHandleForReading.readabilityHandler = nil }
        try process.run()
        let deadline = Date().addingTimeInterval(name == "docker" ? 300 : 120)
        while process.isRunning {
            if Date() > deadline || Task.isCancelled { process.terminate(); throw CleaningExecutionError.activeOrUnknown }
            usleep(50_000)
        }
        usleep(100_000)
        guard process.terminationStatus == 0 else { throw CleaningExecutionError.unsafeResource }
        return buffer.value
    }

    static func runSimctl(_ arguments: [String]) throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        process.arguments = ["simctl"] + arguments
        let output = Pipe()
        process.standardOutput = output; process.standardError = FileHandle.nullDevice
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        let deadline = Date().addingTimeInterval(180)
        while process.isRunning {
            if Date() > deadline || Task.isCancelled { process.terminate(); throw CleaningExecutionError.activeOrUnknown }
            usleep(50_000)
        }
        guard process.terminationStatus == 0 else { throw CleaningExecutionError.unsafeResource }
        return data
    }
}

final class LockedData: @unchecked Sendable {
    private let lock = NSLock(); private var data = Data()
    func append(_ chunk: Data) { lock.lock(); data.append(chunk); lock.unlock() }
    var value: Data { lock.lock(); defer { lock.unlock() }; return data }
}
