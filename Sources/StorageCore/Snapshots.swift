import Foundation
import Darwin

public struct SnapshotReport: Sendable {
    public let state: AccessState
    public let names: [String]
    public let estimatedRecoverableBytes: Int64?
    public let reason: String
}
private final class SnapshotTask: @unchecked Sendable {
    private let lock = NSLock()
    let process = Process()
    private var cancelled = false
    func cancel() {
        lock.lock(); cancelled = true
        if process.isRunning { process.terminate() }
        lock.unlock()
    }
    func start() throws {
        lock.lock(); defer { lock.unlock() }
        if cancelled { throw CancellationError() }
        try process.run()
    }
}
public struct SnapshotAnalyzer: Sendable {
    public init() {}
    public func inspect() async -> SnapshotReport {
        let box = SnapshotTask()
        return await withTaskCancellationHandler {
            await Task.detached(priority: .utility) {
                let process = box.process
                // tmutil is Apple's documented snapshot interface. No public Foundation API
                // provides this listing. Fixed read-only operation; never launch a shell.
                process.executableURL = URL(fileURLWithPath: "/usr/bin/tmutil")
                process.arguments = ["listlocalsnapshots", "/"]
                process.environment = ["PATH": "/usr/bin:/bin", "LC_ALL": "C"]
                process.standardInput = FileHandle.nullDevice
                process.standardError = FileHandle.nullDevice
                let output = Pipe(); process.standardOutput = output
                do { try box.start() }
                catch { return SnapshotReport(state: .unknown, names: [], estimatedRecoverableBytes: nil, reason: "No se ha podido consultar las instantáneas; no se modifica ninguna.") }
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 3) { box.cancel() }
                var data = Data()
                while let chunk = try? output.fileHandleForReading.read(upToCount: 4096), !chunk.isEmpty {
                    if data.count + chunk.count > 262_144 { box.cancel(); break }
                    data.append(chunk)
                }
                process.waitUntilExit()
                guard process.terminationStatus == 0 else { return SnapshotReport(state: .unknown, names: [], estimatedRecoverableBytes: nil, reason: "Consulta incompleta o acceso insuficiente. Las instantáneas no se consideran espacio recuperable.") }
                let names = String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init).filter { $0.hasPrefix("com.apple.TimeMachine.") }
                return SnapshotReport(state: .complete, names: names, estimatedRecoverableBytes: nil, reason: "Instantáneas locales de Time Machine detectadas. macOS administra sus bloques; no se prometen GB recuperables ni se eliminan.")
            }.value
        } onCancel: { box.cancel() }
    }
}
