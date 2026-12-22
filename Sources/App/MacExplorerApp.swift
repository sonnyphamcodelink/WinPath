import AppKit
import MacExplorerCore
import SwiftUI

@main
struct MacExplorerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var sharedState = SharedAppState()

    var body: some Scene {
        WindowGroup {
            MainWindowView(sharedState: sharedState)
        }
        .handlesExternalEvents(matching: [])
        .commands {
            ExplorerCommands(sharedState: sharedState)
        }

        Settings {
            SettingsView(sharedState: sharedState)
                .preferredColorScheme(sharedState.preferences.appearanceMode.preferredColorScheme)
        }
    }
}

private struct ExplorerCommands: Commands {
    let sharedState: SharedAppState
    @FocusedValue(\.explorerViewModel) private var viewModel

    var body: some Commands {
        let isTextActive = sharedState.isEditingText
        let isEditableTextActive = sharedState.isEditingEditableText
        let isTerminalActive = sharedState.isTerminalFocused

        // MARK: File Menu Additions
        CommandGroup(after: .newItem) {
            Button("New Folder") {
                viewModel?.createNewFolder()
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])
            .disabled(viewModel == nil)

            Menu("New File") {
                ForEach(NewFileTemplate.allCases) { template in
                    Button("New \(template.displayName)") {
                        viewModel?.createNewFile(template: template)
                    }
                }
            }
            .disabled(viewModel == nil)

            Divider()

            Button("Open") {
                viewModel?.openSelectedItems()
            }
            .keyboardShortcut("o", modifiers: .command)
            .disabled(viewModel?.hasSelection != true || isTerminalActive)

            Button("Rename") {
                viewModel?.triggerInlineRenameForSelection()
            }
            .disabled(viewModel?.selectedItems.count != 1 || isTerminalActive)

            Button("Get Info") {
                viewModel?.showGetInfoForSelection()
            }
            .keyboardShortcut("i", modifiers: .command)
            .disabled(viewModel?.hasSelection != true)

            Divider()

            Button("Move to Trash") {
                if let textView = activeTextView, textView.isEditable {
                    NSApp.sendAction(#selector(NSResponder.deleteToBeginningOfLine(_:)), to: nil, from: nil)
                } else if !isTerminalActive {
                    viewModel?.trashSelectedItems()
                }
            }
            .keyboardShortcut(.delete, modifiers: .command)
            .disabled((viewModel?.hasSelection != true || isTerminalActive) && !isEditableTextActive)

            Button("Delete Permanently…") {
                viewModel?.requestPermanentDeleteSelectedItems()
            }
            .keyboardShortcut(.delete, modifiers: [.command, .option])
            .disabled(viewModel?.hasSelection != true || isTerminalActive)
        }

        // MARK: Edit Menu — Undo / Redo
        CommandGroup(replacing: .undoRedo) {
            Button(isEditableTextActive ? "Undo" : (viewModel?.undoMenuTitle ?? "Undo")) {
                if let textView = activeTextView, textView.isEditable {
                    NSApp.sendAction(Selector(("undo:")), to: nil, from: nil)
                } else if !isTerminalActive {
                    viewModel?.undo()
                }
            }
            .keyboardShortcut("z", modifiers: .command)
            .disabled((viewModel?.canUndo != true || isTerminalActive) && !isEditableTextActive)

            Button(isEditableTextActive ? "Redo" : (viewModel?.redoMenuTitle ?? "Redo")) {
                if let textView = activeTextView, textView.isEditable {
                    NSApp.sendAction(Selector(("redo:")), to: nil, from: nil)
                } else if !isTerminalActive {
                    viewModel?.redo()
                }
            }
            .keyboardShortcut("z", modifiers: [.command, .shift])
            .disabled((viewModel?.canRedo != true || isTerminalActive) && !isEditableTextActive)
        }

        // MARK: Edit Menu — Cut / Copy / Paste / Copy as Path / Select All / Quick Filter
        CommandGroup(replacing: .pasteboard) {
            Button("Cut") {
                if let textView = activeTextView, textView.isEditable {
                    NSApp.sendAction(#selector(NSText.cut(_:)), to: nil, from: nil)
                } else if !isTerminalActive {
                    viewModel?.cutSelectedItems()
                }
            }
            .keyboardShortcut("x", modifiers: .command)
            .disabled((viewModel?.hasSelection != true || isTerminalActive) && !isEditableTextActive)

            Button("Copy") {
                if activeTextView != nil || isTerminalActive {
                    NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil)
                } else {
                    viewModel?.copySelectedItems()
                }
            }
            .keyboardShortcut("c", modifiers: .command)
            .disabled(viewModel?.hasSelection != true && !isTextActive && !isTerminalActive)

            Button("Copy as Path") {
                viewModel?.copySelectedOrCurrentAsPath(style: .posix)
            }
            .keyboardShortcut("c", modifiers: [.command, .shift])
            .disabled(viewModel == nil)

            Button("Paste") {
                if (activeTextView?.isEditable == true) || isTerminalActive {
                    NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil)
                } else {
                    viewModel?.pasteIntoCurrentDirectory()
                }
            }
            .keyboardShortcut("v", modifiers: .command)
            .disabled(viewModel?.hasPasteableFiles != true && !isEditableTextActive && !isTerminalActive)

            Divider()

            Button("Select All") {
                if activeTextView != nil || isTerminalActive {
                    NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil)
                } else {
                    viewModel?.selectAll()
                }
            }
            .keyboardShortcut("a", modifiers: .command)
            .disabled(viewModel == nil && !isTextActive && !isTerminalActive)

            Divider()

            Button("Filter Current Folder…") {
                viewModel?.showQuickFilter()
            }
            .keyboardShortcut("f", modifiers: .command)
            .disabled(viewModel == nil)
        }

        // MARK: View Menu
        CommandGroup(after: .toolbar) {
            Button("as List") {
                viewModel?.setViewMode(.list)
            }
            .keyboardShortcut("1", modifiers: .command)
            .disabled(viewModel == nil)

            Button("as Grid") {
                viewModel?.setViewMode(.grid)
            }
            .keyboardShortcut("2", modifiers: .command)
            .disabled(viewModel == nil)

            Divider()

            Button(viewModel?.paneState.showHiddenFiles == true ? "Hide Hidden Files" : "Show Hidden Files") {
                viewModel?.toggleHiddenFiles()
            }
            .keyboardShortcut(".", modifiers: [.command, .shift])
            .disabled(viewModel == nil)

            Button(viewModel?.isPreviewPaneVisible == true ? "Hide Preview Pane" : "Show Preview Pane") {
                viewModel?.togglePreviewPane()
            }
            .keyboardShortcut("p", modifiers: [.command, .shift])
            .disabled(viewModel == nil)

            #if DIRECT_BUILD
            Divider()

            Button(viewModel?.isTerminalVisible == true ? "Hide Terminal" : "Show Terminal") {
                viewModel?.toggleTerminal()
            }
            .keyboardShortcut("`", modifiers: .control)
            .disabled(viewModel == nil)
            #endif
        }

        // MARK: Go Menu
        CommandMenu("Go") {
            Button("Back") {
                viewModel?.goBack()
            }
            .keyboardShortcut("[", modifiers: .command)
            .disabled(viewModel?.paneState.canGoBack != true)

            Button("Forward") {
                viewModel?.goForward()
            }
            .keyboardShortcut("]", modifiers: .command)
            .disabled(viewModel?.paneState.canGoForward != true)

            Button("Enclosing Folder") {
                viewModel?.goUp()
            }
            .keyboardShortcut(.upArrow, modifiers: .command)
            .disabled(viewModel?.paneState.canGoUp != true)

            Divider()

            Button("Edit Address Bar") {
                viewModel?.beginEditingAddressBar()
            }
            .keyboardShortcut("l", modifiers: .command)
            .disabled(viewModel == nil)

            Button("Focus Address Bar") {
                viewModel?.beginEditingAddressBar()
            }
            .keyboardShortcut("d", modifiers: .option)
            .disabled(viewModel == nil)
        }
    }

    @MainActor
    private var activeTextView: NSTextView? {
        NSApp.keyWindow?.firstResponder as? NSTextView
    }
}
