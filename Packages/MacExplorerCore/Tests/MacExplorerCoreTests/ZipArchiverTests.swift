import Foundation
import XCTest
@testable import MacExplorerCore

final class ZipArchiverTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("MacExplorerZipTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
        try super.tearDownWithError()
    }

    func testCompressSingleFileAndVerifyWithUnzip() throws {
        let sourceFile = tempRoot.appendingPathComponent("hello.txt")
        let content = Data(repeating: 0x41, count: 4096) + Data("MacExplorer pure-Swift ZIP test 🚀\n".utf8)
        try content.write(to: sourceFile)

        let archiveURL = tempRoot.appendingPathComponent("hello.zip")
        let resultURL = try ZipArchiver.compress(items: [sourceFile], to: archiveURL)
        XCTAssertEqual(resultURL, archiveURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: archiveURL.path))

        // Verify archive integrity with /usr/bin/unzip -t
        XCTAssertEqual(try runUnzip(["-t", archiveURL.path]), 0)

        // Extract and verify byte-identical content
        let extractDir = tempRoot.appendingPathComponent("extracted", isDirectory: true)
        try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)
        XCTAssertEqual(try runUnzip(["-q", archiveURL.path, "-d", extractDir.path]), 0)

        let extractedFile = extractDir.appendingPathComponent("hello.txt")
        XCTAssertEqual(try Data(contentsOf: extractedFile), content)
    }

    func testCompressNestedFolderAndMultiItems() throws {
        let fm = FileManager.default
        let projectDir = tempRoot.appendingPathComponent("Project", isDirectory: true)
        let nestedDir = projectDir.appendingPathComponent("src/nested", isDirectory: true)
        let emptyDir = projectDir.appendingPathComponent("empty-folder", isDirectory: true)
        try fm.createDirectory(at: nestedDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: emptyDir, withIntermediateDirectories: true)

        let readme = projectDir.appendingPathComponent("README.md")
        let readmeData = Data("# Project\nHello from MacExplorer\n".utf8)
        try readmeData.write(to: readme)

        let codeFile = nestedDir.appendingPathComponent("main.swift")
        let codeData = Data("print(\"Hello, world!\")\n".utf8)
        try codeData.write(to: codeFile)

        let emptyFile = projectDir.appendingPathComponent("empty.txt")
        try Data().write(to: emptyFile)

        let standaloneFile = tempRoot.appendingPathComponent("notes.txt")
        let standaloneData = Data("Standalone file alongside folder".utf8)
        try standaloneData.write(to: standaloneFile)

        let archiveURL = tempRoot.appendingPathComponent("Archive.zip")
        _ = try ZipArchiver.compress(items: [projectDir, standaloneFile], to: archiveURL)

        // Verify integrity with /usr/bin/unzip -t
        XCTAssertEqual(try runUnzip(["-t", archiveURL.path]), 0)

        // Extract and verify directory structure & byte-identical contents
        let extractDir = tempRoot.appendingPathComponent("extracted-multi", isDirectory: true)
        try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)
        XCTAssertEqual(try runUnzip(["-q", archiveURL.path, "-d", extractDir.path]), 0)

        XCTAssertEqual(
            try Data(contentsOf: extractDir.appendingPathComponent("Project/README.md")),
            readmeData
        )
        XCTAssertEqual(
            try Data(contentsOf: extractDir.appendingPathComponent("Project/src/nested/main.swift")),
            codeData
        )
        XCTAssertEqual(
            try Data(contentsOf: extractDir.appendingPathComponent("Project/empty.txt")),
            Data()
        )
        XCTAssertEqual(
            try Data(contentsOf: extractDir.appendingPathComponent("notes.txt")),
            standaloneData
        )

        var isDir: ObjCBool = false
        let emptyExtractedPath = extractDir.appendingPathComponent("Project/empty-folder").path
        XCTAssertTrue(fm.fileExists(atPath: emptyExtractedPath, isDirectory: &isDir))
        XCTAssertTrue(isDir.boolValue)
    }

    func testCompressSkipsSymlinkLoopAndBrokenSymlink() throws {
        let fm = FileManager.default
        let rootDir = tempRoot.appendingPathComponent("WithSymlinks", isDirectory: true)
        let subDir = rootDir.appendingPathComponent("sub", isDirectory: true)
        try fm.createDirectory(at: subDir, withIntermediateDirectories: true)

        let regularFile = subDir.appendingPathComponent("valid.txt")
        let expectedData = Data("safe content".utf8)
        try expectedData.write(to: regularFile)

        // Symlink pointing to ancestor directory (would cause infinite recursion if followed)
        let loopLink = subDir.appendingPathComponent("loop-to-root")
        try fm.createSymbolicLink(at: loopLink, withDestinationURL: rootDir)

        // Broken symlink pointing to nonexistent target
        let brokenLink = rootDir.appendingPathComponent("broken-link")
        try fm.createSymbolicLink(atPath: brokenLink.path, withDestinationPath: "/nonexistent/macexplorer/missing-target")

        let archiveURL = tempRoot.appendingPathComponent("WithSymlinks.zip")
        _ = try ZipArchiver.compress(items: [rootDir], to: archiveURL)

        // Verify archive integrity with /usr/bin/unzip -t
        XCTAssertEqual(try runUnzip(["-t", archiveURL.path]), 0)

        let extractDir = tempRoot.appendingPathComponent("extracted-symlinks", isDirectory: true)
        try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)
        XCTAssertEqual(try runUnzip(["-q", archiveURL.path, "-d", extractDir.path]), 0)

        XCTAssertEqual(
            try Data(contentsOf: extractDir.appendingPathComponent("WithSymlinks/sub/valid.txt")),
            expectedData
        )
        XCTAssertFalse(fm.fileExists(atPath: extractDir.appendingPathComponent("WithSymlinks/sub/loop-to-root").path))
        XCTAssertFalse(fm.fileExists(atPath: extractDir.appendingPathComponent("WithSymlinks/broken-link").path))
    }

    func testCompressRespectsTaskCancellation() async throws {
        let fm = FileManager.default
        let file = tempRoot.appendingPathComponent("cancel.txt")
        try Data("payload".utf8).write(to: file)
        let archiveURL = tempRoot.appendingPathComponent("cancel.zip")

        let task = Task.detached {
            try ZipArchiver.compress(items: [file], to: archiveURL)
        }
        task.cancel()

        do {
            _ = try await task.value
            XCTFail("Expected FileOperationError.cancelled when task is cancelled")
        } catch let error as FileOperationError {
            XCTAssertEqual(error, .cancelled)
        }
        XCTAssertFalse(fm.fileExists(atPath: archiveURL.path))
    }

    private func runUnzip(_ arguments: [String]) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = arguments
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }
}
