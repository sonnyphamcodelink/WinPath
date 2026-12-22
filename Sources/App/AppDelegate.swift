import AppKit
import Carbon
import Foundation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let kEventClassMisc: AEEventClass = 0x6D697363 // 'misc'
    private static let kEventIDReveal: AEEventID = 0x6D766973     // 'mvis'

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DIRECT_BUILD
        LaunchAtLoginManager.shared.enableDefaultIfNeeded()
        #endif

        NSApp.servicesProvider = self
        NSUpdateDynamicServices()

        let appleEventManager = NSAppleEventManager.shared()
        appleEventManager.setEventHandler(
            self,
            andSelector: #selector(handleRevealAppleEvent(_:withReplyEvent:)),
            forEventClass: Self.kEventClassMisc,
            andEventID: Self.kEventIDReveal
        )
        appleEventManager.setEventHandler(
            self,
            andSelector: #selector(handleRevealAppleEvent(_:withReplyEvent:)),
            forEventClass: AEEventClass(kCoreEventClass),
            andEventID: Self.kEventIDReveal
        )
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        var fileURLs: [URL] = []

        for url in urls {
            if url.scheme?.lowercased() == "winpath" {
                RevealCoordinator.shared.handleRevealURLScheme(url)
            } else if url.isFileURL {
                fileURLs.append(url)
            }
        }

        if !fileURLs.isEmpty {
            RevealCoordinator.shared.reveal(urls: fileURLs, openIfSingleDirectory: true)
        }
    }

    @objc(showInWinPath:userData:error:)
    func showInWinPath(
        _ pboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString?>
    ) {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true
        ]
        if let urls = pboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL],
           !urls.isEmpty {
            RevealCoordinator.shared.reveal(urls: urls, openIfSingleDirectory: false)
            return
        }

        if let text = pboard.string(forType: .string), !text.isEmpty {
            if RevealCoordinator.shared.handleServiceText(text) {
                return
            }
        }

        error.pointee = "No valid file URLs were provided to WinPath."
    }

    @objc(showPathTextInWinPath:userData:error:)
    func showPathTextInWinPath(
        _ pboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString?>
    ) {
        guard let text = pboard.string(forType: .string), !text.isEmpty else {
            error.pointee = "No path text was provided to WinPath."
            return
        }

        if !RevealCoordinator.shared.handleServiceText(text) {
            error.pointee = "Could not resolve any existing file or folder from the selected text."
        }
    }

    @objc private func handleRevealAppleEvent(
        _ event: NSAppleEventDescriptor,
        withReplyEvent replyEvent: NSAppleEventDescriptor
    ) {
        guard let directObject = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject)) else {
            return
        }

        let urls = extractFileURLs(from: directObject)
        if !urls.isEmpty {
            RevealCoordinator.shared.reveal(urls: urls, openIfSingleDirectory: false)
        }
    }

    private func extractFileURLs(from descriptor: NSAppleEventDescriptor) -> [URL] {
        if descriptor.descriptorType == DescType(typeAEList) {
            var results: [URL] = []
            let count = descriptor.numberOfItems
            if count > 0 {
                for index in 1...count {
                    if let item = descriptor.atIndex(index),
                       let url = extractSingleFileURL(from: item) {
                        results.append(url)
                    }
                }
            }
            return results
        }

        if let url = extractSingleFileURL(from: descriptor) {
            return [url]
        }

        return []
    }

    private func extractSingleFileURL(from descriptor: NSAppleEventDescriptor) -> URL? {
        if let coerced = descriptor.coerce(toDescriptorType: DescType(typeFileURL)),
           let urlString = String(data: coerced.data, encoding: .utf8),
           let url = URL(string: urlString),
           url.isFileURL {
            return url
        }

        if let path = descriptor.stringValue, !path.isEmpty {
            if path.hasPrefix("file://"), let url = URL(string: path), url.isFileURL {
                return url
            }
            return URL(fileURLWithPath: path)
        }

        return nil
    }
}
