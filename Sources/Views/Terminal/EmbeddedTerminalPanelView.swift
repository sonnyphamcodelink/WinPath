import AppKit
import Foundation
import MacExplorerCore
import Observation
import SwiftUI

#if DIRECT_BUILD
import SwiftTerm
#endif

// MARK: - Shared Terminal Styling Config & Palettes (used by both Terminal and Settings preview)

struct TerminalPaletteSnapshot: Sendable {
    let backgroundRGB: (Double, Double, Double)
    let foregroundRGB: (Double, Double, Double)
    let cursorRGB: (Double, Double, Double)
    let ansi16: [(UInt16, UInt16, UInt16)]

    var backgroundNSColor: NSColor {
        NSColor(srgbRed: backgroundRGB.0, green: backgroundRGB.1, blue: backgroundRGB.2, alpha: 1.0)
    }

    var foregroundNSColor: NSColor {
        NSColor(srgbRed: foregroundRGB.0, green: foregroundRGB.1, blue: foregroundRGB.2, alpha: 1.0)
    }

    var cursorNSColor: NSColor {
        NSColor(srgbRed: cursorRGB.0, green: cursorRGB.1, blue: cursorRGB.2, alpha: 1.0)
    }

    var backgroundColor: SwiftUI.Color {
        SwiftUI.Color(nsColor: backgroundNSColor)
    }

    var foregroundColor: SwiftUI.Color {
        SwiftUI.Color(nsColor: foregroundNSColor)
    }

    var cursorColor: SwiftUI.Color {
        SwiftUI.Color(nsColor: cursorNSColor)
    }
}

struct TerminalStylingConfig: Equatable, Sendable {
    let colorScheme: MacExplorerCore.TerminalColorScheme
    let fontName: String
    let fontSize: Double
    let cursorStyle: TerminalCursorStyle
    let cursorBlink: Bool
    let optionAsMeta: Bool

    @MainActor
    init(preferences: AppPreferences) {
        self.colorScheme = preferences.terminalColorScheme
        self.fontName = preferences.terminalFontName
        self.fontSize = preferences.terminalFontSize
        self.cursorStyle = preferences.terminalCursorStyle
        self.cursorBlink = preferences.terminalCursorBlink
        self.optionAsMeta = preferences.terminalOptionAsMeta
    }

    @MainActor
    func resolvedNSFont() -> NSFont {
        let size = CGFloat(AppPreferences.clampTerminalFontSize(fontSize))
        if fontName == AppPreferences.systemMonospaceFontName {
            return NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
        }
        if let direct = NSFont(name: fontName, size: size) {
            return direct
        }
        if let byFamily = NSFontManager.shared.font(withFamily: fontName, traits: [], weight: 5, size: size) {
            return byFamily
        }
        return NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
    }

    func resolvedPalette(for systemColorScheme: ColorScheme) -> TerminalPaletteSnapshot {
        switch colorScheme {
        case .systemAdaptive:
            return systemColorScheme == .dark ? Self.vsCodeDarkPalette : Self.lightPalette
        case .vsCodeDark:
            return Self.vsCodeDarkPalette
        case .ubuntuAubergine:
            return Self.ubuntuAuberginePalette
        case .dracula:
            return Self.draculaPalette
        case .solarizedDark:
            return Self.solarizedDarkPalette
        case .light:
            return Self.lightPalette
        }
    }

    private static let vsCodeDarkPalette = TerminalPaletteSnapshot(
        backgroundRGB: (0.118, 0.118, 0.125),
        foregroundRGB: (0.855, 0.867, 0.886),
        cursorRGB: (0.682, 0.722, 0.780),
        ansi16: [
            (0, 0, 0), (205, 49, 49), (13, 188, 121), (229, 229, 16),
            (36, 114, 200), (188, 63, 188), (17, 168, 205), (229, 229, 229),
            (102, 102, 102), (241, 76, 76), (35, 209, 139), (245, 245, 67),
            (59, 142, 234), (214, 112, 214), (41, 184, 219), (255, 255, 255)
        ]
    )

    private static let ubuntuAuberginePalette = TerminalPaletteSnapshot(
        backgroundRGB: (0.188, 0.039, 0.141), // #300A24
        foregroundRGB: (0.949, 0.949, 0.949),
        cursorRGB: (0.914, 0.329, 0.125),     // #E95420
        ansi16: [
            (46, 52, 54), (204, 0, 0), (78, 154, 6), (196, 160, 0),
            (52, 101, 164), (117, 80, 123), (6, 152, 154), (211, 215, 207),
            (85, 87, 83), (239, 41, 41), (138, 226, 52), (252, 233, 79),
            (114, 159, 207), (173, 127, 168), (52, 226, 226), (238, 238, 236)
        ]
    )

    private static let draculaPalette = TerminalPaletteSnapshot(
        backgroundRGB: (0.157, 0.165, 0.212), // #282A36
        foregroundRGB: (0.973, 0.973, 0.949), // #F8F8F2
        cursorRGB: (0.741, 0.576, 0.976),     // #BD93F9
        ansi16: [
            (33, 34, 44), (255, 85, 85), (80, 250, 123), (241, 250, 140),
            (189, 147, 249), (255, 121, 198), (139, 233, 253), (248, 248, 242),
            (98, 114, 164), (255, 110, 110), (105, 255, 148), (255, 255, 165),
            (214, 172, 255), (255, 146, 223), (164, 255, 255), (255, 255, 255)
        ]
    )

    private static let solarizedDarkPalette = TerminalPaletteSnapshot(
        backgroundRGB: (0.000, 0.169, 0.212), // #002B36
        foregroundRGB: (0.514, 0.580, 0.588), // #839496
        cursorRGB: (0.576, 0.631, 0.631),     // #93A1A1
        ansi16: [
            (7, 54, 66), (220, 50, 47), (133, 153, 0), (181, 137, 0),
            (38, 139, 210), (211, 54, 130), (42, 161, 152), (238, 232, 213),
            (0, 43, 54), (203, 75, 22), (88, 110, 117), (101, 123, 131),
            (131, 148, 150), (108, 113, 196), (147, 161, 161), (253, 246, 227)
        ]
    )

    private static let lightPalette = TerminalPaletteSnapshot(
        backgroundRGB: (0.980, 0.980, 0.988),
        foregroundRGB: (0.118, 0.129, 0.149),
        cursorRGB: (0.200, 0.220, 0.260),
        ansi16: [
            (0, 0, 0), (194, 54, 33), (37, 150, 72), (173, 127, 0),
            (0, 102, 204), (171, 56, 171), (14, 138, 158), (110, 114, 122),
            (102, 102, 102), (229, 57, 53), (46, 179, 89), (204, 153, 0),
            (26, 127, 230), (196, 77, 196), (20, 162, 184), (30, 33, 38)
        ]
    )
}

#if DIRECT_BUILD

// MARK: - Container NSView (hosts LocalProcessTerminalView + tracks firstResponder via KVO)

@MainActor
final class TerminalContainerView: NSView {
    let terminalView: LocalProcessTerminalView
    var onFocusChange: (() -> Void)?

    private var firstResponderObservation: NSKeyValueObservation?

    override init(frame frameRect: NSRect) {
        self.terminalView = LocalProcessTerminalView(frame: frameRect)
        super.init(frame: frameRect)
        terminalView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(terminalView)
        NSLayoutConstraint.activate([
            terminalView.leadingAnchor.constraint(equalTo: leadingAnchor),
            terminalView.trailingAnchor.constraint(equalTo: trailingAnchor),
            terminalView.topAnchor.constraint(equalTo: topAnchor),
            terminalView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        firstResponderObservation?.invalidate()
        firstResponderObservation = nil

        guard let window else {
            onFocusChange?()
            return
        }

        firstResponderObservation = window.observe(\.firstResponder, options: [.initial, .new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.onFocusChange?()
            }
        }
    }
}

// MARK: - Individual Terminal Tab Session

@MainActor
@Observable
final class TerminalTabSession: NSObject, Identifiable, LocalProcessTerminalViewDelegate {
    let id = UUID()
    private(set) var title: String = "zsh"
    private(set) var workingDirectory: URL? = nil
    private(set) var isRunning: Bool = false
    private(set) var lastExitCode: Int32? = nil
    private(set) var launchError: String? = nil

    @ObservationIgnored let containerView: TerminalContainerView
    @ObservationIgnored var onFocusChange: (() -> Void)?

    var terminalView: LocalProcessTerminalView {
        containerView.terminalView
    }

    override init() {
        self.containerView = TerminalContainerView(frame: NSRect(x: 0, y: 0, width: 640, height: 220))
        super.init()
        self.containerView.terminalView.processDelegate = self
        self.containerView.onFocusChange = { [weak self] in
            self?.onFocusChange?()
        }
    }

    func applyStyling(_ styling: TerminalStylingConfig, systemColorScheme: ColorScheme) {
        let view = terminalView
        let palette = styling.resolvedPalette(for: systemColorScheme)
        let font = styling.resolvedNSFont()
        if view.font != font {
            view.font = font
        }
        view.optionAsMetaKey = styling.optionAsMeta
        view.nativeBackgroundColor = palette.backgroundNSColor
        view.nativeForegroundColor = palette.foregroundNSColor
        view.caretColor = palette.cursorNSColor
        let ansiColors = palette.ansi16.map {
            SwiftTerm.Color(red8: $0.0, green8: $0.1, blue8: $0.2)
        }
        view.installColors(ansiColors)
        view.setCursorStyle(Self.swiftTermCursorStyle(styling.cursorStyle, blink: styling.cursorBlink))
    }

    func startShell(in directory: URL) {
        let targetDir = directory.standardizedFileURL
        let shellPath = Self.resolvedShellPath()
        let shellName = URL(fileURLWithPath: shellPath).lastPathComponent
        let env = Self.buildShellEnvironment()

        isRunning = true
        lastExitCode = nil
        launchError = nil
        workingDirectory = targetDir
        title = shellName

        terminalView.startProcess(
            executable: shellPath,
            args: [],
            environment: env,
            execName: "-\(shellName)",
            currentDirectory: targetDir.path(percentEncoded: false)
        )
    }

    func restartShell(in directory: URL) {
        if isRunning {
            terminalView.terminate()
        }
        terminalView.feed(text: "\u{1B}[2J\u{1B}[H")
        startShell(in: directory)
        focus()
    }

    func changeDirectory(to directory: URL) {
        let targetDir = directory.standardizedFileURL
        if !isRunning {
            startShell(in: targetDir)
            focus()
            return
        }

        let path = targetDir.path(percentEncoded: false)
        if workingDirectory?.standardizedFileURL.path(percentEncoded: false) == path {
            focus()
            return
        }

        workingDirectory = targetDir
        terminalView.send(txt: " cd \(Self.shellSingleQuoted(path))\r")
        focus()
    }

    func clearScreen() {
        if isRunning {
            terminalView.send([0x0C])
        } else {
            terminalView.feed(text: "\u{1B}[2J\u{1B}[H")
        }
        focus()
    }

    func focus() {
        let view = terminalView
        DispatchQueue.main.async { [weak view] in
            guard let view, let window = view.window else { return }
            if window.firstResponder !== view {
                window.makeFirstResponder(view)
            }
        }
    }

    func terminate() {
        if isRunning {
            terminalView.terminate()
        }
        isRunning = false
        onFocusChange?()
    }

    // MARK: - LocalProcessTerminalViewDelegate

    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}

    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            self.title = trimmed
        }
    }

    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {
        guard let directory, !directory.isEmpty else { return }
        if let url = URL(string: directory), url.isFileURL {
            workingDirectory = url.standardizedFileURL
        } else if directory.hasPrefix("/") {
            workingDirectory = URL(fileURLWithPath: directory).standardizedFileURL
        }
    }

    func processTerminated(source: TerminalView, exitCode: Int32?) {
        isRunning = false
        lastExitCode = exitCode
    }

    func processFailedToStart(source: TerminalView, error: LocalProcessError) {
        isRunning = false
        launchError = "\(error)"
    }

    // MARK: - Helpers

    private static func swiftTermCursorStyle(_ style: TerminalCursorStyle, blink: Bool) -> CursorStyle {
        switch (style, blink) {
        case (.block, true): return .blinkBlock
        case (.block, false): return .steadyBlock
        case (.underline, true): return .blinkUnderline
        case (.underline, false): return .steadyUnderline
        case (.bar, true): return .blinkBar
        case (.bar, false): return .steadyBar
        }
    }

    private static func resolvedShellPath() -> String {
        if let envShell = ProcessInfo.processInfo.environment["SHELL"],
           !envShell.isEmpty,
           FileManager.default.isExecutableFile(atPath: envShell) {
            return envShell
        }
        if FileManager.default.isExecutableFile(atPath: "/bin/zsh") {
            return "/bin/zsh"
        }
        return "/bin/bash"
    }

    private static func buildShellEnvironment() -> [String] {
        var env = ProcessInfo.processInfo.environment
        env["TERM"] = "xterm-256color"
        env["COLORTERM"] = "truecolor"
        env["TERM_PROGRAM"] = "WinPath"
        if env["LANG"] == nil {
            env["LANG"] = "en_US.UTF-8"
        }
        if env["HOME"] == nil {
            env["HOME"] = BuildFlavor.realUserHomeDirectoryURL.path(percentEncoded: false)
        }
        return env.map { "\($0.key)=\($0.value)" }
    }

    static func shellSingleQuoted(_ path: String) -> String {
        "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

// MARK: - Multi-Tab Terminal Session Controller

@MainActor
@Observable
final class EmbeddedTerminalController {
    private(set) var tabs: [TerminalTabSession] = []
    var activeTabID: UUID? = nil

    @ObservationIgnored var onFocusChange: (() -> Void)?
    @ObservationIgnored var onRequestHide: (() -> Void)?
    @ObservationIgnored private var pendingInitialDirectory: URL? = nil

    static func isTerminalResponder(_ responder: NSResponder?) -> Bool {
        responder is LocalProcessTerminalView
    }

    var activeTab: TerminalTabSession? {
        if let activeTabID, let match = tabs.first(where: { $0.id == activeTabID }) {
            return match
        }
        return tabs.first
    }

    @discardableResult
    func ensureActiveTab(
        initialDirectory: URL,
        styling: TerminalStylingConfig,
        systemColorScheme: ColorScheme
    ) -> TerminalTabSession {
        if let existing = activeTab {
            existing.applyStyling(styling, systemColorScheme: systemColorScheme)
            return existing
        }
        let launchDir = pendingInitialDirectory ?? initialDirectory
        pendingInitialDirectory = nil
        return addTab(in: launchDir, styling: styling, systemColorScheme: systemColorScheme)
    }

    @discardableResult
    func addTab(
        in directory: URL,
        styling: TerminalStylingConfig,
        systemColorScheme: ColorScheme
    ) -> TerminalTabSession {
        let session = TerminalTabSession()
        session.onFocusChange = { [weak self] in
            self?.onFocusChange?()
        }
        session.applyStyling(styling, systemColorScheme: systemColorScheme)
        session.startShell(in: directory)
        tabs.append(session)
        activeTabID = session.id
        session.focus()
        return session
    }

    func selectTab(_ id: UUID) {
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        activeTabID = tab.id
        tab.focus()
    }

    func closeTab(_ id: UUID) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        let removed = tabs.remove(at: index)
        removed.terminate()

        if tabs.isEmpty {
            activeTabID = nil
            onFocusChange?()
            onRequestHide?()
        } else if activeTabID == id {
            let nextIndex = min(index, tabs.count - 1)
            activeTabID = tabs[nextIndex].id
            tabs[nextIndex].focus()
        }
    }

    func applyStyling(_ styling: TerminalStylingConfig, systemColorScheme: ColorScheme) {
        for tab in tabs {
            tab.applyStyling(styling, systemColorScheme: systemColorScheme)
        }
    }

    func changeDirectory(to directory: URL) {
        let target = directory.standardizedFileURL
        if let tab = activeTab {
            tab.changeDirectory(to: target)
        } else {
            pendingInitialDirectory = target
        }
    }

    func restartActiveTab(in directory: URL) {
        activeTab?.restartShell(in: directory)
    }

    func clearActiveTab() {
        activeTab?.clearScreen()
    }

    func focusTerminal() {
        activeTab?.focus()
    }

    func terminate() {
        for tab in tabs {
            tab.terminate()
        }
        tabs.removeAll()
        activeTabID = nil
        onFocusChange?()
    }
}

// MARK: - NSViewRepresentable Deck (instant zero-flicker tab switching)

private final class TerminalDeckView: NSView {
    private weak var currentHosted: NSView?

    func show(_ child: NSView) {
        guard currentHosted !== child else { return }
        currentHosted?.removeFromSuperview()
        child.translatesAutoresizingMaskIntoConstraints = false
        addSubview(child)
        NSLayoutConstraint.activate([
            child.leadingAnchor.constraint(equalTo: leadingAnchor),
            child.trailingAnchor.constraint(equalTo: trailingAnchor),
            child.topAnchor.constraint(equalTo: topAnchor),
            child.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        currentHosted = child
    }
}

private struct EmbeddedTerminalHostView: NSViewRepresentable {
    let controller: EmbeddedTerminalController
    let initialDirectory: URL
    let styling: TerminalStylingConfig
    let systemColorScheme: ColorScheme
    let focusNonce: Int
    let activeTabID: UUID?

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> TerminalDeckView {
        let deck = TerminalDeckView(frame: NSRect(x: 0, y: 0, width: 640, height: 220))
        let tab = controller.ensureActiveTab(
            initialDirectory: initialDirectory,
            styling: styling,
            systemColorScheme: systemColorScheme
        )
        deck.show(tab.containerView)
        context.coordinator.lastFocusNonce = focusNonce
        context.coordinator.lastActiveTabID = tab.id
        tab.focus()
        return deck
    }

    func updateNSView(_ nsView: TerminalDeckView, context: Context) {
        let tab = controller.ensureActiveTab(
            initialDirectory: initialDirectory,
            styling: styling,
            systemColorScheme: systemColorScheme
        )
        nsView.show(tab.containerView)
        controller.applyStyling(styling, systemColorScheme: systemColorScheme)

        if context.coordinator.lastFocusNonce != focusNonce || context.coordinator.lastActiveTabID != tab.id {
            context.coordinator.lastFocusNonce = focusNonce
            context.coordinator.lastActiveTabID = tab.id
            tab.focus()
        }
    }

    @MainActor
    final class Coordinator {
        var lastFocusNonce: Int = -1
        var lastActiveTabID: UUID? = nil
    }
}

// MARK: - VS Code-Style Bottom Terminal Panel with Tab Bar

struct EmbeddedTerminalPanelView: View {
    let controller: EmbeddedTerminalController
    let currentDirectory: URL
    let styling: TerminalStylingConfig
    let focusNonce: Int
    @Binding var panelHeight: CGFloat
    let minHeight: CGFloat
    let maxHeight: CGFloat
    let onOpenExternalTerminal: () -> Void
    let onClose: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.appTheme) private var appTheme
    @State private var dragStartHeight: CGFloat? = nil
    @State private var isHoveringResizeHandle: Bool = false
    @State private var didPushResizeCursor: Bool = false

    private var activeTab: TerminalTabSession? {
        controller.activeTab
    }

    private var currentFolderName: String {
        let name = currentDirectory.lastPathComponent
        return name.isEmpty ? "/" : name
    }

    private var terminalDirectoryMatchesBrowser: Bool {
        guard let termDir = activeTab?.workingDirectory else { return false }
        return termDir.standardizedFileURL.path(percentEncoded: false)
            == currentDirectory.standardizedFileURL.path(percentEncoded: false)
    }

    private var resolvedPalette: TerminalPaletteSnapshot {
        styling.resolvedPalette(for: colorScheme)
    }

    var body: some View {
        VStack(spacing: 0) {
            resizeHandle
            panelHeader
            Divider()

            ZStack(alignment: .bottomTrailing) {
                EmbeddedTerminalHostView(
                    controller: controller,
                    initialDirectory: currentDirectory,
                    styling: styling,
                    systemColorScheme: colorScheme,
                    focusNonce: focusNonce,
                    activeTabID: controller.activeTabID
                )
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background(resolvedPalette.backgroundColor)

                if let tab = activeTab, !tab.isRunning {
                    HStack(spacing: 8) {
                        Image(systemName: "info.circle")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Text(terminatedStatusText(for: tab))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                        Button("Restart Shell") {
                            tab.restartShell(in: currentDirectory)
                        }
                        .controlSize(.small)
                        .buttonStyle(.borderedProminent)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(SwiftUI.Color(nsColor: .controlBackgroundColor).opacity(0.95))
                            .shadow(color: SwiftUI.Color.black.opacity(0.18), radius: 6, y: 2)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(SwiftUI.Color(nsColor: .separatorColor).opacity(0.7), lineWidth: 1)
                    )
                    .padding(10)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(height: panelHeight)
        .background(resolvedPalette.backgroundColor)
    }

    private func terminatedStatusText(for tab: TerminalTabSession) -> String {
        if let error = tab.launchError {
            return "Shell failed to start: \(error)"
        }
        if let exitCode = tab.lastExitCode {
            return "Shell exited (code \(exitCode))"
        }
        return "Shell exited"
    }

    private var resizeHandle: some View {
        ZStack {
            Rectangle()
                .fill(isHoveringResizeHandle || dragStartHeight != nil
                    ? appTheme.accentColor.opacity(0.7)
                    : SwiftUI.Color(nsColor: .separatorColor))
                .frame(height: isHoveringResizeHandle || dragStartHeight != nil ? 2 : 1)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 6)
        .contentShape(Rectangle())
        .onHover { hovering in
            isHoveringResizeHandle = hovering
            if hovering {
                if !didPushResizeCursor {
                    NSCursor.resizeUpDown.push()
                    didPushResizeCursor = true
                }
            } else if didPushResizeCursor {
                NSCursor.pop()
                didPushResizeCursor = false
            }
        }
        .onDisappear {
            if didPushResizeCursor {
                NSCursor.pop()
                didPushResizeCursor = false
            }
        }
        .gesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    if dragStartHeight == nil {
                        dragStartHeight = panelHeight
                    }
                    let proposed = (dragStartHeight ?? panelHeight) - value.translation.height
                    panelHeight = min(max(proposed, minHeight), maxHeight)
                }
                .onEnded { _ in
                    dragStartHeight = nil
                }
        )
    }

    private var panelHeader: some View {
        HStack(spacing: 6) {
            // Multi-tab strip + New Tab (+) button
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 3) {
                    ForEach(Array(controller.tabs.enumerated()), id: \.element.id) { index, tab in
                        TerminalTabPill(
                            title: tabDisplayTitle(tab, index: index),
                            isActive: tab.id == activeTab?.id,
                            isRunning: tab.isRunning,
                            accentColor: appTheme.accentColor,
                            onSelect: {
                                controller.selectTab(tab.id)
                            },
                            onClose: {
                                controller.closeTab(tab.id)
                            }
                        )
                    }

                    TerminalHeaderIconButton(
                        systemImage: "plus",
                        help: "New Terminal Tab"
                    ) {
                        controller.addTab(
                            in: currentDirectory,
                            styling: styling,
                            systemColorScheme: colorScheme
                        )
                    }
                }
                .padding(.vertical, 2)
            }

            Spacer(minLength: 4)

            if !terminalDirectoryMatchesBrowser {
                Button {
                    controller.changeDirectory(to: currentDirectory)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.turn.down.right")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text("cd \(currentFolderName)")
                            .font(.system(size: 10.5, weight: .medium))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    .foregroundStyle(appTheme.accentColor)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Capsule()
                            .fill(appTheme.accentColor.opacity(0.14))
                    )
                }
                .buttonStyle(.plain)
                .help("Change active terminal directory to \(currentDirectory.path(percentEncoded: false))")
            }

            HStack(spacing: 2) {
                TerminalHeaderIconButton(
                    systemImage: "eraser",
                    help: "Clear Terminal"
                ) {
                    controller.clearActiveTab()
                }

                TerminalHeaderIconButton(
                    systemImage: "arrow.clockwise",
                    help: "Restart Shell in Current Folder"
                ) {
                    controller.restartActiveTab(in: currentDirectory)
                }

                TerminalHeaderIconButton(
                    systemImage: "arrow.up.forward.square",
                    help: "Open in External Terminal App"
                ) {
                    onOpenExternalTerminal()
                }

                Divider()
                    .frame(height: 12)
                    .padding(.horizontal, 3)

                TerminalHeaderIconButton(
                    systemImage: "xmark",
                    help: "Hide Terminal (⌃`)"
                ) {
                    onClose()
                }
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 29)
        .background(appTheme.commandStripBackground)
    }

    private func tabDisplayTitle(_ tab: TerminalTabSession, index: Int) -> String {
        let base = tab.title
        if let dirName = tab.workingDirectory?.lastPathComponent, !dirName.isEmpty,
           !base.localizedCaseInsensitiveContains(dirName) {
            return "\(base) — \(dirName)"
        }
        return controller.tabs.count > 1 && base == "zsh" ? "zsh \(index + 1)" : base
    }
}

private struct TerminalTabPill: View {
    let title: String
    let isActive: Bool
    let isRunning: Bool
    let accentColor: SwiftUI.Color
    let onSelect: () -> Void
    let onClose: () -> Void

    @State private var isHovering = false
    @State private var isHoveringClose = false

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "terminal")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(isActive ? accentColor : .secondary)

            Text(title)
                .font(.system(size: 11, weight: isActive ? .semibold : .regular))
                .foregroundStyle(isActive ? .primary : .secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 160, alignment: .leading)

            if !isRunning {
                Circle()
                    .fill(SwiftUI.Color.orange)
                    .frame(width: 5, height: 5)
            }

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(isHoveringClose ? .primary : .secondary)
                    .frame(width: 14, height: 14)
                    .background(
                        Circle()
                            .fill(isHoveringClose ? SwiftUI.Color.primary.opacity(0.14) : SwiftUI.Color.clear)
                    )
            }
            .buttonStyle(.plain)
            .opacity(isActive || isHovering ? 1.0 : 0.35)
            .help("Close Tab")
            .onHover { hovering in
                isHoveringClose = hovering
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, 5)
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(
                    isActive
                        ? SwiftUI.Color(nsColor: .textBackgroundColor).opacity(0.9)
                        : (isHovering ? SwiftUI.Color.primary.opacity(0.07) : SwiftUI.Color.clear)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .strokeBorder(
                    isActive ? accentColor.opacity(0.45) : SwiftUI.Color.clear,
                    lineWidth: 1
                )
        )
        .contentShape(Rectangle())
        .onTapGesture {
            onSelect()
        }
        .onHover { hovering in
            isHovering = hovering
        }
    }
}

private struct TerminalHeaderIconButton: View {
    let systemImage: String
    let help: String
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 22, height: 20)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(isHovering ? SwiftUI.Color.primary.opacity(0.08) : SwiftUI.Color.clear)
                )
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { hovering in
            isHovering = hovering
        }
    }
}

#else

// MARK: - AppStore Fallback Stub (no embedded PTY shell in sandboxed build)

@MainActor
@Observable
final class EmbeddedTerminalController {
    var onFocusChange: (() -> Void)?
    var onRequestHide: (() -> Void)?
    static func isTerminalResponder(_ responder: NSResponder?) -> Bool { false }
    func changeDirectory(to directory: URL) {}
    func focusTerminal() {}
    func terminate() {}
}

#endif
