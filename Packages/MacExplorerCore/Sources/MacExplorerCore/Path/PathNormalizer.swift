import Foundation

public struct PathNormalizer: Sendable {
    public static func normalize(
        _ rawInput: String,
        relativeTo baseURL: URL?,
        homeDirectory: String = NSHomeDirectory(),
        fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) -> String {
        var value = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return "" }

        value = stripMatchingOuterQuotes(value)
        guard !value.isEmpty else { return "" }

        if value.lowercased().hasPrefix("file://"),
           let fileURL = URL(string: value),
           fileURL.isFileURL {
            value = fileURL.path(percentEncoded: false)
        }

        let cleanHome = homeDirectory.hasSuffix("/") && homeDirectory.count > 1
            ? String(homeDirectory.dropLast())
            : homeDirectory

        if value == "~" {
            value = cleanHome
        } else if value.hasPrefix("~/") {
            value = cleanHome + String(value.dropFirst())
        }

        if !value.hasPrefix("/"), let baseURL {
            let basePath = baseURL.path(percentEncoded: false)
            let separator = basePath.hasSuffix("/") ? "" : "/"
            value = basePath + separator + value
        }

        if value.hasPrefix("/") {
            value = standardizeLexically(value)
        }

        if value.contains("\\"), !fileExists(value) {
            let unescaped = unescapeShellPath(value)
            return unescaped.hasPrefix("/") ? standardizeLexically(unescaped) : unescaped
        }

        return value
    }

    private static func stripMatchingOuterQuotes(_ input: String) -> String {
        guard input.count >= 2,
              let first = input.first,
              let last = input.last,
              (first == "\"" && last == "\"") || (first == "'" && last == "'")
        else {
            return input
        }
        return String(input.dropFirst().dropLast())
    }

    private static func standardizeLexically(_ absolutePath: String) -> String {
        URL(fileURLWithPath: absolutePath).standardized.path(percentEncoded: false)
    }

    private static func unescapeShellPath(_ input: String) -> String {
        var result = ""
        result.reserveCapacity(input.count)
        var iterator = input.makeIterator()
        while let ch = iterator.next() {
            if ch == "\\" {
                if let escaped = iterator.next() {
                    result.append(escaped)
                } else {
                    result.append("\\")
                }
            } else {
                result.append(ch)
            }
        }
        return result
    }
}
