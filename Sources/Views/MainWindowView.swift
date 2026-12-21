import AppKit
import Foundation
import MacExplorerCore
import SwiftUI

struct MainWindowView: View {
    @State private var preferences: AppPreferences
    @State private var accessManager: AccessManager
    @State private var paneState: PaneState
    @State private var sidebarStore: SidebarStore
    @State private var cutCoordinator = CutPasteCoordinator()
    @State private var renameRequestURL: URL?

    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var isEditingAddressBar: Bool = false
    @State private var isQuickFilterVisible: Bool = false
    @State private var operationProgress: OperationProgressSummary? = nil
    @State private var accessRevision: Int = 0
    @FocusState private var isQuickFilterFocused: Bool

    private let fileOperations = FileOperationService()

    init() {
        let prefs = AppPreferences()
        let manager = BuildFlavor.makeAccessManager()
        let initialURL = FileManager.default.homeDirectoryForCurrentUser
        _preferences = State(initialValue: prefs)
        _accessManager = State(initialValue: manager)
        _paneState = State(
            initialValue: PaneState(
                initialURL: initialURL,
                accessManager: manager,
                sortSpec: SortSpec(foldersOnTop: prefs.foldersOnTop),
                viewMode: prefs.defaultViewMode,
                showHiddenFiles: prefs.showHiddenFiles
            )
        )
        _sidebarStore = State(
            initialValue: SidebarStore(
                accessManager: manager,
                homeDirectory: initialURL
            )
        )
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView(
                sidebarStore: sidebarStore,
                currentURL: paneState.currentURL,
                activeTagFilter: paneState.activeTagFilter,
                onNavigate: { url in
                    paneState.navigate(to: url)
                },
                onToggleTag: { tag in
                    paneState.toggleTagFilter(tag)
                },
                onRequestSandboxAccess: { url in
                    requestSandboxAccess(for: url)
                },
                hasAccess: { url in
                    accessManager.hasAccess(to: url)
                },
                accessRevision: accessRevision
            )
            .navigationSplitViewColumnWidth(min: 190, ideal: 225, max: 320)
        } detail: {
            detailContent
        }
        .frame(minWidth: 820, minHeight: 500)
        .background(keyboardShortcutsLayer)
        .onAppear {
            RevealCoordinator.shared.registerHandler { urls, openIfSingleDirectory in
                handleReveal(urls: urls, openIfSingleDirectory: openIfSingleDirectory)
            }
        }
        .onChange(of: isQuickFilterVisible) { _, visible in
            if visible {
                DispatchQueue.main.async {
                    isQuickFilterFocused = true
                }
            } else {
                paneState.quickFilter = ""
                isQuickFilterFocused = false
            }
        }
    }

    // MARK: - Detail Pane (Two-Row Top Bar + Quick Filter + Browser + Status Bar)

    private var detailContent: some View {
        let actions = makeActions()
        let selectedItems = resolvedSelectedItems
        let hasPasteableFiles = NSPasteboard.general.canReadObject(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        )

        return VStack(alignment: .leading, spacing: 0) {
            // Row 1: Navigation + Wide Windows-style Address Bar + Quick Launch + Quick Filter toggle
            TopNavigationBar(
                currentURL: paneState.currentURL,
                canGoBack: paneState.canGoBack,
                canGoForward: paneState.canGoForward,
                canGoUp: paneState.canGoUp,
                isEditingAddressBar: $isEditingAddressBar,
                showHiddenFiles: paneState.showHiddenFiles,
                isQuickFilterVisible: $isQuickFilterVisible,
                hasActiveQuickFilter: !paneState.quickFilter.isEmpty,
                onGoBack: { paneState.goBack() },
                onGoForward: { paneState.goForward() },
                onGoUp: { paneState.goUp() },
                onNavigateDirectory: { url in
                    paneState.navigate(to: url)
                },
                onLaunchFile: { fileURL in
                    ExternalAppLauncher.openFile(fileURL)
                },
                onRevealFile: { fileURL in
                    let parent = fileURL.deletingLastPathComponent().standardizedFileURL
                    paneState.navigate(to: parent, selecting: [fileURL.standardizedFileURL])
                },
                onRequestSandboxAccess: { url in
                    requestSandboxAccess(for: url)
                },
                loadSubfolders: { dirURL in
                    loadSubfolders(in: dirURL)
                },
                hasAccess: { url in
                    accessManager.hasAccess(to: url)
                },
                onOpenInTerminal: {
                    actions.openInTerminal(paneState.currentURL)
                },
                onOpenInEditor: {
                    actions.openInEditor(paneState.currentURL)
                }
            )
            .zIndex(20)

            Divider()

            // Row 2: Slim Command Strip
            CommandStripView(
                selectionCount: selectedItems.count,
                hasPasteableFiles: hasPasteableFiles,
                sortSpec: $paneState.sortSpec,
                viewMode: $paneState.viewMode,
                showHiddenFiles: paneState.showHiddenFiles,
                operationProgress: operationProgress,
                onCreateNewFolder: {
                    actions.createNewFolder(paneState.currentURL)
                },
                onCreateNewFile: { template in
                    actions.createNewFile(paneState.currentURL, template)
                },
                onCut: {
                    actions.cutSelection(selectedItems)
                },
                onCopy: {
                    actions.copySelection(selectedItems)
                },
                onPaste: {
                    actions.pasteHere(paneState.currentURL)
                },
                onRename: {
                    if let first = selectedItems.first, selectedItems.count == 1 {
                        renameRequestURL = first.url.standardizedFileURL
                    }
                },
                onShare: { anchorView in
                    actions.shareItems(selectedItems.map(\.url), anchorView)
                },
                onTrash: {
                    actions.trashSelection(selectedItems)
                },
                onToggleHiddenFiles: {
                    paneState.toggleHiddenFiles()
                }
            )
            .zIndex(10)

            Divider()

            // Collapsible Cmd+F Quick Filter Bar
            if isQuickFilterVisible || !paneState.quickFilter.isEmpty {
                quickFilterBar
                Divider()
            }

            // Main File Browser Area
            Group {
                if let error = paneState.lastError {
                    ContentUnavailableView {
                        Label("Unable to Open Folder", systemImage: "folder.badge.questionmark")
                    } description: {
                        Text(error)
                    } actions: {
                        if accessManager.isSandboxed && !accessManager.hasAccess(to: paneState.currentURL) {
                            Button("Grant Folder Access…") {
                                requestSandboxAccess(for: paneState.currentURL)
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    fileBrowserContent(actions: actions, hasPasteableFiles: hasPasteableFiles)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            // Bottom Status Bar
            statusBar(selectedItems: selectedItems)
        }
    }

    // MARK: - Quick Filter Bar (Cmd+F)

    private var quickFilterBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

            TextField("Filter items in this folder…", text: $paneState.quickFilter)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .focused($isQuickFilterFocused)
                .onExitCommand {
                    dismissQuickFilter()
                }

            if !paneState.quickFilter.isEmpty {
                Text("\(paneState.displayedItems.count) of \(paneState.allItems.count)")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()

                Button {
                    paneState.quickFilter = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Clear filter")
            }

            Button("Done") {
                dismissQuickFilter()
            }
            .buttonStyle(.borderless)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.85))
    }

    private func dismissQuickFilter() {
        paneState.quickFilter = ""
        isQuickFilterVisible = false
        isQuickFilterFocused = false
    }

    // MARK: - Bottom Status Bar

    private func statusBar(selectedItems: [FileItem]) -> some View {
        let totalCount = paneState.allItems.count
        let shownCount = paneState.displayedItems.count
        let isFiltered = !paneState.quickFilter.isEmpty || paneState.activeTagFilter != nil

        let selectedFileBytes: Int64 = selectedItems.reduce(0) { partial, item in
            partial + (item.size ?? 0)
        }
        let hasFileSizes = selectedItems.contains { $0.size != nil }

        return HStack(spacing: 10) {
            // Item count
            if isFiltered {
                Text("\(shownCount) of \(totalCount) \(totalCount == 1 ? "item" : "items")")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            } else {
                Text("\(totalCount) \(totalCount == 1 ? "item" : "items")")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            // Selection count + total size
            if !selectedItems.isEmpty {
                Divider()
                    .frame(height: 11)

                let sizeSuffix: String = hasFileSizes
                    ? " (\(ByteCountFormatter.string(fromByteCount: selectedFileBytes, countStyle: .file)))"
                    : ""
                Text("\(selectedItems.count) selected\(sizeSuffix)")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            // Active Tag filter pill
            if let activeTag = paneState.activeTagFilter {
                HStack(spacing: 5) {
                    Circle()
                        .fill(Color(nsColor: activeTag.nsColor))
                        .frame(width: 8, height: 8)
                    Text(activeTag.finderName)
                        .font(.system(size: 11, weight: .medium))
                    Button {
                        paneState.activeTagFilter = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Clear tag filter")
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(
                    Capsule()
                        .fill(Color.primary.opacity(0.08))
                )
            }

            // Active Quick Filter pill
            if !paneState.quickFilter.isEmpty {
                HStack(spacing: 5) {
                    Image(systemName: "line.3.horizontal.decrease")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                    Text("\"\(paneState.quickFilter)\"")
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                    Button {
                        dismissQuickFilter()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Clear quick filter")
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(
                    Capsule()
                        .fill(Color.accentColor.opacity(0.14))
                )
            }

            Spacer(minLength: 8)

            // Grid zoom slider (visible in Grid mode)
            if paneState.viewMode == .grid {
                HStack(spacing: 5) {
                    Image(systemName: "square.grid.3x3")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                    Slider(value: $paneState.iconSize, in: 36...140)
                        .controlSize(.mini)
                        .frame(width: 96)
                        .help("Grid Icon Size")
                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 24)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - File Browser Content

    @ViewBuilder
    private func fileBrowserContent(actions: FileBrowserActions, hasPasteableFiles: Bool) -> some View {
        let cutURLs = cutCoordinator.cutState?.urls ?? []

        switch paneState.viewMode {
        case .list:
            FileListView(
                items: paneState.displayedItems,
                selection: $paneState.selection,
                sortSpec: $paneState.sortSpec,
                currentDirectory: paneState.currentURL,
                cutURLs: cutURLs,
                hasPasteableFiles: hasPasteableFiles,
                renameRequestURL: $renameRequestURL,
                isPinned: { sidebarStore.isPinned($0) },
                actions: actions
            )
        case .grid:
            FileGridView(
                items: paneState.displayedItems,
                selection: $paneState.selection,
                currentDirectory: paneState.currentURL,
                cutURLs: cutURLs,
                iconSize: paneState.iconSize,
                hasPasteableFiles: hasPasteableFiles,
                renameRequestURL: $renameRequestURL,
                isPinned: { sidebarStore.isPinned($0) },
                actions: actions
            )
        }
    }

    // MARK: - Window-Level Keyboard Shortcuts

    private var keyboardShortcutsLayer: some View {
        Group {
            Button("") {
                isEditingAddressBar = true
            }
            .keyboardShortcut("l", modifiers: .command)

            Button("") {
                isEditingAddressBar = true
            }
            .keyboardShortcut("d", modifiers: .option)

            Button("") {
                isQuickFilterVisible = true
                DispatchQueue.main.async {
                    isQuickFilterFocused = true
                }
            }
            .keyboardShortcut("f", modifiers: .command)

            Button("") {
                paneState.toggleHiddenFiles()
            }
            .keyboardShortcut(".", modifiers: [.command, .shift])

            Button("") {
                paneState.viewMode = .list
            }
            .keyboardShortcut("1", modifiers: .command)

            Button("") {
                paneState.viewMode = .grid
            }
            .keyboardShortcut("2", modifiers: .command)
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .accessibilityHidden(true)
    }

    // MARK: - Helpers

    private var resolvedSelectedItems: [FileItem] {
        guard !paneState.selection.isEmpty else { return [] }
        return paneState.displayedItems.filter {
            paneState.selection.contains($0.url.standardizedFileURL)
        }
    }

    private func loadSubfolders(in directory: URL) -> [URL] {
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

    private func requestSandboxAccess(for url: URL) {
        let panel = NSOpenPanel()
        panel.title = "Grant Folder Access"
        panel.message = "Allow MacExplorer to access \"\(url.lastPathComponent)\"."
        panel.prompt = "Grant Access"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = url

        if panel.runModal() == .OK, let chosenURL = panel.url {
            do {
                try accessManager.storeBookmark(for: chosenURL)
                sidebarStore.treeRoots = sidebarStore.treeRoots.map { root in
                    var updated = root
                    updated.isLocked = !accessManager.hasAccess(to: root.url)
                    return updated
                }
                accessRevision &+= 1
                paneState.navigate(to: chosenURL)
            } catch {
                NSSound.beep()
            }
        }
    }

    private func makeActions() -> FileBrowserActions {
        FileBrowserActions(
            openItems: { items in
                if items.count == 1, let first = items.first, first.isNavigableDirectory {
                    paneState.navigate(to: first.url)
                    return
                }
                for item in items {
                    if item.isNavigableDirectory {
                        paneState.navigate(to: item.url)
                        return
                    } else {
                        ExternalAppLauncher.openFile(item.url)
                    }
                }
            },
            renameItem: { item, newName in
                do {
                    let result = try fileOperations.rename(item: item.url, to: newName)
                    paneState.selection = [result.newURL.standardizedFileURL]
                    paneState.refresh()
                } catch {
                    NSSound.beep()
                }
            },
            cutSelection: { items in
                let urls = items.map(\.url)
                guard !urls.isEmpty else { return }
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                pasteboard.writeObjects(urls as [NSURL])
                cutCoordinator.registerCut(urls: urls, pasteboardChangeCount: pasteboard.changeCount)
            },
            copySelection: { items in
                let urls = items.map(\.url)
                guard !urls.isEmpty else { return }
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                pasteboard.writeObjects(urls as [NSURL])
                cutCoordinator.registerCopy()
            },
            pasteHere: { destination in
                let pasteboard = NSPasteboard.general
                let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
                let urls = (pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL]) ?? []
                guard !urls.isEmpty else { return }

                let mode = cutCoordinator.resolvePasteMode(currentPasteboardChangeCount: pasteboard.changeCount)
                Task { @MainActor in
                    let keepBoth: ConflictPromptHandler = { _, _ in
                        ConflictDecision(action: .keepBoth, applyToAll: false)
                    }
                    do {
                        switch mode {
                        case let .move(cutURLs):
                            operationProgress = OperationProgressSummary(
                                title: "Moving \(cutURLs.count) item(s)…",
                                detail: destination.lastPathComponent
                            )
                            defer { operationProgress = nil }
                            _ = try await fileOperations.move(items: cutURLs, to: destination, onConflict: keepBoth)
                            _ = cutCoordinator.consumeCutIfMatching(pasteboardChangeCount: pasteboard.changeCount)
                        case .copy:
                            operationProgress = OperationProgressSummary(
                                title: "Copying \(urls.count) item(s)…",
                                detail: destination.lastPathComponent
                            )
                            defer { operationProgress = nil }
                            _ = try await fileOperations.copy(items: urls, to: destination, onConflict: keepBoth)
                        }
                        paneState.refresh()
                    } catch {
                        NSSound.beep()
                    }
                }
            },
            cancelCut: {
                cutCoordinator.cancelCut()
            },
            trashSelection: { items in
                do {
                    _ = try fileOperations.moveToTrash(items: items.map(\.url))
                    paneState.selection = []
                    paneState.refresh()
                } catch {
                    NSSound.beep()
                }
            },
            permanentlyDeleteSelection: { items in
                do {
                    try fileOperations.permanentlyDelete(items: items.map(\.url))
                    paneState.selection = []
                    paneState.refresh()
                } catch {
                    NSSound.beep()
                }
            },
            createNewFolder: { directory in
                do {
                    let created = try fileOperations.createFolder(in: directory)
                    paneState.refresh()
                    paneState.selection = [created.url.standardizedFileURL]
                    renameRequestURL = created.url.standardizedFileURL
                } catch {
                    NSSound.beep()
                }
            },
            createNewFile: { directory, template in
                do {
                    let created = try fileOperations.createFile(in: directory, template: template)
                    paneState.refresh()
                    paneState.selection = [created.url.standardizedFileURL]
                    renameRequestURL = created.url.standardizedFileURL
                } catch {
                    NSSound.beep()
                }
            },
            copyAsPath: { urls, style in
                let formatted = PathFormatter.format(urls, style: style)
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                pasteboard.setString(formatted, forType: .string)
            },
            openInTerminal: { url in
                ExternalAppLauncher.openFolder(url, inAppWithBundleID: preferences.preferredTerminalBundleID)
            },
            openInEditor: { url in
                ExternalAppLauncher.openFolder(url, inAppWithBundleID: preferences.preferredEditorBundleID)
            },
            compressSelection: { items in
                let urls = items.map(\.url)
                guard !urls.isEmpty else { return }
                let destDir = paneState.currentURL
                let baseName = items.count == 1 ? items[0].url.deletingPathExtension().lastPathComponent : "Archive"
                let desiredArchive = destDir.appendingPathComponent("\(baseName).zip")
                let archiveURL = UniqueNameGenerator.nextAvailableURL(for: desiredArchive)
                Task { @MainActor in
                    operationProgress = OperationProgressSummary(
                        title: "Compressing…",
                        detail: archiveURL.lastPathComponent
                    )
                    defer { operationProgress = nil }
                    do {
                        _ = try await Task.detached(priority: .userInitiated) {
                            try ZipArchiver.compress(items: urls, to: archiveURL)
                        }.value
                        paneState.refresh()
                    } catch {
                        NSSound.beep()
                    }
                }
            },
            toggleTag: { items, tag in
                let allHaveTag = items.allSatisfy { $0.tags.contains(tag) }
                for item in items {
                    var updated = item.tags
                    if allHaveTag {
                        updated.removeAll { $0 == tag }
                    } else if !updated.contains(tag) {
                        updated.append(tag)
                    }
                    _ = try? fileOperations.setTags(updated, on: item.url)
                }
                paneState.refresh()
            },
            pinOrUnpin: { item in
                let url = item.url.standardizedFileURL
                if sidebarStore.isPinned(url) {
                    sidebarStore.unpin(url)
                } else {
                    sidebarStore.pin(url)
                }
            },
            goUp: { paneState.goUp() },
            goBack: { paneState.goBack() },
            goForward: { paneState.goForward() },
            dropURLsOntoFolder: { urls, destination, isCopy in
                Task { @MainActor in
                    let keepBoth: ConflictPromptHandler = { _, _ in
                        ConflictDecision(action: .keepBoth, applyToAll: false)
                    }
                    operationProgress = OperationProgressSummary(
                        title: isCopy ? "Copying \(urls.count) item(s)…" : "Moving \(urls.count) item(s)…",
                        detail: destination.lastPathComponent
                    )
                    defer { operationProgress = nil }
                    do {
                        if isCopy {
                            _ = try await fileOperations.copy(items: urls, to: destination, onConflict: keepBoth)
                        } else {
                            _ = try await fileOperations.move(items: urls, to: destination, onConflict: keepBoth)
                        }
                        paneState.refresh()
                    } catch {
                        NSSound.beep()
                    }
                }
            },
            triggerInlineRenameRequest: { url in
                renameRequestURL = url.standardizedFileURL
            }
        )
    }

    private func handleReveal(urls: [URL], openIfSingleDirectory: Bool) {
        guard let first = urls.first else { return }

        if urls.count == 1, openIfSingleDirectory {
            let resolution = PathResolver.resolve(first.path(percentEncoded: false), relativeTo: nil)
            if case let .directory(dirURL) = resolution {
                paneState.navigate(to: dirURL)
                return
            }
        }

        let parentURL = first.deletingLastPathComponent().standardizedFileURL
        let selectionSet = Set(urls.map(\.standardizedFileURL))
        paneState.navigate(to: parentURL, selecting: selectionSet)
    }
}
