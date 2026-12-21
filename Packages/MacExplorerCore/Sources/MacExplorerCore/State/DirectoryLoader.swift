import Foundation

public struct DirectoryLoader: Sendable {
    private static let bulkKeys: [URLResourceKey] = [
        .isDirectoryKey,
        .isPackageKey,
        .isHiddenKey,
        .isSymbolicLinkKey,
        .fileSizeKey,
        .contentModificationDateKey,
        .localizedTypeDescriptionKey
    ]

    public static func loadItems(in directory: URL, includeHidden: Bool) throws -> [FileItem] {
        let options: FileManager.DirectoryEnumerationOptions = includeHidden ? [] : [.skipsHiddenFiles]
        let childURLs = try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: bulkKeys,
            options: options
        )

        let keySet = Set(bulkKeys)
        let standardizedParent = directory.standardizedFileURL

        return childURLs.map { rawURL in
            let values = try? rawURL.resourceValues(forKeys: keySet)
            var tagURL = URL(fileURLWithPath: rawURL.path(percentEncoded: false))
            tagURL.removeCachedResourceValue(forKey: .tagNamesKey)
            let rawTags = (try? tagURL.resourceValues(forKeys: [.tagNamesKey]))?.tagNames ?? []
            let isDirectory = values?.isDirectory ?? false
            let isPackage = values?.isPackage ?? false
            let isHidden = values?.isHidden ?? rawURL.lastPathComponent.hasPrefix(".")
            let isSymlink = values?.isSymbolicLink ?? false
            let size: Int64? = (isDirectory && !isPackage) ? nil : values?.fileSize.map(Int64.init)
            let modifiedDate = values?.contentModificationDate
            let kindDescription = values?.localizedTypeDescription ?? (isDirectory ? "Folder" : "Document")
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
}
