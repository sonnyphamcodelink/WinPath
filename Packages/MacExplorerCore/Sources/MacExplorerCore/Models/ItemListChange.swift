import Foundation

/// How a file list or grid should apply a new set of items to what it is showing.
public enum ItemListChange: Equatable, Sendable {
    case none
    /// Same files in the same order; only the details of these rows differ.
    case rows(IndexSet)
    case all
    /// Reloading now would end the inline rename in progress.
    case afterRename

    public init(from old: [FileItem], to new: [FileItem], renaming: URL? = nil) {
        if old == new {
            self = .none
        } else if old.count == new.count, zip(old, new).allSatisfy({ $0.url == $1.url }) {
            self = .rows(IndexSet(old.indices.filter { old[$0] != new[$0] }))
        } else if let renaming, new.contains(where: { $0.url == renaming }) {
            self = .afterRename
        } else {
            self = .all
        }
    }
}
