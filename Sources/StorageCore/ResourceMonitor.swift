import Foundation
import IOKit.ps

public struct PowerSnapshot: Sendable {
    public let onBattery: Bool?
    public let batteryPercent: Int?
    public static func current() -> Self {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return Self(onBattery: nil, batteryPercent: nil) }
        var battery: Bool?, percent: Int?
        for source in sources {
            guard let d = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any] else { continue }
            if let state = d[kIOPSPowerSourceStateKey] as? String { battery = state == kIOPSBatteryPowerValue }
            if let current = d[kIOPSCurrentCapacityKey] as? Int, let max = d[kIOPSMaxCapacityKey] as? Int, max > 0 { percent = current * 100 / max }
        }
        return Self(onBattery: battery, batteryPercent: percent)
    }
}
public final class MemoryPressureMonitor: @unchecked Sendable {
    public static let shared = MemoryPressureMonitor()
    private let source: DispatchSourceMemoryPressure
    private let lock = NSLock()
    private var high = false
    private init() {
        source = DispatchSource.makeMemoryPressureSource(eventMask: [.normal, .warning, .critical], queue: DispatchQueue(label: "local.storageautopilot.memory"))
        source.setEventHandler { [weak self] in
            guard let self else { return }
            let event = self.source.data
            self.lock.lock(); self.high = event.contains(.warning) || event.contains(.critical); self.lock.unlock()
        }
        source.resume()
    }
    public func isHigh() -> Bool { lock.lock(); defer { lock.unlock() }; return high }
}

/// Local to a worker. Healthy Macs run without artificial pauses; recheck at most
/// twice a second so resource monitoring does not become per-file overhead.
struct WorkResourceGuard {
    private let supplied: ResourceBudget?
    private var snapshot: ResourceBudget
    private var nextCheck: TimeInterval = 0
    /// Set when `checkpoint()` refuses to continue because of a resource, not a cancellation.
    private(set) var blockedBy: TruncationReason?
    init(_ supplied: ResourceBudget? = nil) {
        self.supplied = supplied
        snapshot = supplied ?? ResourceBudget.current()
    }
    mutating func checkpoint() -> Bool {
        if Task.isCancelled { return false }
        let now = ProcessInfo.processInfo.systemUptime
        let refreshed = now >= nextCheck
        if refreshed {
            snapshot = supplied ?? ResourceBudget.current()
            nextCheck = now + 0.5
        }
        if snapshot.memoryPressureHigh { blockedBy = .memoryPressure; return false }
        if snapshot.thermalSerious { blockedBy = .thermal; return false }
        if refreshed && !snapshot.allowsHeavyWork { Thread.sleep(forTimeInterval: 0.05) }
        return !Task.isCancelled
    }
}
