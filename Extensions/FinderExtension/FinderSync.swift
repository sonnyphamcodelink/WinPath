import Cocoa
import FinderSync

final class FinderSync: FIFinderSync {
    override init() {
        super.init()
        FIFinderSyncController.default().directoryURLs = [
            URL(fileURLWithPath: "/", isDirectory: true)
        ]
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu {
        let menu = NSMenu(title: "")

        let item = NSMenuItem(
            title: "Show in WinPath",
            action: #selector(showInWinPath(_:)),
            keyEquivalent: ""
        )
        item.target = self
        item.image = NSImage(
            systemSymbolName: "folder.badge.gearshape",
            accessibilityDescription: "Show in WinPath"
        )
        menu.addItem(item)

        return menu
    }

    @objc private func showInWinPath(_ sender: AnyObject?) {
        let controller = FIFinderSyncController.default()
        let selected = controller.selectedItemURLs() ?? []
        let targetURLs: [URL]
        if !selected.isEmpty {
            targetURLs = selected
        } else if let targeted = controller.targetedURL() {
            targetURLs = [targeted]
        } else {
            return
        }

        var components = URLComponents()
        components.scheme = "winpath"
        components.host = "reveal"
        components.queryItems = targetURLs.map { url in
            URLQueryItem(name: "path", value: url.path(percentEncoded: false))
        }

        if let revealURL = components.url {
            NSWorkspace.shared.open(revealURL)
        }
    }
}
