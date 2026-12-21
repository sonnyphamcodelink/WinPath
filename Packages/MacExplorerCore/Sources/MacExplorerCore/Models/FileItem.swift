import Foundation

public struct FileItem: Identifiable, Hashable, Sendable {
    public var id: URL { url }
    public let url: URL
    public let name: String
    public let isDirectory: Bool
    public let isPackage: Bool
    public let isHidden: Bool
    public let isSymlink: Bool
    public let size: Int64?
    public let modifiedDate: Date?
    public let kindDescription: String
    public let tags: [FinderTag]

    public var isNavigableDirectory: Bool {
        isDirectory && !isPackage
    }

    public init(
        url: URL,
        name: String,
        isDirectory: Bool,
        isPackage: Bool = false,
        isHidden: Bool = false,
        isSymlink: Bool = false,
        size: Int64? = nil,
        modifiedDate: Date? = nil,
        kindDescription: String = "",
        tags: [FinderTag] = []
    ) {
        self.url = url
        self.name = name
        self.isDirectory = isDirectory
        self.isPackage = isPackage
        self.isHidden = isHidden
        self.isSymlink = isSymlink
        self.size = size
        self.modifiedDate = modifiedDate
        self.kindDescription = kindDescription
        self.tags = tags
    }
}
