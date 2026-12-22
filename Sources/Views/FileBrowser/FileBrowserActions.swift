import AppKit
import Foundation
import MacExplorerCore

@MainActor
struct FileBrowserActions {
    var openItems: ([FileItem]) -> Void = { _ in }
    var openWithApplication: ([URL], URL) -> Void = { urls, appURL in
        let config = NSWorkspace.OpenConfiguration()
        NSWorkspace.shared.open(urls, withApplicationAt: appURL, configuration: config)
    }
    var renameItem: (FileItem, String) -> Void = { _, _ in }
    var cutSelection: ([FileItem]) -> Void = { _ in }
    var copySelection: ([FileItem]) -> Void = { _ in }
    var pasteHere: (URL) -> Void = { _ in }
    var cancelCut: () -> Void = {}
    var trashSelection: ([FileItem]) -> Void = { _ in }
    var permanentlyDeleteSelection: ([FileItem]) -> Void = { _ in }
    var createNewFolder: (URL) -> Void = { _ in }
    var createNewFile: (URL, NewFileTemplate) -> Void = { _, _ in }
    var copyAsPath: ([URL], PathCopyStyle) -> Void = { _, _ in }
    var openInTerminal: (URL) -> Void = { _ in }
    var openInEditor: (URL) -> Void = { _ in }
    var compressSelection: ([FileItem]) -> Void = { _ in }
    var toggleTag: ([FileItem], FinderTag) -> Void = { _, _ in }
    var pinOrUnpin: (FileItem) -> Void = { _ in }
    var shareItems: ([URL], NSView?) -> Void = { urls, anchorView in
        guard !urls.isEmpty else { return }
        let picker = NSSharingServicePicker(items: urls)
        if let view = anchorView ?? NSApp.keyWindow?.contentView {
            let rect = NSRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
            picker.show(relativeTo: rect, of: view, preferredEdge: .minY)
        }
    }
    var showGetInfo: ([FileItem]) -> Void = { _ in }
    var toggleQuickLook: ([URL]) -> Void = { urls in
        QuickLookCoordinator.shared.toggle(urls: urls)
    }
    var goUp: () -> Void = {}
    var goBack: () -> Void = {}
    var goForward: () -> Void = {}
    var dropURLsOntoFolder: ([URL], URL, Bool) -> Void = { _, _, _ in }
    var triggerInlineRenameRequest: (URL) -> Void = { _ in }
    var deleteKeyMovesToTrash: Bool = true
    var shortcutStyle: ShortcutStyle = .macOS
}

extension FinderTag {
    var nsColor: NSColor {
        switch self {
        case .red: .systemRed
        case .orange: .systemOrange
        case .yellow: .systemYellow
        case .green: .systemGreen
        case .blue: .systemBlue
        case .purple: .systemPurple
        case .gray: .systemGray
        }
    }

    func dotImage(diameter: CGFloat = 10) -> NSImage {
        let size = NSSize(width: diameter, height: diameter)
        let image = NSImage(size: size, flipped: false) { rect in
            let insetRect = rect.insetBy(dx: 0.5, dy: 0.5)
            let path = NSBezierPath(ovalIn: insetRect)
            self.nsColor.setFill()
            path.fill()
            NSColor.labelColor.withAlphaComponent(0.18).setStroke()
            path.lineWidth = 0.5
            path.stroke()
            return true
        }
        image.isTemplate = false
        return image
    }
}

@MainActor
enum FileBrowserKeyHandler {
    static func handleKeyDown(
        _ event: NSEvent,
        selectedItems: [FileItem],
        currentDirectory: URL,
        actions: FileBrowserActions,
        onStartInlineRename: () -> Void,
        onSelectAll: () -> Void
    ) -> Bool {
        let rawFlags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let modifiers = rawFlags.subtracting([.numericPad, .function, .capsLock])

        switch event.keyCode {
        case 36, 76: // Return / Keypad Enter
            if modifiers.isEmpty {
                switch actions.shortcutStyle {
                case .windows:
                    if !selectedItems.isEmpty {
                        actions.openItems(selectedItems)
                        return true
                    }
                case .macOS:
                    if selectedItems.count == 1 {
                        onStartInlineRename()
                        return true
                    }
                }
            }

        case 120: // F2
            if modifiers.isEmpty, actions.shortcutStyle == .windows {
                if selectedItems.count == 1 {
                    onStartInlineRename()
                    return true
                }
            }

        case 49: // Space
            if modifiers.isEmpty {
                actions.toggleQuickLook(selectedItems.map(\.url))
                return true
            }

        case 51: // Backspace (Delete backward)
            if modifiers.isEmpty {
                if actions.shortcutStyle == .windows {
                    actions.goUp()
                    return true
                }
            } else if modifiers == .command {
                if !selectedItems.isEmpty {
                    actions.trashSelection(selectedItems)
                    return true
                }
            } else if modifiers == [.command, .option] {
                if !selectedItems.isEmpty {
                    actions.permanentlyDeleteSelection(selectedItems)
                    return true
                }
            }

        case 117: // Forward Delete
            if modifiers.isEmpty {
                if actions.deleteKeyMovesToTrash && !selectedItems.isEmpty {
                    actions.trashSelection(selectedItems)
                    return true
                }
            } else if modifiers == [.command, .option] {
                if !selectedItems.isEmpty {
                    actions.permanentlyDeleteSelection(selectedItems)
                    return true
                }
            }

        case 125: // Down Arrow
            if modifiers == .command, !selectedItems.isEmpty {
                actions.openItems(selectedItems)
                return true
            }

        case 126: // Up Arrow
            if modifiers == .command {
                actions.goUp()
                return true
            }

        case 123: // Left Arrow
            if modifiers == .option, actions.shortcutStyle == .windows {
                actions.goBack()
                return true
            }

        case 124: // Right Arrow
            if modifiers == .option, actions.shortcutStyle == .windows {
                actions.goForward()
                return true
            }

        case 53: // Escape
            if modifiers.isEmpty {
                actions.cancelCut()
                return true
            }

        default:
            break
        }

        if let chars = event.charactersIgnoringModifiers?.lowercased() {
            if modifiers == .command {
                switch chars {
                case "o":
                    if !selectedItems.isEmpty {
                        actions.openItems(selectedItems)
                        return true
                    }
                case "[":
                    actions.goBack()
                    return true
                case "]":
                    actions.goForward()
                    return true
                case "c":
                    if !selectedItems.isEmpty {
                        actions.copySelection(selectedItems)
                        return true
                    }
                case "x":
                    if !selectedItems.isEmpty {
                        actions.cutSelection(selectedItems)
                        return true
                    }
                case "v":
                    actions.pasteHere(currentDirectory)
                    return true
                case "a":
                    onSelectAll()
                    return true
                case "i":
                    if !selectedItems.isEmpty {
                        actions.showGetInfo(selectedItems)
                        return true
                    }
                default:
                    break
                }
            } else if modifiers == [.command, .shift] {
                switch chars {
                case "c":
                    let urls = selectedItems.isEmpty ? [currentDirectory] : selectedItems.map(\.url)
                    actions.copyAsPath(urls, .posix)
                    return true
                case "n":
                    actions.createNewFolder(currentDirectory)
                    return true
                default:
                    break
                }
            }
        }

        return false
    }
}

final class TagDotsView: NSView {
    private var tags: [FinderTag] = []
    private let dotSize: CGFloat = 8
    private let dotSpacing: CGFloat = 3

    override var intrinsicContentSize: NSSize {
        guard !tags.isEmpty else {
            return NSSize(width: 0, height: dotSize)
        }
        let count = CGFloat(tags.count)
        let width = count * dotSize + max(0, count - 1) * dotSpacing
        return NSSize(width: width, height: dotSize)
    }

    func configure(tags: [FinderTag]) {
        guard self.tags != tags else { return }
        self.tags = tags
        isHidden = tags.isEmpty
        invalidateIntrinsicContentSize()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard !tags.isEmpty else { return }
        let yOffset = (bounds.height - dotSize) / 2
        for (index, tag) in tags.enumerated() {
            let xOffset = CGFloat(index) * (dotSize + dotSpacing)
            let rect = NSRect(x: xOffset, y: yOffset, width: dotSize, height: dotSize).insetBy(dx: 0.5, dy: 0.5)
            let path = NSBezierPath(ovalIn: rect)
            tag.nsColor.setFill()
            path.fill()
            NSColor.labelColor.withAlphaComponent(0.18).setStroke()
            path.lineWidth = 0.5
            path.stroke()
        }
    }
}
