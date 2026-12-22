import Foundation

@MainActor
public final class RecentsLoader {
    private var activeQuery: NSMetadataQuery?
    private var activeToken: UUID?
    private var finishObserver: NSObjectProtocol?
    private var timeoutTask: Task<Void, Never>?

    public init() {}

    public func cancel() {
        activeToken = nil
        timeoutTask?.cancel()
        timeoutTask = nil
        if let observer = finishObserver {
            NotificationCenter.default.removeObserver(observer)
            finishObserver = nil
        }
        if let query = activeQuery {
            query.stop()
            activeQuery = nil
        }
    }

    public func loadRecents(
        searchScopes: [URL],
        homeDirectory: URL,
        includeHidden: Bool,
        limit: Int = 150,
        completion: @escaping @MainActor ([FileItem]) -> Void
    ) {
        cancel()

        let existingScopes = deduplicatedScopes(searchScopes, homeDirectory: homeDirectory)
        guard !existingScopes.isEmpty else {
            completion([])
            return
        }

        let token = UUID()
        let query = NSMetadataQuery()
        query.searchScopes = existingScopes

        let cutoff = Date().addingTimeInterval(-30 * 24 * 3600)
        query.predicate = NSPredicate(
            format: "(kMDItemLastUsedDate >= %@ OR kMDItemContentModificationDate >= %@) AND (kMDItemContentTypeTree != %@)",
            cutoff as NSDate,
            cutoff as NSDate,
            "public.folder"
        )
        query.sortDescriptors = [
            NSSortDescriptor(key: "kMDItemContentModificationDate", ascending: false)
        ]

        let homeLibraryPrefix = homeDirectory.standardizedFileURL.path(percentEncoded: false) + "/Library/"

        let observer = NotificationCenter.default.addObserver(
            forName: .NSMetadataQueryDidFinishGathering,
            object: query,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.activeToken == token, let currentQuery = self.activeQuery else { return }
                let items = self.extractItems(
                    from: currentQuery,
                    homeLibraryPrefix: homeLibraryPrefix,
                    includeHidden: includeHidden,
                    limit: limit
                )
                self.cancel()
                completion(items)
            }
        }

        self.activeToken = token
        self.activeQuery = query
        self.finishObserver = observer
        query.start()

        timeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, let self, self.activeToken == token, let currentQuery = self.activeQuery else { return }
            let items = self.extractItems(
                from: currentQuery,
                homeLibraryPrefix: homeLibraryPrefix,
                includeHidden: includeHidden,
                limit: limit
            )
            self.cancel()
            completion(items)
        }
    }

    private func extractItems(
        from query: NSMetadataQuery,
        homeLibraryPrefix: String,
        includeHidden: Bool,
        limit: Int
    ) -> [FileItem] {
        query.disableUpdates()
        defer { query.enableUpdates() }

        var candidates: [(url: URL, sortDate: Date)] = []
        var seenPaths = Set<String>()
        let maxInspect = min(query.resultCount, limit * 4)

        for i in 0..<maxInspect {
            guard let mdItem = query.result(at: i) as? NSMetadataItem,
                  let path = mdItem.value(forAttribute: kMDItemPath as String) as? String else {
                continue
            }

            if Self.shouldSkip(path: path, homeLibraryPrefix: homeLibraryPrefix) {
                continue
            }

            let url = URL(fileURLWithPath: path).standardizedFileURL
            if !includeHidden && url.lastPathComponent.hasPrefix(".") {
                continue
            }

            let canonical = url.canonicalFilePath
            guard seenPaths.insert(canonical).inserted else { continue }

            let used = mdItem.value(forAttribute: kMDItemLastUsedDate as String) as? Date
            let modified = mdItem.value(forAttribute: kMDItemContentModificationDate as String) as? Date
            let sortDate = [used, modified].compactMap { $0 }.max() ?? .distantPast
            candidates.append((url, sortDate))
        }

        candidates.sort { $0.sortDate > $1.sortDate }

        var results: [FileItem] = []
        results.reserveCapacity(min(candidates.count, limit))

        for candidate in candidates.prefix(limit) {
            if let item = DirectoryLoader.loadItem(at: candidate.url) {
                if !includeHidden && item.isHidden { continue }
                if item.isNavigableDirectory { continue }
                results.append(item)
            }
        }

        return results
    }

    private func deduplicatedScopes(_ rawScopes: [URL], homeDirectory: URL) -> [URL] {
        let homePath = homeDirectory.standardizedFileURL.canonicalFilePath
        var seen = Set<String>()
        var result: [URL] = []

        for url in rawScopes {
            let standardized = url.standardizedFileURL
            let path = standardized.canonicalFilePath
            // Avoid scanning root `/` or entire home `~` directly (keeps Spotlight instant & skips ~/Library)
            if path == "/" || path == homePath {
                continue
            }
            guard FileManager.default.fileExists(atPath: path) else { continue }
            if seen.insert(path).inserted {
                result.append(standardized)
            }
        }
        return result
    }

    private static func shouldSkip(path: String, homeLibraryPrefix: String) -> Bool {
        if path.hasPrefix(homeLibraryPrefix) { return true }
        let ignoredFragments = [
            "/.Trash/",
            "/.git/",
            "/node_modules/",
            "/.build/",
            "/DerivedData/",
            "/.worktrees/"
        ]
        for fragment in ignoredFragments where path.contains(fragment) {
            return true
        }
        return false
    }
}
