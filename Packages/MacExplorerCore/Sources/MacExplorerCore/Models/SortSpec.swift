import Foundation

public enum SortField: String, CaseIterable, Codable, Sendable {
    case name
    case dateModified
    case size
    case kind
}

public struct SortSpec: Equatable, Codable, Sendable {
    public var field: SortField
    public var ascending: Bool
    public var foldersOnTop: Bool

    public init(
        field: SortField = .name,
        ascending: Bool = true,
        foldersOnTop: Bool = true
    ) {
        self.field = field
        self.ascending = ascending
        self.foldersOnTop = foldersOnTop
    }

    public func sorted(_ items: [FileItem]) -> [FileItem] {
        items.sorted { lhs, rhs in
            if foldersOnTop && lhs.isNavigableDirectory != rhs.isNavigableDirectory {
                return lhs.isNavigableDirectory
            }

            let primary = comparePrimary(lhs, rhs)
            if primary != .orderedSame {
                return ascending ? (primary == .orderedAscending) : (primary == .orderedDescending)
            }

            let tieBreak = compareName(lhs, rhs)
            if tieBreak != .orderedSame {
                return tieBreak == .orderedAscending
            }

            return lhs.url.path < rhs.url.path
        }
    }

    private func comparePrimary(_ lhs: FileItem, _ rhs: FileItem) -> ComparisonResult {
        switch field {
        case .name:
            return compareName(lhs, rhs)
        case .size:
            let lSize = lhs.size ?? -1
            let rSize = rhs.size ?? -1
            if lSize == rSize { return .orderedSame }
            return lSize < rSize ? .orderedAscending : .orderedDescending
        case .dateModified:
            let lDate = lhs.modifiedDate ?? .distantPast
            let rDate = rhs.modifiedDate ?? .distantPast
            if lDate == rDate { return .orderedSame }
            return lDate < rDate ? .orderedAscending : .orderedDescending
        case .kind:
            return lhs.kindDescription.localizedStandardCompare(rhs.kindDescription)
        }
    }

    private func compareName(_ lhs: FileItem, _ rhs: FileItem) -> ComparisonResult {
        lhs.name.localizedStandardCompare(rhs.name)
    }
}
