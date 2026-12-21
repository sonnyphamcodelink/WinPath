import Foundation

public struct RenameSelectionHelper: Sendable {
    public static func stemRange(for filename: String, isDirectory: Bool) -> NSRange {
        let utf16Length = filename.utf16.count
        guard utf16Length > 0 else {
            return NSRange(location: 0, length: 0)
        }

        if isDirectory {
            return NSRange(location: 0, length: utf16Length)
        }

        guard let lastDotIndex = filename.lastIndex(of: ".") else {
            return NSRange(location: 0, length: utf16Length)
        }

        // Hidden dotfiles without an additional extension (e.g. ".env") or trailing dot ("foo.")
        if lastDotIndex == filename.startIndex || filename.index(after: lastDotIndex) == filename.endIndex {
            return NSRange(location: 0, length: utf16Length)
        }

        let stemUTF16Length = filename.utf16.distance(from: filename.startIndex, to: lastDotIndex)
        return NSRange(location: 0, length: stemUTF16Length)
    }
}
