import Foundation
import Network

/// Observes network path availability using `NWPathMonitor`.
public final class NetworkMonitor: @unchecked Sendable {
    private let monitor: NWPathMonitor
    private let queue = DispatchQueue(label: "es.opinasdeque.threemusts.networkmonitor")
    private let lock = NSLock()
    private var started = false
    private var _isSatisfied: Bool = true
    private var onChangeHandler: (@Sendable (Bool) -> Void)?

    public init() {
        self.monitor = NWPathMonitor()
    }

    public var isSatisfied: Bool {
        lock.lock()
        defer { lock.unlock() }
        return _isSatisfied
    }

    public func start(onChange: @escaping @Sendable (Bool) -> Void) {
        lock.lock()
        self.onChangeHandler = onChange
        guard !started else {
            lock.unlock()
            return
        }
        started = true
        lock.unlock()

        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            let satisfied = path.status == .satisfied
            self.lock.lock()
            let changed = self._isSatisfied != satisfied
            self._isSatisfied = satisfied
            let handler = self.onChangeHandler
            self.lock.unlock()
            if changed {
                handler?(satisfied)
            }
        }
        monitor.start(queue: queue)
    }

    public func stop() {
        lock.lock()
        let wasStarted = started
        started = false
        onChangeHandler = nil
        lock.unlock()
        if wasStarted {
            monitor.cancel()
        }
    }

    deinit {
        monitor.cancel()
    }
}
