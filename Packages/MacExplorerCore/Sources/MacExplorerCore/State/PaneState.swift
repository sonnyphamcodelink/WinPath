import Foundation
import Observation

@MainActor
@Observable
public final class PaneState {
    public private(set) var currentURL: URL
    public private(set) var isShowingRecents: Bool = false
    public private(set) var isLoadingRecents: Bool = false
    public private(set) var backStack: [URL] = []
    public private(set) var forwardStack: [URL] = []
    public private(set) var allItems: [FileItem] = []

    public var selection: Set<URL> = []
    public var sortSpec: SortSpec
    public var viewMode: ViewMode
    public var showHiddenFiles: Bool
    public var quickFilter: String = ""
    public var activeTagFilter: FinderTag? = nil
    public var iconSize: Double = 64.0
    public private(set) var lastError: String? = nil

    private let accessManager: AccessManager
    private var activeScope: AccessScope?
    private var watcher: DirectoryWatcher?
    private var savedFolderSortSpec: SortSpec?

    public init(
        initialURL: URL,
        accessManager: AccessManager = DirectAccessManager(),
        sortSpec: SortSpec = SortSpec(),
        viewMode: ViewMode = .list,
        showHiddenFiles: Bool = false
    ) {
        self.currentURL = Self.normalizedDirectoryURL(initialURL)
        self.accessManager = accessManager
        self.sortSpec = sortSpec
        self.viewMode = viewMode
        self.showHiddenFiles = showHiddenFiles
        refresh()
    }

    public var displayedItems: [FileItem] {
        var filtered = allItems

        if !quickFilter.isEmpty {
            let needle = quickFilter
            filtered = filtered.filter { $0.name.localizedCaseInsensitiveContains(needle) }
        }

        if let tag = activeTagFilter {
            filtered = filtered.filter { $0.tags.contains(tag) }
        }

        return sortSpec.sorted(filtered)
    }

    public var canGoBack: Bool {
        !backStack.isEmpty
    }

    public var canGoForward: Bool {
        !forwardStack.isEmpty
    }

    public var canGoUp: Bool {
        !isShowingRecents && currentURL.canonicalFilePath != "/"
    }

    public func enterRecents(recordHistory: Bool = true) {
        if !isShowingRecents {
            if recordHistory {
                backStack.append(currentURL)
                forwardStack.removeAll()
            }
            savedFolderSortSpec = sortSpec
            sortSpec = SortSpec(field: .dateModified, ascending: false, foldersOnTop: sortSpec.foldersOnTop)
            isShowingRecents = true
            quickFilter = ""
            activeTagFilter = nil
            selection = []
            watcher?.stop()
            watcher = nil
        }
        lastError = nil
        isLoadingRecents = true
    }

    public func applyRecentsItems(_ items: [FileItem]) {
        guard isShowingRecents else { return }
        allItems = items
        isLoadingRecents = false
        lastError = nil
        selection = Self.reconcileSelection(selection, against: allItems)
    }

    public func navigate(to url: URL, recordHistory: Bool = true, selecting: Set<URL> = []) {
        let target = Self.normalizedDirectoryURL(url)
        let wasShowingRecents = isShowingRecents
        let changedDirectory = wasShowingRecents || target.canonicalFilePath != currentURL.canonicalFilePath

        if wasShowingRecents {
            isShowingRecents = false
            isLoadingRecents = false
            if let restored = savedFolderSortSpec {
                sortSpec = restored
                savedFolderSortSpec = nil
            }
        } else if recordHistory && changedDirectory {
            backStack.append(currentURL)
            forwardStack.removeAll()
        }

        currentURL = target

        if changedDirectory {
            quickFilter = ""
            activeTagFilter = nil
        }

        refresh()
        selection = Self.reconcileSelection(selecting, against: allItems)
        if changedDirectory {
            restartWatcher()
        }
    }

    public func goBack() {
        guard let previous = backStack.popLast() else { return }
        if !isShowingRecents {
            forwardStack.append(currentURL)
        }
        navigate(to: previous, recordHistory: false)
    }

    public func goForward() {
        guard let next = forwardStack.popLast() else { return }
        backStack.append(currentURL)
        navigate(to: next, recordHistory: false)
    }

    public func goUp() {
        guard canGoUp else { return }
        let exited = currentURL
        let parent = Self.normalizedDirectoryURL(currentURL.deletingLastPathComponent())
        guard parent.canonicalFilePath != exited.canonicalFilePath else { return }
        navigate(to: parent, recordHistory: true, selecting: [exited])
    }

    public func refresh() {
        guard !isShowingRecents else { return }
        let scope = accessManager.beginAccess(to: currentURL)
        if scope == nil {
            activeScope = nil
            watcher?.stop()
            allItems = []
            lastError = "Access not granted for \(currentURL.path(percentEncoded: false))"
            return
        }
        activeScope = scope

        do {
            allItems = try DirectoryLoader.loadItems(in: currentURL, includeHidden: showHiddenFiles)
            lastError = nil
        } catch {
            allItems = []
            lastError = error.localizedDescription
        }

        if activeScope != nil && watcher?.isRunning != true {
            restartWatcher()
        }
    }

    public func toggleTagFilter(_ tag: FinderTag) {
        if activeTagFilter == tag {
            activeTagFilter = nil
        } else {
            activeTagFilter = tag
        }
    }

    public func toggleHiddenFiles() {
        showHiddenFiles.toggle()
        refresh()
    }

    private func restartWatcher() {
        watcher?.stop()
        let newWatcher = DirectoryWatcher(url: currentURL) { [weak self] in
            Task { @MainActor [weak self] in
                self?.refresh()
            }
        }
        watcher = newWatcher
        newWatcher.start()
    }

    private static func normalizedDirectoryURL(_ url: URL) -> URL {
        URL(fileURLWithPath: url.canonicalFilePath, isDirectory: true).standardizedFileURL
    }

    private static func reconcileSelection(_ selecting: Set<URL>, against items: [FileItem]) -> Set<URL> {
        guard !selecting.isEmpty else { return [] }
        let desiredPaths = Set(selecting.map(\.canonicalFilePath))
        var matched: Set<URL> = []
        var matchedPaths: Set<String> = []
        for item in items {
            let path = item.url.canonicalFilePath
            if desiredPaths.contains(path) {
                matched.insert(item.url)
                matchedPaths.insert(path)
            }
        }
        for url in selecting where !matchedPaths.contains(url.canonicalFilePath) {
            matched.insert(url.standardizedFileURL)
        }
        return matched
    }
}
