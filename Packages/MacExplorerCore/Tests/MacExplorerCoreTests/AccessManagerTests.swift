import Foundation
import XCTest
@testable import MacExplorerCore

final class AccessManagerTests: XCTestCase {
    private var suiteName: String!
    private var userDefaults: UserDefaults!

    override func setUpWithError() throws {
        try super.setUpWithError()
        suiteName = "MacExplorerAccessManagerTests.\(UUID().uuidString)"
        userDefaults = UserDefaults(suiteName: suiteName)
        userDefaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDownWithError() throws {
        if let suiteName {
            userDefaults?.removePersistentDomain(forName: suiteName)
        }
        try super.tearDownWithError()
    }

    func testNearestCoveringRootStrictPathBoundary() {
        let rootSlash = URL(fileURLWithPath: "/", isDirectory: true)
        let alice = URL(fileURLWithPath: "/Users/alice", isDirectory: true)
        let aliceDocs = URL(fileURLWithPath: "/Users/alice/Docs", isDirectory: true)

        // /Users/alice/Docs/a.txt matches /Users/alice
        let fileInAlice = URL(fileURLWithPath: "/Users/alice/Docs/a.txt")
        XCTAssertEqual(
            SandboxedAccessManager.nearestCoveringRoot(for: fileInAlice, in: [alice]),
            alice
        )

        // Strict path boundary: /Users/alice2/Docs does NOT match /Users/alice
        let alice2Docs = URL(fileURLWithPath: "/Users/alice2/Docs", isDirectory: true)
        XCTAssertNil(
            SandboxedAccessManager.nearestCoveringRoot(for: alice2Docs, in: [alice])
        )

        // Deeper root /Users/alice/Docs wins over /Users/alice
        XCTAssertEqual(
            SandboxedAccessManager.nearestCoveringRoot(for: fileInAlice, in: [alice, aliceDocs]),
            aliceDocs
        )
        XCTAssertEqual(
            SandboxedAccessManager.nearestCoveringRoot(for: fileInAlice, in: [aliceDocs, alice]),
            aliceDocs
        )

        // Exact match returns itself
        XCTAssertEqual(
            SandboxedAccessManager.nearestCoveringRoot(for: alice, in: [alice]),
            alice
        )

        // "/" covers everything
        XCTAssertEqual(
            SandboxedAccessManager.nearestCoveringRoot(for: alice2Docs, in: [rootSlash]),
            rootSlash
        )
        XCTAssertEqual(
            SandboxedAccessManager.nearestCoveringRoot(for: fileInAlice, in: [rootSlash, alice]),
            alice
        )
    }

    func testSandboxedAccessManagerBookmarkStoreAndRemove() throws {
        let encoder: SandboxedAccessManager.BookmarkEncoder = { url in
            Data(url.standardizedFileURL.path(percentEncoded: false).utf8)
        }
        let resolver: SandboxedAccessManager.BookmarkResolver = { data in
            guard let path = String(data: data, encoding: .utf8) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            return (URL(fileURLWithPath: path, isDirectory: true), false)
        }

        let startedCounter = LockedCounter()
        let stoppedCounter = LockedCounter()

        let manager = SandboxedAccessManager(
            userDefaults: userDefaults,
            bookmarkEncoder: encoder,
            bookmarkResolver: resolver,
            startAccessing: { _ in
                startedCounter.increment()
                return true
            },
            stopAccessing: { _ in
                stoppedCounter.increment()
            }
        )

        XCTAssertTrue(manager.isSandboxed)
        XCTAssertFalse(manager.supportsAutoFileViewerToggle)

        let projects = URL(fileURLWithPath: "/Users/alice/Projects", isDirectory: true)
        let nestedFile = URL(fileURLWithPath: "/Users/alice/Projects/app/README.md")
        let sibling = URL(fileURLWithPath: "/Users/alice/Projects2/file.txt")

        XCTAssertFalse(manager.hasAccess(to: projects))
        XCTAssertNil(manager.beginAccess(to: nestedFile))

        try manager.storeBookmark(for: projects)

        XCTAssertTrue(manager.hasAccess(to: projects))
        XCTAssertTrue(manager.hasAccess(to: nestedFile))
        XCTAssertFalse(manager.hasAccess(to: sibling))
        XCTAssertEqual(manager.authorizedRoots(), [projects])

        do {
            let scope = manager.beginAccess(to: nestedFile)
            XCTAssertNotNil(scope)
            XCTAssertEqual(startedCounter.value, 1)
            XCTAssertEqual(stoppedCounter.value, 0)
        }
        XCTAssertEqual(stoppedCounter.value, 1)

        // Verify persistence across a new instance with the same UserDefaults suite
        let reloaded = SandboxedAccessManager(
            userDefaults: userDefaults,
            bookmarkEncoder: encoder,
            bookmarkResolver: resolver
        )
        XCTAssertTrue(reloaded.hasAccess(to: nestedFile))
        XCTAssertEqual(reloaded.authorizedRoots(), [projects])

        reloaded.removeBookmark(for: projects)
        XCTAssertFalse(reloaded.hasAccess(to: nestedFile))
        XCTAssertTrue(reloaded.authorizedRoots().isEmpty)

        // Confirm removal persisted
        let reloadedAfterRemove = SandboxedAccessManager(
            userDefaults: userDefaults,
            bookmarkEncoder: encoder,
            bookmarkResolver: resolver
        )
        XCTAssertFalse(reloadedAfterRemove.hasAccess(to: projects))
    }

    func testBeginAccessUsesExactBookmarkResolvedURL() throws {
        // Use a non-standardized URL so any `.standardizedFileURL` derivation is observable.
        let unstandardizedResolvedURL = URL(fileURLWithPath: "/Users/alice/sub/../Projects", isDirectory: true)
        XCTAssertNotEqual(
            unstandardizedResolvedURL.absoluteString,
            unstandardizedResolvedURL.standardizedFileURL.absoluteString
        )

        let encoder: SandboxedAccessManager.BookmarkEncoder = { _ in
            Data("bookmark-token".utf8)
        }
        let resolver: SandboxedAccessManager.BookmarkResolver = { _ in
            (unstandardizedResolvedURL, false)
        }

        let startedURLs = LockedURLArray()
        let stoppedURLs = LockedURLArray()

        let manager = SandboxedAccessManager(
            userDefaults: userDefaults,
            bookmarkEncoder: encoder,
            bookmarkResolver: resolver,
            startAccessing: { url in
                startedURLs.append(url)
                return true
            },
            stopAccessing: { url in
                stoppedURLs.append(url)
            }
        )

        let inputURL = URL(fileURLWithPath: "/Users/alice/Projects", isDirectory: true)
        let nestedFile = URL(fileURLWithPath: "/Users/alice/Projects/app/main.swift")
        try manager.storeBookmark(for: inputURL)

        do {
            let scope = manager.beginAccess(to: nestedFile)
            XCTAssertNotNil(scope)
        }

        XCTAssertEqual(startedURLs.values.map(\.absoluteString), [unstandardizedResolvedURL.absoluteString])
        XCTAssertEqual(stoppedURLs.values.map(\.absoluteString), [unstandardizedResolvedURL.absoluteString])

        // Also verify after reloading from UserDefaults (loadStoredBookmarks path)
        let reloadedStarted = LockedURLArray()
        let reloadedStopped = LockedURLArray()
        let reloaded = SandboxedAccessManager(
            userDefaults: userDefaults,
            bookmarkEncoder: encoder,
            bookmarkResolver: resolver,
            startAccessing: { url in
                reloadedStarted.append(url)
                return true
            },
            stopAccessing: { url in
                reloadedStopped.append(url)
            }
        )

        do {
            let scope = reloaded.beginAccess(to: nestedFile)
            XCTAssertNotNil(scope)
        }

        XCTAssertEqual(reloadedStarted.values.map(\.absoluteString), [unstandardizedResolvedURL.absoluteString])
        XCTAssertEqual(reloadedStopped.values.map(\.absoluteString), [unstandardizedResolvedURL.absoluteString])
    }

    func testDirectAccessManagerAllowsEverything() throws {
        let direct = DirectAccessManager()
        XCTAssertFalse(direct.isSandboxed)
        XCTAssertTrue(direct.supportsAutoFileViewerToggle)

        let url = URL(fileURLWithPath: "/tmp/anything")
        XCTAssertTrue(direct.hasAccess(to: url))
        XCTAssertNotNil(direct.beginAccess(to: url))
        XCTAssertEqual(direct.authorizedRoots(), [URL(fileURLWithPath: "/", isDirectory: true)])
        try direct.storeBookmark(for: url)
        direct.removeBookmark(for: url)
    }

    func testDirectAccessManagerProtectedFoldersStayLockedUntilApprovedAndPersist() throws {
        let desktop = URL(fileURLWithPath: "/Users/alice/Desktop", isDirectory: true)
        let desktopFile = URL(fileURLWithPath: "/Users/alice/Desktop/notes.txt")
        let otherFolder = URL(fileURLWithPath: "/Users/alice/Projects", isDirectory: true)

        let direct = DirectAccessManager(
            userDefaults: userDefaults,
            protectedRoots: [desktop]
        )

        // Unprotected folder is immediately accessible; protected folder is locked
        XCTAssertTrue(direct.hasAccess(to: otherFolder))
        XCTAssertFalse(direct.hasAccess(to: desktop))
        XCTAssertFalse(direct.hasAccess(to: desktopFile))
        XCTAssertNil(direct.beginAccess(to: desktop))

        // Approving unlocks both the protected root and nested items, and persists
        try direct.storeBookmark(for: desktopFile)
        XCTAssertTrue(direct.hasAccess(to: desktop))
        XCTAssertTrue(direct.hasAccess(to: desktopFile))
        XCTAssertNotNil(direct.beginAccess(to: desktopFile))

        let reloaded = DirectAccessManager(
            userDefaults: userDefaults,
            protectedRoots: [desktop]
        )
        XCTAssertTrue(reloaded.hasAccess(to: desktop))
        XCTAssertTrue(reloaded.hasAccess(to: desktopFile))

        // Revoking locks it again
        reloaded.removeBookmark(for: desktop)
        XCTAssertFalse(reloaded.hasAccess(to: desktop))
    }

    func testStaleBookmarkRefreshUsesSecurityScope() throws {
        let rootURL = URL(fileURLWithPath: "/Users/alice/StaleFolder", isDirectory: true)
        let events = LockedStringArray()

        // Seed stale bookmark data directly in UserDefaults
        let canonicalKey = rootURL.canonicalFilePath
        userDefaults.set([canonicalKey: Data("stale".utf8)], forKey: SandboxedAccessManager.defaultStorageKey)

        let manager = SandboxedAccessManager(
            userDefaults: userDefaults,
            bookmarkEncoder: { _ in
                events.append("encode")
                return Data("refreshed".utf8)
            },
            bookmarkResolver: { _ in
                (rootURL, true)
            },
            startAccessing: { _ in
                events.append("start")
                return true
            },
            stopAccessing: { _ in
                events.append("stop")
            }
        )

        XCTAssertTrue(manager.hasAccess(to: rootURL))
        XCTAssertEqual(events.values, ["start", "encode", "stop"])
        let stored = userDefaults.dictionary(forKey: SandboxedAccessManager.defaultStorageKey) as? [String: Data]
        XCTAssertEqual(stored?[canonicalKey], Data("refreshed".utf8))
    }
}

private final class LockedStringArray: @unchecked Sendable {
    private let lock = NSLock()
    private var _values: [String] = []

    var values: [String] {
        lock.lock()
        defer { lock.unlock() }
        return _values
    }

    func append(_ value: String) {
        lock.lock()
        _values.append(value)
        lock.unlock()
    }
}

private final class LockedCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var _value = 0

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return _value
    }

    func increment() {
        lock.lock()
        _value += 1
        lock.unlock()
    }
}

private final class LockedURLArray: @unchecked Sendable {
    private let lock = NSLock()
    private var _values: [URL] = []

    var values: [URL] {
        lock.lock()
        defer { lock.unlock() }
        return _values
    }

    func append(_ url: URL) {
        lock.lock()
        _values.append(url)
        lock.unlock()
    }
}
