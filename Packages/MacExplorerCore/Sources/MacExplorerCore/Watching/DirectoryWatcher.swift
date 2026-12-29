import Darwin
import Foundation

/// Reports changes to the directory at a path: entries added, removed or renamed, and entries whose
/// size or modification date changes.
///
/// The kernel event source is bound to the directory that was opened, not to its path. When that
/// directory is deleted or renamed (e.g. `rm -rf build && mkdir build`), the watcher reattaches to
/// whatever is at the path, retrying until a directory shows up there again.
///
/// Writing to an existing file raises no event on its directory, so the entries are also polled.
public final class DirectoryWatcher: @unchecked Sendable {
    private let url: URL
    private let debounceSeconds: TimeInterval
    private let onChange: @Sendable () -> Void

    private let lock = NSLock()
    private let queue = DispatchQueue(label: "com.winpath.DirectoryWatcher", qos: .utility)
    private let reattachSeconds: TimeInterval = 1
    private let pollSeconds: TimeInterval = 1
    /// A stream of events can postpone a report by no more than this.
    private let maxDelaySeconds: TimeInterval = 1
    private var isStarted = false
    private var source: DispatchSourceFileSystemObject?
    private var debounceWorkItem: DispatchWorkItem?
    private var reattachWorkItem: DispatchWorkItem?
    private var pollWorkItem: DispatchWorkItem?
    private var changePendingSince: DispatchTime?
    /// Only read and written on `queue`.
    private var lastSnapshot: [String: EntryState]?

    private struct EntryState: Equatable {
        let size: off_t
        let modifiedSeconds: Int
        let modifiedNanoseconds: Int
    }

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
        defer { lock.unlock() }

        guard !isStarted else { return }
        isStarted = attachLocked()
        if isStarted {
            schedulePollLocked(after: 0)
        }
    }

    public func stop() {
        lock.lock()
        let activeSource = source
        let pendingChange = debounceWorkItem
        let pendingReattach = reattachWorkItem
        let pendingPoll = pollWorkItem
        isStarted = false
        source = nil
        debounceWorkItem = nil
        reattachWorkItem = nil
        pollWorkItem = nil
        changePendingSince = nil
        lock.unlock()

        pendingChange?.cancel()
        pendingReattach?.cancel()
        pendingPoll?.cancel()
        activeSource?.cancel()
    }

    private func attachLocked() -> Bool {
        let fd = open(url.path(percentEncoded: false), O_EVTONLY)
        guard fd >= 0 else { return false }

        let newSource = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .delete, .rename, .revoke, .extend, .attrib, .link],
            queue: queue
        )

        newSource.setEventHandler { [weak self] in
            self?.handleEvent()
        }
        newSource.setCancelHandler {
            close(fd)
        }

        source = newSource
        newSource.resume()
        return true
    }

    private func handleEvent() {
        lock.lock()
        defer { lock.unlock() }

        guard let current = source else { return }

        if !current.data.isDisjoint(with: [.delete, .rename, .revoke]) {
            current.cancel()
            source = nil
            if !attachLocked() {
                scheduleReattachLocked()
            }
        }

        scheduleChangeLocked()
    }

    private func scheduleReattachLocked() {
        let workItem = DispatchWorkItem { [weak self] in
            self?.reattach()
        }
        reattachWorkItem = workItem
        queue.asyncAfter(deadline: .now() + reattachSeconds, execute: workItem)
    }

    private func reattach() {
        lock.lock()
        defer { lock.unlock() }

        guard isStarted, source == nil else { return }

        if attachLocked() {
            scheduleChangeLocked()
        } else {
            scheduleReattachLocked()
        }
    }

    private func scheduleChangeLocked() {
        let now = DispatchTime.now()
        let pendingSince = changePendingSince ?? now
        changePendingSince = pendingSince

        debounceWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            self?.reportChange()
        }
        debounceWorkItem = workItem
        let deadline = min(now + debounceSeconds, pendingSince + maxDelaySeconds)
        queue.asyncAfter(deadline: deadline, execute: workItem)
    }

    private func reportChange() {
        lock.lock()
        changePendingSince = nil
        let active = isStarted
        lock.unlock()

        guard active else { return }
        // Taken before the listener reads the directory, so later writes still count as changes.
        lastSnapshot = snapshot()
        onChange()
    }

    private func schedulePollLocked(after delay: TimeInterval) {
        let workItem = DispatchWorkItem { [weak self] in
            self?.poll()
        }
        pollWorkItem = workItem
        queue.asyncAfter(deadline: .now() + delay, execute: workItem)
    }

    private func poll() {
        let startedAt = DispatchTime.now()
        let current = snapshot()
        let scanSeconds = Double(DispatchTime.now().uptimeNanoseconds - startedAt.uptimeNanoseconds) / 1e9

        lock.lock()
        defer { lock.unlock() }

        guard isStarted else { return }

        if let current {
            if let lastSnapshot, lastSnapshot != current {
                scheduleChangeLocked()
            }
            lastSnapshot = current
        }

        // Large or slow directories are polled less often, to spend at most ~5% of the time scanning.
        schedulePollLocked(after: max(pollSeconds, scanSeconds * 20))
    }

    private func snapshot() -> [String: EntryState]? {
        let path = url.path(percentEncoded: false)
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: path) else {
            return nil
        }

        var entries = [String: EntryState](minimumCapacity: names.count)
        for name in names {
            var info = stat()
            guard lstat((path as NSString).appendingPathComponent(name), &info) == 0 else { continue }
            entries[name] = EntryState(
                size: info.st_size,
                modifiedSeconds: info.st_mtimespec.tv_sec,
                modifiedNanoseconds: info.st_mtimespec.tv_nsec
            )
        }
        return entries
    }

    private func isActive() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return isStarted
    }
}
