import Foundation

public struct PathAutocomplete: Sendable {
    public static func suggestions(
        for rawInput: String,
        relativeTo baseURL: URL?,
        homeDirectory: String = NSHomeDirectory(),
        includeHidden: Bool = false,
        limit: Int = 12
    ) -> [URL] {
        guard limit > 0 else { return [] }

        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let unquoted: String
        if trimmed.count >= 2,
           let first = trimmed.first,
           let last = trimmed.last,
           (first == "\"" && last == "\"") || (first == "'" && last == "'") {
            unquoted = String(trimmed.dropFirst().dropLast())
        } else {
            unquoted = trimmed
        }

        let endsWithSlash = unquoted.hasSuffix("/")
        let normalized = PathNormalizer.normalize(
            rawInput,
            relativeTo: baseURL,
            homeDirectory: homeDirectory
        )
        guard !normalized.isEmpty else { return [] }

        let parentPath: String
        let prefix: String

        if endsWithSlash || normalized == "/" {
            parentPath = normalized
            prefix = ""
        } else {
            let nsPath = normalized as NSString
            parentPath = nsPath.deletingLastPathComponent
            prefix = nsPath.lastPathComponent
        }

        guard !parentPath.isEmpty else { return [] }

        let parentURL = URL(fileURLWithPath: parentPath, isDirectory: true)
        let resourceKeys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .isHiddenKey]

        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: parentURL,
            includingPropertiesForKeys: Array(resourceKeys),
            options: []
        ) else {
            return []
        }

        let lowercasedPrefix = prefix.lowercased()

        struct Candidate {
            let url: URL
            let name: String
            let isNavigableDirectory: Bool
        }

        var candidates: [Candidate] = []
        for entry in entries {
            let name = entry.lastPathComponent
            let values = try? entry.resourceValues(forKeys: resourceKeys)
            let isHidden = name.hasPrefix(".") || (values?.isHidden ?? false)

            if !includeHidden && isHidden {
                continue
            }

            if !lowercasedPrefix.isEmpty && !name.lowercased().hasPrefix(lowercasedPrefix) {
                continue
            }

            let isDirectory = values?.isDirectory ?? false
            let isPackage = values?.isPackage ?? false
            candidates.append(
                Candidate(
                    url: entry,
                    name: name,
                    isNavigableDirectory: isDirectory && !isPackage
                )
            )
        }

        candidates.sort { lhs, rhs in
            if lhs.isNavigableDirectory != rhs.isNavigableDirectory {
                return lhs.isNavigableDirectory
            }
            let cmp = lhs.name.localizedStandardCompare(rhs.name)
            if cmp != .orderedSame {
                return cmp == .orderedAscending
            }
            return lhs.url.path < rhs.url.path
        }

        return Array(candidates.prefix(limit).map(\.url))
    }
}
