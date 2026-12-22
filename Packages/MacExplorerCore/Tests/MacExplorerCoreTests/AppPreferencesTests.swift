import Foundation
import XCTest
@testable import MacExplorerCore

final class AppPreferencesTests: XCTestCase {
    private var suiteName: String!
    private var userDefaults: UserDefaults!

    override func setUpWithError() throws {
        try super.setUpWithError()
        suiteName = "WinPathAppPreferencesTests.\(UUID().uuidString)"
        userDefaults = UserDefaults(suiteName: suiteName)
        userDefaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDownWithError() throws {
        if let suiteName {
            userDefaults?.removePersistentDomain(forName: suiteName)
        }
        try super.tearDownWithError()
    }

    @MainActor
    func testThemeTerminalAndShortcutPreferencesPersistAndClamp() {
        let prefs = AppPreferences(userDefaults: userDefaults)

        // Defaults
        XCTAssertEqual(prefs.appThemeStyle, .macOS)
        XCTAssertEqual(prefs.appearanceMode, .system)
        XCTAssertEqual(prefs.shortcutStyle, .macOS)
        XCTAssertEqual(prefs.terminalColorScheme, .systemAdaptive)
        XCTAssertEqual(prefs.terminalFontName, AppPreferences.systemMonospaceFontName)
        XCTAssertEqual(prefs.terminalFontSize, 12.5)
        XCTAssertEqual(prefs.terminalCursorStyle, .block)
        XCTAssertTrue(prefs.terminalCursorBlink)
        XCTAssertTrue(prefs.terminalOptionAsMeta)
        XCTAssertEqual(prefs.listIconSize, AppPreferences.defaultListIconSize)
        XCTAssertEqual(prefs.sidebarIconSize, AppPreferences.defaultSidebarIconSize)

        // Mutate and test font-size clamping
        prefs.appThemeStyle = .ubuntu
        prefs.appearanceMode = .dark
        prefs.shortcutStyle = .windows
        prefs.terminalColorScheme = .ubuntuAubergine
        prefs.terminalFontName = "Menlo"
        prefs.terminalFontSize = 99.0
        XCTAssertEqual(prefs.terminalFontSize, AppPreferences.maxTerminalFontSize)
        prefs.terminalFontSize = 4.0
        XCTAssertEqual(prefs.terminalFontSize, AppPreferences.minTerminalFontSize)
        prefs.terminalFontSize = 14.0
        prefs.terminalCursorStyle = .bar
        prefs.terminalCursorBlink = false
        prefs.terminalOptionAsMeta = false
        prefs.listIconSize = 100.0
        XCTAssertEqual(prefs.listIconSize, AppPreferences.maxListIconSize)
        prefs.listIconSize = 2.0
        XCTAssertEqual(prefs.listIconSize, AppPreferences.minListIconSize)
        prefs.listIconSize = 26.0

        prefs.sidebarIconSize = 80.0
        XCTAssertEqual(prefs.sidebarIconSize, AppPreferences.maxSidebarIconSize)
        prefs.sidebarIconSize = 1.0
        XCTAssertEqual(prefs.sidebarIconSize, AppPreferences.minSidebarIconSize)
        prefs.sidebarIconSize = 18.0

        // Reload fresh instance from same UserDefaults suite
        let reloaded = AppPreferences(userDefaults: userDefaults)
        XCTAssertEqual(reloaded.appThemeStyle, .ubuntu)
        XCTAssertEqual(reloaded.appearanceMode, .dark)
        XCTAssertEqual(reloaded.shortcutStyle, .windows)
        XCTAssertEqual(reloaded.terminalColorScheme, .ubuntuAubergine)
        XCTAssertEqual(reloaded.terminalFontName, "Menlo")
        XCTAssertEqual(reloaded.terminalFontSize, 14.0)
        XCTAssertEqual(reloaded.terminalCursorStyle, .bar)
        XCTAssertFalse(reloaded.terminalCursorBlink)
        XCTAssertFalse(reloaded.terminalOptionAsMeta)
        XCTAssertEqual(reloaded.listIconSize, 26.0)
        XCTAssertEqual(reloaded.sidebarIconSize, 18.0)
    }
}
