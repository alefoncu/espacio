import Foundation

final class AsyncReply<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value?
    private var continuation: CheckedContinuation<Value, Never>?
    private var finished = false
    func install(_ continuation: CheckedContinuation<Value, Never>) {
        lock.lock()
        if let value, finished { lock.unlock(); continuation.resume(returning: value) }
        else { self.continuation = continuation; lock.unlock() }
    }
    func finish(_ value: Value) {
        lock.lock()
        guard !finished else { lock.unlock(); return }
        finished = true; self.value = value
        let continuation = self.continuation; self.continuation = nil
        lock.unlock(); continuation?.resume(returning: value)
    }
}
