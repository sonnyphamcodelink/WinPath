import Foundation

public enum AppThemeStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case macOS
    case windows
    case ubuntu

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .macOS: "macOS"
        case .windows: "Windows"
        case .ubuntu: "Ubuntu"
        }
    }

    public var subtitle: String {
        switch self {
        case .macOS: "Native Apple blue folders & chrome"
        case .windows: "Fluent blue accent & yellow folders"
        case .ubuntu: "Yaru orange accent & warm folders"
        }
    }
}

public enum AppearanceMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case system
    case light
    case dark

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}

public enum ShortcutStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case windows
    case macOS

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .windows: "Windows"
        case .macOS: "macOS (Finder)"
        }
    }

    public var renameHint: String {
        switch self {
        case .windows: "F2"
        case .macOS: "↩"
        }
    }

    public var openHint: String {
        switch self {
        case .windows: "↩"
        case .macOS: "⌘O / ⌘↓"
        }
    }
}

public enum TerminalColorScheme: String, CaseIterable, Identifiable, Codable, Sendable {
    case systemAdaptive
    case vsCodeDark
    case ubuntuAubergine
    case dracula
    case solarizedDark
    case light

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .systemAdaptive: "System Adaptive"
        case .vsCodeDark: "VS Code Dark+"
        case .ubuntuAubergine: "Ubuntu Aubergine"
        case .dracula: "Dracula"
        case .solarizedDark: "Solarized Dark"
        case .light: "Light"
        }
    }
}

public enum TerminalCursorStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case block
    case underline
    case bar

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .block: "Block"
        case .underline: "Underline"
        case .bar: "Bar"
        }
    }
}
