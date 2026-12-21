import Foundation
import XCTest
@testable import MacExplorerCore

final class SidebarStoreTests: XCTestCase {
    private var suiteName: String!
    private var userDefaults: UserDefaults!
    private var tempRoot: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        suiteName = "MacExplorerSidebarStoreTests.\(UUID().uuidString)"
        userDefaults = UserDefaults(suiteName: suiteName)
        userDefaults.removePersistentDomain(forName: suiteName)

        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("MacExplorerSidebarTests-\(UUID().uuidString)", isDirectory: true)
            .standardizedFileURL
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let suiteName {
            userDefaults?.removePersistentDomain(forName: suiteName)
        }
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
        try super.tearDownWithError()
    }

    @MainActor
    func testPinUnpinReorderPersistence() throws {
        let folderA = tempRoot.appendingPathComponent("Alpha", isDirectory: true)
        let folderB = tempRoot.appendingPathComponent("Beta", isDirectory: true)
        let folderC = tempRoot.appendingPathComponent("Gamma", isDirectory: true)
        try FileManager.default.createDirectory(at: folderA, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: folderB, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: folderC, withIntermediateDirectories: true)

        let store = SidebarStore(userDefaults: userDefaults)
        // Clear any default seeded favorites to test pin/unpin/reorder cleanly
        for fav in store.favorites {
            store.unpin(fav.url)
        }
        XCTAssertTrue(store.favorites.isEmpty)

        store.pin(folderA)
        store.pin(folderB)
        store.pin(folderC)
        // Duplicate pin should be ignored
        store.pin(folderB)

        XCTAssertTrue(store.isPinned(folderA))
        XCTAssertTrue(store.isPinned(folderB))
        XCTAssertTrue(store.isPinned(folderC))
        XCTAssertEqual(store.favorites.map(\.url), [folderA, folderB, folderC])

        // Reorder: move Gamma (index 2) to index 0
        store.moveFavorite(fromOffsets: IndexSet(integer: 2), toOffset: 0)
        XCTAssertEqual(store.favorites.map(\.url), [folderC, folderA, folderB])

        // Unpin Beta
        store.unpin(folderB)
        XCTAssertFalse(store.isPinned(folderB))
        XCTAssertEqual(store.favorites.map(\.url), [folderC, folderA])

        // Reload fresh SidebarStore with same suite and verify persistence
        let reloaded = SidebarStore(userDefaults: userDefaults)
        XCTAssertEqual(reloaded.favorites.map(\.url), [folderC, folderA])
        XCTAssertTrue(reloaded.isPinned(folderC))
        XCTAssertTrue(reloaded.isPinned(folderA))
        XCTAssertFalse(reloaded.isPinned(folderB))

        // AirDrop must NOT be in Sidebar locations
        XCTAssertFalse(
            reloaded.locations.contains { $0.name.localizedCaseInsensitiveContains("airdrop") }
        )
    }

    @MainActor
    func testLoadChildrenMarksUngrantedDirectoryAsLockedWithoutThrowing() throws {
        let lockedDir = tempRoot.appendingPathComponent("SecretFolder", isDirectory: true)
        let innerChild = lockedDir.appendingPathComponent("Inner", isDirectory: true)
        try FileManager.default.createDirectory(at: innerChild, withIntermediateDirectories: true)

        let denyingManager = DenyingAccessManager()
        let store = SidebarStore(userDefaults: userDefaults, accessManager: denyingManager)

        let result = store.loadChildren(of: lockedDir)
        XCTAssertTrue(result.isLocked)
        XCTAssertTrue(result.children.isEmpty)
    }

    @MainActor
    func testSandboxedUngrantedStoreKeepsDefaultHomeFavorites() {
        let ungrantedHome = tempRoot.appendingPathComponent("NonExistentSandboxedHome", isDirectory: true)
        let denyingManager = DenyingAccessManager()
        let store = SidebarStore(
            userDefaults: userDefaults,
            accessManager: denyingManager,
            homeDirectory: ungrantedHome
        )

        let names = store.favorites.map(\.name)
        XCTAssertEqual(names, ["Home", "Desktop", "Documents", "Downloads", "Pictures", "Music"])
        XCTAssertTrue(store.isPinned(URL(fileURLWithPath: ungrantedHome.path, isDirectory: false)))
    }
}

private final class DenyingAccessManager: AccessManager {
    var isSandboxed: Bool { true }
    var supportsAutoFileViewerToggle: Bool { false }
    func hasAccess(to url: URL) -> Bool { false }
    func beginAccess(to url: URL) -> AccessScope? { nil }
    func authorizedRoots() -> [URL] { [] }
    func storeBookmark(for url: URL) throws {}
    func removeBookmark(for url: URL) {}
}
