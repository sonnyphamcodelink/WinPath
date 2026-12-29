import Foundation
import XCTest
@testable import MacExplorerCore

final class PaneStateTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("MacExplorerPaneStateTests-\(UUID().uuidString)", isDirectory: true)
            .standardizedFileURL
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
        try super.tearDownWithError()
    }

    @MainActor
    func testNavigationHistoryBackForwardAndGoUpReselectsExitedChild() throws {
        let child = tempRoot.appendingPathComponent("child", isDirectory: true).standardizedFileURL
        let grandchild = child.appendingPathComponent("grandchild", isDirectory: true).standardizedFileURL
        try FileManager.default.createDirectory(at: grandchild, withIntermediateDirectories: true)

        let pane = PaneState(initialURL: tempRoot)
        XCTAssertEqual(pane.currentURL, tempRoot)
        XCTAssertFalse(pane.canGoBack)
        XCTAssertFalse(pane.canGoForward)
        XCTAssertTrue(pane.canGoUp)

        pane.navigate(to: child)
        XCTAssertEqual(pane.currentURL, child)
        XCTAssertTrue(pane.canGoBack)
        XCTAssertFalse(pane.canGoForward)

        pane.navigate(to: grandchild)
        XCTAssertEqual(pane.currentURL, grandchild)
        XCTAssertEqual(pane.backStack, [tempRoot, child])

        // Review Focus #4: goUp() re-selects the exited child folder
        pane.goUp()
        XCTAssertEqual(pane.currentURL, child)
        XCTAssertEqual(pane.selection, [grandchild])
        XCTAssertTrue(pane.canGoBack)
        XCTAssertFalse(pane.canGoForward)

        // goBack() returns to grandchild
        pane.goBack()
        XCTAssertEqual(pane.currentURL, grandchild)
        XCTAssertTrue(pane.canGoForward)

        // goForward() returns to child
        pane.goForward()
        XCTAssertEqual(pane.currentURL, child)
        XCTAssertFalse(pane.canGoForward)
    }

    @MainActor
    func testPaneShowsFileAddedByAnotherProcess() async throws {
        let pane = PaneState(initialURL: tempRoot)

        try Data("a".utf8).write(to: tempRoot.appendingPathComponent("added.txt"))

        try await waitForNames(["added.txt"], in: pane)
    }

    @MainActor
    func testPaneKeepsWatchingAfterFolderIsDeletedAndRecreated() async throws {
        let folder = tempRoot.appendingPathComponent("release", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let pane = PaneState(initialURL: folder)

        try FileManager.default.removeItem(at: folder)
        try await Task.sleep(for: .milliseconds(600))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("a".utf8).write(to: folder.appendingPathComponent("rebuilt.txt"))

        try await waitForNames(["rebuilt.txt"], in: pane)
    }

    @MainActor
    func testPaneKeepsWatchingWhenFolderIsReplacedImmediately() async throws {
        let folder = tempRoot.appendingPathComponent("release", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let pane = PaneState(initialURL: folder)

        // Same as a build script doing `rm -rf release && mkdir release`.
        try FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try await Task.sleep(for: .milliseconds(600))
        try Data("a".utf8).write(to: folder.appendingPathComponent("rebuilt.txt"))

        try await waitForNames(["rebuilt.txt"], in: pane)
    }

    @MainActor
    func testPaneUpdatesSizeWhileExistingFileIsBeingWritten() async throws {
        let download = tempRoot.appendingPathComponent("download.bin")
        try Data("a".utf8).write(to: download)
        let pane = PaneState(initialURL: tempRoot)
        XCTAssertEqual(pane.displayedItems.first?.size, 1)
        try await Task.sleep(for: .milliseconds(300))

        // Appending to an existing file changes no directory entry.
        let handle = try FileHandle(forWritingTo: download)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("bcd".utf8))

        let deadline = ContinuousClock.now + .seconds(4)
        while pane.displayedItems.first?.size != 4, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertEqual(pane.displayedItems.first?.size, 4)
    }

    @MainActor
    private func waitForNames(
        _ expected: [String],
        in pane: PaneState,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws {
        let deadline = ContinuousClock.now + .seconds(4)
        while pane.displayedItems.map(\.name) != expected, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertEqual(pane.displayedItems.map(\.name), expected, file: file, line: line)
    }

    @MainActor
    func testQuickFilterTagFilterAndHiddenFiles() throws {
        let alphaURL = tempRoot.appendingPathComponent("Alpha.txt")
        let betaURL = tempRoot.appendingPathComponent("betaReport.md")
        let hiddenURL = tempRoot.appendingPathComponent(".secret")

        try Data("a".utf8).write(to: alphaURL)
        try Data("b".utf8).write(to: betaURL)
        try Data("h".utf8).write(to: hiddenURL)

        // Tag Alpha.txt with Finder "Red" tag
        try (alphaURL as NSURL).setResourceValue(["Red"], forKey: .tagNamesKey)

        let pane = PaneState(initialURL: tempRoot, showHiddenFiles: false)
        let initialNames = pane.displayedItems.map(\.name)
        XCTAssertEqual(initialNames, ["Alpha.txt", "betaReport.md"])

        // Case-insensitive quickFilter
        pane.quickFilter = "BETA"
        XCTAssertEqual(pane.displayedItems.map(\.name), ["betaReport.md"])
        pane.quickFilter = ""
        XCTAssertEqual(pane.displayedItems.map(\.name), ["Alpha.txt", "betaReport.md"])

        // Tag filter toggles on and off
        pane.toggleTagFilter(.red)
        XCTAssertEqual(pane.activeTagFilter, .red)
        XCTAssertEqual(pane.displayedItems.map(\.name), ["Alpha.txt"])

        pane.toggleTagFilter(.red)
        XCTAssertNil(pane.activeTagFilter)
        XCTAssertEqual(pane.displayedItems.map(\.name), ["Alpha.txt", "betaReport.md"])

        // Hidden files toggle
        pane.toggleHiddenFiles()
        XCTAssertTrue(pane.showHiddenFiles)
        XCTAssertTrue(pane.displayedItems.map(\.name).contains(".secret"))

        pane.toggleHiddenFiles()
        XCTAssertFalse(pane.showHiddenFiles)
        XCTAssertFalse(pane.displayedItems.map(\.name).contains(".secret"))
    }

    @MainActor
    func testGoUpFromNonTrailingSlashFolderURLSelectsMatchingDisplayedItem() throws {
        let child = tempRoot.appendingPathComponent("Projects", isDirectory: true).standardizedFileURL
        try FileManager.default.createDirectory(at: child, withIntermediateDirectories: true)

        let pane = PaneState(initialURL: tempRoot)
        let childWithoutTrailingSlash = URL(fileURLWithPath: child.path, isDirectory: false)
        XCTAssertFalse(childWithoutTrailingSlash.absoluteString.hasSuffix("/"))

        pane.navigate(to: childWithoutTrailingSlash)
        pane.goUp()

        let displayedChild = try XCTUnwrap(pane.displayedItems.first { $0.name == "Projects" })
        XCTAssertTrue(
            pane.selection.contains(displayedChild.url),
            "Expected selection \(pane.selection) to contain displayed item URL \(displayedChild.url)"
        )
    }

    @MainActor
    func testRecentsModeEnterApplyNavigateAndBack() throws {
        let fileA = tempRoot.appendingPathComponent("Older.txt")
        let fileB = tempRoot.appendingPathComponent("Newer.txt")
        try Data("a".utf8).write(to: fileA)
        try Data("b".utf8).write(to: fileB)

        let pane = PaneState(initialURL: tempRoot)
        let originalSort = pane.sortSpec
        XCTAssertFalse(pane.isShowingRecents)

        pane.enterRecents()
        XCTAssertTrue(pane.isShowingRecents)
        XCTAssertTrue(pane.isLoadingRecents)
        XCTAssertFalse(pane.canGoUp)
        XCTAssertTrue(pane.canGoBack)
        XCTAssertEqual(pane.sortSpec.field, .dateModified)
        XCTAssertFalse(pane.sortSpec.ascending)

        let olderItem = FileItem(
            url: fileA,
            name: "Older.txt",
            isDirectory: false,
            isPackage: false,
            isHidden: false,
            isSymlink: false,
            size: 1,
            modifiedDate: Date(timeIntervalSince1970: 1_000),
            kindDescription: "Plain Text",
            tags: []
        )
        let newerItem = FileItem(
            url: fileB,
            name: "Newer.txt",
            isDirectory: false,
            isPackage: false,
            isHidden: false,
            isSymlink: false,
            size: 1,
            modifiedDate: Date(timeIntervalSince1970: 2_000),
            kindDescription: "Plain Text",
            tags: []
        )
        pane.applyRecentsItems([olderItem, newerItem])
        XCTAssertFalse(pane.isLoadingRecents)
        XCTAssertEqual(pane.displayedItems.map(\.name), ["Newer.txt", "Older.txt"])

        // Going back exits Recents and restores previous folder & sortSpec
        pane.goBack()
        XCTAssertFalse(pane.isShowingRecents)
        XCTAssertEqual(pane.currentURL, tempRoot)
        XCTAssertEqual(pane.sortSpec, originalSort)
    }
}
