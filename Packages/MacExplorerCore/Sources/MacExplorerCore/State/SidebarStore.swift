import Foundation
import Observation

public struct FolderTreeNode: Identifiable, Equatable, Sendable {
    public var id: URL { url }
    public let url: URL
    public let name: String
    public var isLocked: Bool
    public var children: [FolderTreeNode]?

    public init(
        url: URL,
        name: String,
        isLocked: Bool = false,
        children: [FolderTreeNode]? = nil
    ) {
        self.url = url.standardizedFileURL
        self.name = name
        self.isLocked = isLocked
        self.children = children
    }
}

@MainActor
@Observable
public final class SidebarStore {
    public static let defaultFavoritesKey = "WinPath.SidebarFavorites"

    public private(set) var favorites: [FavoriteItem]
    public private(set) var locations: [FavoriteItem]
    public var treeRoots: [FolderTreeNode]

    private let userDefaults: UserDefaults
    private let storageKey: String
    private let accessManager: AccessManager

    public init(
        userDefaults: UserDefaults = .standard,
        accessManager: AccessManager = DirectAccessManager(),
        storageKey: String = SidebarStore.defaultFavoritesKey,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) {
        self.userDefaults = userDefaults
        self.storageKey = storageKey
        self.accessManager = accessManager

        if let data = userDefaults.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode([FavoriteItem].self, from: data) {
            self.favorites = decoded
        } else {
            self.favorites = Self.defaultFavorites(homeDirectory: homeDirectory, accessManager: accessManager)
        }

        self.locations = Self.discoverLocations()
        self.treeRoots = Self.buildTreeRoots(homeDirectory: homeDirectory, accessManager: accessManager)
    }

    public func pin(_ url: URL) {
        let standardized = url.standardizedFileURL
        guard !isPinned(standardized) else { return }

        let name = standardized.lastPathComponent.isEmpty ? "/" : standardized.lastPathComponent
        let item = FavoriteItem(
            name: name,
            url: standardized,
            systemImage: Self.systemImage(for: standardized)
        )
        favorites.append(item)
        persistFavorites()
    }

    public func pin(_ url: URL, at destination: Int) {
        let standardized = url.standardizedFileURL
        let targetPath = standardized.canonicalFilePath
        if let existingIndex = favorites.firstIndex(where: { $0.url.canonicalFilePath == targetPath }) {
            moveFavorite(fromOffsets: IndexSet(integer: existingIndex), toOffset: destination)
            return
        }

        let name = standardized.lastPathComponent.isEmpty ? "/" : standardized.lastPathComponent
        let item = FavoriteItem(
            name: name,
            url: standardized,
            systemImage: Self.systemImage(for: standardized)
        )
        let clampedIndex = max(0, min(destination, favorites.count))
        favorites.insert(item, at: clampedIndex)
        persistFavorites()
    }

    public func unpin(_ url: URL) {
        let targetPath = url.canonicalFilePath
        favorites.removeAll { $0.url.canonicalFilePath == targetPath }
        persistFavorites()
    }

    public func isPinned(_ url: URL) -> Bool {
        let targetPath = url.canonicalFilePath
        return favorites.contains { $0.url.canonicalFilePath == targetPath }
    }

    public func moveFavorite(id: UUID, toOffset destination: Int) {
        guard let currentIndex = favorites.firstIndex(where: { $0.id == id }) else { return }
        moveFavorite(fromOffsets: IndexSet(integer: currentIndex), toOffset: destination)
    }

    public func moveFavorite(fromOffsets source: IndexSet, toOffset destination: Int) {
        guard !source.isEmpty else { return }
        let moving = source.sorted().compactMap { index -> FavoriteItem? in
            guard favorites.indices.contains(index) else { return nil }
            return favorites[index]
        }
        guard !moving.isEmpty else { return }

        let countBeforeDestination = source.filter { $0 < destination }.count
        for index in source.sorted(by: >) where favorites.indices.contains(index) {
            favorites.remove(at: index)
        }

        let targetIndex = max(0, min(destination - countBeforeDestination, favorites.count))
        favorites.insert(contentsOf: moving, at: targetIndex)
        persistFavorites()
    }

    public func loadChildren(of url: URL) -> (children: [FolderTreeNode], isLocked: Bool) {
        let standardized = url.standardizedFileURL
        guard accessManager.hasAccess(to: standardized),
              let scope = accessManager.beginAccess(to: standardized) else {
            return ([], true)
        }

        return withExtendedLifetime(scope) {
            do {
                let items = try DirectoryLoader.loadItems(in: standardized, includeHidden: false)
                let folders = items
                    .filter(\.isNavigableDirectory)
                    .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                    .map { item in
                        FolderTreeNode(
                            url: item.url,
                            name: item.name,
                            isLocked: !accessManager.hasAccess(to: item.url),
                            children: nil
                        )
                    }
                return (folders, false)
            } catch let error as CocoaError where error.code == .fileReadNoPermission {
                return ([], true)
            } catch let error as POSIXError where error.code == .EACCES || error.code == .EPERM {
                return ([], true)
            } catch {
                return ([], false)
            }
        }
    }

    private func persistFavorites() {
        if let encoded = try? JSONEncoder().encode(favorites) {
            userDefaults.set(encoded, forKey: storageKey)
        }
    }

    private static func defaultFavorites(
        homeDirectory: URL,
        accessManager: AccessManager
    ) -> [FavoriteItem] {
        let candidates: [(name: String, url: URL, icon: String, isStandardHomeCandidate: Bool)] = [
            ("Home", homeDirectory, "house", true),
            ("Desktop", homeDirectory.appendingPathComponent("Desktop", isDirectory: true), "menubar.dock.rectangle", true),
            ("Documents", homeDirectory.appendingPathComponent("Documents", isDirectory: true), "doc", true),
            ("Downloads", homeDirectory.appendingPathComponent("Downloads", isDirectory: true), "arrow.down.circle", true),
            ("Pictures", homeDirectory.appendingPathComponent("Pictures", isDirectory: true), "photo", true),
            ("Music", homeDirectory.appendingPathComponent("Music", isDirectory: true), "music.note", true),
            ("Applications", URL(fileURLWithPath: "/Applications", isDirectory: true), "app.badge", false)
        ]

        return candidates.compactMap { name, url, icon, isStandardHomeCandidate in
            let standardized = url.standardizedFileURL
            if !accessManager.hasAccess(to: standardized) {
                guard isStandardHomeCandidate else { return nil }
                return FavoriteItem(name: name, url: standardized, systemImage: icon)
            }

            let scope = accessManager.beginAccess(to: standardized)
            let exists = withExtendedLifetime(scope) {
                FileManager.default.fileExists(atPath: standardized.canonicalFilePath)
            }
            guard exists else {
                return nil
            }
            return FavoriteItem(name: name, url: standardized, systemImage: icon)
        }
    }

    private static func discoverLocations() -> [FavoriteItem] {
        var result: [FavoriteItem] = []
        let keys: [URLResourceKey] = [.volumeNameKey, .volumeIsBrowsableKey]
        let volumeURLs = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: keys,
            options: [.skipHiddenVolumes]
        ) ?? [URL(fileURLWithPath: "/", isDirectory: true)]

        for volumeURL in volumeURLs {
            let standardized = volumeURL.standardizedFileURL
            let values = try? standardized.resourceValues(forKeys: Set(keys))
            let name = values?.volumeName ?? (standardized.path(percentEncoded: false) == "/" ? "Macintosh HD" : standardized.lastPathComponent)
            let icon = standardized.path(percentEncoded: false) == "/" ? "internaldrive" : "externaldrive"
            result.append(FavoriteItem(name: name, url: standardized, systemImage: icon))
        }

        if result.isEmpty {
            let root = URL(fileURLWithPath: "/", isDirectory: true)
            result.append(FavoriteItem(name: "Macintosh HD", url: root, systemImage: "internaldrive"))
        }

        return result
    }

    private static func buildTreeRoots(homeDirectory: URL, accessManager: AccessManager) -> [FolderTreeNode] {
        let home = homeDirectory.standardizedFileURL
        var roots: [FolderTreeNode] = [
            FolderTreeNode(
                url: home,
                name: home.lastPathComponent,
                isLocked: !accessManager.hasAccess(to: home),
                children: nil
            )
        ]

        let rootURL = URL(fileURLWithPath: "/", isDirectory: true)
        if !accessManager.isSandboxed || accessManager.hasAccess(to: rootURL) {
            roots.append(
                FolderTreeNode(
                    url: rootURL,
                    name: "Macintosh HD",
                    isLocked: !accessManager.hasAccess(to: rootURL),
                    children: nil
                )
            )
        }

        return roots
    }

    private static func systemImage(for url: URL) -> String {
        switch url.lastPathComponent.lowercased() {
        case "desktop": return "menubar.dock.rectangle"
        case "documents": return "doc"
        case "downloads": return "arrow.down.circle"
        case "pictures": return "photo"
        case "music": return "music.note"
        case "applications": return "app.badge"
        default: return "folder"
        }
    }
}
