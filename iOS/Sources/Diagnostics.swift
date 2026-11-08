import Photos
import Foundation

/// Public-API check of whether a resource's bytes are physically on this device: asks for the data with network access
/// disabled and stops after the first chunk. Cloud-only originals fail immediately instead of downloading.
enum LocalProbe {
    private final class State: @unchecked Sendable {
        let lock = NSLock()
        var finished = false
        var requestID: PHAssetResourceDataRequestID = 0
        var sawData = false
    }

    static func isOnDevice(_ resource: PHAssetResource) async -> Bool {
        await withCheckedContinuation { continuation in
            let state = State()
            let manager = PHAssetResourceManager.default()
            let options = PHAssetResourceRequestOptions()
            options.isNetworkAccessAllowed = false
            func finish(_ value: Bool) {
                state.lock.lock()
                let already = state.finished
                state.finished = true
                let id = state.requestID
                state.lock.unlock()
                guard !already else { return }
                if value, id != 0 { manager.cancelDataRequest(id) }
                continuation.resume(returning: value)
            }
            let id = manager.requestData(for: resource, options: options,
                                         dataReceivedHandler: { _ in state.sawData = true; finish(true) },
                                         completionHandler: { error in finish(error == nil) })
            state.lock.lock()
            state.requestID = id
            let done = state.finished
            state.lock.unlock()
            if done { manager.cancelDataRequest(id) }
        }
    }
}

/// `-diagnose YES`: prints how reliable the "locallyAvailable" flag is on this device, then exits.
enum LibraryDiagnostics {
    static func run() async {
        let fetch = PHAsset.fetchAssets(with: nil)
        var total = 0, flagTrue = 0, flagFalse = 0
        var bytesFlagTrue: Int64 = 0, bytesFlagFalse: Int64 = 0
        var samples: [PHAssetResource] = []
        var sampleBytes: [Int64] = []
        fetch.enumerateObjects { asset, index, _ in
            guard asset.mediaType == .image || asset.mediaType == .video else { return }
            let resources = PHAssetResource.assetResources(for: asset)
            guard let primary = resources.first(where: { $0.type == .photo || $0.type == .video }) ?? resources.first else { return }
            total += 1
            let size = primary.fileSizeBytes
            if primary.isLocallyAvailable { flagTrue += 1; bytesFlagTrue += size; if index % 70 == 0 { samples.append(primary); sampleBytes.append(size) } }
            else { flagFalse += 1; bytesFlagFalse += size }
        }
        NSLog("DIAG assets=%d flagLocal=%d flagCloud=%d bytesFlagLocal=%lld bytesFlagCloud=%lld", total, flagTrue, flagFalse, bytesFlagTrue, bytesFlagFalse)
        var onDevice = 0, notOnDevice = 0
        var bytesOn: Int64 = 0, bytesOff: Int64 = 0
        for (resource, size) in zip(samples, sampleBytes) {
            if await LocalProbe.isOnDevice(resource) { onDevice += 1; bytesOn += size } else { notOnDevice += 1; bytesOff += size }
        }
        NSLog("DIAG probedSamples=%d onDevice=%d notOnDevice=%d bytesOn=%lld bytesOff=%lld", samples.count, onDevice, notOnDevice, bytesOn, bytesOff)
        if let disk = DiskInfo.read() { NSLog("DIAG disk total=%lld available=%lld used=%lld", disk.total, disk.available, disk.used) }
        NSLog("DIAG done")
    }
}
