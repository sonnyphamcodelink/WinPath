import AppKit
import Foundation
import MacExplorerCore
import SwiftUI

struct SettingsView: View {
    let sharedState: SharedAppState
    @State private var selectedTab: Int

    init(sharedState: SharedAppState, initialTab: Int = 0) {
        self.sharedState = sharedState
        _selectedTab = State(initialValue: initialTab)
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            GeneralSettingsTab(preferences: sharedState.preferences)
                .tabItem {
                    Label("General", systemImage: "gearshape")
                }
                .tag(0)

            AppearanceSettingsTab(preferences: sharedState.preferences)
                .tabItem {
                    Label("Appearance", systemImage: "paintbrush")
                }
                .tag(1)

            #if DIRECT_BUILD
            TerminalSettingsTab(preferences: sharedState.preferences)
                .tabItem {
                    Label("Terminal", systemImage: "terminal")
                }
                .tag(2)
            #endif

            ExternalAppsSettingsTab(preferences: sharedState.preferences)
                .tabItem {
                    Label("External Apps", systemImage: "app.badge")
                }
                .tag(3)

            SystemIntegrationSettingsTab(sharedState: sharedState)
                .tabItem {
                    Label("System Integration", systemImage: "puzzlepiece.extension")
                }
                .tag(4)
        }
        .frame(width: 580, height: 580)
    }
}

// MARK: - General Tab (Browsing + Shortcut Style + Deletion)

private struct GeneralSettingsTab: View {
    @Bindable var preferences: AppPreferences

    @State private var launchAtLoginEnabled: Bool = LaunchAtLoginManager.shared.isEnabled
    @State private var launchAtLoginRequiresApproval: Bool = LaunchAtLoginManager.shared.requiresApproval
    @State private var launchAtLoginError: String? = nil

    var body: some View {
        Form {
            Section("Startup") {
                Toggle(
                    "Open WinPath at login",
                    isOn: Binding(
                        get: { launchAtLoginEnabled },
                        set: { enabled in
                            updateLaunchAtLogin(enabled)
                        }
                    )
                )

                if launchAtLoginRequiresApproval {
                    HStack(spacing: 8) {
                        Label(
                            "Approval required in System Settings → Login Items.",
                            systemImage: "exclamationmark.triangle.fill"
                        )
                        .font(.caption)
                        .foregroundStyle(.orange)
                        Spacer()
                        Button("Open Settings…") {
                            LaunchAtLoginManager.shared.openLoginItemsSettings()
                        }
                        .controlSize(.small)
                    }
                }

                if let launchAtLoginError {
                    Label(launchAtLoginError, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            Section("Browsing & Sorting") {
                Toggle("Folders on top", isOn: $preferences.foldersOnTop)
                Toggle("Show hidden files", isOn: $preferences.showHiddenFiles)

                Picker("Default View", selection: $preferences.defaultViewMode) {
                    Text("List").tag(ViewMode.list)
                    Text("Grid").tag(ViewMode.grid)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 200)
            }

            Section("Keyboard & Shortcuts") {
                Picker("Shortcut Style", selection: $preferences.shortcutStyle) {
                    ForEach(ShortcutStyle.allCases) { style in
                        Text(style.displayName).tag(style)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 260)

                shortcutSummaryGrid(for: preferences.shortcutStyle)
                    .padding(.vertical, 4)

                Toggle("Delete key moves selected items to Trash", isOn: $preferences.deleteKeyMovesToTrash)
                Text("⌘⌫ always moves selected items to Trash. ⌘⌥⌫ prompts before permanently deleting.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding(8)
        .onAppear {
            refreshLaunchAtLoginStatus()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshLaunchAtLoginStatus()
        }
    }

    private func refreshLaunchAtLoginStatus() {
        launchAtLoginEnabled = LaunchAtLoginManager.shared.isEnabled
        launchAtLoginRequiresApproval = LaunchAtLoginManager.shared.requiresApproval
    }

    private func updateLaunchAtLogin(_ enabled: Bool) {
        launchAtLoginError = nil
        do {
            try LaunchAtLoginManager.shared.setEnabled(enabled)
            refreshLaunchAtLoginStatus()
        } catch {
            refreshLaunchAtLoginStatus()
            launchAtLoginError = error.localizedDescription
        }
    }

    @ViewBuilder
    private func shortcutSummaryGrid(for style: ShortcutStyle) -> some View {
        let rows: [(String, String)] = {
            switch style {
            case .windows:
                return [
                    ("Open selected", "Return / Enter or ⌘O"),
                    ("Rename item", "F2"),
                    ("Enclosing folder", "Backspace or ⌘↑"),
                    ("Back / Forward", "⌥← / ⌥→ or ⌘[ / ⌘]")
                ]
            case .macOS:
                return [
                    ("Open selected", "⌘O or ⌘↓"),
                    ("Rename item", "Return / Enter"),
                    ("Enclosing folder", "⌘↑"),
                    ("Back / Forward", "⌘[ / ⌘]")
                ]
            }
        }()

        VStack(alignment: .leading, spacing: 4) {
            ForEach(rows, id: \.0) { action, keys in
                HStack {
                    Text(action)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(keys)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(Color.primary.opacity(0.06))
                        )
                }
            }
        }
    }
}

// MARK: - Appearance Tab (OS Themes: macOS / Windows / Ubuntu + Light/Dark Mode)

private struct AppearanceSettingsTab: View {
    @Bindable var preferences: AppPreferences
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Form {
            Section("Theme (Icons & Colors)") {
                HStack(spacing: 12) {
                    ForEach(AppThemeStyle.allCases) { style in
                        ThemeOptionCard(
                            style: style,
                            colorScheme: preferences.appearanceMode.preferredColorScheme ?? colorScheme,
                            isSelected: preferences.appThemeStyle == style
                        ) {
                            preferences.appThemeStyle = style
                        }
                    }
                }
                .padding(.vertical, 4)

                Text("Applies OS-inspired accent colors, toolbar surfaces, sidebar icons, and folder icons. App bundles and document previews keep their native macOS icons.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Color Mode") {
                Picker("Appearance", selection: $preferences.appearanceMode) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 260)
            }

            Section("Icon Sizes") {
                HStack {
                    Text("List View Icons")
                    Spacer()
                    Slider(
                        value: $preferences.listIconSize,
                        in: AppPreferences.minListIconSize...AppPreferences.maxListIconSize,
                        step: 2
                    )
                    .frame(width: 180)
                    Text("\(Int(preferences.listIconSize)) px")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 44, alignment: .trailing)
                }

                HStack {
                    Text("Sidebar Icons")
                    Spacer()
                    Slider(
                        value: $preferences.sidebarIconSize,
                        in: AppPreferences.minSidebarIconSize...AppPreferences.maxSidebarIconSize,
                        step: 1
                    )
                    .frame(width: 180)
                    Text("\(Int(preferences.sidebarIconSize)) px")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 44, alignment: .trailing)
                }

                if preferences.listIconSize != AppPreferences.defaultListIconSize
                    || preferences.sidebarIconSize != AppPreferences.defaultSidebarIconSize {
                    HStack {
                        Spacer()
                        Button("Reset Icon Sizes") {
                            preferences.listIconSize = AppPreferences.defaultListIconSize
                            preferences.sidebarIconSize = AppPreferences.defaultSidebarIconSize
                        }
                        .controlSize(.small)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding(8)
    }
}

private struct ThemeOptionCard: View {
    let style: AppThemeStyle
    let colorScheme: ColorScheme
    let isSelected: Bool
    let action: () -> Void

    private var previewTheme: AppTheme {
        AppTheme(style: style, colorScheme: colorScheme)
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                // Mini chrome + folder preview
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(previewTheme.topBarBackground)
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 0.75)
                        )

                    VStack(spacing: 6) {
                        HStack(spacing: 4) {
                            Image(systemName: previewTheme.toolbarSymbol(for: .back))
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Image(systemName: previewTheme.toolbarSymbol(for: .forward))
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                            RoundedRectangle(cornerRadius: previewTheme.addressBarCornerRadius * 0.5)
                                .fill(previewTheme.addressBarBackground)
                                .frame(height: 11)
                            Circle()
                                .fill(previewTheme.accentColor)
                                .frame(width: 7, height: 7)
                        }
                        .padding(.horizontal, 8)
                        .padding(.top, 7)

                        Image(nsImage: ThemedIconProvider.shared.previewFolderIcon(theme: style, size: 38))
                            .resizable()
                            .frame(width: 38, height: 38)
                            .padding(.bottom, 6)
                    }
                }
                .frame(height: 76)

                HStack(spacing: 5) {
                    Text(style.displayName)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.primary)
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(previewTheme.accentColor)
                    }
                }

                Text(style.subtitle)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(10)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isSelected ? previewTheme.accentColor.opacity(0.10) : Color(nsColor: .controlBackgroundColor).opacity(0.5))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(
                        isSelected ? previewTheme.accentColor : Color(nsColor: .separatorColor).opacity(0.6),
                        lineWidth: isSelected ? 1.75 : 1
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Terminal Styling Tab

#if DIRECT_BUILD
private struct TerminalSettingsTab: View {
    @Bindable var preferences: AppPreferences
    @Environment(\.colorScheme) private var colorScheme
    @State private var availableFonts: [String] = AppPreferences.availableMonospaceFonts()

    private var effectiveColorScheme: ColorScheme {
        preferences.appearanceMode.preferredColorScheme ?? colorScheme
    }

    private var styling: TerminalStylingConfig {
        TerminalStylingConfig(preferences: preferences)
    }

    private var palette: TerminalPaletteSnapshot {
        styling.resolvedPalette(for: effectiveColorScheme)
    }

    private var fontChoices: [String] {
        if availableFonts.contains(preferences.terminalFontName) {
            return availableFonts
        }
        return [preferences.terminalFontName] + availableFonts
    }

    var body: some View {
        Form {
            Section("Preview") {
                terminalPreview
            }

            Section("Colors & Typography") {
                Picker("Color Scheme", selection: $preferences.terminalColorScheme) {
                    ForEach(TerminalColorScheme.allCases) { scheme in
                        Text(scheme.displayName).tag(scheme)
                    }
                }

                Picker("Font Family", selection: $preferences.terminalFontName) {
                    ForEach(fontChoices, id: \.self) { fontName in
                        Text(fontName).tag(fontName)
                    }
                }

                HStack {
                    Text("Font Size")
                    Spacer()
                    Slider(
                        value: $preferences.terminalFontSize,
                        in: AppPreferences.minTerminalFontSize...AppPreferences.maxTerminalFontSize,
                        step: 0.5
                    )
                    .frame(width: 170)
                    Text(String(format: "%.1f pt", preferences.terminalFontSize))
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 52, alignment: .trailing)
                }
            }

            Section("Cursor & Input") {
                Picker("Cursor Style", selection: $preferences.terminalCursorStyle) {
                    ForEach(TerminalCursorStyle.allCases) { style in
                        Text(style.displayName).tag(style)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 240)

                Toggle("Blinking cursor", isOn: $preferences.terminalCursorBlink)
                Toggle("Use Option (⌥) as Meta key", isOn: $preferences.terminalOptionAsMeta)

                if BuildFlavor.isAppStore {
                    Text("Integrated terminal styling applies to the Direct build. In the Mac App Store build, the Terminal button opens your external terminal app.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .padding(8)
        .onAppear {
            availableFonts = AppPreferences.availableMonospaceFonts()
        }
    }

    private var terminalPreview: some View {
        let previewFont = Font(styling.resolvedNSFont())
        let green = ansiSwiftUIColor(index: 10)
        let blue = ansiSwiftUIColor(index: 12)
        let yellow = ansiSwiftUIColor(index: 11)

        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text("user@mac")
                    .foregroundStyle(green)
                Text("~/Projects/WinPath")
                    .foregroundStyle(blue)
                Text("% ls -la")
                    .foregroundStyle(palette.foregroundColor)
            }
            HStack(spacing: 12) {
                Text("Sources/")
                    .foregroundStyle(blue)
                Text("Makefile")
                    .foregroundStyle(yellow)
                Text("project.yml")
                    .foregroundStyle(palette.foregroundColor)
            }
            HStack(spacing: 4) {
                Text("user@mac")
                    .foregroundStyle(green)
                Text("~/Projects/WinPath %")
                    .foregroundStyle(palette.foregroundColor)
                cursorPreviewShape
            }
        }
        .font(previewFont)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(palette.backgroundColor)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1)
        )
    }

    @ViewBuilder
    private var cursorPreviewShape: some View {
        let h = CGFloat(max(10, preferences.terminalFontSize * 1.15))
        switch preferences.terminalCursorStyle {
        case .block:
            Rectangle()
                .fill(palette.cursorColor)
                .frame(width: max(6, CGFloat(preferences.terminalFontSize) * 0.58), height: h)
        case .underline:
            VStack {
                Spacer()
                Rectangle()
                    .fill(palette.cursorColor)
                    .frame(width: max(6, CGFloat(preferences.terminalFontSize) * 0.58), height: 2)
            }
            .frame(height: h)
        case .bar:
            Rectangle()
                .fill(palette.cursorColor)
                .frame(width: 2, height: h)
        }
    }

    private func ansiSwiftUIColor(index: Int) -> Color {
        guard palette.ansi16.indices.contains(index) else { return palette.foregroundColor }
        let rgb = palette.ansi16[index]
        return Color(
            red: Double(rgb.0) / 255.0,
            green: Double(rgb.1) / 255.0,
            blue: Double(rgb.2) / 255.0
        )
    }
}
#endif

// MARK: - External Apps Tab

private struct ExternalAppsSettingsTab: View {
    @Bindable var preferences: AppPreferences

    @State private var installedTerminals: [ExternalAppOption] = []
    @State private var installedEditors: [ExternalAppOption] = []

    private var terminalOptions: [ExternalAppOption] {
        ensureSelectionPresent(
            options: installedTerminals,
            selectedBundleID: preferences.preferredTerminalBundleID,
            fallbackName: "Terminal"
        )
    }

    private var editorOptions: [ExternalAppOption] {
        ensureSelectionPresent(
            options: installedEditors,
            selectedBundleID: preferences.preferredEditorBundleID,
            fallbackName: "TextEdit"
        )
    }

    var body: some View {
        Form {
            Section("Quick Launch Applications") {
                Picker("Preferred Terminal", selection: $preferences.preferredTerminalBundleID) {
                    ForEach(terminalOptions) { option in
                        HStack(spacing: 6) {
                            if let appURL = option.appURL {
                                Image(nsImage: appIcon(for: appURL))
                            }
                            Text(option.name)
                        }
                        .tag(option.bundleIdentifier)
                    }
                }

                Picker("Preferred Editor", selection: $preferences.preferredEditorBundleID) {
                    ForEach(editorOptions) { option in
                        HStack(spacing: 6) {
                            if let appURL = option.appURL {
                                Image(nsImage: appIcon(for: appURL))
                            }
                            Text(option.name)
                        }
                        .tag(option.bundleIdentifier)
                    }
                }
            }

            Section {
                Text(
                    BuildFlavor.isAppStore
                        ? "Used by the \"Open in Terminal\" button and the \"Open in Editor\" context menu action."
                        : "Used by the \"Open in External Terminal\" button and the \"Open in Editor\" context menu action."
                )
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding(8)
        .onAppear {
            installedTerminals = AppPreferences.installedTerminals()
            installedEditors = AppPreferences.installedEditors()
        }
    }

    private func ensureSelectionPresent(
        options: [ExternalAppOption],
        selectedBundleID: String,
        fallbackName: String
    ) -> [ExternalAppOption] {
        if options.contains(where: { $0.bundleIdentifier == selectedBundleID }) {
            return options
        }
        let fallback = ExternalAppOption(
            bundleIdentifier: selectedBundleID,
            name: selectedBundleID.split(separator: ".").last.map(String.init) ?? fallbackName,
            appURL: NSWorkspace.shared.urlForApplication(withBundleIdentifier: selectedBundleID)
        )
        return [fallback] + options
    }

    private func appIcon(for appURL: URL) -> NSImage {
        let icon = NSWorkspace.shared.icon(forFile: appURL.path(percentEncoded: false))
        icon.size = NSSize(width: 16, height: 16)
        return icon
    }
}

// MARK: - System Integration Tab

private struct SystemIntegrationSettingsTab: View {
    let sharedState: SharedAppState

    @State private var isDefaultFileViewer = ExternalAppLauncher.isDefaultFileViewer()
    @State private var statusMessage: String?
    @State private var errorMessage: String?
    @State private var authorizedRoots: [URL] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if !BuildFlavor.isAppStore {
                    directBuildSection
                } else {
                    appStoreBuildSection
                }

                servicesGuideSection
            }
            .padding(18)
        }
        .onAppear {
            isDefaultFileViewer = ExternalAppLauncher.isDefaultFileViewer()
            reloadAuthorizedRoots()
        }
        .onChange(of: sharedState.accessRevision) { _, _ in
            reloadAuthorizedRoots()
        }
    }

    // MARK: Direct Build Controls

    private var directBuildSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            GroupBox("Default File Viewer (NSFileViewer)") {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle(
                        "Set as Default File Viewer (NSFileViewer)",
                        isOn: Binding(
                            get: { isDefaultFileViewer },
                            set: { enabled in
                                applyDefaultFileViewerToggle(enabled)
                            }
                        )
                    )

                    Text("Makes \"Reveal in Finder\" in browsers, terminals, and third-party apps open in WinPath. Running apps may need to be relaunched to pick up this change.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    if let statusMessage {
                        Label(statusMessage, systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.green)
                    }

                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
                .padding(6)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            GroupBox("Finder Right-Click Extension") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Enable WinPathFinderExtension in System Settings to add \"Show in WinPath\" directly to Finder's context menu and toolbar.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Button("Open System Settings → Extensions…") {
                        openExtensionsSettings()
                    }
                }
                .padding(6)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // MARK: App Store Build Controls

    private var appStoreBuildSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Security-Scoped Bookmarks")
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        Button {
                            addAuthorizedFolder()
                        } label: {
                            Label("Add Folder…", systemImage: "plus")
                        }
                        .controlSize(.small)
                    }

                    if authorizedRoots.isEmpty {
                        Text("No folders have been authorized yet. Click \"Add Folder…\" to grant WinPath access to a folder.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 4)
                    } else {
                        VStack(spacing: 6) {
                            ForEach(authorizedRoots, id: \.self) { rootURL in
                                HStack(spacing: 8) {
                                    Image(nsImage: folderIcon(for: rootURL))
                                        .resizable()
                                        .frame(width: 18, height: 18)

                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(rootURL.lastPathComponent.isEmpty ? "/" : rootURL.lastPathComponent)
                                            .font(.system(size: 12, weight: .medium))
                                            .lineLimit(1)
                                        Text(rootURL.path(percentEncoded: false))
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }

                                    Spacer(minLength: 8)

                                    Button("Remove", role: .destructive) {
                                        sharedState.accessManager.removeBookmark(for: rootURL)
                                        sharedState.notifyAccessChanged()
                                        reloadAuthorizedRoots()
                                    }
                                    .controlSize(.small)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(Color(nsColor: .controlBackgroundColor))
                                )
                            }
                        }
                    }

                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
                .padding(6)
                .frame(maxWidth: .infinity, alignment: .leading)
            } label: {
                Text("Authorized Folders")
            }
        }
    }

    // MARK: Shared Services Guide

    private var servicesGuideSection: some View {
        GroupBox("macOS Services (Show in WinPath)") {
            VStack(alignment: .leading, spacing: 6) {
                Text("Right-click any file, folder, or selected path text in Finder or other apps and choose Services → Show in WinPath (or Show Path in WinPath).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Text("You can also assign a global keyboard shortcut in System Settings → Keyboard → Keyboard Shortcuts → Services.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(6)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Actions

    private func applyDefaultFileViewerToggle(_ enabled: Bool) {
        statusMessage = nil
        errorMessage = nil
        do {
            try ExternalAppLauncher.setAsDefaultFileViewer(enabled)
            isDefaultFileViewer = ExternalAppLauncher.isDefaultFileViewer()
            statusMessage = enabled
                ? "WinPath is now configured as the default file viewer."
                : "Restored Finder as the default file viewer."
        } catch {
            isDefaultFileViewer = ExternalAppLauncher.isDefaultFileViewer()
            errorMessage = error.localizedDescription
        }
    }

    private func openExtensionsSettings() {
        let candidates = [
            "x-apple.systempreferences:com.apple.ExtensionsPreferences",
            "x-apple.systempreferences:com.apple.LoginItems-Settings.extension"
        ]
        for raw in candidates {
            if let url = URL(string: raw), NSWorkspace.shared.open(url) {
                return
            }
        }
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/System Settings.app"))
    }

    private func addAuthorizedFolder() {
        errorMessage = nil
        let panel = NSOpenPanel()
        panel.title = "Add Authorized Folder"
        panel.message = "Select a folder to grant WinPath persistent access."
        panel.prompt = "Grant Access"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.directoryURL = BuildFlavor.realUserHomeDirectoryURL

        if panel.runModal() == .OK {
            for url in panel.urls {
                do {
                    try sharedState.accessManager.storeBookmark(for: url)
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
            sharedState.notifyAccessChanged()
            reloadAuthorizedRoots()
        }
    }

    private func reloadAuthorizedRoots() {
        authorizedRoots = sharedState.accessManager.authorizedRoots()
    }

    private func folderIcon(for url: URL) -> NSImage {
        let icon = NSWorkspace.shared.icon(forFile: url.path(percentEncoded: false))
        icon.size = NSSize(width: 18, height: 18)
        return icon
    }
}
