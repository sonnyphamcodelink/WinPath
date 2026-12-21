import Foundation

public struct BreadcrumbSegment: Identifiable, Equatable, Sendable {
    public var id: URL { url }
    public let title: String
    public let url: URL
    public let isHome: Bool
    public let isRoot: Bool

    public init(
        title: String,
        url: URL,
        isHome: Bool = false,
        isRoot: Bool = false
    ) {
        self.title = title
        self.url = url
        self.isHome = isHome
        self.isRoot = isRoot
    }
}

public struct BreadcrumbBuilder: Sendable {
    public static func build(
        for url: URL,
        homeURL: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> [BreadcrumbSegment] {
        let targetPath = url.standardized.path(percentEncoded: false)
        let homePath = homeURL.standardized.path(percentEncoded: false)

        let normalizedHome = homePath.hasSuffix("/") && homePath.count > 1
            ? String(homePath.dropLast())
            : homePath

        let isInsideHome = targetPath == normalizedHome ||
            (normalizedHome != "/" && targetPath.hasPrefix(normalizedHome + "/"))

        if isInsideHome {
            let baseHomeURL = URL(fileURLWithPath: normalizedHome, isDirectory: true)
            var segments = [
                BreadcrumbSegment(
                    title: "Home",
                    url: baseHomeURL,
                    isHome: true,
                    isRoot: false
                )
            ]

            let suffix = String(targetPath.dropFirst(normalizedHome.count))
            let relativeComponents = suffix.split(separator: "/").map(String.init)
            var currentURL = baseHomeURL
            for component in relativeComponents {
                currentURL = currentURL.appendingPathComponent(component, isDirectory: true)
                segments.append(
                    BreadcrumbSegment(
                        title: component,
                        url: currentURL,
                        isHome: false,
                        isRoot: false
                    )
                )
            }
            return segments
        }

        let rootURL = URL(fileURLWithPath: "/", isDirectory: true)
        var segments = [
            BreadcrumbSegment(
                title: "Macintosh HD",
                url: rootURL,
                isHome: false,
                isRoot: true
            )
        ]

        let components = targetPath.split(separator: "/").map(String.init)
        var currentURL = rootURL
        for component in components {
            currentURL = currentURL.appendingPathComponent(component, isDirectory: true)
            segments.append(
                BreadcrumbSegment(
                    title: component,
                    url: currentURL,
                    isHome: false,
                    isRoot: false
                )
            )
        }

        return segments
    }
}
