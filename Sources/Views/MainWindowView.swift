import AppKit
import Foundation
import MacExplorerCore
import SwiftUI

struct MainWindowView: View {
    @State private var preferences: AppPreferences
    @State private var paneState: PaneState
    @State private var cutCoordinator = CutPasteCoordinator()
    @State private var renameRequestURL: URL?
    @State private var pinnedURLs: Set<URL> = []

    private let fileOperations = FileOperationService()

    init() {
        let prefs = AppPreferences()
        let accessManager = BuildFlavor.makeAccessManager()
        let initialURL = FileManager.default.homeDirectoryForCurrentUser
        _preferences = State(initialValue: prefs)
        _paneState = State(
            initialValue: PaneState(
                initialURL: initialURL,
                accessManager: accessManager,
                sortSpec: SortSpec(foldersOnTop: prefs.foldersOnTop),
                viewMode: prefs.defaultViewMode,
                showHiddenFiles: prefs.showHiddenFiles
            )
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                HStack(spacing: 4) {
                    Button {
                        paneState.goBack()
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .disabled(!paneState.canGoBack)

                    Button {
                        paneState.goForward()
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    .disabled(!paneState.canGoForward)

                    Button {
                        paneState.goUp()
                    } label: {
                        Image(systemName: "arrow.up")
                    }
                    .disabled(!paneState.canGoUp)
                }
                .buttonStyle(.borderless)

                Text(paneState.currentURL.path(percentEncoded: false))
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer()

                if paneState.viewMode == .grid {
                    Slider(value: $paneState.iconSize, in: 36...140)
                        .frame(width: 96)
                }

                Picker("View", selection: $paneState.viewMode) {
                    Image(systemName: "list.bullet").tag(ViewMode.list)
                    Image(systemName: "square.grid.2x2").tag(ViewMode.grid)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 72)

                Text(BuildFlavor.isAppStore ? "App Store" : "Direct")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Divider()

            if let error = paneState.lastError {
                ContentUnavailableView(
                    "Unable to Open Folder",
                    systemImage: "folder.badge.questionmark",
                    description: Text(error)
                )
            } else {
                fileBrowserContent
            }
        }
        .frame(minWidth: 720, minHeight: 460)
        .onAppear {
            RevealCoordinator.shared.registerHandler { urls, openIfSingleDirectory in
                handleReveal(urls: urls, openIfSingleDirectory: openIfSingleDirectory)
            }
        }
    }

    @ViewBuilder
    private var fileBrowserContent: some View {
        let cutURLs = cutCoordinator.cutState?.urls ?? []
        let hasPasteableFiles = NSPasteboard.general.canReadObject(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        )
        let actions = makeActions()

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
                isPinned: { pinnedURLs.contains($0.standardizedFileURL) },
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
                isPinned: { pinnedURLs.contains($0.standardizedFileURL) },
                actions: actions
            )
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
                            _ = try await fileOperations.move(items: cutURLs, to: destination, onConflict: keepBoth)
                            _ = cutCoordinator.consumeCutIfMatching(pasteboardChangeCount: pasteboard.changeCount)
                        case .copy:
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
                if pinnedURLs.contains(url) {
                    pinnedURLs.remove(url)
                } else {
                    pinnedURLs.insert(url)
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
