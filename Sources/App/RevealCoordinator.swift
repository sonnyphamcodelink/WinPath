import AppKit
import Foundation
import MacExplorerCore
import Observation

@MainActor
@Observable
final class RevealCoordinator {
    static let shared = RevealCoordinator()

    private struct PendingRequest {
        let urls: [URL]
        let openIfSingleDirectory: Bool
    }

    private struct RegisteredHandler {
        let id: UUID
        let handler: ([URL], Bool) -> Void
    }

    private static let allowedURLHosts: Set<String> = ["reveal", "open", ""]

    private var handlers: [RegisteredHandler] = []
    private var pendingRequests: [PendingRequest] = []

    private init() {}

    @discardableResult
    func registerHandler(_ handler: @escaping ([URL], Bool) -> Void) -> UUID {
        let id = UUID()
        handlers.append(RegisteredHandler(id: id, handler: handler))

        if !pendingRequests.isEmpty {
            let queued = pendingRequests
            pendingRequests.removeAll()
            for pending in queued {
                handler(pending.urls, pending.openIfSingleDirectory)
            }
        }
        return id
    }

    func unregisterHandler(_ id: UUID) {
        handlers.removeAll { $0.id == id }
    }

    func reveal(urls: [URL], openIfSingleDirectory: Bool = false) {
        let normalized = urls.map(\.canonicalFileURL)
        guard !normalized.isEmpty else { return }

        NSApp.activate(ignoringOtherApps: true)

        if let activeHandler = handlers.last?.handler {
            activeHandler(normalized, openIfSingleDirectory)
        } else {
            pendingRequests.append(
                PendingRequest(
                    urls: normalized,
                    openIfSingleDirectory: openIfSingleDirectory
                )
            )
        }
    }

    @discardableResult
    func handleRevealURLScheme(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "macexplorer" else {
            return false
        }

        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return false
        }

        let host = components.host?.lowercased() ?? ""
        guard Self.allowedURLHosts.contains(host) else {
            return false
        }

        let queryItems = components.queryItems ?? []

        var paths: [String] = []
        var openFlag = (host == "open")

        for item in queryItems {
            switch item.name.lowercased() {
            case "path":
                if let value = item.value, !value.isEmpty {
                    paths.append(value)
                }
            case "open":
                if let value = item.value?.lowercased(),
                   value == "1" || value == "true" || value == "yes" {
                    openFlag = true
                }
            default:
                break
            }
        }

        let homePath = BuildFlavor.realUserHomeDirectoryURL.path(percentEncoded: false)
        let resolvedURLs: [URL] = paths.compactMap { rawPath in
            let normalized = PathNormalizer.normalize(rawPath, relativeTo: nil, homeDirectory: homePath)
            guard !normalized.isEmpty else { return nil }
            return URL(fileURLWithPath: normalized).canonicalFileURL
        }

        guard !resolvedURLs.isEmpty else {
            return false
        }

        reveal(urls: resolvedURLs, openIfSingleDirectory: openFlag)
        return true
    }

    @discardableResult
    func handleServiceText(_ text: String) -> Bool {
        let lines = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard !lines.isEmpty else { return false }

        let homePath = BuildFlavor.realUserHomeDirectoryURL.path(percentEncoded: false)
        var resolvedURLs: [URL] = []
        for line in lines {
            if BuildFlavor.isAppStore {
                let normalized = PathNormalizer.normalize(line, relativeTo: nil, homeDirectory: homePath)
                if normalized.hasPrefix("/") {
                    resolvedURLs.append(URL(fileURLWithPath: normalized).canonicalFileURL)
                }
            } else {
                switch PathResolver.resolve(line, relativeTo: nil, homeDirectory: homePath) {
                case let .directory(url):
                    resolvedURLs.append(url.canonicalFileURL)
                case let .launchableFile(url):
                    resolvedURLs.append(url.canonicalFileURL)
                case .notFound:
                    continue
                }
            }
        }

        guard !resolvedURLs.isEmpty else { return false }

        reveal(urls: resolvedURLs, openIfSingleDirectory: false)
        return true
    }
}
