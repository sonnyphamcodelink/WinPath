import Foundation

public enum ConflictAction: Sendable, Equatable {
    case keepBoth
    case replace
    case skip
}

public struct ConflictDecision: Sendable, Equatable {
    public let action: ConflictAction
    public let applyToAll: Bool

    public init(action: ConflictAction, applyToAll: Bool = false) {
        self.action = action
        self.applyToAll = applyToAll
    }
}

public typealias ConflictPromptHandler = @Sendable (_ source: URL, _ destination: URL) async -> ConflictDecision

public struct OperationProgress: Sendable, Equatable {
    public let completedItems: Int
    public let totalItems: Int
    public let currentItemName: String

    public init(completedItems: Int, totalItems: Int, currentItemName: String) {
        self.completedItems = completedItems
        self.totalItems = totalItems
        self.currentItemName = currentItemName
    }
}
