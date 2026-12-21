import Foundation

public extension URL {
    /// Canonical POSIX path for file URLs with standardized path components
    /// and no trailing slash (except for root `"/"`).
    var canonicalFilePath: String {
        var path = standardizedFileURL.path(percentEncoded: false)
        while path.count > 1 && path.hasSuffix("/") {
            path.removeLast()
        }
        return path
    }

    /// Canonical file URL without trailing-slash ambiguity for non-security-scoped equality checks.
    var canonicalFileURL: URL {
        URL(fileURLWithPath: canonicalFilePath, isDirectory: false)
    }
}
