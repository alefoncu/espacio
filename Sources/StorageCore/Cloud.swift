import Foundation
import FileProvider
import Network

public struct CloudCapabilities: Codable, Sendable {
    public let provider: String
    public let readMetadata: AccessState
    public let evict: AccessState
    public let archive: AccessState
    public let reason: String
}
public protocol CloudProviderAdapter: Sendable {
    func capabilities(for candidate: StorageCandidate) async -> CloudCapabilities
    func evict(_ candidate: StorageCandidate, policy: RolloutPolicy) async throws
}
public struct LocalOnlyAdapter: CloudProviderAdapter {
    public init() {}
    public func capabilities(for candidate: StorageCandidate) async -> CloudCapabilities { CloudCapabilities(provider: "Local", readMetadata: .complete, evict: .providerRestricted, archive: .unknown, reason: "Sin copia remota verificada") }
    public func evict(_ candidate: StorageCandidate, policy: RolloutPolicy) async throws { throw ExecutionError.mutationsDisabled }
}
public struct ICloudAdapter: CloudProviderAdapter {
    public init() {}
    public func capabilities(for c: StorageCandidate) async -> CloudCapabilities {
        CloudCapabilities(provider: "iCloud (Foundation)", readMetadata: c.isCloud ? .complete : .unknown, evict: safeState(c) ? .partial : .providerRestricted, archive: .unknown, reason: "La fijación local y el estado remoto deben verificarse; las mutaciones están en Shadow.")
    }
    private func safeState(_ c: StorageCandidate) -> Bool {
        c.cloudState == .uploadedAndLocal && c.isUploaded == true && c.isUploading == false && c.isDownloading == false && c.hasConflict == false && c.hasUnsyncedChanges == false && c.isPinned == false && c.isFile
    }
    public func evict(_ candidate: StorageCandidate, policy: RolloutPolicy) async throws {
        guard policy.permits(candidate), safeState(candidate) else { throw ExecutionError.mutationsDisabled }
        try DryRunExecutor().validate(candidate)
        let now = try MetadataReader().read(candidate.url)
        guard safeState(now) else { throw ExecutionError.changedResource }
        // This API coordinates internally. Do not wrap it in a coordinated write.
        try FileManager.default.evictUbiquitousItem(at: candidate.url)
        // Failure propagates as DEFER. There is deliberately no delete fallback.
    }
}
public struct FileProviderAdapter: CloudProviderAdapter {
    public init() {}
    public func capabilities(for candidate: StorageCandidate) async -> CloudCapabilities {
        let reply = AsyncReply<CloudCapabilities>()
        let unavailable = CloudCapabilities(provider: "Proveedor no verificable", readMetadata: .providerRestricted, evict: .providerRestricted, archive: .providerRestricted, reason: "El proveedor no respondió o el análisis se canceló; se conserva el archivo.")
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                reply.install(continuation)
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 3) { reply.finish(unavailable) }
                NSFileProviderManager.getIdentifierForUserVisibleFile(at: candidate.url) { _, domain, error in
                    if let domain, error == nil {
                        reply.finish(CloudCapabilities(provider: domain.rawValue, readMetadata: .partial, evict: .providerRestricted, archive: .providerRestricted, reason: "Dominio identificado; administrar proveedores externos exige una capacidad pública validada."))
                    } else { reply.finish(unavailable) }
                }
            }
        } onCancel: { reply.finish(unavailable) }
    }
    public func evict(_ candidate: StorageCandidate, policy: RolloutPolicy) async throws { throw ExecutionError.mutationsDisabled }
}
public struct NetworkPolicy: Sendable {
    public var online: Bool
    public var expensive: Bool
    public var constrained: Bool
    public var onBattery: Bool
    public init(online: Bool = false, expensive: Bool = true, constrained: Bool = true, onBattery: Bool = true) {
        self.online = online; self.expensive = expensive; self.constrained = constrained; self.onBattery = onBattery
    }
    public func permitsArchive(bytes: Int64) -> Bool { online && !expensive && !constrained && (!onBattery || bytes < 100_000_000) }
}
@MainActor public final class NetworkPolicyMonitor {
    private let monitor = NWPathMonitor()
    public private(set) var policy = NetworkPolicy()
    public init() {}
    public func start() {
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in
                self?.policy = NetworkPolicy(online: path.status == .satisfied, expensive: path.isExpensive, constrained: path.isConstrained, onBattery: PowerSnapshot.current().onBattery ?? true)
            }
        }
        monitor.start(queue: DispatchQueue(label: "local.storageautopilot.network", qos: .utility))
    }
    public func stop() { monitor.cancel() }
}
public enum ArchiveState: String, Codable, Sendable { case proposed, copied, contentVerified, waitingRemote, remoteVerified, sourceRetained, deferred, failed }
public struct ArchiveTransaction: Codable, Sendable {
    public let id: UUID
    public let source: StorageCandidate
    public let approvedDestination: URL
    public var state: ArchiveState = .proposed
    public var verifiedLocalHash: String?
    public var remoteUploadConfirmed = false
    public var conflictFree = false
    public var sourceUnchanged = false
    public var canReleaseSource: Bool {
        state == .remoteVerified && verifiedLocalHash != nil && remoteUploadConfirmed && conflictFree && sourceUnchanged
    }
}
public struct TransactionalArchiveEngine: Sendable {
    public init() {}
    public func evaluate(_ transaction: ArchiveTransaction, network: NetworkPolicy, quotaAvailable: Int64?, home: URL) -> ArchiveTransaction {
        var tx = transaction
        if NeverTouchEngine().reason(for: tx.source.canonicalURL, home: home) != nil || tx.source.projectContext != nil || tx.source.isPackage || !tx.source.isFile {
            tx.state = .sourceRetained; return tx
        }
        if !network.permitsArchive(bytes: tx.source.logicalSize ?? 0) || quotaAvailable.map({ $0 < (tx.source.logicalSize ?? 0) }) == true {
            tx.state = .deferred; return tx
        }
        if !tx.canReleaseSource { tx.state = .sourceRetained }
        return tx
    }
    public func execute(_ transaction: ArchiveTransaction, policy: RolloutPolicy) throws {
        // Source-removal is intentionally inaccessible until cloud rollout validation.
        throw ExecutionError.mutationsDisabled
    }
}
