import Foundation

public struct FavoriteItem: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public var name: String
    public var url: URL
    public var systemImage: String

    public init(
        id: UUID = UUID(),
        name: String,
        url: URL,
        systemImage: String
    ) {
        self.id = id
        self.name = name
        self.url = url
        self.systemImage = systemImage
    }
}
