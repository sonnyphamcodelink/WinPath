import AppKit
import Foundation
import MacExplorerCore
import Observation
import SwiftUI
import UniformTypeIdentifiers

private enum FavoritesDragPayload {
    static let prefix = "winpath-favorite:"

    static func encode(_ id: UUID) -> NSString {
        "\(prefix)\(id.uuidString)" as NSString
    }

    static func decode(_ string: String) -> UUID? {
        guard string.hasPrefix(prefix) else { return nil }
        let rawID = String(string.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        return UUID(uuidString: rawID)
    }
}

@MainActor
@Observable
private final class FavoritesDragState {
    var draggedFavoriteID: UUID? = nil
    var insertionIndex: Int? = nil
    var targetedFolderID: UUID? = nil
    var isHeaderTargeted: Bool = false
    var activeDropTargetKey: String? = nil

    func reset() {
        draggedFavoriteID = nil
        insertionIndex = nil
        targetedFolderID = nil
        isHeaderTargeted = false
        activeDropTargetKey = nil
    }

    func clearTargetIfActive(_ key: String) {
        guard activeDropTargetKey == key else { return }
        insertionIndex = nil
        targetedFolderID = nil
        isHeaderTargeted = false
        activeDropTargetKey = nil
    }
}

struct SidebarView: View {
    let sidebarStore: SidebarStore
    let currentURL: URL
    let isShowingRecents: Bool
    let activeTagFilter: FinderTag?
    let onSelectRecents: () -> Void
    let onNavigate: (URL) -> Void
    let onToggleTag: (FinderTag) -> Void
    let onRequestSandboxAccess: (URL) -> Void
    var onDropURLsOntoFolder: (([URL], URL, Bool) -> Void)? = nil
    var isNavigableDirectory: ((URL) -> Bool)? = nil
    var hasAccess: ((URL) -> Bool)? = nil
    var accessManager: AccessManager? = nil
    var accessRevision: Int = 0
    var iconSize: Double = AppPreferences.defaultSidebarIconSize

    @Environment(\.appTheme) private var appTheme
    @State private var iCloudDriveURL: URL? = nil
    @State private var dragState = FavoritesDragState()
    @State private var isFavoritesExpanded = true
    @State private var isLocationsExpanded = true
    @State private var isFoldersExpanded = true
    @State private var isTagsExpanded = true

    private var clampedIconSize: CGFloat {
        CGFloat(AppPreferences.clampSidebarIconSize(iconSize))
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 14) {
                // MARK: Top Smart Item — Recents (Finder-style)
                VStack(alignment: .leading, spacing: 2) {
                    SidebarLinkRow(
                        title: "Recents",
                        systemImage: "clock",
                        iconSize: clampedIconSize,
                        isSelected: isShowingRecents,
                        isLocked: false,
                        accentIconAlways: true
                    ) {
                        onSelectRecents()
                    }
                }

                // MARK: Favorites (Drag to reorder, drop folders to pin, drop files to move/copy)
                VStack(alignment: .leading, spacing: 2) {
                    SidebarSectionHeader(
                        title: "Favorites",
                        isExpanded: $isFavoritesExpanded,
                        badgeText: dragState.isHeaderTargeted ? "Drop to Add" : nil
                    )
                    .onDrop(
                        of: [.plainText, .fileURL],
                        delegate: FavoritesPinZoneDropDelegate(
                            targetKey: "header",
                            insertionOffset: nil,
                            sidebarStore: sidebarStore,
                            dragState: dragState,
                            isNavigableDirectory: checkIsNavigableDirectory,
                            accessManager: accessManager
                        )
                    )

                    if isFavoritesExpanded {
                        if sidebarStore.favorites.isEmpty {
                            Text("Drop folders here to add to Favorites")
                                .font(.system(size: 11.5))
                                .foregroundStyle(dragState.isHeaderTargeted ? appTheme.accentColor : .secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: appTheme.controlCornerRadius, style: .continuous)
                                        .strokeBorder(
                                            dragState.isHeaderTargeted ? appTheme.accentColor : Color.secondary.opacity(0.3),
                                            style: StrokeStyle(lineWidth: 1, dash: [4, 3])
                                        )
                                )
                                .onDrop(
                                    of: [.plainText, .fileURL],
                                    delegate: FavoritesPinZoneDropDelegate(
                                        targetKey: "empty-zone",
                                        insertionOffset: 0,
                                        sidebarStore: sidebarStore,
                                        dragState: dragState,
                                        isNavigableDirectory: checkIsNavigableDirectory,
                                        accessManager: accessManager
                                    )
                                )
                        } else {
                            ForEach(Array(sidebarStore.favorites.enumerated()), id: \.element.id) { index, favorite in
                                let isLast = index == sidebarStore.favorites.count - 1
                                let showTopLine = dragState.insertionIndex == index
                                let showBottomLine = isLast && dragState.insertionIndex == sidebarStore.favorites.count

                                FavoriteRow(
                                    favorite: favorite,
                                    index: index,
                                    iconSize: clampedIconSize,
                                    isSelected: !isShowingRecents && isCurrent(favorite.url),
                                    isLocked: isLocked(favorite.url),
                                    isDragged: dragState.draggedFavoriteID == favorite.id,
                                    isFolderDropTarget: dragState.targetedFolderID == favorite.id,
                                    showTopInsertionLine: showTopLine,
                                    showBottomInsertionLine: showBottomLine,
                                    sidebarStore: sidebarStore,
                                    dragState: dragState,
                                    isNavigableDirectory: checkIsNavigableDirectory,
                                    accessManager: accessManager,
                                    onNavigate: {
                                        navigateOrRequestAccess(favorite.url)
                                    },
                                    onDropURLsOntoFolder: onDropURLsOntoFolder
                                )
                                .contextMenu {
                                    Button("Open") {
                                        navigateOrRequestAccess(favorite.url)
                                    }
                                    Divider()
                                    Button("Remove from Favorites", role: .destructive) {
                                        sidebarStore.unpin(favorite.url)
                                    }
                                }
                            }
                        }
                    }
                }

                // MARK: Locations
                VStack(alignment: .leading, spacing: 2) {
                    SidebarSectionHeader(title: "Locations", isExpanded: $isLocationsExpanded)

                    if isLocationsExpanded {
                        if let iCloudURL = iCloudDriveURL {
                            SidebarLinkRow(
                                title: "iCloud Drive",
                                systemImage: "icloud",
                                iconSize: clampedIconSize,
                                isSelected: !isShowingRecents && isCurrent(iCloudURL),
                                isLocked: isLocked(iCloudURL)
                            ) {
                                navigateOrRequestAccess(iCloudURL)
                            }
                        }

                        ForEach(sidebarStore.locations) { location in
                            SidebarLinkRow(
                                title: location.name,
                                systemImage: location.systemImage,
                                iconSize: clampedIconSize,
                                isSelected: !isShowingRecents && isCurrent(location.url),
                                isLocked: isLocked(location.url)
                            ) {
                                navigateOrRequestAccess(location.url)
                            }
                        }
                    }
                }

                // MARK: Folder Tree
                VStack(alignment: .leading, spacing: 2) {
                    SidebarSectionHeader(title: "Folders", isExpanded: $isFoldersExpanded)

                    if isFoldersExpanded {
                        FolderTreeView(
                            sidebarStore: sidebarStore,
                            currentURL: currentURL,
                            onNavigate: onNavigate,
                            onRequestSandboxAccess: onRequestSandboxAccess,
                            hasAccess: hasAccess,
                            accessRevision: accessRevision,
                            iconSize: clampedIconSize
                        )
                    }
                }

                // MARK: Color Tags
                VStack(alignment: .leading, spacing: 2) {
                    SidebarSectionHeader(title: "Tags", isExpanded: $isTagsExpanded)

                    if isTagsExpanded {
                        let tagDotSize = max(10, clampedIconSize * 0.76)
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
                                        .frame(width: tagDotSize, height: tagDotSize)

                                    Text(tag.finderName)
                                        .font(.system(size: 12.5, weight: isActive ? .semibold : .regular))
                                        .foregroundStyle(.primary)

                                    Spacer()

                                    if isActive {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(appTheme.accentColor)
                                    }
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(
                                    RoundedRectangle(cornerRadius: appTheme.controlCornerRadius, style: .continuous)
                                        .fill(isActive ? appTheme.selectionFill : Color.clear)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("Filter current view by \(tag.finderName) tag")
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
        }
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

    private func checkIsNavigableDirectory(_ url: URL) -> Bool {
        if let isNavigableDirectory {
            return isNavigableDirectory(url)
        }
        let values = try? url.standardizedFileURL.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        return (values?.isDirectory ?? false) && !(values?.isPackage ?? false)
    }
}

// MARK: - Sidebar Section Header

private struct SidebarSectionHeader: View {
    let title: String
    @Binding var isExpanded: Bool
    var badgeText: String? = nil

    @Environment(\.appTheme) private var appTheme
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)

            if let badgeText {
                Text(badgeText)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(appTheme.accentColor)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(
                        Capsule()
                            .fill(appTheme.accentColor.opacity(0.16))
                    )
            }

            Spacer()

            if isHovering || !isExpanded {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.14)) {
                isExpanded.toggle()
            }
        }
        .onHover { hovering in
            isHovering = hovering
        }
    }
}

// MARK: - Favorite Row (100% native drag-to-reorder + drop folder to pin + drop file to move/copy)

private struct FavoriteRow: View {
    let favorite: FavoriteItem
    let index: Int
    let iconSize: CGFloat
    let isSelected: Bool
    let isLocked: Bool
    let isDragged: Bool
    let isFolderDropTarget: Bool
    let showTopInsertionLine: Bool
    let showBottomInsertionLine: Bool
    let sidebarStore: SidebarStore
    let dragState: FavoritesDragState
    let isNavigableDirectory: (URL) -> Bool
    let accessManager: AccessManager?
    let onNavigate: () -> Void
    let onDropURLsOntoFolder: (([URL], URL, Bool) -> Void)?

    @Environment(\.appTheme) private var appTheme
    @State private var isHovering = false
    @State private var rowHeight: CGFloat = 26

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: appTheme.sidebarSymbol(for: favorite.systemImage))
                .font(.system(size: iconSize))
                .foregroundStyle(
                    isFolderDropTarget
                        ? appTheme.accentColor
                        : appTheme.sidebarIconColor(for: favorite.systemImage, isSelected: isSelected)
                )
                .frame(width: max(18, iconSize + 5), height: max(18, iconSize + 2))

            Text(favorite.name)
                .font(.system(size: 13, weight: (isSelected || isFolderDropTarget) ? .medium : .regular))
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
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: appTheme.controlCornerRadius, style: .continuous)
                .fill(backgroundFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: appTheme.controlCornerRadius, style: .continuous)
                .strokeBorder(
                    isFolderDropTarget ? appTheme.accentColor : Color.clear,
                    lineWidth: 1.5
                )
        )
        .overlay(alignment: .top) {
            if showTopInsertionLine {
                FavoritesInsertionIndicator()
                    .offset(y: -1)
            }
        }
        .overlay(alignment: .bottom) {
            if showBottomInsertionLine {
                FavoritesInsertionIndicator()
                    .offset(y: 1)
            }
        }
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear {
                        rowHeight = max(geo.size.height, 20)
                    }
                    .onChange(of: geo.size.height) { _, newHeight in
                        rowHeight = max(newHeight, 20)
                    }
            }
        )
        .contentShape(Rectangle())
        .opacity(isDragged ? 0.45 : 1.0)
        .onHover { hovering in
            isHovering = hovering
        }
        .onTapGesture {
            onNavigate()
        }
        .accessibilityAddTraits(.isButton)
        .onDrag {
            dragState.draggedFavoriteID = favorite.id
            return NSItemProvider(object: FavoritesDragPayload.encode(favorite.id))
        }
        .onDrop(
            of: [.plainText, .fileURL],
            delegate: FavoriteRowDropDelegate(
                favorite: favorite,
                index: index,
                rowHeight: rowHeight,
                sidebarStore: sidebarStore,
                dragState: dragState,
                isNavigableDirectory: isNavigableDirectory,
                accessManager: accessManager,
                onDropURLsOntoFolder: onDropURLsOntoFolder
            )
        )
    }

    private var backgroundFill: Color {
        if isFolderDropTarget {
            return appTheme.accentColor.opacity(0.22)
        }
        if isSelected {
            return appTheme.selectionFill
        }
        if isHovering {
            return appTheme.hoverFill
        }
        return Color.clear
    }
}

private struct FavoritesInsertionIndicator: View {
    @Environment(\.appTheme) private var appTheme

    var body: some View {
        HStack(spacing: 0) {
            Circle()
                .fill(appTheme.accentColor)
                .frame(width: 6, height: 6)
            Rectangle()
                .fill(appTheme.accentColor)
                .frame(height: 2)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Favorites Drop Delegates

@MainActor
private struct FavoriteRowDropDelegate: DropDelegate {
    let favorite: FavoriteItem
    let index: Int
    let rowHeight: CGFloat
    let sidebarStore: SidebarStore
    let dragState: FavoritesDragState
    let isNavigableDirectory: (URL) -> Bool
    let accessManager: AccessManager?
    let onDropURLsOntoFolder: (([URL], URL, Bool) -> Void)?

    private var targetKey: String { "row-\(favorite.id.uuidString)" }

    func validateDrop(info: DropInfo) -> Bool {
        if FavoritesDropHelpers.isFavoriteReorderDrag(info: info, dragState: dragState) {
            return true
        }
        return info.hasItemsConforming(to: [.fileURL])
    }

    func dropEntered(info: DropInfo) {
        _ = dropUpdated(info: info)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        dragState.activeDropTargetKey = targetKey

        // 1. Internal Favorites reorder drag
        if FavoritesDropHelpers.isFavoriteReorderDrag(info: info, dragState: dragState) {
            dragState.targetedFolderID = nil
            dragState.isHeaderTargeted = false
            dragState.insertionIndex = info.location.y < (rowHeight * 0.5) ? index : (index + 1)
            return DropProposal(operation: .move)
        }

        // 2. External file/folder drag from FileListView, FileGridView, or Finder
        guard info.hasItemsConforming(to: [.fileURL]) else {
            dragState.clearTargetIfActive(targetKey)
            return DropProposal(operation: .forbidden)
        }

        let draggedURLs = FavoritesDropHelpers.peekDraggedFileURLs()
        let canPin = !draggedURLs.isEmpty && draggedURLs.allSatisfy { isNavigableDirectory($0) }

        if canPin && info.location.y < (rowHeight * 0.28) {
            dragState.targetedFolderID = nil
            dragState.isHeaderTargeted = false
            dragState.insertionIndex = index
            return DropProposal(operation: .copy)
        }

        if canPin && info.location.y > (rowHeight * 0.72) {
            dragState.targetedFolderID = nil
            dragState.isHeaderTargeted = false
            dragState.insertionIndex = index + 1
            return DropProposal(operation: .copy)
        }

        guard onDropURLsOntoFolder != nil else {
            dragState.clearTargetIfActive(targetKey)
            return DropProposal(operation: .forbidden)
        }

        let isCopy = NSEvent.modifierFlags.contains(.option)
        let destPath = favorite.url.canonicalFilePath
        if !draggedURLs.isEmpty {
            if draggedURLs.contains(where: { $0.canonicalFilePath == destPath }) {
                dragState.clearTargetIfActive(targetKey)
                return DropProposal(operation: .forbidden)
            }
            if !isCopy && draggedURLs.allSatisfy({ $0.deletingLastPathComponent().canonicalFilePath == destPath }) {
                dragState.clearTargetIfActive(targetKey)
                return DropProposal(operation: .forbidden)
            }
        }

        dragState.insertionIndex = nil
        dragState.isHeaderTargeted = false
        dragState.targetedFolderID = favorite.id
        return DropProposal(operation: isCopy ? .copy : .move)
    }

    func dropExited(info: DropInfo) {
        dragState.clearTargetIfActive(targetKey)
    }

    func performDrop(info: DropInfo) -> Bool {
        let dropY = info.location.y
        let isCopy = NSEvent.modifierFlags.contains(.option)

        // 1. Internal Favorites reorder
        if FavoritesDropHelpers.isFavoriteReorderDrag(info: info, dragState: dragState) {
            let targetOffset = dropY < (rowHeight * 0.5) ? index : (index + 1)
            let knownID = FavoritesDropHelpers.peekDraggedFavoriteID() ?? dragState.draggedFavoriteID
            dragState.reset()

            if let knownID {
                withAnimation(.easeInOut(duration: 0.15)) {
                    sidebarStore.moveFavorite(id: knownID, toOffset: targetOffset)
                }
                return true
            }

            let store = sidebarStore
            FavoritesDropHelpers.loadFavoriteID(from: info) { favoriteID in
                guard let favoriteID else { return }
                withAnimation(.easeInOut(duration: 0.15)) {
                    store.moveFavorite(id: favoriteID, toOffset: targetOffset)
                }
            }
            return true
        }

        // 2. External file/folder drop
        guard info.hasItemsConforming(to: [.fileURL]) else {
            dragState.reset()
            return false
        }

        let isTopEdge = dropY < (rowHeight * 0.28)
        let isBottomEdge = dropY > (rowHeight * 0.72)
        let destinationURL = favorite.url
        let baseIndex = isTopEdge ? index : (index + 1)
        let store = sidebarStore
        let checkDir = isNavigableDirectory
        let manager = accessManager
        let dropHandler = onDropURLsOntoFolder

        dragState.reset()

        FavoritesDropHelpers.loadDroppedFileURLs(from: info) { urls in
            guard !urls.isEmpty else { return }
            let allFolders = urls.allSatisfy { checkDir($0) }

            if allFolders && (isTopEdge || isBottomEdge) {
                FavoritesDropHelpers.pinFolders(
                    urls,
                    at: baseIndex,
                    in: store,
                    accessManager: manager
                )
            } else if let dropHandler {
                let destPath = destinationURL.canonicalFilePath
                let validURLs = urls.filter { url in
                    if url.canonicalFilePath == destPath { return false }
                    if !isCopy && url.deletingLastPathComponent().canonicalFilePath == destPath { return false }
                    return true
                }
                guard !validURLs.isEmpty else { return }
                dropHandler(validURLs, destinationURL, isCopy)
            }
        }
        return true
    }
}

@MainActor
private struct FavoritesPinZoneDropDelegate: DropDelegate {
    let targetKey: String
    let insertionOffset: Int?
    let sidebarStore: SidebarStore
    let dragState: FavoritesDragState
    let isNavigableDirectory: (URL) -> Bool
    let accessManager: AccessManager?

    func validateDrop(info: DropInfo) -> Bool {
        if FavoritesDropHelpers.isFavoriteReorderDrag(info: info, dragState: dragState) {
            return true
        }
        return info.hasItemsConforming(to: [.fileURL])
    }

    func dropEntered(info: DropInfo) {
        _ = dropUpdated(info: info)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        dragState.activeDropTargetKey = targetKey

        if FavoritesDropHelpers.isFavoriteReorderDrag(info: info, dragState: dragState) {
            dragState.targetedFolderID = nil
            dragState.isHeaderTargeted = false
            dragState.insertionIndex = 0
            return DropProposal(operation: .move)
        }

        guard info.hasItemsConforming(to: [.fileURL]) else {
            dragState.clearTargetIfActive(targetKey)
            return DropProposal(operation: .forbidden)
        }

        let draggedURLs = FavoritesDropHelpers.peekDraggedFileURLs()
        let canPin = !draggedURLs.isEmpty && draggedURLs.allSatisfy { isNavigableDirectory($0) }
        guard canPin else {
            dragState.clearTargetIfActive(targetKey)
            return DropProposal(operation: .forbidden)
        }

        dragState.targetedFolderID = nil
        dragState.insertionIndex = nil
        dragState.isHeaderTargeted = true
        return DropProposal(operation: .copy)
    }

    func dropExited(info: DropInfo) {
        dragState.clearTargetIfActive(targetKey)
    }

    func performDrop(info: DropInfo) -> Bool {
        if FavoritesDropHelpers.isFavoriteReorderDrag(info: info, dragState: dragState) {
            let knownID = FavoritesDropHelpers.peekDraggedFavoriteID() ?? dragState.draggedFavoriteID
            dragState.reset()
            if let knownID {
                withAnimation(.easeInOut(duration: 0.15)) {
                    sidebarStore.moveFavorite(id: knownID, toOffset: 0)
                }
                return true
            }
            let store = sidebarStore
            FavoritesDropHelpers.loadFavoriteID(from: info) { favoriteID in
                guard let favoriteID else { return }
                withAnimation(.easeInOut(duration: 0.15)) {
                    store.moveFavorite(id: favoriteID, toOffset: 0)
                }
            }
            return true
        }

        guard info.hasItemsConforming(to: [.fileURL]) else {
            dragState.reset()
            return false
        }

        let store = sidebarStore
        let checkDir = isNavigableDirectory
        let manager = accessManager
        let targetOffset = insertionOffset
        dragState.reset()

        FavoritesDropHelpers.loadDroppedFileURLs(from: info) { urls in
            let folders = urls.filter { checkDir($0) }
            guard !folders.isEmpty else { return }
            FavoritesDropHelpers.pinFolders(
                folders,
                at: targetOffset,
                in: store,
                accessManager: manager
            )
        }
        return true
    }
}

@MainActor
private enum FavoritesDropHelpers {
    private final class LockedURLCollector: @unchecked Sendable {
        private let lock = NSLock()
        private var entries: [(Int, URL)] = []

        func append(_ index: Int, _ url: URL) {
            lock.lock()
            entries.append((index, url))
            lock.unlock()
        }

        func sortedURLs() -> [URL] {
            lock.lock()
            let snapshot = entries
            lock.unlock()
            return snapshot.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    static func peekDraggedFavoriteID() -> UUID? {
        let pasteboard = NSPasteboard(name: .drag)
        guard let str = pasteboard.string(forType: .string) else { return nil }
        return FavoritesDragPayload.decode(str)
    }

    static func isFavoriteReorderDrag(info: DropInfo, dragState: FavoritesDragState) -> Bool {
        if peekDraggedFavoriteID() != nil {
            return true
        }
        return dragState.draggedFavoriteID != nil
            && !info.hasItemsConforming(to: [.fileURL])
            && info.hasItemsConforming(to: [.plainText])
    }

    static func peekDraggedFileURLs() -> [URL] {
        let pasteboard = NSPasteboard(name: .drag)
        let options: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true
        ]
        return (pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL]) ?? []
    }

    static func loadFavoriteID(from info: DropInfo, completion: @escaping @MainActor (UUID?) -> Void) {
        guard let provider = info.itemProviders(for: [.plainText]).first else {
            completion(nil)
            return
        }
        provider.loadObject(ofClass: NSString.self) { object, _ in
            let uuid = (object as? String).flatMap(FavoritesDragPayload.decode)
            Task { @MainActor in
                completion(uuid)
            }
        }
    }

    static func loadDroppedFileURLs(from info: DropInfo, completion: @escaping @MainActor ([URL]) -> Void) {
        let providers = info.itemProviders(for: [.fileURL])
        guard !providers.isEmpty else {
            completion(peekDraggedFileURLs())
            return
        }

        let group = DispatchGroup()
        let collector = LockedURLCollector()

        for (idx, provider) in providers.enumerated() {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                defer { group.leave() }
                let resolved: URL?
                if let url = item as? URL {
                    resolved = url
                } else if let data = item as? Data {
                    resolved = URL(dataRepresentation: data, relativeTo: nil)
                } else if let str = item as? String {
                    resolved = URL(string: str)
                } else {
                    resolved = nil
                }

                if let resolved, resolved.isFileURL {
                    collector.append(idx, resolved.standardizedFileURL)
                }
            }
        }

        group.notify(queue: .main) {
            let ordered = collector.sortedURLs()
            completion(ordered.isEmpty ? peekDraggedFileURLs() : ordered)
        }
    }

    static func pinFolders(
        _ folders: [URL],
        at offset: Int?,
        in sidebarStore: SidebarStore,
        accessManager: AccessManager?
    ) {
        withAnimation(.easeInOut(duration: 0.15)) {
            if let offset {
                var insertAt = offset
                for folder in folders {
                    let standardized = folder.standardizedFileURL
                    if let manager = accessManager, manager.isSandboxed, !manager.hasAccess(to: standardized) {
                        try? manager.storeBookmark(for: standardized)
                    }
                    let existingIndex = sidebarStore.favorites.firstIndex {
                        $0.url.canonicalFilePath == standardized.canonicalFilePath
                    }
                    sidebarStore.pin(standardized, at: insertAt)
                    if existingIndex == nil || existingIndex! >= insertAt {
                        insertAt += 1
                    }
                }
            } else {
                for folder in folders {
                    let standardized = folder.standardizedFileURL
                    if let manager = accessManager, manager.isSandboxed, !manager.hasAccess(to: standardized) {
                        try? manager.storeBookmark(for: standardized)
                    }
                    sidebarStore.pin(standardized)
                }
            }
        }
    }
}

private struct SidebarLinkRow: View {
    let title: String
    let systemImage: String
    let iconSize: CGFloat
    let isSelected: Bool
    let isLocked: Bool
    var accentIconAlways: Bool = false
    let action: () -> Void

    @Environment(\.appTheme) private var appTheme
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: appTheme.sidebarSymbol(for: systemImage))
                    .font(.system(size: iconSize))
                    .foregroundStyle(
                        accentIconAlways
                            ? appTheme.accentColor
                            : appTheme.sidebarIconColor(for: systemImage, isSelected: isSelected)
                    )
                    .frame(width: max(18, iconSize + 5), height: max(18, iconSize + 2))

                Text(title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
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
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: appTheme.controlCornerRadius, style: .continuous)
                    .fill(
                        isSelected
                            ? appTheme.selectionFill
                            : (isHovering ? appTheme.hoverFill : Color.clear)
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
