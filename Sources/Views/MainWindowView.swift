import AppKit
import Foundation
import MacExplorerCore
import SwiftUI

struct MainWindowView: View {
    let sharedState: SharedAppState

    @Environment(\.colorScheme) private var systemColorScheme
    @State private var viewModel: ExplorerViewModel
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var terminalPanelHeight: CGFloat = 240
    @State private var previewPaneWidth: CGFloat = 300
    @FocusState private var isQuickFilterFocused: Bool

    private var effectiveColorScheme: ColorScheme {
        sharedState.preferences.appearanceMode.preferredColorScheme ?? systemColorScheme
    }

    private var appTheme: AppTheme {
        AppTheme(style: sharedState.preferences.appThemeStyle, colorScheme: effectiveColorScheme)
    }

    init(sharedState: SharedAppState, viewModel: ExplorerViewModel? = nil) {
        self.sharedState = sharedState
        _viewModel = State(initialValue: viewModel ?? ExplorerViewModel(sharedState: sharedState))
    }

    var body: some View {
        @Bindable var vm = viewModel
        @Bindable var paneState = viewModel.paneState

        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView(
                sidebarStore: viewModel.sidebarStore,
                currentURL: paneState.currentURL,
                isShowingRecents: paneState.isShowingRecents,
                activeTagFilter: paneState.activeTagFilter,
                onSelectRecents: {
                    viewModel.showRecents()
                },
                onNavigate: { url in
                    viewModel.navigate(to: url)
                },
                onToggleTag: { tag in
                    paneState.toggleTagFilter(tag)
                },
                onRequestSandboxAccess: { url in
                    viewModel.requestSandboxAccess(for: url)
                },
                onDropURLsOntoFolder: { urls, destination, isCopy in
                    viewModel.dropURLs(urls, onto: destination, isCopy: isCopy)
                },
                isNavigableDirectory: { url in
                    viewModel.isNavigableDirectory(url)
                },
                hasAccess: { url in
                    viewModel.accessManager.hasAccess(to: url)
                },
                accessManager: viewModel.accessManager,
                accessRevision: viewModel.accessRevision,
                iconSize: sharedState.preferences.sidebarIconSize
            )
            .navigationSplitViewColumnWidth(min: 190, ideal: 225, max: 320)
        } detail: {
            detailContent(vm: vm, paneState: paneState)
        }
        .frame(minWidth: 820, minHeight: 500)
        .environment(\.appTheme, appTheme)
        .tint(appTheme.accentColor)
        .preferredColorScheme(sharedState.preferences.appearanceMode.preferredColorScheme)
        .focusedSceneValue(\.explorerViewModel, viewModel)
        .onAppear {
            viewModel.handleWindowAppear()
        }
        .onDisappear {
            viewModel.handleWindowDisappear()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            viewModel.refreshPasteboardState()
        }
        .onChange(of: viewModel.isQuickFilterVisible) { _, visible in
            if visible {
                DispatchQueue.main.async {
                    isQuickFilterFocused = true
                    sharedState.refreshTextEditingState()
                }
            } else {
                viewModel.paneState.quickFilter = ""
                isQuickFilterFocused = false
                DispatchQueue.main.async {
                    sharedState.refreshTextEditingState()
                }
            }
        }
        .onChange(of: viewModel.quickFilterFocusNonce) { _, _ in
            if viewModel.isQuickFilterVisible {
                DispatchQueue.main.async {
                    isQuickFilterFocused = true
                    sharedState.refreshTextEditingState()
                }
            }
        }
        .onChange(of: viewModel.isEditingAddressBar) { _, _ in
            DispatchQueue.main.async {
                sharedState.refreshTextEditingState()
            }
        }
        .onChange(of: isQuickFilterFocused) { _, _ in
            DispatchQueue.main.async {
                sharedState.refreshTextEditingState()
            }
        }
        .onChange(of: sharedState.preferences.foldersOnTop) { _, newValue in
            viewModel.syncPreferencesFoldersOnTop(newValue)
        }
        .onChange(of: sharedState.preferences.showHiddenFiles) { _, newValue in
            viewModel.syncPreferencesShowHiddenFiles(newValue)
        }
        .onChange(of: sharedState.accessRevision) { _, _ in
            viewModel.syncAccessState()
        }
        .sheet(item: $vm.pendingConflict) { prompt in
            ConflictSheetView(prompt: prompt, accessManager: viewModel.accessManager) { decision in
                viewModel.resolveConflict(decision)
            }
        }
        .sheet(isPresented: $vm.showSandboxOnboarding) {
            SandboxOnboardingView(
                errorMessage: viewModel.sandboxOnboardingError,
                onGrantHomeFolder: {
                    viewModel.grantHomeFolderFromOnboarding()
                },
                onChooseCustomFolder: {
                    viewModel.chooseCustomFolderFromOnboarding()
                },
                onDismiss: {
                    viewModel.dismissSandboxOnboarding()
                }
            )
        }
        .sheet(item: $vm.getInfoItem) { item in
            GetInfoSheetView(
                item: item,
                currentTags: viewModel.currentTagsForGetInfo,
                accessManager: viewModel.accessManager,
                onToggleTag: { tag in
                    viewModel.toggleTagFromGetInfo(tag)
                },
                onDismiss: {
                    viewModel.dismissGetInfo()
                }
            )
        }
        .confirmationDialog(
            permanentDeleteDialogTitle,
            isPresented: Binding(
                get: { viewModel.pendingPermanentDeleteItems != nil },
                set: { isPresented in
                    if !isPresented {
                        viewModel.cancelPermanentDelete()
                    }
                }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete Permanently", role: .destructive) {
                viewModel.confirmPermanentDelete()
            }
            Button("Cancel", role: .cancel) {
                viewModel.cancelPermanentDelete()
            }
        } message: {
            Text(permanentDeleteDialogMessage)
        }
    }

    // MARK: - Permanent Delete Dialog Text

    private var permanentDeleteDialogTitle: String {
        guard let items = viewModel.pendingPermanentDeleteItems else {
            return "Delete Permanently?"
        }
        if items.count == 1, let first = items.first {
            return "Permanently delete \"\(first.name)\"?"
        }
        return "Permanently delete \(items.count) items?"
    }

    private var permanentDeleteDialogMessage: String {
        let count = viewModel.pendingPermanentDeleteItems?.count ?? 0
        if count == 1 {
            return "This item will be deleted immediately. You cannot undo this action."
        }
        return "These \(count) items will be deleted immediately. You cannot undo this action."
    }

    // MARK: - Detail Pane (Two-Row Top Bar + Quick Filter + Error Banner + Browser + Status Bar)

    @ViewBuilder
    private func detailContent(vm: ExplorerViewModel, paneState: PaneState) -> some View {
        @Bindable var bindableVM = vm
        @Bindable var bindablePane = paneState

        let actions = viewModel.makeBrowserActions()
        let selectedItems = viewModel.selectedItems
        let hasPasteableFiles = viewModel.hasPasteableFiles

        VStack(alignment: .leading, spacing: 0) {
            // Row 1: Navigation + Wide Windows-style Address Bar + Quick Launch + Quick Filter toggle
            TopNavigationBar(
                currentURL: paneState.currentURL,
                isShowingRecents: paneState.isShowingRecents,
                canGoBack: paneState.canGoBack,
                canGoForward: paneState.canGoForward,
                canGoUp: paneState.canGoUp,
                isEditingAddressBar: $bindableVM.isEditingAddressBar,
                isQuickFilterVisible: $bindableVM.isQuickFilterVisible,
                hasActiveQuickFilter: !paneState.quickFilter.isEmpty,
                isTerminalVisible: viewModel.isTerminalVisible,
                shortcutStyle: sharedState.preferences.shortcutStyle,
                onGoBack: { viewModel.goBack() },
                onGoForward: { viewModel.goForward() },
                onGoUp: { viewModel.goUp() },
                onNavigateDirectory: { url in
                    viewModel.navigate(to: url)
                },
                onRequestSandboxAccess: { url in
                    viewModel.requestSandboxAccess(for: url)
                },
                loadSubfolders: { dirURL in
                    viewModel.loadSubfolders(in: dirURL)
                },
                autocompletePaths: { input in
                    viewModel.autocompleteAddressBar(for: input)
                },
                submitAddressBarPath: { rawInput, revealInParent in
                    viewModel.submitAddressBarPath(rawInput, revealInParent: revealInParent)
                },
                isNavigableDirectory: { url in
                    viewModel.isNavigableDirectory(url)
                },
                hasAccess: { url in
                    viewModel.accessManager.hasAccess(to: url)
                },
                onOpenInTerminal: {
                    viewModel.toggleTerminal()
                }
            )
            .zIndex(20)

            Divider()

            // Row 2: Slim Command Strip
            CommandStripView(
                selectionCount: selectedItems.count,
                hasPasteableFiles: hasPasteableFiles,
                sortSpec: $bindablePane.sortSpec,
                viewMode: $bindablePane.viewMode,
                showHiddenFiles: paneState.showHiddenFiles,
                isVirtualFolder: paneState.isShowingRecents,
                isPreviewPaneVisible: viewModel.isPreviewPaneVisible,
                shortcutStyle: sharedState.preferences.shortcutStyle,
                operationProgress: viewModel.operationProgress,
                onCreateNewFolder: {
                    viewModel.createNewFolder(in: paneState.currentURL)
                },
                onCreateNewFile: { template in
                    viewModel.createNewFile(in: paneState.currentURL, template: template)
                },
                onCut: {
                    viewModel.cutSelection(selectedItems)
                },
                onCopy: {
                    viewModel.copySelection(selectedItems)
                },
                onPaste: {
                    viewModel.pasteHere(paneState.currentURL)
                },
                onRename: {
                    viewModel.triggerInlineRenameForSelection()
                },
                onShare: { anchorView in
                    actions.shareItems(selectedItems.map(\.url), anchorView)
                },
                onTrash: {
                    viewModel.trashSelection(selectedItems)
                },
                onToggleHiddenFiles: {
                    viewModel.toggleHiddenFiles()
                },
                onTogglePreviewPane: {
                    viewModel.togglePreviewPane()
                },
                onCancelOperation: {
                    viewModel.cancelCurrentOperation()
                }
            )
            .zIndex(10)

            Divider()

            // Collapsible Cmd+F Quick Filter Bar
            if viewModel.isQuickFilterVisible || !paneState.quickFilter.isEmpty {
                quickFilterBar(paneState: paneState)
                Divider()
            }

            // Transient Error Banner (for failed file operations)
            if let errorMessage = viewModel.operationErrorMessage {
                errorBanner(message: errorMessage)
                Divider()
            }

            // Main File Browser Area + Optional Right Preview Pane + Optional Bottom Terminal Drawer
            GeometryReader { geo in
                let maxTerminalHeight = max(140, geo.size.height - 120)
                let clampedTerminalHeight = Binding<CGFloat>(
                    get: { min(max(terminalPanelHeight, 120), maxTerminalHeight) },
                    set: { terminalPanelHeight = min(max($0, 120), maxTerminalHeight) }
                )
                let maxPreviewWidth = max(220, min(520, geo.size.width - 280))
                let clampedPreviewWidth = Binding<CGFloat>(
                    get: { min(max(previewPaneWidth, 220), maxPreviewWidth) },
                    set: { previewPaneWidth = min(max($0, 220), maxPreviewWidth) }
                )

                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        Group {
                            if paneState.isShowingRecents && paneState.isLoadingRecents && paneState.allItems.isEmpty {
                                VStack(spacing: 10) {
                                    ProgressView()
                                        .controlSize(.regular)
                                    Text("Loading Recents…")
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                            } else if paneState.isShowingRecents && !paneState.isLoadingRecents && paneState.allItems.isEmpty {
                                ContentUnavailableView {
                                    Label("No Recent Files", systemImage: "clock")
                                } description: {
                                    Text("Recently opened or modified files from the last 30 days will appear here.")
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                            } else if let error = paneState.lastError {
                                ContentUnavailableView {
                                    Label("Unable to Open Folder", systemImage: "folder.badge.questionmark")
                                } description: {
                                    Text(error)
                                } actions: {
                                    if !viewModel.accessManager.hasAccess(to: paneState.currentURL) {
                                        Button("Allow Access…") {
                                            viewModel.requestSandboxAccess(for: paneState.currentURL)
                                        }
                                        .buttonStyle(.borderedProminent)
                                    }
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                            } else {
                                fileBrowserContent(
                                    vm: vm,
                                    paneState: paneState,
                                    actions: actions,
                                    hasPasteableFiles: hasPasteableFiles
                                )
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                        if viewModel.isPreviewPaneVisible {
                            PreviewPaneView(
                                selectedItems: selectedItems,
                                themeStyle: sharedState.preferences.appThemeStyle,
                                accessManager: viewModel.accessManager,
                                panelWidth: clampedPreviewWidth,
                                minWidth: 220,
                                maxWidth: maxPreviewWidth,
                                onOpen: { items in
                                    viewModel.openItems(items)
                                },
                                onQuickLook: { urls in
                                    QuickLookCoordinator.shared.toggle(urls: urls)
                                },
                                onClose: {
                                    viewModel.isPreviewPaneVisible = false
                                }
                            )
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    #if DIRECT_BUILD
                    if viewModel.isTerminalVisible {
                        EmbeddedTerminalPanelView(
                            controller: viewModel.terminalController,
                            currentDirectory: paneState.currentURL,
                            styling: TerminalStylingConfig(preferences: sharedState.preferences),
                            focusNonce: viewModel.terminalFocusNonce,
                            panelHeight: clampedTerminalHeight,
                            minHeight: 120,
                            maxHeight: maxTerminalHeight,
                            onOpenExternalTerminal: {
                                viewModel.openInExternalTerminal(paneState.currentURL)
                            },
                            onClose: {
                                viewModel.closeTerminal()
                            }
                        )
                    }
                    #endif
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            // Bottom Status Bar
            statusBar(paneState: paneState, selectedItems: selectedItems)
        }
    }

    // MARK: - Quick Filter Bar (Cmd+F)

    @ViewBuilder
    private func quickFilterBar(paneState: PaneState) -> some View {
        @Bindable var bindablePane = paneState

        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

            TextField("Filter items in this folder…", text: $bindablePane.quickFilter)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .focused($isQuickFilterFocused)
                .onExitCommand {
                    viewModel.dismissQuickFilter()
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
                viewModel.dismissQuickFilter()
            }
            .buttonStyle(.borderless)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.85))
    }

    // MARK: - Error Banner

    private func errorBanner(message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12))
                .foregroundStyle(.orange)

            Text(message)
                .font(.system(size: 12))
                .lineLimit(2)

            Spacer()

            Button {
                viewModel.dismissErrorBanner()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Dismiss")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.orange.opacity(0.12))
    }

    // MARK: - Bottom Status Bar

    @ViewBuilder
    private func statusBar(paneState: PaneState, selectedItems: [FileItem]) -> some View {
        @Bindable var bindablePane = paneState

        let totalCount = paneState.allItems.count
        let shownCount = paneState.displayedItems.count
        let isFiltered = !paneState.quickFilter.isEmpty || paneState.activeTagFilter != nil

        let selectedFileBytes: Int64 = selectedItems.reduce(0) { partial, item in
            partial + (item.size ?? 0)
        }
        let hasFileSizes = selectedItems.contains { $0.size != nil }

        HStack(spacing: 10) {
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
                        viewModel.dismissQuickFilter()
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
                    Slider(value: $bindablePane.iconSize, in: 36...140)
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
        .background(appTheme.statusBarBackground)
    }

    // MARK: - File Browser Content

    @ViewBuilder
    private func fileBrowserContent(
        vm: ExplorerViewModel,
        paneState: PaneState,
        actions: FileBrowserActions,
        hasPasteableFiles: Bool
    ) -> some View {
        @Bindable var bindableVM = vm
        @Bindable var bindablePane = paneState

        switch paneState.viewMode {
        case .list:
            FileListView(
                items: paneState.displayedItems,
                selection: $bindablePane.selection,
                sortSpec: $bindablePane.sortSpec,
                currentDirectory: paneState.currentURL,
                cutURLs: viewModel.cutURLs,
                hasPasteableFiles: hasPasteableFiles,
                renameRequestURL: $bindableVM.renameRequestURL,
                themeStyle: sharedState.preferences.appThemeStyle,
                iconSize: sharedState.preferences.listIconSize,
                isPinned: { viewModel.sidebarStore.isPinned($0) },
                actions: actions
            )
        case .grid:
            FileGridView(
                items: paneState.displayedItems,
                selection: $bindablePane.selection,
                currentDirectory: paneState.currentURL,
                cutURLs: viewModel.cutURLs,
                iconSize: paneState.iconSize,
                hasPasteableFiles: hasPasteableFiles,
                renameRequestURL: $bindableVM.renameRequestURL,
                themeStyle: sharedState.preferences.appThemeStyle,
                isPinned: { viewModel.sidebarStore.isPinned($0) },
                actions: actions
            )
        }
    }
}
