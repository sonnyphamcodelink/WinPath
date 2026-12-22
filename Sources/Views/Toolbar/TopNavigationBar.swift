import Foundation
import MacExplorerCore
import SwiftUI

struct TopNavigationBar: View {
    let currentURL: URL
    var isShowingRecents: Bool = false
    let canGoBack: Bool
    let canGoForward: Bool
    let canGoUp: Bool
    @Binding var isEditingAddressBar: Bool
    @Binding var isQuickFilterVisible: Bool
    let hasActiveQuickFilter: Bool
    var isTerminalVisible: Bool = false
    var shortcutStyle: ShortcutStyle = .macOS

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

    @Environment(\.appTheme) private var appTheme

    var body: some View {
        HStack(spacing: 8) {
            // Navigation controls: Back, Forward, Up
            HStack(spacing: 2) {
                TopBarIconButton(
                    systemImage: appTheme.toolbarSymbol(for: .back),
                    help: shortcutStyle == .windows ? "Back (⌥← or ⌘[)" : "Back (⌘[)",
                    isDisabled: !canGoBack,
                    action: onGoBack
                )

                TopBarIconButton(
                    systemImage: appTheme.toolbarSymbol(for: .forward),
                    help: shortcutStyle == .windows ? "Forward (⌥→ or ⌘])" : "Forward (⌘])",
                    isDisabled: !canGoForward,
                    action: onGoForward
                )

                TopBarIconButton(
                    systemImage: appTheme.toolbarSymbol(for: .up),
                    help: shortcutStyle == .windows ? "Enclosing Folder (⌫ or ⌘↑)" : "Enclosing Folder (⌘↑)",
                    isDisabled: !canGoUp,
                    action: onGoUp
                )
            }

            // Wide Windows-style Address Bar
            AddressBarView(
                currentURL: currentURL,
                isShowingRecents: isShowingRecents,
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

            // Terminal + Quick Filter toggle
            HStack(spacing: 2) {
                TopBarIconButton(
                    systemImage: appTheme.toolbarSymbol(for: .terminal),
                    help: BuildFlavor.isAppStore
                        ? "Open Current Folder in Terminal"
                        : "Toggle Integrated Terminal (⌃`)",
                    isActive: isTerminalVisible,
                    action: onOpenInTerminal
                )

                Divider()
                    .frame(height: 16)
                    .padding(.horizontal, 4)

                TopBarIconButton(
                    systemImage: (isQuickFilterVisible || hasActiveQuickFilter)
                        ? appTheme.toolbarSymbol(for: .filterActive)
                        : appTheme.toolbarSymbol(for: .filter),
                    help: "Filter Current Folder (⌘F)",
                    isActive: isQuickFilterVisible || hasActiveQuickFilter
                ) {
                    isQuickFilterVisible.toggle()
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(appTheme.topBarBackground)
    }
}

private struct TopBarIconButton: View {
    let systemImage: String
    let help: String
    var isDisabled: Bool = false
    var isActive: Bool = false
    let action: () -> Void

    @Environment(\.appTheme) private var appTheme
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(
                    isDisabled
                        ? Color.secondary.opacity(0.4)
                        : (isActive ? appTheme.accentColor : Color.primary.opacity(0.85))
                )
                .frame(width: 26, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: appTheme.controlCornerRadius, style: .continuous)
                        .fill(
                            isActive
                                ? appTheme.selectionFill
                                : (isHovering && !isDisabled ? appTheme.hoverFill : Color.clear)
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
