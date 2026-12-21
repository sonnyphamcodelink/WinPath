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
            ExplorerCommands()
        }

        Settings {
            SettingsView(sharedState: sharedState)
        }
    }
}

private struct ExplorerCommands: Commands {
    @FocusedValue(\.explorerViewModel) private var viewModel

    var body: some Commands {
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

            Button("Get Info") {
                viewModel?.showGetInfoForSelection()
            }
            .keyboardShortcut("i", modifiers: .command)
            .disabled(viewModel?.hasSelection != true)

            Divider()

            Button("Move to Trash") {
                if isEditingTextField {
                    NSApp.sendAction(#selector(NSText.delete(_:)), to: nil, from: nil)
                } else {
                    viewModel?.trashSelectedItems()
                }
            }
            .keyboardShortcut(.delete, modifiers: .command)
            .disabled(viewModel?.hasSelection != true && !isEditingTextField)

            Button("Delete Permanently…") {
                viewModel?.requestPermanentDeleteSelectedItems()
            }
            .keyboardShortcut(.delete, modifiers: [.command, .option])
            .disabled(viewModel?.hasSelection != true)
        }

        // MARK: Edit Menu — Undo / Redo
        CommandGroup(replacing: .undoRedo) {
            Button(viewModel?.undoMenuTitle ?? "Undo") {
                if let textView = activeTextView, textView.undoManager?.canUndo == true {
                    textView.undoManager?.undo()
                } else {
                    viewModel?.undo()
                }
            }
            .keyboardShortcut("z", modifiers: .command)
            .disabled(viewModel?.canUndo != true && activeTextView?.undoManager?.canUndo != true)

            Button(viewModel?.redoMenuTitle ?? "Redo") {
                if let textView = activeTextView, textView.undoManager?.canRedo == true {
                    textView.undoManager?.redo()
                } else {
                    viewModel?.redo()
                }
            }
            .keyboardShortcut("z", modifiers: [.command, .shift])
            .disabled(viewModel?.canRedo != true && activeTextView?.undoManager?.canRedo != true)
        }

        // MARK: Edit Menu — Cut / Copy / Paste / Copy as Path / Select All / Quick Filter
        CommandGroup(replacing: .pasteboard) {
            Button("Cut") {
                if isEditingTextField {
                    NSApp.sendAction(#selector(NSText.cut(_:)), to: nil, from: nil)
                } else {
                    viewModel?.cutSelectedItems()
                }
            }
            .keyboardShortcut("x", modifiers: .command)
            .disabled(viewModel?.hasSelection != true && !isEditingTextField)

            Button("Copy") {
                if isEditingTextField {
                    NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil)
                } else {
                    viewModel?.copySelectedItems()
                }
            }
            .keyboardShortcut("c", modifiers: .command)
            .disabled(viewModel?.hasSelection != true && !isEditingTextField)

            Button("Copy as Path") {
                viewModel?.copySelectedOrCurrentAsPath(style: .posix)
            }
            .keyboardShortcut("c", modifiers: [.command, .shift])
            .disabled(viewModel == nil)

            Button("Paste") {
                if isEditingTextField {
                    NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil)
                } else {
                    viewModel?.pasteIntoCurrentDirectory()
                }
            }
            .keyboardShortcut("v", modifiers: .command)
            .disabled(viewModel?.hasPasteableFiles != true && !isEditingTextField)

            Divider()

            Button("Select All") {
                if isEditingTextField {
                    NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil)
                } else {
                    viewModel?.selectAll()
                }
            }
            .keyboardShortcut("a", modifiers: .command)
            .disabled(viewModel == nil && !isEditingTextField)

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

    @MainActor
    private var isEditingTextField: Bool {
        activeTextView != nil
    }
}
