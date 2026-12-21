import Foundation
import XCTest
@testable import MacExplorerCore

@MainActor
final class CutPasteCoordinatorTests: XCTestCase {

    func testCutThenPasteWithMatchingChangeCountMovesAndClearsCutState() {
        let coordinator = CutPasteCoordinator()
        let urlA = URL(fileURLWithPath: "/tmp/a.txt")
        let urlB = URL(fileURLWithPath: "/tmp/b.txt")

        coordinator.registerCut(urls: [urlA, urlB], pasteboardChangeCount: 42)

        XCTAssertNotNil(coordinator.cutState)
        XCTAssertTrue(coordinator.isCut(urlA))
        XCTAssertTrue(coordinator.isCut(urlB))
        XCTAssertFalse(coordinator.isCut(URL(fileURLWithPath: "/tmp/c.txt")))

        let resolvedMode = coordinator.resolvePasteMode(currentPasteboardChangeCount: 42)
        XCTAssertEqual(resolvedMode, .move([urlA.standardizedFileURL, urlB.standardizedFileURL]))

        let consumed = coordinator.consumeCutIfMatching(pasteboardChangeCount: 42)
        XCTAssertEqual(consumed, [urlA.standardizedFileURL, urlB.standardizedFileURL])
        XCTAssertNil(coordinator.cutState)
        XCTAssertFalse(coordinator.isCut(urlA))
        XCTAssertEqual(coordinator.resolvePasteMode(currentPasteboardChangeCount: 42), .copy)
    }

    func testCutThenExternalClipboardChangeCancelsCutAndFallsBackToCopy() {
        let coordinator = CutPasteCoordinator()
        let urlA = URL(fileURLWithPath: "/tmp/secret.txt")

        coordinator.registerCut(urls: [urlA], pasteboardChangeCount: 100)
        XCTAssertTrue(coordinator.isCut(urlA))

        // External app changed pasteboard, bumping changeCount to 101
        let mode = coordinator.resolvePasteMode(currentPasteboardChangeCount: 101)
        XCTAssertEqual(mode, .copy)
        XCTAssertNil(coordinator.cutState)
        XCTAssertFalse(coordinator.isCut(urlA))

        // Also test consumeCutIfMatching directly with mismatch
        coordinator.registerCut(urls: [urlA], pasteboardChangeCount: 200)
        let consumed = coordinator.consumeCutIfMatching(pasteboardChangeCount: 201)
        XCTAssertNil(consumed)
        XCTAssertNil(coordinator.cutState)
        XCTAssertFalse(coordinator.isCut(urlA))
    }

    func testCancelCutAndNewCopyClearDimmedState() {
        let coordinator = CutPasteCoordinator()
        let urlA = URL(fileURLWithPath: "/tmp/doc.pdf")

        coordinator.registerCut(urls: [urlA], pasteboardChangeCount: 7)
        XCTAssertTrue(coordinator.isCut(urlA))

        coordinator.cancelCut()
        XCTAssertNil(coordinator.cutState)
        XCTAssertFalse(coordinator.isCut(urlA))

        coordinator.registerCut(urls: [urlA], pasteboardChangeCount: 8)
        XCTAssertTrue(coordinator.isCut(urlA))

        coordinator.registerCopy()
        XCTAssertNil(coordinator.cutState)
        XCTAssertFalse(coordinator.isCut(urlA))
        XCTAssertEqual(coordinator.resolvePasteMode(currentPasteboardChangeCount: 8), .copy)
    }
}
