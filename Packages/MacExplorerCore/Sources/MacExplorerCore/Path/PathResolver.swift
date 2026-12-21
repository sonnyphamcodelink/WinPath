import Foundation

public enum PathResolution: Equatable, Sendable {
    case directory(URL)
    case launchableFile(URL)
    case notFound(String)
}

public struct PathResolver: Sendable {
    private static let packageExtensions: Set<String> = [
        "app",
        "pkg",
        "bundle",
        "xcodeproj",
        "xcworkspace"
    ]

    public static func resolve(
        _ rawInput: String,
        relativeTo baseURL: URL?,
        homeDirectory: String = NSHomeDirectory()
    ) -> PathResolution {
        let normalized = PathNormalizer.normalize(
            rawInput,
            relativeTo: baseURL,
            homeDirectory: homeDirectory
        )
        guard !normalized.isEmpty else {
            return .notFound(normalized)
        }

        var isDirectoryObjC: ObjCBool = false
        guard FileManager.default.fileExists(atPath: normalized, isDirectory: &isDirectoryObjC) else {
            return .notFound(normalized)
        }

        let isDirectory = isDirectoryObjC.boolValue
        let probeURL = URL(fileURLWithPath: normalized, isDirectory: isDirectory)

        if isDirectory {
            let ext = probeURL.pathExtension.lowercased()
            let isPackageFlag = (try? probeURL.resourceValues(forKeys: [.isPackageKey]).isPackage) ?? false
            if packageExtensions.contains(ext) || isPackageFlag {
                return .launchableFile(URL(fileURLWithPath: normalized, isDirectory: false))
            }
            return .directory(URL(fileURLWithPath: normalized, isDirectory: true))
        }

        return .launchableFile(URL(fileURLWithPath: normalized, isDirectory: false))
    }
}
