import Foundation
import MacExplorerCore
import SwiftUI

struct MainWindowView: View {
    @State private var preferences: AppPreferences
    @State private var paneState: PaneState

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
            HStack {
                Text(paneState.currentURL.path(percentEncoded: false))
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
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
                List(paneState.displayedItems, id: \.url, selection: $paneState.selection) { item in
                    HStack(spacing: 8) {
                        Image(systemName: item.isDirectory ? "folder.fill" : "doc")
                            .foregroundStyle(item.isDirectory ? .blue : .secondary)
                        Text(item.name)
                            .lineLimit(1)
                    }
                }
            }
        }
        .frame(minWidth: 720, minHeight: 460)
        .onAppear {
            RevealCoordinator.shared.registerHandler { urls, openIfSingleDirectory in
                handleReveal(urls: urls, openIfSingleDirectory: openIfSingleDirectory)
            }
        }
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
