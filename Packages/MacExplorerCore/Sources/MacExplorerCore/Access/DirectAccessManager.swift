import Foundation

public final class DirectAccessManager: AccessManager {
    public init() {}

    public var isSandboxed: Bool { false }
    public var supportsAutoFileViewerToggle: Bool { true }

    public func hasAccess(to url: URL) -> Bool {
        true
    }

    public func beginAccess(to url: URL) -> AccessScope? {
        AccessScope()
    }

    public func authorizedRoots() -> [URL] {
        [URL(fileURLWithPath: "/", isDirectory: true)]
    }

    public func storeBookmark(for url: URL) throws {}

    public func removeBookmark(for url: URL) {}
}
