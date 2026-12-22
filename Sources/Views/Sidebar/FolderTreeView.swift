import Foundation
import MacExplorerCore
import SwiftUI

struct FolderTreeView: View {
    let sidebarStore: SidebarStore
    let currentURL: URL
    let onNavigate: (URL) -> Void
    let onRequestSandboxAccess: (URL) -> Void
    var hasAccess: ((URL) -> Bool)? = nil
    var accessRevision: Int = 0
    var iconSize: CGFloat = CGFloat(AppPreferences.defaultSidebarIconSize)

    private var roots: [FolderTreeNode] {
        var combined = sidebarStore.treeRoots
        let existingPaths = Set(combined.map { $0.url.canonicalFilePath })

        for location in sidebarStore.locations {
            let standardized = location.url.standardizedFileURL
            if !existingPaths.contains(standardized.canonicalFilePath) {
                let locked = hasAccess.map { !$0(standardized) } ?? false
                combined.append(
                    FolderTreeNode(
                        url: standardized,
                        name: location.name,
                        isLocked: locked,
                        children: nil
                    )
                )
            }
        }
        return combined
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(roots) { root in
                FolderTreeRow(
                    node: root,
                    depth: 0,
                    sidebarStore: sidebarStore,
                    currentURL: currentURL,
                    onNavigate: onNavigate,
                    onRequestSandboxAccess: onRequestSandboxAccess,
                    hasAccess: hasAccess,
                    accessRevision: accessRevision,
                    iconSize: iconSize
                )
            }
        }
    }
}

private struct FolderTreeRow: View {
    let node: FolderTreeNode
    let depth: Int
    let sidebarStore: SidebarStore
    let currentURL: URL
    let onNavigate: (URL) -> Void
    let onRequestSandboxAccess: (URL) -> Void
    let hasAccess: ((URL) -> Bool)?
    let accessRevision: Int
    let iconSize: CGFloat

    @Environment(\.appTheme) private var appTheme
    @State private var isExpanded: Bool = false
    @State private var loadedChildren: [FolderTreeNode]? = nil
    @State private var permissionDeniedAtRevision: Int? = nil
    @State private var isHovering: Bool = false

    private var isSelected: Bool {
        node.url.canonicalFilePath == currentURL.canonicalFilePath
    }

    private var effectiveLocked: Bool {
        if let hasAccess {
            if !hasAccess(node.url) {
                return true
            }
            return permissionDeniedAtRevision == accessRevision
        }
        return node.isLocked || permissionDeniedAtRevision == accessRevision
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                // Disclosure chevron
                Button {
                    toggleExpanded()
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        .frame(width: 14, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .opacity(hasNoChildren ? 0.25 : 1.0)

                // Folder icon + name + optional lock indicator
                Button {
                    if effectiveLocked {
                        onRequestSandboxAccess(node.url)
                    } else {
                        onNavigate(node.url)
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: appTheme.sidebarSymbol(for: iconName))
                            .font(.system(size: max(11, iconSize - 1)))
                            .foregroundStyle(appTheme.sidebarIconColor(for: iconName, isSelected: isSelected))
                            .frame(width: max(15, iconSize + 4), height: max(15, iconSize + 1))

                        Text(node.name)
                            .font(.system(size: 12.5, weight: isSelected ? .medium : .regular))
                            .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.9))
                            .lineLimit(1)
                            .truncationMode(.tail)

                        Spacer(minLength: 4)

                        if effectiveLocked {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 9.5))
                                .foregroundStyle(.secondary)
                                .help("Click to grant folder access")
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.leading, CGFloat(depth) * 14)
            .padding(.trailing, 6)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: appTheme.controlCornerRadius, style: .continuous)
                    .fill(
                        isSelected
                            ? appTheme.selectionFill
                            : (isHovering ? appTheme.hoverFill : Color.clear)
                    )
            )
            .onHover { hovering in
                isHovering = hovering
            }

            if isExpanded, let children = loadedChildren, !children.isEmpty {
                ForEach(children) { child in
                    FolderTreeRow(
                        node: child,
                        depth: depth + 1,
                        sidebarStore: sidebarStore,
                        currentURL: currentURL,
                        onNavigate: onNavigate,
                        onRequestSandboxAccess: onRequestSandboxAccess,
                        hasAccess: hasAccess,
                        accessRevision: accessRevision,
                        iconSize: iconSize
                    )
                }
            }
        }
        .onChange(of: accessRevision) { _, _ in
            permissionDeniedAtRevision = nil
            if isExpanded {
                let result = sidebarStore.loadChildren(of: node.url)
                if result.isLocked {
                    permissionDeniedAtRevision = accessRevision
                    loadedChildren = nil
                    isExpanded = false
                } else {
                    loadedChildren = result.children
                }
            }
        }
    }

    private var hasNoChildren: Bool {
        if let loadedChildren {
            return loadedChildren.isEmpty
        }
        return false
    }

    private var iconName: String {
        let path = node.url.canonicalFilePath
        let homePath = BuildFlavor.realUserHomeDirectoryURL.canonicalFilePath
        if path == homePath {
            return "house"
        } else if path == "/" {
            return "internaldrive"
        } else if path.hasPrefix("/Volumes/") && depth == 0 {
            return "externaldrive"
        } else {
            return isExpanded ? "folder.fill" : "folder"
        }
    }

    private func toggleExpanded() {
        if isExpanded {
            isExpanded = false
            return
        }

        // Lazy load children without ever prompting for sandbox access on expand
        if loadedChildren == nil {
            let result = sidebarStore.loadChildren(of: node.url)
            if result.isLocked {
                permissionDeniedAtRevision = accessRevision
                // Do not cache empty children when locked so expanding retries after access is granted
                loadedChildren = nil
                isExpanded = false
                return
            }
            permissionDeniedAtRevision = nil
            loadedChildren = result.children
        }
        isExpanded = true
    }
}
