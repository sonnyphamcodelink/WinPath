import Foundation

public final class SandboxedAccessManager: AccessManager, @unchecked Sendable {
    public typealias BookmarkEncoder = @Sendable (URL) throws -> Data
    public typealias BookmarkResolver = @Sendable (Data) throws -> (url: URL, isStale: Bool)

    public static let defaultStorageKey = "MacExplorer.SecurityScopedBookmarks"

    private let lock = NSLock()
    private let userDefaults: UserDefaults
    private let storageKey: String
    private let bookmarkEncoder: BookmarkEncoder
    private let bookmarkResolver: BookmarkResolver
    private let startAccessing: @Sendable (URL) -> Bool
    private let stopAccessing: @Sendable (URL) -> Void

    private var resolvedRootsByPath: [String: URL] = [:]

    public init(
        userDefaults: UserDefaults = .standard,
        storageKey: String = SandboxedAccessManager.defaultStorageKey,
        bookmarkEncoder: @escaping BookmarkEncoder = { url in
            try url.bookmarkData(
                options: .withSecurityScope,
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
        },
        bookmarkResolver: @escaping BookmarkResolver = { data in
            var isStale = false
            let url = try URL(
                resolvingBookmarkData: data,
                options: .withSecurityScope,
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )
            return (url, isStale)
        },
        startAccessing: @escaping @Sendable (URL) -> Bool = { $0.startAccessingSecurityScopedResource() },
        stopAccessing: @escaping @Sendable (URL) -> Void = { $0.stopAccessingSecurityScopedResource() }
    ) {
        self.userDefaults = userDefaults
        self.storageKey = storageKey
        self.bookmarkEncoder = bookmarkEncoder
        self.bookmarkResolver = bookmarkResolver
        self.startAccessing = startAccessing
        self.stopAccessing = stopAccessing
        loadStoredBookmarksLocked()
    }

    public var isSandboxed: Bool { true }
    public var supportsAutoFileViewerToggle: Bool { false }

    public func hasAccess(to url: URL) -> Bool {
        Self.nearestCoveringRoot(for: url, in: authorizedRoots()) != nil
    }

    public func beginAccess(to url: URL) -> AccessScope? {
        guard let root = Self.nearestCoveringRoot(for: url, in: authorizedRoots()) else {
            return nil
        }
        guard startAccessing(root) else {
            return nil
        }
        let stop = stopAccessing
        return AccessScope {
            stop(root)
        }
    }

    public func authorizedRoots() -> [URL] {
        lock.lock()
        defer { lock.unlock() }
        return resolvedRootsByPath.keys.sorted().compactMap { resolvedRootsByPath[$0] }
    }

    public func storeBookmark(for url: URL) throws {
        let standardized = url.standardizedFileURL
        let data = try bookmarkEncoder(standardized)
        let resolvedURL: URL
        if let resolved = try? bookmarkResolver(data) {
            resolvedURL = resolved.url.standardizedFileURL
        } else {
            resolvedURL = standardized
        }

        let canonicalKey = Self.canonicalPath(for: resolvedURL)

        lock.lock()
        defer { lock.unlock() }

        var stored = (userDefaults.dictionary(forKey: storageKey) as? [String: Data]) ?? [:]
        stored[canonicalKey] = data
        userDefaults.set(stored, forKey: storageKey)
        resolvedRootsByPath[canonicalKey] = resolvedURL
    }

    public func removeBookmark(for url: URL) {
        let canonicalKey = Self.canonicalPath(for: url)

        lock.lock()
        defer { lock.unlock() }

        var stored = (userDefaults.dictionary(forKey: storageKey) as? [String: Data]) ?? [:]
        stored.removeValue(forKey: canonicalKey)
        userDefaults.set(stored, forKey: storageKey)
        resolvedRootsByPath.removeValue(forKey: canonicalKey)
    }

    public static func nearestCoveringRoot(for target: URL, in roots: [URL]) -> URL? {
        let targetPath = canonicalPath(for: target)
        guard targetPath.hasPrefix("/") else { return nil }

        var bestMatch: (root: URL, pathLength: Int)?

        for root in roots {
            let rootPath = canonicalPath(for: root)
            guard rootPath.hasPrefix("/") else { continue }

            let covers: Bool
            if rootPath == "/" {
                covers = true
            } else {
                covers = (targetPath == rootPath) || targetPath.hasPrefix(rootPath + "/")
            }

            if covers {
                let candidateLength = rootPath.count
                if bestMatch == nil || candidateLength > bestMatch!.pathLength {
                    bestMatch = (root, candidateLength)
                }
            }
        }

        return bestMatch?.root
    }

    private func loadStoredBookmarksLocked() {
        lock.lock()
        defer { lock.unlock() }

        guard var stored = userDefaults.dictionary(forKey: storageKey) as? [String: Data] else {
            resolvedRootsByPath = [:]
            return
        }

        var updatedStorage = false
        var loaded: [String: URL] = [:]

        for (key, data) in stored {
            guard let resolved = try? bookmarkResolver(data) else {
                continue
            }
            let resolvedURL = resolved.url.standardizedFileURL
            let canonicalKey = Self.canonicalPath(for: resolvedURL)
            loaded[canonicalKey] = resolvedURL

            if resolved.isStale, let refreshed = try? bookmarkEncoder(resolvedURL) {
                stored[canonicalKey] = refreshed
                if key != canonicalKey {
                    stored.removeValue(forKey: key)
                }
                updatedStorage = true
            }
        }

        if updatedStorage {
            userDefaults.set(stored, forKey: storageKey)
        }
        resolvedRootsByPath = loaded
    }

    private static func canonicalPath(for url: URL) -> String {
        var path = url.standardizedFileURL.path(percentEncoded: false)
        while path.count > 1 && path.hasSuffix("/") {
            path.removeLast()
        }
        return path
    }
}
