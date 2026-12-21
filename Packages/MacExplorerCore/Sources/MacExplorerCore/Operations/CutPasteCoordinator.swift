import Foundation
import Observation

public enum PasteMode: Equatable, Sendable {
    case move([URL])
    case copy
}

@MainActor
@Observable
public final class CutPasteCoordinator {
    public private(set) var cutState: CutState?
    private var orderedCutURLs: [URL] = []

    public init() {}

    public func registerCopy() {
        cancelCut()
    }

    public func registerCut(urls: [URL], pasteboardChangeCount: Int) {
        let standardized = urls.map(\.standardizedFileURL)
        guard !standardized.isEmpty else {
            cancelCut()
            return
        }
        orderedCutURLs = standardized
        cutState = CutState(urls: Set(standardized), pasteboardChangeCount: pasteboardChangeCount)
    }

    public func cancelCut() {
        cutState = nil
        orderedCutURLs = []
    }

    public func isCut(_ url: URL) -> Bool {
        guard let cutState else { return false }
        return cutState.urls.contains(url.standardizedFileURL)
    }

    public func resolvePasteMode(currentPasteboardChangeCount: Int) -> PasteMode {
        guard let cutState else {
            return .copy
        }
        if cutState.pasteboardChangeCount == currentPasteboardChangeCount {
            return .move(orderedCutURLs)
        } else {
            cancelCut()
            return .copy
        }
    }

    public func consumeCutIfMatching(pasteboardChangeCount: Int) -> [URL]? {
        guard let cutState else {
            return nil
        }
        if cutState.pasteboardChangeCount == pasteboardChangeCount {
            let urls = orderedCutURLs
            cancelCut()
            return urls
        } else {
            cancelCut()
            return nil
        }
    }
}
