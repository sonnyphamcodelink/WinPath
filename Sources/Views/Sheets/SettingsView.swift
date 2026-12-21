import AppKit
import Foundation
import MacExplorerCore
import SwiftUI

struct SettingsView: View {
    let sharedState: SharedAppState

    var body: some View {
        TabView {
            GeneralSettingsTab(preferences: sharedState.preferences)
                .tabItem {
                    Label("General", systemImage: "gearshape")
                }

            ExternalAppsSettingsTab(preferences: sharedState.preferences)
                .tabItem {
                    Label("External Apps", systemImage: "terminal")
                }

            SystemIntegrationSettingsTab(sharedState: sharedState)
                .tabItem {
                    Label("System Integration", systemImage: "puzzlepiece.extension")
                }
        }
        .frame(width: 540, height: 420)
    }
}

// MARK: - General Tab

private struct GeneralSettingsTab: View {
    @Bindable var preferences: AppPreferences

    var body: some View {
        Form {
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

            Section("Keyboard & Deletion") {
                Toggle("Delete key moves selected items to Trash", isOn: $preferences.deleteKeyMovesToTrash)
                Text("⌘⌫ always moves selected items to Trash. ⌘⌥⌫ prompts before permanently deleting.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding(8)
    }
}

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
                Text("Used by the top toolbar quick-launch buttons and the \"Open in Terminal\" / \"Open in Editor\" context menu actions.")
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
    @State private var copiedCommand = false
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

                    Text("Makes \"Reveal in Finder\" in browsers, terminals, and third-party apps open in MacExplorer. Running apps may need to be relaunched to pick up this change.")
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
                    Text("Enable MacExplorerFinderExtension in System Settings to add \"Show in MacExplorer\" directly to Finder's context menu and toolbar.")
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
            GroupBox("Default File Viewer (NSFileViewer)") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Because the Mac App Store build runs inside the macOS App Sandbox, MacExplorer cannot change global defaults automatically. To set MacExplorer as your default file viewer, copy and run this command in Terminal:")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 8) {
                        Text(ExternalAppLauncher.manualFileViewerCommand)
                            .font(.system(size: 11.5, design: .monospaced))
                            .textSelection(.enabled)
                            .lineLimit(2)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color(nsColor: .textBackgroundColor))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1)
                            )

                        Button {
                            copyManualFileViewerCommand()
                        } label: {
                            Label(
                                copiedCommand ? "Copied" : "Copy",
                                systemImage: copiedCommand ? "checkmark" : "doc.on.doc"
                            )
                        }
                    }

                    Text("To restore Finder later, run: defaults delete -g NSFileViewer")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(6)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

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
                        Text("No folders have been authorized yet. Click \"Add Folder…\" to grant MacExplorer access to a folder.")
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
        GroupBox("macOS Services (Show in MacExplorer)") {
            VStack(alignment: .leading, spacing: 6) {
                Text("Right-click any file, folder, or selected path text in Finder or other apps and choose Services → Show in MacExplorer (or Show Path in MacExplorer).")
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
                ? "MacExplorer is now configured as the default file viewer."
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

    private func copyManualFileViewerCommand() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(ExternalAppLauncher.manualFileViewerCommand, forType: .string)
        copiedCommand = true
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            copiedCommand = false
        }
    }

    private func addAuthorizedFolder() {
        errorMessage = nil
        let panel = NSOpenPanel()
        panel.title = "Add Authorized Folder"
        panel.message = "Select a folder to grant MacExplorer persistent access."
        panel.prompt = "Grant Access"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser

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
