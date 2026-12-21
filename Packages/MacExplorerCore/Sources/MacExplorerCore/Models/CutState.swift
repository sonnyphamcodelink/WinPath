import Foundation

public struct CutState: Equatable, Sendable {
    public let urls: Set<URL>
    public let pasteboardChangeCount: Int

    public init(urls: Set<URL>, pasteboardChangeCount: Int) {
        self.urls = urls
        self.pasteboardChangeCount = pasteboardChangeCount
    }
}
