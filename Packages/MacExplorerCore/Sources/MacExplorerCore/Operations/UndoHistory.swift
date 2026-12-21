import Foundation

public struct URLPair: Equatable, Sendable {
    public let source: URL
    public let destination: URL

    public init(source: URL, destination: URL) {
        self.source = source
        self.destination = destination
    }
}

public enum UndoableOperation: Sendable, Equatable {
    case rename(from: URL, to: URL)
    case move(pairs: [URLPair])
    case copy(created: [URL])
    case create(created: URL)
    case trash(pairs: [URLPair])
    case tags(url: URL, previous: [String], updated: [String])
}

public struct UndoHistory: Sendable, Equatable {
    public private(set) var undoStack: [UndoableOperation] = []
    public private(set) var redoStack: [UndoableOperation] = []

    public init() {}

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    public mutating func record(_ operation: UndoableOperation) {
        undoStack.append(operation)
        redoStack.removeAll()
    }

    public mutating func popUndo() -> UndoableOperation? {
        undoStack.popLast()
    }

    public mutating func pushRedo(_ operation: UndoableOperation) {
        redoStack.append(operation)
    }

    public mutating func popRedo() -> UndoableOperation? {
        redoStack.popLast()
    }

    public mutating func pushUndo(_ operation: UndoableOperation) {
        undoStack.append(operation)
    }

    public mutating func clear() {
        undoStack.removeAll()
        redoStack.removeAll()
    }
}
