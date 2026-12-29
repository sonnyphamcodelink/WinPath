import Foundation
import XCTest
@testable import MacExplorerCore

final class ItemListChangeTests: XCTestCase {
    private func item(_ name: String, size: Int64 = 1) -> FileItem {
        FileItem(url: URL(fileURLWithPath: "/tmp/\(name)"), name: name, isDirectory: false, size: size)
    }

    func testSameItemsNeedNoReload() {
        let change = ItemListChange(from: [item("a")], to: [item("a")])
        XCTAssertEqual(change, .none)
    }

    func testChangedDetailsReloadOnlyThoseRows() {
        let change = ItemListChange(
            from: [item("a"), item("b")],
            to: [item("a"), item("b", size: 2)]
        )
        XCTAssertEqual(change, .rows([1]))
    }

    func testAddedItemReloadsEverything() {
        let change = ItemListChange(from: [item("a")], to: [item("a"), item("b")])
        XCTAssertEqual(change, .all)
    }

    func testAddedItemWaitsWhileAnItemIsBeingRenamed() {
        let change = ItemListChange(
            from: [item("a")],
            to: [item("a"), item("b")],
            renaming: item("a").url
        )
        XCTAssertEqual(change, .afterRename)
    }

    func testListReloadsWhenTheRenamedItemIsGone() {
        let change = ItemListChange(from: [item("a")], to: [item("b")], renaming: item("a").url)
        XCTAssertEqual(change, .all)
    }
}
