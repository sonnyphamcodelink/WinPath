import Foundation

public enum FinderTag: String, CaseIterable, Codable, Sendable, Identifiable {
    case red
    case orange
    case yellow
    case green
    case blue
    case purple
    case gray

    public var id: String { rawValue }

    public var finderName: String {
        switch self {
        case .red: "Red"
        case .orange: "Orange"
        case .yellow: "Yellow"
        case .green: "Green"
        case .blue: "Blue"
        case .purple: "Purple"
        case .gray: "Gray"
        }
    }

    public static func from(finderTagNames: [String]) -> [FinderTag] {
        var result: [FinderTag] = []
        var seen: Set<FinderTag> = []

        for rawName in finderTagNames {
            let baseName = rawName.split(separator: "\n", maxSplits: 1).first.map(String.init) ?? rawName
            let normalized = baseName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if let tag = FinderTag(rawValue: normalized), !seen.contains(tag) {
                seen.insert(tag)
                result.append(tag)
            }
        }

        return result
    }
}
