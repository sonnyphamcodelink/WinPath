import AppKit
import Foundation
import MacExplorerCore

@MainActor
private final class ClosureMenuItem: NSMenuItem {
    private let handler: (() -> Void)?

    init(title: String, keyEquivalent: String = "", isEnabled: Bool = true, handler: (() -> Void)? = nil) {
        self.handler = handler
        super.init(title: title, action: handler != nil ? #selector(invoke) : nil, keyEquivalent: keyEquivalent)
        self.target = handler != nil ? self : nil
        self.isEnabled = isEnabled
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func invoke() {
        handler?()
    }
}

@MainActor
struct ContextMenuBuilder {
    static func makeMenu(
        targetItems: [FileItem],
        currentDirectory: URL,
        hasPasteableFiles: Bool,
        isPinned: (URL) -> Bool,
        actions: FileBrowserActions,
        anchorView: NSView? = nil
    ) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false

        if targetItems.isEmpty {
            buildBackgroundMenu(
                into: menu,
                currentDirectory: currentDirectory,
                hasPasteableFiles: hasPasteableFiles,
                actions: actions
            )
        } else {
            buildSelectionMenu(
                into: menu,
                targetItems: targetItems,
                currentDirectory: currentDirectory,
                hasPasteableFiles: hasPasteableFiles,
                isPinned: isPinned,
                actions: actions,
                anchorView: anchorView
            )
        }

        return menu
    }

    private static func buildBackgroundMenu(
        into menu: NSMenu,
        currentDirectory: URL,
        hasPasteableFiles: Bool,
        actions: FileBrowserActions
    ) {
        menu.addItem(ClosureMenuItem(title: "New Folder") {
            actions.createNewFolder(currentDirectory)
        })
        menu.addItem(makeNewFileMenuItem(destinationDirectory: currentDirectory, actions: actions))

        menu.addItem(.separator())

        menu.addItem(ClosureMenuItem(title: "Paste", isEnabled: hasPasteableFiles) {
            actions.pasteHere(currentDirectory)
        })

        menu.addItem(.separator())

        menu.addItem(ClosureMenuItem(title: "Open in Terminal") {
            actions.openInTerminal(currentDirectory)
        })
        menu.addItem(ClosureMenuItem(title: "Open in Editor") {
            actions.openInEditor(currentDirectory)
        })

        menu.addItem(.separator())

        addCopyAsPathMenuItems(
            into: menu,
            directTitle: "Copy Current Folder Path",
            submenuTitle: "Copy Path As…",
            urls: [currentDirectory],
            actions: actions
        )
    }

    private static func buildSelectionMenu(
        into menu: NSMenu,
        targetItems: [FileItem],
        currentDirectory: URL,
        hasPasteableFiles: Bool,
        isPinned: (URL) -> Bool,
        actions: FileBrowserActions,
        anchorView: NSView?
    ) {
        let targetURLs = targetItems.map(\.url)
        let singleItem = targetItems.count == 1 ? targetItems[0] : nil
        let targetDirectory = (singleItem?.isNavigableDirectory == true) ? singleItem!.url : currentDirectory

        menu.addItem(ClosureMenuItem(title: "Open") {
            actions.openItems(targetItems)
        })

        if let first = targetItems.first {
            menu.addItem(makeOpenWithMenuItem(sampleURL: first.url, targetURLs: targetURLs, actions: actions))
        }

        menu.addItem(ClosureMenuItem(title: "Quick Look") {
            actions.toggleQuickLook(targetURLs)
        })

        menu.addItem(.separator())

        menu.addItem(ClosureMenuItem(title: "Cut") {
            actions.cutSelection(targetItems)
        })
        menu.addItem(ClosureMenuItem(title: "Copy") {
            actions.copySelection(targetItems)
        })
        menu.addItem(ClosureMenuItem(title: "Paste", isEnabled: hasPasteableFiles) {
            actions.pasteHere(targetDirectory)
        })
        menu.addItem(ClosureMenuItem(title: "Rename", isEnabled: singleItem != nil) {
            if let item = singleItem {
                actions.triggerInlineRenameRequest(item.url)
            }
        })

        menu.addItem(.separator())

        addCopyAsPathMenuItems(
            into: menu,
            directTitle: "Copy as Path",
            submenuTitle: "Copy Path As…",
            urls: targetURLs,
            actions: actions
        )
        menu.addItem(makeNewFileMenuItem(destinationDirectory: currentDirectory, actions: actions))

        menu.addItem(.separator())

        menu.addItem(ClosureMenuItem(title: "Open in Terminal") {
            actions.openInTerminal(targetDirectory)
        })
        let editorTarget = singleItem?.url ?? currentDirectory
        menu.addItem(ClosureMenuItem(title: "Open in Editor") {
            actions.openInEditor(editorTarget)
        })
        menu.addItem(ClosureMenuItem(title: "Compress to ZIP") {
            actions.compressSelection(targetItems)
        })

        menu.addItem(.separator())

        menu.addItem(makeTagsMenuItem(targetItems: targetItems, actions: actions))

        if let folderItem = singleItem, folderItem.isNavigableDirectory {
            let pinned = isPinned(folderItem.url)
            let pinTitle = pinned ? "Unpin from Quick Access" : "Pin to Quick Access"
            menu.addItem(ClosureMenuItem(title: pinTitle) {
                actions.pinOrUnpin(folderItem)
            })
        }

        menu.addItem(ClosureMenuItem(title: "Share") {
            actions.shareItems(targetURLs, anchorView)
        })
        menu.addItem(ClosureMenuItem(title: "Get Info") {
            actions.showGetInfo(targetItems)
        })

        menu.addItem(.separator())

        menu.addItem(ClosureMenuItem(title: "Move to Trash") {
            actions.trashSelection(targetItems)
        })
    }

    private static func makeOpenWithMenuItem(
        sampleURL: URL,
        targetURLs: [URL],
        actions: FileBrowserActions
    ) -> NSMenuItem {
        let item = NSMenuItem(title: "Open With…", action: nil, keyEquivalent: "")
        let submenu = NSMenu(title: "Open With…")
        submenu.autoenablesItems = false

        let appURLs = NSWorkspace.shared.urlsForApplications(toOpen: sampleURL)
        if appURLs.isEmpty {
            submenu.addItem(ClosureMenuItem(title: "No Applications Found", isEnabled: false))
        } else {
            let defaultAppURL = NSWorkspace.shared.urlForApplication(toOpen: sampleURL)
            let sortedApps = appURLs.sorted { lhs, rhs in
                if lhs == defaultAppURL { return true }
                if rhs == defaultAppURL { return false }
                return lhs.lastPathComponent.localizedStandardCompare(rhs.lastPathComponent) == .orderedAscending
            }

            for appURL in sortedApps {
                let rawName = FileManager.default.displayName(atPath: appURL.path(percentEncoded: false))
                let appName = rawName.hasSuffix(".app") ? String(rawName.dropLast(4)) : rawName
                let label = appURL == defaultAppURL ? "\(appName) (Default)" : appName
                let appItem = ClosureMenuItem(title: label) {
                    actions.openWithApplication(targetURLs, appURL)
                }
                let icon = NSWorkspace.shared.icon(forFile: appURL.path(percentEncoded: false))
                icon.size = NSSize(width: 16, height: 16)
                appItem.image = icon
                submenu.addItem(appItem)
            }
        }

        item.submenu = submenu
        return item
    }

    private static func addCopyAsPathMenuItems(
        into menu: NSMenu,
        directTitle: String,
        submenuTitle: String,
        urls: [URL],
        actions: FileBrowserActions
    ) {
        menu.addItem(ClosureMenuItem(title: directTitle) {
            actions.copyAsPath(urls, .posix)
        })

        let submenuItem = NSMenuItem(title: submenuTitle, action: nil, keyEquivalent: "")
        let submenu = NSMenu(title: submenuTitle)
        submenu.autoenablesItems = false

        submenu.addItem(ClosureMenuItem(title: "POSIX Path") {
            actions.copyAsPath(urls, .posix)
        })
        submenu.addItem(ClosureMenuItem(title: "Quoted Path") {
            actions.copyAsPath(urls, .quoted)
        })
        submenu.addItem(ClosureMenuItem(title: "Shell-Escaped Path") {
            actions.copyAsPath(urls, .shellEscaped)
        })

        submenuItem.submenu = submenu
        menu.addItem(submenuItem)
    }

    private static func makeNewFileMenuItem(
        destinationDirectory: URL,
        actions: FileBrowserActions
    ) -> NSMenuItem {
        let item = NSMenuItem(title: "New File", action: nil, keyEquivalent: "")
        let submenu = NSMenu(title: "New File")
        submenu.autoenablesItems = false

        let entries: [(String, NewFileTemplate)] = [
            ("Text (.txt)", .text),
            ("Markdown (.md)", .markdown),
            ("JSON (.json)", .json),
            ("Blank File…", .blank)
        ]

        for (title, template) in entries {
            submenu.addItem(ClosureMenuItem(title: title) {
                actions.createNewFile(destinationDirectory, template)
            })
        }

        item.submenu = submenu
        return item
    }

    private static func makeTagsMenuItem(
        targetItems: [FileItem],
        actions: FileBrowserActions
    ) -> NSMenuItem {
        let item = NSMenuItem(title: "Tags", action: nil, keyEquivalent: "")
        let submenu = NSMenu(title: "Tags")
        submenu.autoenablesItems = false

        for tag in FinderTag.allCases {
            let matchCount = targetItems.filter { $0.tags.contains(tag) }.count
            let tagItem = ClosureMenuItem(title: tag.finderName) {
                actions.toggleTag(targetItems, tag)
            }
            tagItem.image = tag.dotImage(diameter: 10)
            if matchCount == targetItems.count {
                tagItem.state = .on
            } else if matchCount > 0 {
                tagItem.state = .mixed
            } else {
                tagItem.state = .off
            }
            submenu.addItem(tagItem)
        }

        item.submenu = submenu
        return item
    }
}
