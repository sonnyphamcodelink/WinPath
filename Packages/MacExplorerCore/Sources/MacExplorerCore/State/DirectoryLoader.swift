import Foundation

public struct DirectoryLoader: Sendable {
    private static let statKeys: [URLResourceKey] = [
        .isDirectoryKey,
        .isPackageKey,
        .isHiddenKey,
        .isSymbolicLinkKey,
        .fileSizeKey,
        .contentModificationDateKey
    ]

    private static let bulkKeys: [URLResourceKey] = statKeys + [.localizedTypeDescriptionKey]

    public static func loadItems(in directory: URL, includeHidden: Bool) throws -> [FileItem] {
        let options: FileManager.DirectoryEnumerationOptions = includeHidden ? [] : [.skipsHiddenFiles]
        let childURLs = try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: bulkKeys,
            options: options
        )

        let statKeySet = Set(statKeys)
        let standardizedParent = directory.standardizedFileURL

        return childURLs.map { rawURL in
            let values = try? rawURL.resourceValues(forKeys: statKeySet)
            let kindValues = try? rawURL.resourceValues(forKeys: [.localizedTypeDescriptionKey])
            var tagURL = URL(fileURLWithPath: rawURL.path(percentEncoded: false))
            tagURL.removeCachedResourceValue(forKey: .tagNamesKey)
            let rawTags = (try? tagURL.resourceValues(forKeys: [.tagNamesKey]))?.tagNames ?? []
            let isDirectory = values?.isDirectory ?? rawURL.hasDirectoryPath
            let isPackage = values?.isPackage ?? false
            let isHidden = values?.isHidden ?? rawURL.lastPathComponent.hasPrefix(".")
            let isSymlink = values?.isSymbolicLink ?? false
            let size: Int64? = (isDirectory && !isPackage) ? nil : values?.fileSize.map(Int64.init)
            let modifiedDate = values?.contentModificationDate
            let kindDescription = kindValues?.localizedTypeDescription ?? (isDirectory ? "Folder" : "Document")
            let tags = FinderTag.from(finderTagNames: rawTags)
            let name = rawURL.lastPathComponent
            let normalizedURL = standardizedParent
                .appendingPathComponent(name, isDirectory: isDirectory)
                .standardizedFileURL

            return FileItem(
                url: normalizedURL,
                name: name,
                isDirectory: isDirectory,
                isPackage: isPackage,
                isHidden: isHidden,
                isSymlink: isSymlink,
                size: size,
                modifiedDate: modifiedDate,
                kindDescription: kindDescription,
                tags: tags
            )
        }
    }

    public static func loadItem(at rawURL: URL) -> FileItem? {
        let standardized = rawURL.standardizedFileURL
        guard FileManager.default.fileExists(atPath: standardized.path(percentEncoded: false)) else {
            return nil
        }

        let statKeySet = Set(statKeys)
        let values = try? standardized.resourceValues(forKeys: statKeySet)
        let kindValues = try? standardized.resourceValues(forKeys: [.localizedTypeDescriptionKey])
        var tagURL = URL(fileURLWithPath: standardized.path(percentEncoded: false))
        tagURL.removeCachedResourceValue(forKey: .tagNamesKey)
        let rawTags = (try? tagURL.resourceValues(forKeys: [.tagNamesKey]))?.tagNames ?? []
        let isDirectory = values?.isDirectory ?? standardized.hasDirectoryPath
        let isPackage = values?.isPackage ?? false
        let isHidden = values?.isHidden ?? standardized.lastPathComponent.hasPrefix(".")
        let isSymlink = values?.isSymbolicLink ?? false
        let size: Int64? = (isDirectory && !isPackage) ? nil : values?.fileSize.map(Int64.init)
        let modifiedDate = values?.contentModificationDate
        let kindDescription = kindValues?.localizedTypeDescription ?? (isDirectory ? "Folder" : "Document")
        let tags = FinderTag.from(finderTagNames: rawTags)
        let name = standardized.lastPathComponent
        let normalizedURL = standardized.deletingLastPathComponent()
            .appendingPathComponent(name, isDirectory: isDirectory)
            .standardizedFileURL

        return FileItem(
            url: normalizedURL,
            name: name,
            isDirectory: isDirectory,
            isPackage: isPackage,
            isHidden: isHidden,
            isSymlink: isSymlink,
            size: size,
            modifiedDate: modifiedDate,
            kindDescription: kindDescription,
            tags: tags
        )
    }
}
