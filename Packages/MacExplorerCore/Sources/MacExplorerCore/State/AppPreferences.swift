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
    private enum Keys {
        static let preferredTerminalBundleID = "MacExplorer.preferredTerminalBundleID"
        static let preferredEditorBundleID = "MacExplorer.preferredEditorBundleID"
        static let foldersOnTop = "MacExplorer.foldersOnTop"
        static let showHiddenFiles = "MacExplorer.showHiddenFiles"
        static let defaultViewMode = "MacExplorer.defaultViewMode"
        static let deleteKeyMovesToTrash = "MacExplorer.deleteKeyMovesToTrash"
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
