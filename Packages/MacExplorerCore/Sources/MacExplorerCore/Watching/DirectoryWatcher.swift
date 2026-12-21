import Darwin
import Foundation

public final class DirectoryWatcher: @unchecked Sendable {
    private let url: URL
    private let debounceSeconds: TimeInterval
    private let onChange: @Sendable () -> Void

    private let lock = NSLock()
    private let queue = DispatchQueue(label: "com.macexplorer.DirectoryWatcher", qos: .utility)
    private var source: DispatchSourceFileSystemObject?
    private var debounceWorkItem: DispatchWorkItem?

    public init(
        url: URL,
        debounceInterval: Duration = .milliseconds(150),
        onChange: @escaping @Sendable () -> Void
    ) {
        self.url = url.standardizedFileURL
        let components = debounceInterval.components
        self.debounceSeconds = max(0, Double(components.seconds) + Double(components.attoseconds) / 1e18)
        self.onChange = onChange
    }

    deinit {
        stop()
    }

    public var isRunning: Bool {
        isActive()
    }

    public func start() {
        lock.lock()
        if source != nil {
            lock.unlock()
            return
        }

        let path = url.path(percentEncoded: false)
        let fd = open(path, O_EVTONLY)
        guard fd >= 0 else {
            lock.unlock()
            return
        }

        let newSource = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .delete, .rename, .extend, .attrib, .link],
            queue: queue
        )

        newSource.setEventHandler { [weak self] in
            self?.scheduleDebouncedChange()
        }
        newSource.setCancelHandler {
            close(fd)
        }

        source = newSource
        lock.unlock()

        newSource.resume()
    }

    public func stop() {
        lock.lock()
        let activeSource = source
        let pendingWork = debounceWorkItem
        source = nil
        debounceWorkItem = nil
        lock.unlock()

        pendingWork?.cancel()
        activeSource?.cancel()
    }

    private func scheduleDebouncedChange() {
        lock.lock()
        guard source != nil else {
            lock.unlock()
            return
        }

        debounceWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let stillActive = self.isActive()
            if stillActive {
                self.onChange()
            }
        }
        debounceWorkItem = workItem
        let delay = debounceSeconds
        lock.unlock()

        queue.asyncAfter(deadline: .now() + delay, execute: workItem)
    }

    private func isActive() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return source != nil
    }
}
