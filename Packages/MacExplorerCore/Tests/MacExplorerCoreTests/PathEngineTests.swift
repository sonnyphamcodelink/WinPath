import Foundation
import XCTest
@testable import MacExplorerCore

final class PathEngineTests: XCTestCase {

    func testNormalizeStripsWhitespaceAndMatchingQuotes() {
        let doubleQuoted = PathNormalizer.normalize("  \"/tmp/my file.txt\" \n", relativeTo: nil)
        XCTAssertEqual(doubleQuoted, "/tmp/my file.txt")

        let singleQuoted = PathNormalizer.normalize("'/tmp/a'", relativeTo: nil)
        XCTAssertEqual(singleQuoted, "/tmp/a")

        let mismatched = PathNormalizer.normalize("\"/tmp/a'", relativeTo: nil)
        XCTAssertEqual(mismatched, "\"/tmp/a'")
    }

    func testNormalizeFileURL() {
        let normalized = PathNormalizer.normalize("file:///tmp/My%20File.pdf", relativeTo: nil)
        XCTAssertEqual(normalized, "/tmp/My File.pdf")
    }

    func testNormalizeTildeAndRelative() {
        let tildePath = PathNormalizer.normalize(
            "~/Downloads/a.txt",
            relativeTo: nil,
            homeDirectory: "/Users/alice"
        )
        XCTAssertEqual(tildePath, "/Users/alice/Downloads/a.txt")

        let homeOnly = PathNormalizer.normalize(
            "~",
            relativeTo: nil,
            homeDirectory: "/Users/alice"
        )
        XCTAssertEqual(homeOnly, "/Users/alice")

        let relativePath = PathNormalizer.normalize(
            "sub/file.txt",
            relativeTo: URL(fileURLWithPath: "/Users/alice/Proj", isDirectory: true),
            homeDirectory: "/Users/alice"
        )
        XCTAssertEqual(relativePath, "/Users/alice/Proj/sub/file.txt")
    }

    func testNormalizeShellEscapedFallbackPreservesLiteralBackslash() {
        let unescaped = PathNormalizer.normalize(
            "/tmp/My\\ Report\\ \\(1\\).pdf",
            relativeTo: nil,
            fileExists: { _ in false }
        )
        XCTAssertEqual(unescaped, "/tmp/My Report (1).pdf")

        let literal = PathNormalizer.normalize(
            "/tmp/My\\ Report\\ \\(1\\).pdf",
            relativeTo: nil,
            fileExists: { path in path == "/tmp/My\\ Report\\ \\(1\\).pdf" }
        )
        XCTAssertEqual(literal, "/tmp/My\\ Report\\ \\(1\\).pdf")
    }

    func testResolveDirectoryFileAppBundleAndNotFound() throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("MacExplorerPathResolve-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let subDir = tempRoot.appendingPathComponent("SubFolder", isDirectory: true)
        try fm.createDirectory(at: subDir, withIntermediateDirectories: true)

        let regularFile = tempRoot.appendingPathComponent("notes.txt", isDirectory: false)
        try Data("hello".utf8).write(to: regularFile)

        let appBundle = tempRoot.appendingPathComponent("Demo.app", isDirectory: true)
        let contentsDir = appBundle.appendingPathComponent("Contents", isDirectory: true)
        try fm.createDirectory(at: contentsDir, withIntermediateDirectories: true)
        let infoPlist = contentsDir.appendingPathComponent("Info.plist", isDirectory: false)
        try Data("<plist></plist>".utf8).write(to: infoPlist)

        let dirResult = PathResolver.resolve(subDir.path, relativeTo: nil)
        if case let .directory(resolvedURL) = dirResult {
            XCTAssertEqual(resolvedURL.standardizedFileURL.path, subDir.standardizedFileURL.path)
        } else {
            XCTFail("Expected .directory, got \(dirResult)")
        }

        let fileResult = PathResolver.resolve(regularFile.path, relativeTo: nil)
        if case let .launchableFile(resolvedURL) = fileResult {
            XCTAssertEqual(resolvedURL.standardizedFileURL.path, regularFile.standardizedFileURL.path)
        } else {
            XCTFail("Expected .launchableFile for regular file, got \(fileResult)")
        }

        let appResult = PathResolver.resolve(appBundle.path, relativeTo: nil)
        if case let .launchableFile(resolvedURL) = appResult {
            XCTAssertEqual(resolvedURL.standardizedFileURL.path, appBundle.standardizedFileURL.path)
        } else {
            XCTFail("Expected .launchableFile for .app bundle, got \(appResult)")
        }

        let missingPath = tempRoot.appendingPathComponent("does-not-exist.txt").path
        let missingResult = PathResolver.resolve(missingPath, relativeTo: nil)
        XCTAssertEqual(missingResult, .notFound(missingPath))
    }

    func testBreadcrumbBuilderHomeAndRoot() {
        let homeURL = URL(fileURLWithPath: "/Users/alice", isDirectory: true)
        let appURL = URL(fileURLWithPath: "/Users/alice/Projects/App", isDirectory: true)
        let homeSegments = BreadcrumbBuilder.build(for: appURL, homeURL: homeURL)

        XCTAssertEqual(homeSegments.map(\.title), ["Home", "Projects", "App"])
        XCTAssertEqual(homeSegments.map(\.url.path), ["/Users/alice", "/Users/alice/Projects", "/Users/alice/Projects/App"])
        XCTAssertTrue(homeSegments[0].isHome)
        XCTAssertFalse(homeSegments[0].isRoot)
        XCTAssertFalse(homeSegments[1].isHome)

        let rootTarget = URL(fileURLWithPath: "/usr/local/bin", isDirectory: true)
        let rootSegments = BreadcrumbBuilder.build(for: rootTarget, homeURL: homeURL)

        XCTAssertEqual(rootSegments.map(\.title), ["Macintosh HD", "usr", "local", "bin"])
        XCTAssertEqual(rootSegments.map(\.url.path), ["/", "/usr", "/usr/local", "/usr/local/bin"])
        XCTAssertTrue(rootSegments[0].isRoot)
        XCTAssertFalse(rootSegments[0].isHome)
    }

    func testPathAutocompletePrefixMatch() throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("MacExplorerAutocomplete-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let alphaDir = tempRoot.appendingPathComponent("alpha", isDirectory: true)
        let alpineFile = tempRoot.appendingPathComponent("alpine.txt", isDirectory: false)
        let betaFile = tempRoot.appendingPathComponent("beta.txt", isDirectory: false)
        let hiddenFile = tempRoot.appendingPathComponent(".hidden", isDirectory: false)

        try fm.createDirectory(at: alphaDir, withIntermediateDirectories: true)
        try Data().write(to: alpineFile)
        try Data().write(to: betaFile)
        try Data().write(to: hiddenFile)

        let prefixInput = tempRoot.path + "/alp"
        let suggestions = PathAutocomplete.suggestions(for: prefixInput, relativeTo: nil, includeHidden: false)
        XCTAssertEqual(suggestions.map(\.lastPathComponent), ["alpha", "alpine.txt"])

        let allNoHidden = PathAutocomplete.suggestions(for: tempRoot.path + "/", relativeTo: nil, includeHidden: false)
        XCTAssertEqual(allNoHidden.map(\.lastPathComponent), ["alpha", "alpine.txt", "beta.txt"])

        let allWithHidden = PathAutocomplete.suggestions(for: tempRoot.path + "/", relativeTo: nil, includeHidden: true)
        XCTAssertEqual(allWithHidden.map(\.lastPathComponent), ["alpha", ".hidden", "alpine.txt", "beta.txt"])
    }

    func testPathFormatterStyles() {
        let single = [URL(fileURLWithPath: "/tmp/My Report (1).pdf")]
        XCTAssertEqual(PathFormatter.format(single, style: .posix), "/tmp/My Report (1).pdf")
        XCTAssertEqual(PathFormatter.format(single, style: .quoted), "\"/tmp/My Report (1).pdf\"")
        XCTAssertEqual(PathFormatter.format(single, style: .shellEscaped), "/tmp/My\\ Report\\ \\(1\\).pdf")

        let multiple = [
            URL(fileURLWithPath: "/tmp/a b.txt"),
            URL(fileURLWithPath: "/tmp/c'd.txt")
        ]
        XCTAssertEqual(
            PathFormatter.format(multiple, style: .posix),
            "/tmp/a b.txt\n/tmp/c'd.txt"
        )
        XCTAssertEqual(
            PathFormatter.format(multiple, style: .quoted),
            "\"/tmp/a b.txt\"\n\"/tmp/c'd.txt\""
        )
        XCTAssertEqual(
            PathFormatter.format(multiple, style: .shellEscaped),
            "/tmp/a\\ b.txt\n/tmp/c\\'d.txt"
        )
    }

    func testRenameSelectionHelperStemRanges() {
        let reportRange = RenameSelectionHelper.stemRange(for: "report.final.pdf", isDirectory: false)
        XCTAssertEqual(reportRange, NSRange(location: 0, length: 12))

        let envRange = RenameSelectionHelper.stemRange(for: ".env", isDirectory: false)
        XCTAssertEqual(envRange, NSRange(location: 0, length: 4))

        let dirRange = RenameSelectionHelper.stemRange(for: "v1.0", isDirectory: true)
        XCTAssertEqual(dirRange, NSRange(location: 0, length: 4))

        let readmeRange = RenameSelectionHelper.stemRange(for: "README", isDirectory: false)
        XCTAssertEqual(readmeRange, NSRange(location: 0, length: 6))

        let unicodeName = "báo cáo.docx"
        let unicodeRange = RenameSelectionHelper.stemRange(for: unicodeName, isDirectory: false)
        let expectedUnicodeLength = ("báo cáo" as NSString).length
        XCTAssertEqual(unicodeRange, NSRange(location: 0, length: expectedUnicodeLength))
        XCTAssertEqual((unicodeName as NSString).substring(with: unicodeRange), "báo cáo")
    }
}
