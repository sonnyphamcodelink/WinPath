import Foundation
import XCTest
@testable import MacExplorerCore

final class SortSpecTests: XCTestCase {

    private func makeItem(
        name: String,
        isDirectory: Bool = false,
        isPackage: Bool = false,
        size: Int64? = nil,
        modifiedDate: Date? = nil,
        kindDescription: String = ""
    ) -> FileItem {
        FileItem(
            url: URL(fileURLWithPath: "/tmp/\(name)", isDirectory: isDirectory && !isPackage),
            name: name,
            isDirectory: isDirectory,
            isPackage: isPackage,
            isHidden: name.hasPrefix("."),
            isSymlink: false,
            size: size,
            modifiedDate: modifiedDate,
            kindDescription: kindDescription,
            tags: []
        )
    }

    func testFoldersOnTopAndNaturalCaseInsensitiveOrder() {
        let items = [
            makeItem(name: "file10.txt"),
            makeItem(name: "File2.txt"),
            makeItem(name: "BetaFolder", isDirectory: true),
            makeItem(name: "alphaFolder", isDirectory: true),
            makeItem(name: "zetaFolder", isDirectory: true),
            makeItem(name: "file1.txt")
        ]

        let ascFoldersOnTop = SortSpec(field: .name, ascending: true, foldersOnTop: true)
        XCTAssertEqual(
            ascFoldersOnTop.sorted(items).map(\.name),
            ["alphaFolder", "BetaFolder", "zetaFolder", "file1.txt", "File2.txt", "file10.txt"]
        )

        let descFoldersOnTop = SortSpec(field: .name, ascending: false, foldersOnTop: true)
        XCTAssertEqual(
            descFoldersOnTop.sorted(items).map(\.name),
            ["zetaFolder", "BetaFolder", "alphaFolder", "file10.txt", "File2.txt", "file1.txt"]
        )

        let ascMixed = SortSpec(field: .name, ascending: true, foldersOnTop: false)
        XCTAssertEqual(
            ascMixed.sorted(items).map(\.name),
            ["alphaFolder", "BetaFolder", "file1.txt", "File2.txt", "file10.txt", "zetaFolder"]
        )

        let descMixed = SortSpec(field: .name, ascending: false, foldersOnTop: false)
        XCTAssertEqual(
            descMixed.sorted(items).map(\.name),
            ["zetaFolder", "file10.txt", "File2.txt", "file1.txt", "BetaFolder", "alphaFolder"]
        )
    }

    func testSortBySizeDateAndKind() {
        let d1 = Date(timeIntervalSince1970: 1_000)
        let d2 = Date(timeIntervalSince1970: 2_000)
        let d3 = Date(timeIntervalSince1970: 3_000)

        let items = [
            makeItem(name: "medium.pdf", size: 500, modifiedDate: d2, kindDescription: "PDF Document"),
            makeItem(name: "small.txt", size: 100, modifiedDate: d3, kindDescription: "Plain Text"),
            makeItem(name: "large.png", size: 2_000, modifiedDate: d1, kindDescription: "PNG Image")
        ]

        let sizeAsc = SortSpec(field: .size, ascending: true, foldersOnTop: false)
        XCTAssertEqual(sizeAsc.sorted(items).map(\.name), ["small.txt", "medium.pdf", "large.png"])

        let sizeDesc = SortSpec(field: .size, ascending: false, foldersOnTop: false)
        XCTAssertEqual(sizeDesc.sorted(items).map(\.name), ["large.png", "medium.pdf", "small.txt"])

        let dateAsc = SortSpec(field: .dateModified, ascending: true, foldersOnTop: false)
        XCTAssertEqual(dateAsc.sorted(items).map(\.name), ["large.png", "medium.pdf", "small.txt"])

        let dateDesc = SortSpec(field: .dateModified, ascending: false, foldersOnTop: false)
        XCTAssertEqual(dateDesc.sorted(items).map(\.name), ["small.txt", "medium.pdf", "large.png"])

        let kindAsc = SortSpec(field: .kind, ascending: true, foldersOnTop: false)
        XCTAssertEqual(kindAsc.sorted(items).map(\.name), ["medium.pdf", "small.txt", "large.png"])

        let kindDesc = SortSpec(field: .kind, ascending: false, foldersOnTop: false)
        XCTAssertEqual(kindDesc.sorted(items).map(\.name), ["large.png", "small.txt", "medium.pdf"])
    }

    func testFinderTagParsingFromFinderTagNames() {
        let parsed = FinderTag.from(finderTagNames: [
            "Red\n6",
            "ProjectX",
            "blue",
            "  GREEN  ",
            "Red",
            "Yellow\n5",
            "Unknown\n2"
        ])
        XCTAssertEqual(parsed, [.red, .blue, .green, .yellow])
    }
}
