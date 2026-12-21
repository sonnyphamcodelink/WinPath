import Foundation
import XCTest
@testable import MacExplorerCore

final class DirectoryWatcherTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("MacExplorerWatcherTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
        try super.tearDownWithError()
    }

    func testWatcherFiresWhenFileCreatedInDirectory() throws {
        let expectation = expectation(description: "DirectoryWatcher fires on file creation")
        let fulfilled = OnceFlag()

        let watcher = DirectoryWatcher(
            url: tempRoot,
            debounceInterval: .milliseconds(50),
            onChange: {
                if fulfilled.trySet() {
                    expectation.fulfill()
                }
            }
        )
        watcher.start()
        defer { watcher.stop() }

        let newFile = tempRoot.appendingPathComponent("created.txt")
        try Data("hello".utf8).write(to: newFile)

        wait(for: [expectation], timeout: 2.0)
    }
}

private final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false

    func trySet() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if flag { return false }
        flag = true
        return true
    }
}
