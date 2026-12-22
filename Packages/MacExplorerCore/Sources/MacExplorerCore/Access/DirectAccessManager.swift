import Foundation

public final class DirectAccessManager: AccessManager, @unchecked Sendable {
    public static let defaultApprovedStorageKey = "WinPath.DirectApprovedProtectedFolders"

    private let lock = NSLock()
    private let userDefaults: UserDefaults
    private let storageKey: String
    private let protectedRoots: [URL]
    private let protectExternalVolumes: Bool
    private var approvedPaths: Set<String>

    public init(
        userDefaults: UserDefaults = .standard,
        storageKey: String = DirectAccessManager.defaultApprovedStorageKey,
        protectedRoots: [URL] = [],
        protectExternalVolumes: Bool = false
    ) {
        self.userDefaults = userDefaults
        self.storageKey = storageKey
        self.protectedRoots = protectedRoots.map {
            URL(fileURLWithPath: $0.canonicalFilePath, isDirectory: true).standardizedFileURL
        }
        self.protectExternalVolumes = protectExternalVolumes
        let stored = userDefaults.stringArray(forKey: storageKey) ?? []
        self.approvedPaths = Set(stored)
    }

    public var isSandboxed: Bool { false }
    public var supportsAutoFileViewerToggle: Bool { true }

    public func protectedRoot(for url: URL) -> URL? {
        if let matched = SandboxedAccessManager.nearestCoveringRoot(for: url, in: protectedRoots) {
            return matched
        }

        if protectExternalVolumes {
            let path = url.canonicalFilePath
            if path.hasPrefix("/Volumes/") {
                let components = path.split(separator: "/")
                if components.count >= 2 {
                    let volumeRootPath = "/Volumes/\(components[1])"
                    let volumeURL = URL(fileURLWithPath: volumeRootPath, isDirectory: true)
                    // Exclude the boot volume symlink (e.g. /Volumes/Macintosh HD -> /)
                    if volumeURL.resolvingSymlinksInPath().canonicalFilePath != "/" {
                        return volumeURL.standardizedFileURL
                    }
                }
            }
        }

        return nil
    }

    public func hasAccess(to url: URL) -> Bool {
        guard let root = protectedRoot(for: url) else {
            return true
        }
        lock.lock()
        defer { lock.unlock() }
        return approvedPaths.contains(root.canonicalFilePath)
    }

    public func beginAccess(to url: URL) -> AccessScope? {
        guard hasAccess(to: url) else {
            return nil
        }
        return AccessScope()
    }

    public func authorizedRoots() -> [URL] {
        [URL(fileURLWithPath: "/", isDirectory: true)]
    }

    public func storeBookmark(for url: URL) throws {
        let key = (protectedRoot(for: url) ?? url).canonicalFilePath
        lock.lock()
        approvedPaths.insert(key)
        let snapshot = Array(approvedPaths).sorted()
        lock.unlock()
        userDefaults.set(snapshot, forKey: storageKey)
    }

    public func removeBookmark(for url: URL) {
        let key = (protectedRoot(for: url) ?? url).canonicalFilePath
        lock.lock()
        approvedPaths.remove(key)
        let snapshot = Array(approvedPaths).sorted()
        lock.unlock()
        userDefaults.set(snapshot, forKey: storageKey)
    }
}
