import Foundation
import MacExplorerCore
import SwiftUI

struct SidebarView: View {
    let sidebarStore: SidebarStore
    let currentURL: URL
    let activeTagFilter: FinderTag?
    let onNavigate: (URL) -> Void
    let onToggleTag: (FinderTag) -> Void
    let onRequestSandboxAccess: (URL) -> Void
    var hasAccess: ((URL) -> Bool)? = nil
    var accessManager: AccessManager? = nil
    var accessRevision: Int = 0

    @State private var iCloudDriveURL: URL? = nil

    var body: some View {
        List {
            // MARK: Quick Access (Pinned Favorites with drag-to-reorder)
            Section("Quick Access") {
                ForEach(sidebarStore.favorites) { favorite in
                    SidebarLinkRow(
                        title: favorite.name,
                        systemImage: favorite.systemImage,
                        isSelected: isCurrent(favorite.url),
                        isLocked: isLocked(favorite.url)
                    ) {
                        navigateOrRequestAccess(favorite.url)
                    }
                    .contextMenu {
                        Button("Open") {
                            navigateOrRequestAccess(favorite.url)
                        }
                        Divider()
                        Button("Unpin from Quick Access", role: .destructive) {
                            sidebarStore.unpin(favorite.url)
                        }
                    }
                }
                .onMove { source, destination in
                    sidebarStore.moveFavorite(fromOffsets: source, toOffset: destination)
                }
            }

            // MARK: Locations (iCloud Drive, Macintosh HD, Mounted /Volumes — no AirDrop)
            Section("Locations") {
                if let iCloudURL = iCloudDriveURL {
                    SidebarLinkRow(
                        title: "iCloud Drive",
                        systemImage: "icloud",
                        isSelected: isCurrent(iCloudURL),
                        isLocked: isLocked(iCloudURL)
                    ) {
                        navigateOrRequestAccess(iCloudURL)
                    }
                }

                ForEach(sidebarStore.locations) { location in
                    SidebarLinkRow(
                        title: location.name,
                        systemImage: location.systemImage,
                        isSelected: isCurrent(location.url),
                        isLocked: isLocked(location.url)
                    ) {
                        navigateOrRequestAccess(location.url)
                    }
                }
            }

            // MARK: Folder Tree (Windows "This PC"-style lazy tree)
            Section("Folders") {
                FolderTreeView(
                    sidebarStore: sidebarStore,
                    currentURL: currentURL,
                    onNavigate: onNavigate,
                    onRequestSandboxAccess: onRequestSandboxAccess,
                    hasAccess: hasAccess,
                    accessRevision: accessRevision
                )
                .listRowInsets(EdgeInsets(top: 2, leading: 2, bottom: 2, trailing: 2))
            }

            // MARK: Color Tags (v1: filters current directory only)
            Section("Tags") {
                ForEach(FinderTag.allCases) { tag in
                    let isActive = activeTagFilter == tag
                    Button {
                        onToggleTag(tag)
                    } label: {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(Color(nsColor: tag.nsColor))
                                .overlay(
                                    Circle()
                                        .strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.5)
                                )
                                .frame(width: 10, height: 10)

                            Text(tag.finderName)
                                .font(.system(size: 12.5, weight: isActive ? .semibold : .regular))
                                .foregroundStyle(.primary)

                            Spacer()

                            if isActive {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(isActive ? Color.accentColor.opacity(0.15) : Color.clear)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Filter current folder by \(tag.finderName) tag")
                }
            }
        }
        .listStyle(.sidebar)
        .onAppear {
            refreshICloudDriveURL()
        }
        .onChange(of: accessRevision) { _, _ in
            refreshICloudDriveURL()
        }
    }

    private func refreshICloudDriveURL() {
        let candidate = BuildFlavor.realUserHomeDirectoryURL
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
            .standardizedFileURL
        let scope = accessManager?.beginAccess(to: candidate)
        let exists = withExtendedLifetime(scope) {
            FileManager.default.fileExists(atPath: candidate.canonicalFilePath)
        }
        iCloudDriveURL = exists ? candidate : nil
    }

    private func isCurrent(_ url: URL) -> Bool {
        url.canonicalFilePath == currentURL.canonicalFilePath
    }

    private func isLocked(_ url: URL) -> Bool {
        _ = accessRevision
        if let hasAccess {
            return !hasAccess(url)
        }
        return false
    }

    private func navigateOrRequestAccess(_ url: URL) {
        if isLocked(url) {
            onRequestSandboxAccess(url)
        } else {
            onNavigate(url)
        }
    }
}

private struct SidebarLinkRow: View {
    let title: String
    let systemImage: String
    let isSelected: Bool
    let isLocked: Bool
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: systemImage)
                    .font(.system(size: 13))
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    .frame(width: 16)

                Text(title)
                    .font(.system(size: 12.5, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 4)

                if isLocked {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .help("Click to grant folder access")
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(
                        isSelected
                            ? Color.accentColor.opacity(0.16)
                            : (isHovering ? Color.primary.opacity(0.06) : Color.clear)
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovering = hovering
        }
    }
}
