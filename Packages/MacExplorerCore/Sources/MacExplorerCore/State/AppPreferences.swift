import Foundation
import Observation
#if canImport(AppKit)
import AppKit
#endif

public struct ExternalAppOption: Identifiable, Hashable, Sendable {
    public var id: String { bundleIdentifier }
    public let bundleIdentifier: String
    public let name: String
    public let appURL: URL?

    public init(bundleIdentifier: String, name: String, appURL: URL? = nil) {
        self.bundleIdentifier = bundleIdentifier
        self.name = name
        self.appURL = appURL
    }
}

@MainActor
@Observable
public final class AppPreferences {
    public static let systemMonospaceFontName = "System Mono"
    public static let minTerminalFontSize: Double = 9.0
    public static let maxTerminalFontSize: Double = 24.0
    public static let minListIconSize: Double = 14.0
    public static let maxListIconSize: Double = 36.0
    public static let defaultListIconSize: Double = 22.0
    public static let minSidebarIconSize: Double = 11.0
    public static let maxSidebarIconSize: Double = 24.0
    public static let defaultSidebarIconSize: Double = 16.0

    private enum Keys {
        static let preferredTerminalBundleID = "WinPath.preferredTerminalBundleID"
        static let preferredEditorBundleID = "WinPath.preferredEditorBundleID"
        static let foldersOnTop = "WinPath.foldersOnTop"
        static let showHiddenFiles = "WinPath.showHiddenFiles"
        static let defaultViewMode = "WinPath.defaultViewMode"
        static let deleteKeyMovesToTrash = "WinPath.deleteKeyMovesToTrash"
        static let appThemeStyle = "WinPath.appThemeStyle"
        static let appearanceMode = "WinPath.appearanceMode"
        static let shortcutStyle = "WinPath.shortcutStyle"
        static let terminalColorScheme = "WinPath.terminalColorScheme"
        static let terminalFontName = "WinPath.terminalFontName"
        static let terminalFontSize = "WinPath.terminalFontSize"
        static let terminalCursorStyle = "WinPath.terminalCursorStyle"
        static let terminalCursorBlink = "WinPath.terminalCursorBlink"
        static let terminalOptionAsMeta = "WinPath.terminalOptionAsMeta"
        static let listIconSize = "WinPath.listIconSize"
        static let sidebarIconSize = "WinPath.sidebarIconSize"
    }

    private let userDefaults: UserDefaults

    public var preferredTerminalBundleID: String {
        didSet { userDefaults.set(preferredTerminalBundleID, forKey: Keys.preferredTerminalBundleID) }
    }

    public var preferredEditorBundleID: String {
        didSet { userDefaults.set(preferredEditorBundleID, forKey: Keys.preferredEditorBundleID) }
    }

    public var foldersOnTop: Bool {
        didSet { userDefaults.set(foldersOnTop, forKey: Keys.foldersOnTop) }
    }

    public var showHiddenFiles: Bool {
        didSet { userDefaults.set(showHiddenFiles, forKey: Keys.showHiddenFiles) }
    }

    public var defaultViewMode: ViewMode {
        didSet { userDefaults.set(defaultViewMode.rawValue, forKey: Keys.defaultViewMode) }
    }

    public var deleteKeyMovesToTrash: Bool {
        didSet { userDefaults.set(deleteKeyMovesToTrash, forKey: Keys.deleteKeyMovesToTrash) }
    }

    public var appThemeStyle: AppThemeStyle {
        didSet { userDefaults.set(appThemeStyle.rawValue, forKey: Keys.appThemeStyle) }
    }

    public var appearanceMode: AppearanceMode {
        didSet { userDefaults.set(appearanceMode.rawValue, forKey: Keys.appearanceMode) }
    }

    public var shortcutStyle: ShortcutStyle {
        didSet { userDefaults.set(shortcutStyle.rawValue, forKey: Keys.shortcutStyle) }
    }

    public var terminalColorScheme: TerminalColorScheme {
        didSet { userDefaults.set(terminalColorScheme.rawValue, forKey: Keys.terminalColorScheme) }
    }

    public var terminalFontName: String {
        didSet { userDefaults.set(terminalFontName, forKey: Keys.terminalFontName) }
    }

    public var terminalFontSize: Double {
        didSet {
            let clamped = Self.clampTerminalFontSize(terminalFontSize)
            if terminalFontSize != clamped {
                terminalFontSize = clamped
                return
            }
            userDefaults.set(clamped, forKey: Keys.terminalFontSize)
        }
    }

    public var terminalCursorStyle: TerminalCursorStyle {
        didSet { userDefaults.set(terminalCursorStyle.rawValue, forKey: Keys.terminalCursorStyle) }
    }

    public var terminalCursorBlink: Bool {
        didSet { userDefaults.set(terminalCursorBlink, forKey: Keys.terminalCursorBlink) }
    }

    public var terminalOptionAsMeta: Bool {
        didSet { userDefaults.set(terminalOptionAsMeta, forKey: Keys.terminalOptionAsMeta) }
    }

    public var listIconSize: Double {
        didSet {
            let clamped = Self.clampListIconSize(listIconSize)
            if listIconSize != clamped {
                listIconSize = clamped
                return
            }
            userDefaults.set(clamped, forKey: Keys.listIconSize)
        }
    }

    public var sidebarIconSize: Double {
        didSet {
            let clamped = Self.clampSidebarIconSize(sidebarIconSize)
            if sidebarIconSize != clamped {
                sidebarIconSize = clamped
                return
            }
            userDefaults.set(clamped, forKey: Keys.sidebarIconSize)
        }
    }

    public init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults

        self.preferredTerminalBundleID = userDefaults.string(forKey: Keys.preferredTerminalBundleID)
            ?? "com.apple.Terminal"
        self.preferredEditorBundleID = userDefaults.string(forKey: Keys.preferredEditorBundleID)
            ?? "com.apple.TextEdit"
        self.foldersOnTop = userDefaults.object(forKey: Keys.foldersOnTop) as? Bool ?? true
        self.showHiddenFiles = userDefaults.object(forKey: Keys.showHiddenFiles) as? Bool ?? false
        if let rawMode = userDefaults.string(forKey: Keys.defaultViewMode),
           let mode = ViewMode(rawValue: rawMode) {
            self.defaultViewMode = mode
        } else {
            self.defaultViewMode = .list
        }
        self.deleteKeyMovesToTrash = userDefaults.object(forKey: Keys.deleteKeyMovesToTrash) as? Bool ?? true

        if let rawTheme = userDefaults.string(forKey: Keys.appThemeStyle),
           let theme = AppThemeStyle(rawValue: rawTheme) {
            self.appThemeStyle = theme
        } else {
            self.appThemeStyle = .macOS
        }

        if let rawAppearance = userDefaults.string(forKey: Keys.appearanceMode),
           let appearance = AppearanceMode(rawValue: rawAppearance) {
            self.appearanceMode = appearance
        } else {
            self.appearanceMode = .system
        }

        if let rawShortcut = userDefaults.string(forKey: Keys.shortcutStyle),
           let shortcut = ShortcutStyle(rawValue: rawShortcut) {
            self.shortcutStyle = shortcut
        } else {
            self.shortcutStyle = .macOS
        }

        if let rawTermScheme = userDefaults.string(forKey: Keys.terminalColorScheme),
           let termScheme = TerminalColorScheme(rawValue: rawTermScheme) {
            self.terminalColorScheme = termScheme
        } else {
            self.terminalColorScheme = .systemAdaptive
        }

        self.terminalFontName = userDefaults.string(forKey: Keys.terminalFontName)
            ?? Self.systemMonospaceFontName
        if let storedSize = userDefaults.object(forKey: Keys.terminalFontSize) as? Double {
            self.terminalFontSize = Self.clampTerminalFontSize(storedSize)
        } else {
            self.terminalFontSize = 12.5
        }

        if let rawCursor = userDefaults.string(forKey: Keys.terminalCursorStyle),
           let cursor = TerminalCursorStyle(rawValue: rawCursor) {
            self.terminalCursorStyle = cursor
        } else {
            self.terminalCursorStyle = .block
        }

        self.terminalCursorBlink = userDefaults.object(forKey: Keys.terminalCursorBlink) as? Bool ?? true
        self.terminalOptionAsMeta = userDefaults.object(forKey: Keys.terminalOptionAsMeta) as? Bool ?? true

        if let storedListIcon = userDefaults.object(forKey: Keys.listIconSize) as? Double {
            self.listIconSize = Self.clampListIconSize(storedListIcon)
        } else {
            self.listIconSize = Self.defaultListIconSize
        }

        if let storedSidebarIcon = userDefaults.object(forKey: Keys.sidebarIconSize) as? Double {
            self.sidebarIconSize = Self.clampSidebarIconSize(storedSidebarIcon)
        } else {
            self.sidebarIconSize = Self.defaultSidebarIconSize
        }
    }

    public static func clampTerminalFontSize(_ size: Double) -> Double {
        min(max(size, minTerminalFontSize), maxTerminalFontSize)
    }

    public static func clampListIconSize(_ size: Double) -> Double {
        min(max(size, minListIconSize), maxListIconSize)
    }

    public static func clampSidebarIconSize(_ size: Double) -> Double {
        min(max(size, minSidebarIconSize), maxSidebarIconSize)
    }

    public static func availableMonospaceFonts() -> [String] {
        var result: [String] = [systemMonospaceFontName]
        #if canImport(AppKit)
        let preferredOrder = [
            "SF Mono",
            "Menlo",
            "Monaco",
            "JetBrains Mono",
            "Fira Code",
            "MesloLGS NF",
            "Hack",
            "Cascadia Code",
            "Source Code Pro",
            "Iosevka",
            "Courier New",
            "Andale Mono"
        ]
        let availableFamilies = Set(NSFontManager.shared.availableFontFamilies)
        for family in preferredOrder where availableFamilies.contains(family) {
            if !result.contains(family) {
                result.append(family)
            }
        }
        #endif
        return result
    }

    public static func installedTerminals() -> [ExternalAppOption] {
        let candidates: [(bundleID: String, fallbackName: String)] = [
            ("com.apple.Terminal", "Terminal"),
            ("com.googlecode.iterm2", "iTerm"),
            ("dev.warp.Warp-Stable", "Warp"),
            ("com.mitchellh.ghostty", "Ghostty"),
            ("net.kovidgoyal.kitty", "kitty"),
            ("org.alacritty", "Alacritty"),
            ("com.github.wez.wezterm", "WezTerm")
        ]
        return detectInstalledApps(from: candidates)
    }

    public static func installedEditors() -> [ExternalAppOption] {
        let candidates: [(bundleID: String, fallbackName: String)] = [
            ("com.microsoft.VSCode", "Visual Studio Code"),
            ("com.todesktop.230313mzl4w4u92", "Cursor"),
            ("dev.zed.Zed", "Zed"),
            ("com.sublimetext.4", "Sublime Text"),
            ("com.apple.dt.Xcode", "Xcode"),
            ("com.apple.TextEdit", "TextEdit"),
            ("com.barebones.bbedit", "BBEdit"),
            ("com.panic.Nova", "Nova")
        ]
        return detectInstalledApps(from: candidates)
    }

    private static func detectInstalledApps(
        from candidates: [(bundleID: String, fallbackName: String)]
    ) -> [ExternalAppOption] {
        #if canImport(AppKit)
        return candidates.compactMap { candidate in
            guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: candidate.bundleID) else {
                return nil
            }
            let displayName = FileManager.default.displayName(atPath: appURL.path(percentEncoded: false))
            let cleanedName = displayName.hasSuffix(".app")
                ? String(displayName.dropLast(4))
                : (displayName.isEmpty ? candidate.fallbackName : displayName)
            return ExternalAppOption(
                bundleIdentifier: candidate.bundleID,
                name: cleanedName,
                appURL: appURL
            )
        }
        #else
        return candidates.map {
            ExternalAppOption(bundleIdentifier: $0.bundleID, name: $0.fallbackName, appURL: nil)
        }
        #endif
    }
}
