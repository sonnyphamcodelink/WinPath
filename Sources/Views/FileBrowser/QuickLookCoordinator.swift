import AppKit
import Foundation
import Quartz

@MainActor
final class QuickLookCoordinator: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    static let shared = QuickLookCoordinator()

    private var previewURLs: [URL] = []

    override init() {
        super.init()
    }

    func toggle(urls: [URL]) {
        guard let panel = QLPreviewPanel.shared() else { return }

        if QLPreviewPanel.sharedPreviewPanelExists() && panel.isVisible {
            panel.orderOut(nil)
            return
        }

        guard !urls.isEmpty else { return }
        previewURLs = urls
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
        panel.makeKeyAndOrderFront(nil)
    }

    func updateSelection(urls: [URL]) {
        previewURLs = urls
        guard QLPreviewPanel.sharedPreviewPanelExists(),
              let panel = QLPreviewPanel.shared(),
              panel.isVisible else {
            return
        }

        if urls.isEmpty {
            panel.orderOut(nil)
        } else {
            panel.dataSource = self
            panel.delegate = self
            panel.reloadData()
        }
    }

    func attach(to panel: QLPreviewPanel) {
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
    }

    func detach(from panel: QLPreviewPanel) {
        if panel.dataSource as AnyObject? === self {
            panel.dataSource = nil
        }
        if panel.delegate as AnyObject? === self {
            panel.delegate = nil
        }
    }

    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated {
            previewURLs.count
        }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        let url: URL? = MainActor.assumeIsolated {
            guard index >= 0, index < previewURLs.count else {
                return nil
            }
            return previewURLs[index]
        }
        return url.map { $0 as NSURL }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        guard let event, event.type == .keyDown else {
            return false
        }

        let keyCode = event.keyCode
        let modifiers = event.modifierFlags
            .intersection(.deviceIndependentFlagsMask)
            .subtracting([.numericPad, .function, .capsLock])

        // Space or Escape closes the Quick Look panel
        if (keyCode == 49 || keyCode == 53) && modifiers.isEmpty {
            let panelBox = UncheckedBox(value: panel)
            MainActor.assumeIsolated {
                panelBox.value?.orderOut(nil)
            }
            return true
        }

        // Forward arrow key navigation to the main window's active file view
        if keyCode == 123 || keyCode == 124 || keyCode == 125 || keyCode == 126 {
            let panelBox = UncheckedBox(value: panel)
            let eventBox = UncheckedBox(value: event)
            return MainActor.assumeIsolated {
                let targetWindow = NSApp.mainWindow
                    ?? NSApp.windows.first(where: { $0 !== panelBox.value && $0.isVisible })
                guard let responder = targetWindow?.firstResponder else {
                    return false
                }
                responder.keyDown(with: eventBox.value)
                return true
            }
        }

        return false
    }
}

private struct UncheckedBox<T>: @unchecked Sendable {
    let value: T
}
