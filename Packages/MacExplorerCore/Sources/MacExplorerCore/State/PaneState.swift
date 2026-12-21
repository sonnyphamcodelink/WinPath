import Foundation
import Observation

@MainActor
@Observable
public final class PaneState {
    public private(set) var currentURL: URL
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

    public init(
        initialURL: URL,
        accessManager: AccessManager = DirectAccessManager(),
        sortSpec: SortSpec = SortSpec(),
        viewMode: ViewMode = .list,
        showHiddenFiles: Bool = false
    ) {
        self.currentURL = initialURL.standardizedFileURL
        self.accessManager = accessManager
        self.sortSpec = sortSpec
        self.viewMode = viewMode
        self.showHiddenFiles = showHiddenFiles
        refresh()
        restartWatcher()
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
        currentURL.standardizedFileURL.path(percentEncoded: false) != "/"
    }

    public func navigate(to url: URL, recordHistory: Bool = true, selecting: Set<URL> = []) {
        let target = url.standardizedFileURL
        let changedDirectory = target != currentURL

        if recordHistory && changedDirectory {
            backStack.append(currentURL)
            forwardStack.removeAll()
        }

        currentURL = target
        selection = Set(selecting.map(\.standardizedFileURL))

        if changedDirectory {
            quickFilter = ""
            activeTagFilter = nil
        }

        refresh()
        if changedDirectory {
            restartWatcher()
        }
    }

    public func goBack() {
        guard let previous = backStack.popLast() else { return }
        forwardStack.append(currentURL)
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
        let parent = currentURL.deletingLastPathComponent().standardizedFileURL
        guard parent != exited else { return }
        navigate(to: parent, recordHistory: true, selecting: [exited])
    }

    public func refresh() {
        let scope = accessManager.beginAccess(to: currentURL)
        if accessManager.isSandboxed && scope == nil {
            activeScope = nil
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
}
