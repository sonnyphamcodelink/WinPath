import Foundation

public struct UniqueNameGenerator: Sendable {
    public static func nextAvailableURL(
        for desiredURL: URL,
        exists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }
    ) -> URL {
        if !exists(desiredURL) {
            return desiredURL
        }

        let directory = desiredURL.deletingLastPathComponent()
        let filename = desiredURL.lastPathComponent
        let isDirectory = desiredURL.hasDirectoryPath
        let (stem, ext) = splitName(filename, isDirectory: isDirectory)

        var counter = 2
        while true {
            let candidateName = ext.isEmpty ? "\(stem) (\(counter))" : "\(stem) (\(counter)).\(ext)"
            let candidateURL = directory.appendingPathComponent(candidateName, isDirectory: isDirectory)
            if !exists(candidateURL) {
                return candidateURL
            }
            counter += 1
        }
    }

    private static func splitName(_ name: String, isDirectory: Bool) -> (stem: String, ext: String) {
        if isDirectory {
            return (name, "")
        }

        guard let dotIndex = name.lastIndex(of: ".") else {
            return (name, "")
        }

        // Dotfile with no secondary extension (e.g. ".env") or trailing dot (e.g. "file.")
        if dotIndex == name.startIndex || name.index(after: dotIndex) == name.endIndex {
            return (name, "")
        }

        let stem = String(name[..<dotIndex])
        let ext = String(name[name.index(after: dotIndex)...])
        return (stem, ext)
    }
}
