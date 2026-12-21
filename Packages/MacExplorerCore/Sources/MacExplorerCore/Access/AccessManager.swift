import Foundation

public final class AccessScope: @unchecked Sendable {
    private let lock = NSLock()
    private let cleanup: @Sendable () -> Void
    private var hasEnded = false

    public init(cleanup: @escaping @Sendable () -> Void = {}) {
        self.cleanup = cleanup
    }

    public func endAccess() {
        lock.lock()
        let shouldRun = !hasEnded
        hasEnded = true
        lock.unlock()

        if shouldRun {
            cleanup()
        }
    }

    deinit {
        endAccess()
    }
}

public protocol AccessManager: Sendable {
    var isSandboxed: Bool { get }
    var supportsAutoFileViewerToggle: Bool { get }

    func hasAccess(to url: URL) -> Bool
    func beginAccess(to url: URL) -> AccessScope?
    func authorizedRoots() -> [URL]
    func storeBookmark(for url: URL) throws
    func removeBookmark(for url: URL)
}
