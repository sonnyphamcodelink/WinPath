import Foundation

public enum PathCopyStyle: Sendable {
    case posix
    case quoted
    case shellEscaped
}

public struct PathFormatter: Sendable {
    private static let shellSpecialCharacters: Set<Character> = [
        " ", "\t", "\n", "\\", "\"", "'", "(", ")", "[", "]", "{", "}",
        "&", ";", "|", "<", ">", "$", "`", "*", "?", "#", "~", "!", "="
    ]

    public static func format(_ urls: [URL], style: PathCopyStyle) -> String {
        urls.map { url in
            let path = url.path(percentEncoded: false)
            switch style {
            case .posix:
                return path
            case .quoted:
                let escaped = path
                    .replacingOccurrences(of: "\\", with: "\\\\")
                    .replacingOccurrences(of: "\"", with: "\\\"")
                return "\"\(escaped)\""
            case .shellEscaped:
                return escapeForShell(path)
            }
        }
        .joined(separator: "\n")
    }

    private static func escapeForShell(_ path: String) -> String {
        var result = ""
        result.reserveCapacity(path.count + 8)
        for ch in path {
            if shellSpecialCharacters.contains(ch) {
                result.append("\\")
            }
            result.append(ch)
        }
        return result
    }
}
