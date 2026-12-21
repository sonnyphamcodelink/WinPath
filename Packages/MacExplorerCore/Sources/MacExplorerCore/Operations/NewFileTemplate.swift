import Foundation

public enum NewFileTemplate: String, CaseIterable, Sendable, Identifiable {
    case text
    case markdown
    case json
    case blank

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .text: "Plain Text"
        case .markdown: "Markdown"
        case .json: "JSON"
        case .blank: "Blank File"
        }
    }

    public var defaultFilename: String {
        switch self {
        case .text: "Untitled.txt"
        case .markdown: "Untitled.md"
        case .json: "Untitled.json"
        case .blank: "Untitled"
        }
    }

    public var defaultContent: Data {
        switch self {
        case .text:
            Data()
        case .markdown:
            Data("# Untitled\n".utf8)
        case .json:
            Data("{\n  \n}\n".utf8)
        case .blank:
            Data()
        }
    }
}
