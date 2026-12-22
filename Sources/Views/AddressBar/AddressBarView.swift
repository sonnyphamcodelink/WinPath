import AppKit
import Foundation
import MacExplorerCore
import SwiftUI

struct AddressBarView: View {
    let currentURL: URL
    var isShowingRecents: Bool = false
    @Binding var isEditing: Bool
    let onNavigateDirectory: (URL) -> Void
    let onRequestSandboxAccess: (URL) -> Void
    let loadSubfolders: (URL) -> [URL]
    let autocompletePaths: (String) -> [URL]
    let submitPath: (_ rawInput: String, _ revealInParent: Bool) -> ExplorerViewModel.AddressBarSubmitResult
    let isNavigableDirectory: (URL) -> Bool
    var hasAccess: ((URL) -> Bool)? = nil

    @Environment(\.appTheme) private var appTheme
    @State private var editText: String = ""
    @State private var suggestions: [URL] = []
    @State private var highlightedIndex: Int? = nil
    @State private var hoveredIndex: Int? = nil
    @State private var errorMessage: String? = nil
    @State private var selectAllNonce: Int = 0
    @State private var errorDismissTask: Task<Void, Never>? = nil
    @State private var isSelectingSuggestion: Bool = false
    @State private var hasPreparedEditMode: Bool = false

    private var segments: [BreadcrumbSegment] {
        BreadcrumbBuilder.build(
            for: currentURL,
            homeURL: BuildFlavor.realUserHomeDirectoryURL
        )
    }

    var body: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: appTheme.addressBarCornerRadius, style: .continuous)
                .fill(appTheme.addressBarBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: appTheme.addressBarCornerRadius, style: .continuous)
                        .strokeBorder(
                            isEditing
                                ? appTheme.accentColor.opacity(0.85)
                                : Color(nsColor: .separatorColor).opacity(0.75),
                            lineWidth: isEditing ? 1.5 : 1
                        )
                )

            if isEditing {
                editModeContent
            } else {
                breadcrumbModeContent
            }
        }
        .frame(height: 28)
        .overlay(alignment: .topLeading) {
            dropdownOverlay
                .offset(y: 32)
        }
        .onChange(of: isEditing) { _, nowEditing in
            if nowEditing {
                if !hasPreparedEditMode {
                    prepareEditMode()
                }
            } else {
                cleanupEditMode()
            }
        }
        .onChange(of: currentURL) { _, _ in
            if isEditing {
                editText = currentURL.path(percentEncoded: false)
                selectAllNonce &+= 1
                updateSuggestions(for: editText)
            }
        }
    }

    // MARK: - Breadcrumb Mode

    private var breadcrumbModeContent: some View {
        HStack(spacing: 0) {
            if isShowingRecents {
                Image(systemName: "clock")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(appTheme.accentColor)
                    .padding(.leading, 8)
                    .padding(.trailing, 6)

                Text("Recents")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.primary)
            } else {
                leadingLocationIcon
                    .padding(.leading, 8)
                    .padding(.trailing, 4)

                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 0) {
                            ForEach(Array(segments.enumerated()), id: \.element.id) { index, segment in
                                BreadcrumbSegmentButton(
                                    title: segment.title,
                                    isLast: index == segments.count - 1
                                ) {
                                    navigateOrRequestAccess(segment.url)
                                }
                                .id(segment.id)

                                BreadcrumbChevronMenuButton(
                                    loadSubfolders: { loadSubfolders(segment.url) },
                                    onSelectFolder: { folderURL in
                                        navigateOrRequestAccess(folderURL)
                                    }
                                )
                                .frame(width: 16, height: 22)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .onChange(of: currentURL) { _, _ in
                        if let lastID = segments.last?.id {
                            proxy.scrollTo(lastID, anchor: .trailing)
                        }
                    }
                }
            }

            // Trailing empty space inside the clickable bar enters Windows-style Edit Mode
            Color.clear
                .frame(minWidth: 28, maxWidth: .infinity, maxHeight: .infinity)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            enterEditMode()
        }
    }

    private var leadingLocationIcon: some View {
        let iconName: String
        if segments.first?.isHome == true {
            iconName = "house"
        } else if segments.first?.isRoot == true {
            iconName = "internaldrive"
        } else {
            iconName = "folder"
        }

        return Image(systemName: appTheme.sidebarSymbol(for: iconName))
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(appTheme.sidebarIconColor(for: iconName, isSelected: false))
    }

    // MARK: - Edit Mode

    private var editModeContent: some View {
        HStack(spacing: 6) {
            Image(systemName: "folder")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.leading, 8)

            PathTextField(
                text: $editText,
                selectAllNonce: selectAllNonce,
                onSubmit: { revealInParent in
                    submitCurrentPath(revealInParent: revealInParent)
                },
                onCancel: {
                    isEditing = false
                },
                onTab: {
                    acceptHighlightedSuggestion()
                },
                onMoveUp: {
                    moveHighlight(delta: -1)
                },
                onMoveDown: {
                    moveHighlight(delta: 1)
                },
                onEndEditing: {
                    if !isSelectingSuggestion {
                        clearError()
                        isEditing = false
                    }
                }
            )
            .onChange(of: editText) { _, newValue in
                if errorMessage != nil {
                    clearError()
                }
                highlightedIndex = nil
                updateSuggestions(for: newValue)
            }

            if !editText.isEmpty {
                Button {
                    editText = ""
                    suggestions = []
                    highlightedIndex = nil
                    hoveredIndex = nil
                    clearError()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .padding(.trailing, 6)
                .help("Clear path")
            }
        }
    }

    // MARK: - Autocomplete Popover & Error Toast Overlay

    @ViewBuilder
    private var dropdownOverlay: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let errorMessage {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.system(size: 12))
                    Text(errorMessage)
                        .font(.system(size: 12))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    Spacer(minLength: 8)
                    Button {
                        clearError()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor))
                        .shadow(color: Color.black.opacity(0.18), radius: 8, y: 3)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.orange.opacity(0.45), lineWidth: 1)
                )
                .frame(maxWidth: 460)
            }

            if isEditing && !suggestions.isEmpty {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(Array(suggestions.enumerated()), id: \.element) { index, suggestionURL in
                        let isHighlighted = highlightedIndex == index
                        let isHovered = hoveredIndex == index
                        AutocompleteRow(
                            url: suggestionURL,
                            isHighlighted: isHighlighted,
                            isHovered: isHovered
                        )
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { _ in
                                    isSelectingSuggestion = true
                                }
                                .onEnded { value in
                                    let withinRow = hoveredIndex == index
                                        || (abs(value.translation.width) < 12 && abs(value.translation.height) < 12)
                                    if withinRow {
                                        selectSuggestion(suggestionURL, submitImmediately: true)
                                    }
                                    DispatchQueue.main.async {
                                        isSelectingSuggestion = false
                                        if !withinRow {
                                            clearError()
                                            isEditing = false
                                        }
                                    }
                                }
                        )
                        .onHover { hovering in
                            if hovering {
                                hoveredIndex = index
                            } else if hoveredIndex == index {
                                hoveredIndex = nil
                            }
                        }
                    }
                }
                .padding(4)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor))
                        .shadow(color: Color.black.opacity(0.22), radius: 10, y: 4)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color(nsColor: .separatorColor).opacity(0.75), lineWidth: 1)
                )
                .frame(minWidth: 280, maxWidth: 520, alignment: .leading)
            }
        }
        .zIndex(100)
    }

    // MARK: - Actions & Helpers

    private func enterEditMode() {
        guard !isEditing else { return }
        prepareEditMode()
        isEditing = true
    }

    private func prepareEditMode() {
        hasPreparedEditMode = true
        clearError()
        editText = currentURL.path(percentEncoded: false)
        selectAllNonce &+= 1
        suggestions = []
        highlightedIndex = nil
        hoveredIndex = nil
    }

    private func cleanupEditMode() {
        hasPreparedEditMode = false
        clearError()
        suggestions = []
        highlightedIndex = nil
        hoveredIndex = nil
        isSelectingSuggestion = false
    }

    private func updateSuggestions(for input: String) {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != currentURL.path(percentEncoded: false) else {
            suggestions = []
            highlightedIndex = nil
            hoveredIndex = nil
            return
        }

        let results = autocompletePaths(input)
        suggestions = results
        if let current = highlightedIndex, current >= results.count {
            highlightedIndex = results.isEmpty ? nil : 0
        }
        if let hovered = hoveredIndex, hovered >= results.count {
            hoveredIndex = nil
        }
    }

    private func moveHighlight(delta: Int) {
        guard !suggestions.isEmpty else { return }
        if let current = highlightedIndex {
            let next = (current + delta + suggestions.count) % suggestions.count
            highlightedIndex = next
        } else {
            highlightedIndex = delta > 0 ? 0 : suggestions.count - 1
        }
    }

    private func acceptHighlightedSuggestion() {
        guard !suggestions.isEmpty else { return }
        let index = highlightedIndex ?? 0
        guard suggestions.indices.contains(index) else { return }
        selectSuggestion(suggestions[index], submitImmediately: false)
    }

    private func selectSuggestion(_ url: URL, submitImmediately: Bool) {
        let isNavigableDir = isNavigableDirectory(url)
        let path = url.path(percentEncoded: false)

        if submitImmediately {
            editText = path
            highlightedIndex = nil
            submitCurrentPath(revealInParent: false)
        } else {
            editText = isNavigableDir && !path.hasSuffix("/") ? path + "/" : path
            highlightedIndex = nil
            hoveredIndex = nil
            updateSuggestions(for: editText)
        }
    }

    private func submitCurrentPath(revealInParent: Bool) {
        let candidateText: String
        if let index = highlightedIndex, suggestions.indices.contains(index) {
            candidateText = suggestions[index].path(percentEncoded: false)
        } else {
            candidateText = editText
        }

        switch submitPath(candidateText, revealInParent) {
        case .handled:
            clearError()
            isEditing = false

        case let .notFound(displayPath):
            showError("Path not found: \(displayPath)")
            selectAllNonce &+= 1
        }
    }

    private func navigateOrRequestAccess(_ url: URL) {
        if let hasAccess, !hasAccess(url) {
            onRequestSandboxAccess(url)
        } else {
            onNavigateDirectory(url)
        }
    }

    private func showError(_ message: String) {
        errorDismissTask?.cancel()
        errorMessage = message
        errorDismissTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(3.5))
            if !Task.isCancelled {
                errorMessage = nil
            }
        }
    }

    private func clearError() {
        errorDismissTask?.cancel()
        errorDismissTask = nil
        errorMessage = nil
    }
}

// MARK: - Breadcrumb Segment Button

private struct BreadcrumbSegmentButton: View {
    let title: String
    let isLast: Bool
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: isLast ? .medium : .regular))
                .foregroundStyle(isLast ? .primary : .secondary)
                .lineLimit(1)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(isHovering ? Color.primary.opacity(0.08) : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovering = hovering
        }
    }
}

// MARK: - Breadcrumb Chevron Dropdown Menu (AppKit-backed for lazy subfolder loading)

private struct BreadcrumbChevronMenuButton: NSViewRepresentable {
    let loadSubfolders: () -> [URL]
    let onSelectFolder: (URL) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(loadSubfolders: loadSubfolders, onSelectFolder: onSelectFolder)
    }

    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(frame: NSRect(x: 0, y: 0, width: 16, height: 22))
        button.bezelStyle = .inline
        button.isBordered = false
        button.imagePosition = .imageOnly
        button.image = NSImage(
            systemSymbolName: "chevron.right",
            accessibilityDescription: "Subfolders"
        )?.withSymbolConfiguration(.init(pointSize: 9, weight: .semibold))
        button.contentTintColor = .tertiaryLabelColor
        button.target = context.coordinator
        button.action = #selector(Coordinator.showSubfoldersMenu(_:))
        return button
    }

    func updateNSView(_ nsView: NSButton, context: Context) {
        context.coordinator.loadSubfolders = loadSubfolders
        context.coordinator.onSelectFolder = onSelectFolder
    }

    @MainActor
    final class Coordinator: NSObject {
        var loadSubfolders: () -> [URL]
        var onSelectFolder: (URL) -> Void

        init(
            loadSubfolders: @escaping () -> [URL],
            onSelectFolder: @escaping (URL) -> Void
        ) {
            self.loadSubfolders = loadSubfolders
            self.onSelectFolder = onSelectFolder
        }

        @objc func showSubfoldersMenu(_ sender: NSButton) {
            let subfolders = loadSubfolders()
            let menu = NSMenu()
            menu.autoenablesItems = false

            if subfolders.isEmpty {
                let emptyItem = NSMenuItem(title: "No Subfolders", action: nil, keyEquivalent: "")
                emptyItem.isEnabled = false
                menu.addItem(emptyItem)
            } else {
                for folderURL in subfolders.prefix(60) {
                    let item = NSMenuItem(
                        title: folderURL.lastPathComponent,
                        action: #selector(selectSubfolder(_:)),
                        keyEquivalent: ""
                    )
                    item.target = self
                    item.representedObject = folderURL
                    let icon = NSWorkspace.shared.icon(forFile: folderURL.path(percentEncoded: false))
                    icon.size = NSSize(width: 16, height: 16)
                    item.image = icon
                    menu.addItem(item)
                }
            }

            let origin = NSPoint(x: 0, y: sender.bounds.height + 2)
            menu.popUp(positioning: nil, at: origin, in: sender)
        }

        @objc private func selectSubfolder(_ sender: NSMenuItem) {
            guard let url = sender.representedObject as? URL else { return }
            onSelectFolder(url)
        }
    }
}

// MARK: - Autocomplete Row

private struct AutocompleteRow: View {
    let url: URL
    let isHighlighted: Bool
    let isHovered: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: iconForURL(url))
                .resizable()
                .frame(width: 16, height: 16)

            Text(url.lastPathComponent)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(isHighlighted ? .white : .primary)
                .lineLimit(1)

            Spacer(minLength: 8)

            Text(url.deletingLastPathComponent().path(percentEncoded: false))
                .font(.system(size: 11))
                .foregroundStyle(isHighlighted ? Color.white.opacity(0.8) : .secondary)
                .lineLimit(1)
                .truncationMode(.head)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(
                    isHighlighted
                        ? Color.accentColor
                        : (isHovered ? Color.primary.opacity(0.08) : Color.clear)
                )
        )
        .contentShape(Rectangle())
    }

    private func iconForURL(_ url: URL) -> NSImage {
        let icon = NSWorkspace.shared.icon(forFile: url.path(percentEncoded: false))
        icon.size = NSSize(width: 16, height: 16)
        return icon
    }
}

// MARK: - AppKit-backed PathTextField

private struct PathTextField: NSViewRepresentable {
    @Binding var text: String
    let selectAllNonce: Int
    let onSubmit: (_ revealInParent: Bool) -> Void
    let onCancel: () -> Void
    let onTab: () -> Void
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void
    let onEndEditing: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(string: text)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = NSFont.systemFont(ofSize: 12.5)
        field.lineBreakMode = .byTruncatingHead
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.placeholderString = "Enter path (e.g. ~/Documents, /Volumes)…"
        field.delegate = context.coordinator
        context.coordinator.textField = field
        context.coordinator.lastSelectAllNonce = selectAllNonce

        DispatchQueue.main.async {
            Self.focusAndSelectAll(field)
        }
        return field
    }

    func updateNSView(_ nsView: NSTextField, context: Context) {
        context.coordinator.parent = self
        if nsView.stringValue != text {
            nsView.stringValue = text
            if let editor = nsView.currentEditor() {
                let end = (text as NSString).length
                editor.selectedRange = NSRange(location: end, length: 0)
            }
        }

        if context.coordinator.lastSelectAllNonce != selectAllNonce {
            context.coordinator.lastSelectAllNonce = selectAllNonce
            DispatchQueue.main.async {
                Self.focusAndSelectAll(nsView)
            }
        }
    }

    @MainActor
    private static func focusAndSelectAll(_ field: NSTextField) {
        guard let window = field.window else { return }
        if let editor = field.currentEditor() {
            editor.selectAll(nil)
        } else {
            window.makeFirstResponder(field)
            field.currentEditor()?.selectAll(nil)
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: PathTextField
        weak var textField: NSTextField?
        var lastSelectAllNonce: Int = -1

        init(parent: PathTextField) {
            self.parent = parent
        }

        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            let value = field.stringValue
            if parent.text != value {
                parent.text = value
            }
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            let field = textField
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                guard field?.currentEditor() == nil else { return }
                self.parent.onEndEditing()
            }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            switch commandSelector {
            case #selector(NSResponder.insertNewline(_:)):
                let flags = NSApp.currentEvent?.modifierFlags ?? []
                let isCommandPressed = flags.contains(.command)
                parent.onSubmit(isCommandPressed)
                return true

            case #selector(NSResponder.cancelOperation(_:)):
                parent.onCancel()
                return true

            case #selector(NSResponder.insertTab(_:)):
                parent.onTab()
                return true

            case #selector(NSResponder.moveUp(_:)):
                parent.onMoveUp()
                return true

            case #selector(NSResponder.moveDown(_:)):
                parent.onMoveDown()
                return true

            default:
                return false
            }
        }
    }
}
