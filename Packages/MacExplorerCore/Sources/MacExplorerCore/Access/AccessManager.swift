import Foundation

public final class AccessScope: Sendable {
    private let cleanup: @Sendable () -> Void

    public init(cleanup: @escaping @Sendable () -> Void = {}) {
        self.cleanup = cleanup
    }

    deinit {
        cleanup()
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
