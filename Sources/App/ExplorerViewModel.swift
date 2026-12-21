import AppKit
import Foundation
import MacExplorerCore
import Observation
import SwiftUI

// MARK: - Shared App State (across Main Windows & Settings)

private final class NotificationObserverBag: @unchecked Sendable {
    private let lock = NSLock()
    private var tokens: [NSObjectProtocol] = []

    func add(_ token: NSObjectProtocol) {
        lock.lock()
        defer { lock.unlock() }
        tokens.append(token)
    }

    deinit {
        lock.lock()
        let current = tokens
        tokens.removeAll()
        lock.unlock()
        for token in current {
            NotificationCenter.default.removeObserver(token)
        }
    }
}

@MainActor
@Observable
final class SharedAppState {
    let preferences: AppPreferences
    let accessManager: AccessManager
    var accessRevision: Int = 0
    private(set) var isEditingText: Bool = false
    private(set) var isEditingEditableText: Bool = false

    private let observerBag = NotificationObserverBag()

    init(
        preferences: AppPreferences = AppPreferences(),
        accessManager: AccessManager = BuildFlavor.makeAccessManager()
    ) {
        self.preferences = preferences
        self.accessManager = accessManager
        startObservingTextFocus()
    }

    func notifyAccessChanged() {
        accessRevision &+= 1
    }

    func refreshTextEditingState() {
        let textView = NSApp.keyWindow?.firstResponder as? NSTextView
        let isText = textView != nil
        let isEditable = textView?.isEditable == true
        if isEditingText != isText {
            isEditingText = isText
        }
        if isEditingEditableText != isEditable {
            isEditingEditableText = isEditable
        }
    }

    private func startObservingTextFocus() {
        let center = NotificationCenter.default

        let beginToken = center.addObserver(
            forName: NSText.didBeginEditingNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isEditingText = true
                self.isEditingEditableText = true
            }
        }
        observerBag.add(beginToken)

        let refreshNames: [Notification.Name] = [
            NSText.didEndEditingNotification,
            NSTextView.didChangeSelectionNotification,
            NSWindow.didBecomeKeyNotification,
            NSWindow.didResignKeyNotification
        ]
        for name in refreshNames {
            let token = center.addObserver(
                forName: name,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refreshTextEditingState()
                }
            }
            observerBag.add(token)
        }
    }
}

// MARK: - FocusedValue Key for Active Window Routing

private struct ExplorerViewModelFocusedKey: FocusedValueKey {
    typealias Value = ExplorerViewModel
}

extension FocusedValues {
    var explorerViewModel: ExplorerViewModel? {
        get { self[ExplorerViewModelFocusedKey.self] }
        set { self[ExplorerViewModelFocusedKey.self] = newValue }
    }
}

// MARK: - ExplorerViewModel

@MainActor
@Observable
final class ExplorerViewModel {
    enum PostAccessAction {
        case navigateDirectory(URL)
        case launchFile(URL)
        case revealURLs([URL], openIfSingleDirectory: Bool)
    }

    let sharedState: SharedAppState
    let paneState: PaneState
    let sidebarStore: SidebarStore
    let cutCoordinator: CutPasteCoordinator
    private let fileOperations = FileOperationService()

    private(set) var undoHistory = UndoHistory()

    // Window UI State
    var renameRequestURL: URL? = nil
    var isEditingAddressBar: Bool = false
    var isQuickFilterVisible: Bool = false
    var quickFilterFocusNonce: Int = 0
    var operationProgress: OperationProgressSummary? = nil
    var pendingConflict: ConflictPrompt? = nil
    var getInfoItem: FileItem? = nil
    var getInfoRevision: Int = 0
    var showSandboxOnboarding: Bool = false
    var sandboxOnboardingError: String? = nil
    var pendingPermanentDeleteItems: [FileItem]? = nil
    var operationErrorMessage: String? = nil
    private(set) var pasteboardRevision: Int = 0

    private var hasCheckedInitialOnboarding = false
    private var conflictContinuation: CheckedContinuation<ConflictDecision, Never>? = nil
    private var activeOperationTask: Task<Void, Never>? = nil
    private var progressDelayTask: Task<Void, Never>? = nil
    private var activeOperationID: UUID? = nil
    private var pendingProgressSummary: OperationProgressSummary? = nil
    private var errorDismissTask: Task<Void, Never>? = nil

    var preferences: AppPreferences { sharedState.preferences }
    var accessManager: AccessManager { sharedState.accessManager }
    var accessRevision: Int { sharedState.accessRevision }

    init(sharedState: SharedAppState) {
        self.sharedState = sharedState
        self.cutCoordinator = CutPasteCoordinator()

        let prefs = sharedState.preferences
        let manager = sharedState.accessManager
        let homeURL = BuildFlavor.realUserHomeDirectoryURL

        let initialURL: URL
        if manager.isSandboxed {
            if manager.hasAccess(to: homeURL) {
                initialURL = homeURL
            } else if let firstRoot = manager.authorizedRoots().first {
                initialURL = firstRoot.standardizedFileURL
            } else {
                initialURL = homeURL
            }
        } else {
            initialURL = homeURL
        }

        self.paneState = PaneState(
            initialURL: initialURL,
            accessManager: manager,
            sortSpec: SortSpec(foldersOnTop: prefs.foldersOnTop),
            viewMode: prefs.defaultViewMode,
            showHiddenFiles: prefs.showHiddenFiles
        )
        self.sidebarStore = SidebarStore(
            accessManager: manager,
            homeDirectory: homeURL
        )
    }

    // MARK: - Computed Properties

    var selectedItems: [FileItem] {
        guard !paneState.selection.isEmpty else { return [] }
        return paneState.displayedItems.filter {
            paneState.selection.contains($0.url.standardizedFileURL)
        }
    }

    var hasSelection: Bool {
        !selectedItems.isEmpty
    }

    var hasPasteableFiles: Bool {
        _ = pasteboardRevision
        return NSPasteboard.general.canReadObject(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        )
    }

    var cutURLs: Set<URL> {
        cutCoordinator.cutState?.urls ?? []
    }

    var canUndo: Bool {
        undoHistory.canUndo
    }

    var canRedo: Bool {
        undoHistory.canRedo
    }

    var undoMenuTitle: String {
        guard let last = undoHistory.undoStack.last else {
            return "Undo"
        }
        return "Undo \(Self.operationLabel(for: last))"
    }

    var redoMenuTitle: String {
        guard let last = undoHistory.redoStack.last else {
            return "Redo"
        }
        return "Redo \(Self.operationLabel(for: last))"
    }

    var currentTagsForGetInfo: [FinderTag] {
        _ = getInfoRevision
        guard let infoItem = getInfoItem else { return [] }
        let targetURL = infoItem.url.standardizedFileURL
        if let liveItem = paneState.allItems.first(where: { $0.url.standardizedFileURL == targetURL }) {
            return liveItem.tags
        }
        let scope = accessManager.beginAccess(to: targetURL)
        defer { _ = scope }
        var freshURL = URL(fileURLWithPath: targetURL.path(percentEncoded: false))
        freshURL.removeCachedResourceValue(forKey: .tagNamesKey)
        let names = (try? freshURL.resourceValues(forKeys: [.tagNamesKey]).tagNames) ?? []
        return FinderTag.from(finderTagNames: names)
    }

    // MARK: - Lifecycle & Sync

    func handleWindowAppear() {
        RevealCoordinator.shared.registerHandler { [weak self] urls, openIfSingleDirectory in
            self?.handleReveal(urls: urls, openIfSingleDirectory: openIfSingleDirectory)
        }

        if !hasCheckedInitialOnboarding {
            hasCheckedInitialOnboarding = true
            if accessManager.isSandboxed && accessManager.authorizedRoots().isEmpty {
                showSandboxOnboarding = true
            }
        }

        refreshPasteboardState()
    }

    func refreshPasteboardState() {
        pasteboardRevision &+= 1
    }

    func syncPreferencesFoldersOnTop(_ foldersOnTop: Bool) {
        if paneState.sortSpec.foldersOnTop != foldersOnTop {
            paneState.sortSpec.foldersOnTop = foldersOnTop
        }
    }

    func syncPreferencesShowHiddenFiles(_ showHiddenFiles: Bool) {
        if paneState.showHiddenFiles != showHiddenFiles {
            paneState.showHiddenFiles = showHiddenFiles
            paneState.refresh()
        }
    }

    func syncAccessState() {
        sidebarStore.treeRoots = sidebarStore.treeRoots.map { root in
            var updated = root
            updated.isLocked = !accessManager.hasAccess(to: root.url)
            return updated
        }
        paneState.refresh()
    }

    // MARK: - Navigation & Address Bar

    func navigate(to url: URL) {
        let target = url.standardizedFileURL
        if accessManager.isSandboxed && !accessManager.hasAccess(to: target) {
            requestSandboxAccess(for: target, retryAction: .navigateDirectory(target))
            return
        }
        paneState.navigate(to: target)
    }

    func launchFile(_ fileURL: URL) {
        let target = fileURL.standardizedFileURL
        if accessManager.isSandboxed && !accessManager.hasAccess(to: target) {
            requestSandboxAccess(for: target, retryAction: .launchFile(target))
            return
        }
        let scope = accessManager.beginAccess(to: target)
        defer { _ = scope }
        ExternalAppLauncher.openFile(target)
    }

    func revealFile(_ fileURL: URL) {
        let target = fileURL.standardizedFileURL
        let parent = target.deletingLastPathComponent().standardizedFileURL
        if accessManager.isSandboxed && !accessManager.hasAccess(to: parent) {
            requestSandboxAccess(for: parent, retryAction: .revealURLs([target], openIfSingleDirectory: false))
            return
        }
        paneState.navigate(to: parent, selecting: [target])
    }

    func goBack() {
        paneState.goBack()
    }

    func goForward() {
        paneState.goForward()
    }

    func goUp() {
        paneState.goUp()
    }

    func beginEditingAddressBar() {
        isEditingAddressBar = true
    }

    func showQuickFilter() {
        isQuickFilterVisible = true
        quickFilterFocusNonce &+= 1
    }

    func dismissQuickFilter() {
        paneState.quickFilter = ""
        isQuickFilterVisible = false
    }

    func toggleHiddenFiles() {
        paneState.toggleHiddenFiles()
    }

    func setViewMode(_ mode: ViewMode) {
        paneState.viewMode = mode
    }

    func selectAll() {
        paneState.selection = Set(paneState.displayedItems.map { $0.url.standardizedFileURL })
    }

    func loadSubfolders(in directory: URL) -> [URL] {
        let standardized = directory.standardizedFileURL
        guard accessManager.hasAccess(to: standardized),
              let scope = accessManager.beginAccess(to: standardized) else {
            return []
        }
        defer { _ = scope }

        guard let items = try? DirectoryLoader.loadItems(
            in: standardized,
            includeHidden: paneState.showHiddenFiles
        ) else {
            return []
        }

        return items
            .filter(\.isNavigableDirectory)
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            .map(\.url)
    }

    // MARK: - Sandbox Access & Onboarding

    func grantHomeFolderFromOnboarding() {
        sandboxOnboardingError = nil
        let homeURL = BuildFlavor.realUserHomeDirectoryURL
        presentFolderAccessPanel(
            title: "Grant Access to Home Folder",
            message: "Click \"Grant Access\" to allow MacExplorer to browse your Home folder and its subfolders.",
            directoryURL: homeURL,
            allowsMultipleSelection: false,
            onGranted: { [weak self] urls in
                guard let self, let first = urls.first else { return }
                self.showSandboxOnboarding = false
                self.paneState.navigate(to: first, recordHistory: false)
            },
            onError: { [weak self] message in
                self?.sandboxOnboardingError = message
            }
        )
    }

    func chooseCustomFolderFromOnboarding() {
        sandboxOnboardingError = nil
        presentFolderAccessPanel(
            title: "Choose Folder to Authorize",
            message: "Select one or more folders that MacExplorer can access.",
            directoryURL: BuildFlavor.realUserHomeDirectoryURL,
            allowsMultipleSelection: true,
            onGranted: { [weak self] urls in
                guard let self, let first = urls.first else { return }
                self.showSandboxOnboarding = false
                self.paneState.navigate(to: first, recordHistory: false)
            },
            onError: { [weak self] message in
                self?.sandboxOnboardingError = message
            }
        )
    }

    func dismissSandboxOnboarding() {
        showSandboxOnboarding = false
        sandboxOnboardingError = nil
    }

    func requestSandboxAccess(for url: URL, retryAction: PostAccessAction? = nil) {
        let standardized = url.standardizedFileURL
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: standardized.path(percentEncoded: false), isDirectory: &isDir)
        let panelDirectory = (exists && !isDir.boolValue)
            ? standardized.deletingLastPathComponent()
            : standardized

        presentFolderAccessPanel(
            title: "Grant Folder Access",
            message: "Allow MacExplorer to access \"\(panelDirectory.lastPathComponent)\".",
            directoryURL: panelDirectory,
            allowsMultipleSelection: false,
            onGranted: { [weak self] grantedURLs in
                guard let self, let chosenURL = grantedURLs.first else { return }
                self.showSandboxOnboarding = false

                if let retryAction {
                    switch retryAction {
                    case let .navigateDirectory(target):
                        if self.accessManager.hasAccess(to: target) {
                            self.paneState.navigate(to: target)
                        } else {
                            self.paneState.navigate(to: chosenURL)
                        }
                    case let .launchFile(fileURL):
                        if self.accessManager.hasAccess(to: fileURL) {
                            let scope = self.accessManager.beginAccess(to: fileURL)
                            defer { _ = scope }
                            ExternalAppLauncher.openFile(fileURL)
                        } else {
                            self.paneState.navigate(to: chosenURL)
                        }
                    case let .revealURLs(urls, openIfSingleDirectory):
                        if let first = urls.first,
                           self.accessManager.hasAccess(to: first.deletingLastPathComponent()) {
                            self.performReveal(urls: urls, openIfSingleDirectory: openIfSingleDirectory)
                        } else {
                            self.paneState.navigate(to: chosenURL)
                        }
                    }
                } else if self.accessManager.hasAccess(to: standardized) {
                    if exists && !isDir.boolValue {
                        self.paneState.navigate(
                            to: standardized.deletingLastPathComponent(),
                            selecting: [standardized]
                        )
                    } else {
                        self.paneState.navigate(to: standardized)
                    }
                } else {
                    self.paneState.navigate(to: chosenURL)
                }
            },
            onError: { [weak self] message in
                self?.reportError(message)
            }
        )
    }

    private func presentFolderAccessPanel(
        title: String,
        message: String,
        directoryURL: URL,
        allowsMultipleSelection: Bool,
        onGranted: @escaping ([URL]) -> Void,
        onError: @escaping (String) -> Void
    ) {
        let panel = NSOpenPanel()
        panel.title = title
        panel.message = message
        panel.prompt = "Grant Access"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = allowsMultipleSelection
        panel.directoryURL = directoryURL

        guard panel.runModal() == .OK, !panel.urls.isEmpty else {
            return
        }

        var storedURLs: [URL] = []
        for chosenURL in panel.urls {
            do {
                try accessManager.storeBookmark(for: chosenURL)
                storedURLs.append(chosenURL.standardizedFileURL)
            } catch {
                onError(error.localizedDescription)
            }
        }

        guard !storedURLs.isEmpty else { return }
        sharedState.notifyAccessChanged()
        syncAccessState()
        onGranted(storedURLs)
    }

    // MARK: - Reveal Handling (Finder Extension, Services, NSFileViewer, URL Scheme)

    func handleReveal(urls: [URL], openIfSingleDirectory: Bool) {
        guard let first = urls.first else { return }

        let targetCheckURL: URL
        if urls.count == 1 && openIfSingleDirectory {
            let scopes = beginAccessScopes(for: [first])
            let resolution = withExtendedLifetime(scopes) {
                PathResolver.resolve(first.path(percentEncoded: false), relativeTo: nil)
            }
            if case let .directory(dirURL) = resolution {
                targetCheckURL = dirURL
            } else {
                targetCheckURL = first.deletingLastPathComponent().standardizedFileURL
            }
        } else {
            targetCheckURL = first.deletingLastPathComponent().standardizedFileURL
        }

        if accessManager.isSandboxed && !accessManager.hasAccess(to: targetCheckURL) {
            requestSandboxAccess(
                for: targetCheckURL,
                retryAction: .revealURLs(urls, openIfSingleDirectory: openIfSingleDirectory)
            )
            return
        }

        performReveal(urls: urls, openIfSingleDirectory: openIfSingleDirectory)
    }

    private func performReveal(urls: [URL], openIfSingleDirectory: Bool) {
        guard let first = urls.first else { return }

        if urls.count == 1, openIfSingleDirectory {
            let scopes = beginAccessScopes(for: [first])
            let resolution = withExtendedLifetime(scopes) {
                PathResolver.resolve(first.path(percentEncoded: false), relativeTo: nil)
            }
            if case let .directory(dirURL) = resolution {
                paneState.navigate(to: dirURL)
                return
            }
        }

        let parentURL = first.deletingLastPathComponent().standardizedFileURL
        let selectionSet = Set(urls.map(\.standardizedFileURL))
        paneState.navigate(to: parentURL, selecting: selectionSet)
    }

    // MARK: - File Operations & Clipboard

    func openItems(_ items: [FileItem]) {
        if items.count == 1, let first = items.first, first.isNavigableDirectory {
            navigate(to: first.url)
            return
        }
        for item in items {
            if item.isNavigableDirectory {
                navigate(to: item.url)
                return
            } else {
                launchFile(item.url)
            }
        }
    }

    func renameItem(_ item: FileItem, to newName: String) {
        let scopes = beginAccessScopes(for: [item.url])
        defer { _ = scopes }
        do {
            let result = try fileOperations.rename(item: item.url, to: newName)
            if result.newURL.standardizedFileURL != item.url.standardizedFileURL {
                undoHistory.record(result.undo)
            }
            paneState.selection = [result.newURL.standardizedFileURL]
            paneState.refresh()
        } catch {
            reportError(error.localizedDescription)
        }
    }

    func triggerInlineRenameForSelection() {
        let items = selectedItems
        guard items.count == 1, let first = items.first else { return }
        renameRequestURL = first.url.standardizedFileURL
    }

    func cutSelection(_ items: [FileItem]) {
        let urls = items.map(\.url)
        guard !urls.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects(urls as [NSURL])
        cutCoordinator.registerCut(urls: urls, pasteboardChangeCount: pasteboard.changeCount)
        refreshPasteboardState()
    }

    func cutSelectedItems() {
        cutSelection(selectedItems)
    }

    func copySelection(_ items: [FileItem]) {
        let urls = items.map(\.url)
        guard !urls.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects(urls as [NSURL])
        cutCoordinator.registerCopy()
        refreshPasteboardState()
    }

    func copySelectedItems() {
        copySelection(selectedItems)
    }

    func cancelCut() {
        cutCoordinator.cancelCut()
    }

    func pasteIntoCurrentDirectory() {
        pasteHere(paneState.currentURL)
    }

    func pasteHere(_ destination: URL) {
        let pasteboard = NSPasteboard.general
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        let urls = (pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL]) ?? []
        guard !urls.isEmpty else { return }

        let currentChangeCount = pasteboard.changeCount
        let mode = cutCoordinator.resolvePasteMode(currentPasteboardChangeCount: currentChangeCount)

        switch mode {
        case let .move(cutURLs):
            runTransferOperation(
                title: "Moving \(cutURLs.count) \(cutURLs.count == 1 ? "item" : "items")…",
                urls: cutURLs,
                destination: destination,
                isCopy: false,
                consumeCutChangeCount: currentChangeCount
            )
        case .copy:
            runTransferOperation(
                title: "Copying \(urls.count) \(urls.count == 1 ? "item" : "items")…",
                urls: urls,
                destination: destination,
                isCopy: true,
                consumeCutChangeCount: nil
            )
        }
    }

    func dropURLs(_ urls: [URL], onto destination: URL, isCopy: Bool) {
        guard !urls.isEmpty else { return }
        let title = isCopy
            ? "Copying \(urls.count) \(urls.count == 1 ? "item" : "items")…"
            : "Moving \(urls.count) \(urls.count == 1 ? "item" : "items")…"
        runTransferOperation(
            title: title,
            urls: urls,
            destination: destination,
            isCopy: isCopy,
            consumeCutChangeCount: nil
        )
    }

    func trashSelection(_ items: [FileItem]) {
        guard !items.isEmpty else { return }
        let urls = items.map(\.url)
        let scopes = beginAccessScopes(for: urls)
        defer { _ = scopes }

        do {
            let undoOp = try fileOperations.moveToTrash(items: urls)
            undoHistory.record(undoOp)
            paneState.selection = []
            paneState.refresh()
        } catch {
            reportError(error.localizedDescription)
        }
    }

    func trashSelectedItems() {
        trashSelection(selectedItems)
    }

    func requestPermanentDelete(_ items: [FileItem]) {
        guard !items.isEmpty else { return }
        pendingPermanentDeleteItems = items
    }

    func requestPermanentDeleteSelectedItems() {
        requestPermanentDelete(selectedItems)
    }

    func cancelPermanentDelete() {
        pendingPermanentDeleteItems = nil
    }

    func confirmPermanentDelete() {
        guard let items = pendingPermanentDeleteItems, !items.isEmpty else {
            pendingPermanentDeleteItems = nil
            return
        }
        pendingPermanentDeleteItems = nil

        let urls = items.map(\.url)
        let scopes = beginAccessScopes(for: urls)
        defer { _ = scopes }

        do {
            try fileOperations.permanentlyDelete(items: urls)
            paneState.selection = []
            paneState.refresh()
        } catch {
            reportError(error.localizedDescription)
        }
    }

    func createNewFolder(in directory: URL? = nil) {
        let targetDir = (directory ?? paneState.currentURL).standardizedFileURL
        let scopes = beginAccessScopes(for: [targetDir])
        defer { _ = scopes }

        do {
            let created = try fileOperations.createFolder(in: targetDir)
            undoHistory.record(created.undo)
            paneState.refresh()
            paneState.selection = [created.url.standardizedFileURL]
            renameRequestURL = created.url.standardizedFileURL
        } catch {
            reportError(error.localizedDescription)
        }
    }

    func createNewFile(in directory: URL? = nil, template: NewFileTemplate) {
        let targetDir = (directory ?? paneState.currentURL).standardizedFileURL
        let scopes = beginAccessScopes(for: [targetDir])
        defer { _ = scopes }

        do {
            let created = try fileOperations.createFile(in: targetDir, template: template)
            undoHistory.record(created.undo)
            paneState.refresh()
            paneState.selection = [created.url.standardizedFileURL]
            renameRequestURL = created.url.standardizedFileURL
        } catch {
            reportError(error.localizedDescription)
        }
    }

    func copyAsPath(_ urls: [URL], style: PathCopyStyle = .posix) {
        guard !urls.isEmpty else { return }
        let formatted = PathFormatter.format(urls, style: style)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(formatted, forType: .string)
        refreshPasteboardState()
    }

    func copySelectedOrCurrentAsPath(style: PathCopyStyle = .posix) {
        let urls = selectedItems.isEmpty ? [paneState.currentURL] : selectedItems.map(\.url)
        copyAsPath(urls, style: style)
    }

    func openInTerminal(_ url: URL? = nil) {
        let target = (url ?? paneState.currentURL).standardizedFileURL
        if !ExternalAppLauncher.openFolder(target, inAppWithBundleID: preferences.preferredTerminalBundleID) {
            _ = ExternalAppLauncher.openFolder(target, inAppWithBundleID: "com.apple.Terminal")
        }
    }

    func openInEditor(_ url: URL? = nil) {
        let target = (url ?? paneState.currentURL).standardizedFileURL
        if !ExternalAppLauncher.openFolder(target, inAppWithBundleID: preferences.preferredEditorBundleID) {
            _ = ExternalAppLauncher.openFolder(target, inAppWithBundleID: "com.apple.TextEdit")
        }
    }

    func compressSelection(_ items: [FileItem]) {
        let urls = items.map(\.url)
        guard !urls.isEmpty else { return }

        let destDir = paneState.currentURL.standardizedFileURL
        let baseName: String
        if items.count == 1 {
            let single = items[0]
            if single.isNavigableDirectory {
                baseName = single.url.lastPathComponent
            } else {
                let stem = single.url.deletingPathExtension().lastPathComponent
                baseName = stem.isEmpty ? single.url.lastPathComponent : stem
            }
        } else {
            baseName = "Archive"
        }

        let desiredArchive = destDir.appendingPathComponent("\(baseName).zip")
        let archiveURL = UniqueNameGenerator.nextAvailableURL(for: desiredArchive)

        startTrackedOperation(
            initialSummary: OperationProgressSummary(
                title: "Compressing…",
                detail: archiveURL.lastPathComponent,
                fractionCompleted: 0,
                canCancel: true
            )
        ) { [weak self] operationID in
            guard let self else { return }
            let scopes = self.beginAccessScopes(for: urls + [destDir])
            defer { _ = scopes }

            let onProgress: @Sendable (OperationProgress) -> Void = { [weak self] progress in
                let fraction = progress.totalItems > 0
                    ? Double(progress.completedItems) / Double(progress.totalItems)
                    : nil
                let summary = OperationProgressSummary(
                    title: "Compressing…",
                    detail: progress.currentItemName,
                    fractionCompleted: fraction,
                    canCancel: true
                )
                Task { @MainActor [weak self] in
                    self?.updateTrackedProgress(summary, for: operationID)
                }
            }

            do {
                let worker = Task.detached(priority: .userInitiated) {
                    if Task.isCancelled {
                        throw FileOperationError.cancelled
                    }
                    return try ZipArchiver.compress(items: urls, to: archiveURL, progress: onProgress)
                }

                let createdArchive = try await withTaskCancellationHandler {
                    try await worker.value
                } onCancel: {
                    worker.cancel()
                }

                if Task.isCancelled {
                    try? FileManager.default.removeItem(at: createdArchive)
                    try? FileManager.default.removeItem(at: archiveURL)
                    self.paneState.refresh()
                    return
                }

                self.undoHistory.record(.create(created: createdArchive))
                self.paneState.refresh()
                self.paneState.selection = [createdArchive.standardizedFileURL]
            } catch FileOperationError.cancelled {
                try? FileManager.default.removeItem(at: archiveURL)
                self.paneState.refresh()
            } catch is CancellationError {
                try? FileManager.default.removeItem(at: archiveURL)
                self.paneState.refresh()
            } catch {
                self.reportError(error.localizedDescription)
            }
        }
    }

    func toggleTag(_ tag: FinderTag, on items: [FileItem]) {
        guard !items.isEmpty else { return }
        let scopes = beginAccessScopes(for: items.map(\.url))
        defer { _ = scopes }

        let allHaveTag = items.allSatisfy { $0.tags.contains(tag) }
        var hadError: Error?

        for item in items {
            var updated = item.tags
            if allHaveTag {
                updated.removeAll { $0 == tag }
            } else if !updated.contains(tag) {
                updated.append(tag)
            }
            do {
                let undoOp = try fileOperations.setTags(updated, on: item.url)
                undoHistory.record(undoOp)
            } catch {
                hadError = error
            }
        }

        paneState.refresh()
        getInfoRevision &+= 1
        if let hadError {
            reportError(hadError.localizedDescription)
        }
    }

    func toggleTagFromGetInfo(_ tag: FinderTag) {
        guard let item = getInfoItem else { return }
        let scopes = beginAccessScopes(for: [item.url])
        defer { _ = scopes }

        do {
            let undoOp = try fileOperations.toggleTag(tag, on: item.url)
            undoHistory.record(undoOp)
            paneState.refresh()
            getInfoRevision &+= 1
        } catch {
            reportError(error.localizedDescription)
        }
    }

    func pinOrUnpin(_ item: FileItem) {
        let url = item.url.standardizedFileURL
        if sidebarStore.isPinned(url) {
            sidebarStore.unpin(url)
        } else {
            sidebarStore.pin(url)
        }
    }

    func showGetInfo(for items: [FileItem]) {
        guard let first = items.first else { return }
        getInfoItem = first
        getInfoRevision &+= 1
    }

    func showGetInfoForSelection() {
        if let first = selectedItems.first {
            showGetInfo(for: [first])
        }
    }

    func dismissGetInfo() {
        getInfoItem = nil
    }

    // MARK: - Undo / Redo

    func undo() {
        guard let operation = undoHistory.popUndo() else { return }
        let scopes = beginAccessScopes(for: Self.involvedURLs(for: operation))
        defer { _ = scopes }

        do {
            let inverse = try fileOperations.undo(operation)
            undoHistory.pushRedo(inverse)
            paneState.refresh()
            getInfoRevision &+= 1
        } catch {
            reportError("Unable to undo: \(error.localizedDescription)")
        }
    }

    func redo() {
        guard let operation = undoHistory.popRedo() else { return }
        let scopes = beginAccessScopes(for: Self.involvedURLs(for: operation))
        defer { _ = scopes }

        do {
            let inverse = try fileOperations.undo(operation)
            undoHistory.pushUndo(inverse)
            paneState.refresh()
            getInfoRevision &+= 1
        } catch {
            reportError("Unable to redo: \(error.localizedDescription)")
        }
    }

    // MARK: - Conflict Sheet & Cancellation

    func resolveConflict(_ decision: ConflictDecision) {
        let continuation = conflictContinuation
        conflictContinuation = nil
        pendingConflict = nil
        continuation?.resume(returning: decision)
    }

    func cancelCurrentOperation() {
        activeOperationTask?.cancel()
        if let continuation = conflictContinuation {
            conflictContinuation = nil
            pendingConflict = nil
            continuation.resume(returning: ConflictDecision(action: .skip, applyToAll: true))
        }
    }

    // MARK: - FileBrowserActions Factory

    func makeBrowserActions() -> FileBrowserActions {
        FileBrowserActions(
            openItems: { [weak self] items in
                self?.openItems(items)
            },
            renameItem: { [weak self] item, newName in
                self?.renameItem(item, to: newName)
            },
            cutSelection: { [weak self] items in
                self?.cutSelection(items)
            },
            copySelection: { [weak self] items in
                self?.copySelection(items)
            },
            pasteHere: { [weak self] destination in
                self?.pasteHere(destination)
            },
            cancelCut: { [weak self] in
                self?.cancelCut()
            },
            trashSelection: { [weak self] items in
                self?.trashSelection(items)
            },
            permanentlyDeleteSelection: { [weak self] items in
                self?.requestPermanentDelete(items)
            },
            createNewFolder: { [weak self] directory in
                self?.createNewFolder(in: directory)
            },
            createNewFile: { [weak self] directory, template in
                self?.createNewFile(in: directory, template: template)
            },
            copyAsPath: { [weak self] urls, style in
                self?.copyAsPath(urls, style: style)
            },
            openInTerminal: { [weak self] url in
                self?.openInTerminal(url)
            },
            openInEditor: { [weak self] url in
                self?.openInEditor(url)
            },
            compressSelection: { [weak self] items in
                self?.compressSelection(items)
            },
            toggleTag: { [weak self] items, tag in
                self?.toggleTag(tag, on: items)
            },
            pinOrUnpin: { [weak self] item in
                self?.pinOrUnpin(item)
            },
            showGetInfo: { [weak self] items in
                self?.showGetInfo(for: items)
            },
            goUp: { [weak self] in
                self?.goUp()
            },
            goBack: { [weak self] in
                self?.goBack()
            },
            goForward: { [weak self] in
                self?.goForward()
            },
            dropURLsOntoFolder: { [weak self] urls, destination, isCopy in
                self?.dropURLs(urls, onto: destination, isCopy: isCopy)
            },
            triggerInlineRenameRequest: { [weak self] url in
                self?.renameRequestURL = url.standardizedFileURL
            },
            deleteKeyMovesToTrash: preferences.deleteKeyMovesToTrash
        )
    }

    // MARK: - Private Operation Runner (>300ms delayed progress + Task cancellation)

    private func runTransferOperation(
        title: String,
        urls: [URL],
        destination: URL,
        isCopy: Bool,
        consumeCutChangeCount: Int?
    ) {
        let standardizedDest = destination.standardizedFileURL
        startTrackedOperation(
            initialSummary: OperationProgressSummary(
                title: title,
                detail: standardizedDest.lastPathComponent,
                fractionCompleted: 0,
                canCancel: true
            )
        ) { [weak self] operationID in
            guard let self else { return }
            let scopes = self.beginAccessScopes(for: urls + [standardizedDest])
            defer { _ = scopes }

            let onConflict: ConflictPromptHandler = { [weak self] source, dest in
                guard let self else {
                    return ConflictDecision(action: .skip, applyToAll: true)
                }
                return await self.requestConflictDecision(source: source, destination: dest)
            }

            let onProgress: @Sendable (OperationProgress) -> Void = { [weak self] progress in
                let fraction = progress.totalItems > 0
                    ? Double(progress.completedItems) / Double(progress.totalItems)
                    : nil
                let summary = OperationProgressSummary(
                    title: title,
                    detail: progress.currentItemName,
                    fractionCompleted: fraction,
                    canCancel: true
                )
                Task { @MainActor [weak self] in
                    self?.updateTrackedProgress(summary, for: operationID)
                }
            }

            do {
                let undoOp: UndoableOperation?
                if isCopy {
                    undoOp = try await self.fileOperations.copy(
                        items: urls,
                        to: standardizedDest,
                        onConflict: onConflict,
                        progress: onProgress
                    )
                } else {
                    undoOp = try await self.fileOperations.move(
                        items: urls,
                        to: standardizedDest,
                        onConflict: onConflict,
                        progress: onProgress
                    )
                }

                if let undoOp {
                    self.undoHistory.record(undoOp)
                }
                if let changeCount = consumeCutChangeCount {
                    _ = self.cutCoordinator.consumeCutIfMatching(pasteboardChangeCount: changeCount)
                }
                self.paneState.refresh()
            } catch FileOperationError.cancelled {
                self.paneState.refresh()
            } catch is CancellationError {
                self.paneState.refresh()
            } catch {
                self.paneState.refresh()
                self.reportError(error.localizedDescription)
            }
        }
    }

    private func startTrackedOperation(
        initialSummary: OperationProgressSummary,
        work: @escaping @MainActor (UUID) async -> Void
    ) {
        guard activeOperationTask == nil else {
            reportError("Another file operation is already in progress. Wait for it to finish or cancel it first.")
            return
        }

        let operationID = UUID()
        activeOperationID = operationID
        pendingProgressSummary = initialSummary

        progressDelayTask?.cancel()
        progressDelayTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let self, self.activeOperationID == operationID else { return }
            self.operationProgress = self.pendingProgressSummary
        }

        activeOperationTask = Task { @MainActor [weak self] in
            await work(operationID)
            self?.finishTrackedOperation(operationID)
        }
    }

    private func updateTrackedProgress(_ summary: OperationProgressSummary, for operationID: UUID) {
        guard activeOperationID == operationID else { return }
        pendingProgressSummary = summary
        if operationProgress != nil {
            operationProgress = summary
        }
    }

    private func finishTrackedOperation(_ operationID: UUID) {
        guard activeOperationID == operationID else { return }
        progressDelayTask?.cancel()
        progressDelayTask = nil
        pendingProgressSummary = nil
        operationProgress = nil
        activeOperationID = nil
        activeOperationTask = nil
    }

    private func requestConflictDecision(source: URL, destination: URL) async -> ConflictDecision {
        if Task.isCancelled {
            return ConflictDecision(action: .skip, applyToAll: true)
        }
        return await withCheckedContinuation { continuation in
            if Task.isCancelled {
                continuation.resume(returning: ConflictDecision(action: .skip, applyToAll: true))
                return
            }
            if let staleContinuation = self.conflictContinuation {
                self.conflictContinuation = nil
                self.pendingConflict = nil
                staleContinuation.resume(returning: ConflictDecision(action: .skip, applyToAll: true))
            }
            self.conflictContinuation = continuation
            self.pendingConflict = ConflictPrompt(sourceURL: source, destinationURL: destination)
        }
    }

    // MARK: - Helpers

    private func beginAccessScopes(for urls: [URL]) -> [AccessScope] {
        var scopes: [AccessScope] = []
        var seenParents: Set<URL> = []
        for url in urls {
            let standardized = url.standardizedFileURL
            if let scope = accessManager.beginAccess(to: standardized) {
                scopes.append(scope)
            }
            let parent = standardized.deletingLastPathComponent().standardizedFileURL
            if seenParents.insert(parent).inserted,
               let parentScope = accessManager.beginAccess(to: parent) {
                scopes.append(parentScope)
            }
        }
        return scopes
    }

    func dismissErrorBanner() {
        errorDismissTask?.cancel()
        errorDismissTask = nil
        operationErrorMessage = nil
    }

    private func reportError(_ message: String) {
        NSSound.beep()
        errorDismissTask?.cancel()
        operationErrorMessage = message
        errorDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled {
                self?.operationErrorMessage = nil
            }
        }
    }

    private static func operationLabel(for operation: UndoableOperation) -> String {
        switch operation {
        case .rename: "Rename"
        case .move: "Move"
        case .copy: "Copy"
        case .create: "Create"
        case .trash: "Move to Trash"
        case .tags: "Tag Change"
        }
    }

    private static func involvedURLs(for operation: UndoableOperation) -> [URL] {
        switch operation {
        case let .rename(from, to):
            return [from, to]
        case let .move(pairs), let .trash(pairs):
            return pairs.flatMap { [$0.source, $0.destination] }
        case let .copy(created):
            return created
        case let .create(created):
            return [created]
        case let .tags(url, _, _):
            return [url]
        }
    }
}
