import Foundation
import MacExplorerCore
import SwiftUI

struct TopNavigationBar: View {
    let currentURL: URL
    let canGoBack: Bool
    let canGoForward: Bool
    let canGoUp: Bool
    @Binding var isEditingAddressBar: Bool
    @Binding var isQuickFilterVisible: Bool
    let hasActiveQuickFilter: Bool

    let onGoBack: () -> Void
    let onGoForward: () -> Void
    let onGoUp: () -> Void
    let onNavigateDirectory: (URL) -> Void
    let onRequestSandboxAccess: (URL) -> Void
    let loadSubfolders: (URL) -> [URL]
    let autocompletePaths: (String) -> [URL]
    let submitAddressBarPath: (_ rawInput: String, _ revealInParent: Bool) -> ExplorerViewModel.AddressBarSubmitResult
    let isNavigableDirectory: (URL) -> Bool
    var hasAccess: ((URL) -> Bool)? = nil
    let onOpenInTerminal: () -> Void
    let onOpenInEditor: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            // Navigation controls: Back, Forward, Up
            HStack(spacing: 2) {
                TopBarIconButton(
                    systemImage: "chevron.left",
                    help: "Back (⌘[)",
                    isDisabled: !canGoBack,
                    action: onGoBack
                )

                TopBarIconButton(
                    systemImage: "chevron.right",
                    help: "Forward (⌘])",
                    isDisabled: !canGoForward,
                    action: onGoForward
                )

                TopBarIconButton(
                    systemImage: "arrow.up",
                    help: "Enclosing Folder (⌘↑)",
                    isDisabled: !canGoUp,
                    action: onGoUp
                )
            }

            // Wide Windows-style Address Bar
            AddressBarView(
                currentURL: currentURL,
                isEditing: $isEditingAddressBar,
                onNavigateDirectory: onNavigateDirectory,
                onRequestSandboxAccess: onRequestSandboxAccess,
                loadSubfolders: loadSubfolders,
                autocompletePaths: autocompletePaths,
                submitPath: submitAddressBarPath,
                isNavigableDirectory: isNavigableDirectory,
                hasAccess: hasAccess
            )
            .frame(maxWidth: .infinity)

            // Quick Launch (Terminal, Editor) + Quick Filter toggle
            HStack(spacing: 2) {
                TopBarIconButton(
                    systemImage: "terminal",
                    help: "Open Current Folder in Terminal",
                    action: onOpenInTerminal
                )

                TopBarIconButton(
                    systemImage: "chevron.left.forwardslash.chevron.right",
                    help: "Open Current Folder in Editor",
                    action: onOpenInEditor
                )

                Divider()
                    .frame(height: 16)
                    .padding(.horizontal, 4)

                TopBarIconButton(
                    systemImage: (isQuickFilterVisible || hasActiveQuickFilter)
                        ? "line.3.horizontal.decrease.circle.fill"
                        : "line.3.horizontal.decrease.circle",
                    help: "Filter Current Folder (⌘F)",
                    isActive: isQuickFilterVisible || hasActiveQuickFilter
                ) {
                    isQuickFilterVisible.toggle()
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

private struct TopBarIconButton: View {
    let systemImage: String
    let help: String
    var isDisabled: Bool = false
    var isActive: Bool = false
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(
                    isDisabled
                        ? Color.secondary.opacity(0.4)
                        : (isActive ? Color.accentColor : Color.primary.opacity(0.85))
                )
                .frame(width: 26, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(
                            isActive
                                ? Color.accentColor.opacity(0.14)
                                : (isHovering && !isDisabled ? Color.primary.opacity(0.08) : Color.clear)
                        )
                )
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .help(help)
        .onHover { hovering in
            isHovering = hovering
        }
    }
}
