import AppKit
import Foundation
import MacExplorerCore
import SwiftUI

struct OperationProgressSummary: Equatable, Sendable {
    let title: String
    let detail: String
    let fractionCompleted: Double?
    let canCancel: Bool

    init(
        title: String,
        detail: String = "",
        fractionCompleted: Double? = nil,
        canCancel: Bool = false
    ) {
        self.title = title
        self.detail = detail
        self.fractionCompleted = fractionCompleted
        self.canCancel = canCancel
    }
}

struct CommandStripView: View {
    let selectionCount: Int
    let hasPasteableFiles: Bool
    @Binding var sortSpec: SortSpec
    @Binding var viewMode: ViewMode
    let showHiddenFiles: Bool
    var isVirtualFolder: Bool = false
    var isPreviewPaneVisible: Bool = false
    var shortcutStyle: ShortcutStyle = .macOS
    var operationProgress: OperationProgressSummary? = nil

    let onCreateNewFolder: () -> Void
    let onCreateNewFile: (NewFileTemplate) -> Void
    let onCut: () -> Void
    let onCopy: () -> Void
    let onPaste: () -> Void
    let onRename: () -> Void
    let onShare: (NSView?) -> Void
    let onTrash: () -> Void
    let onToggleHiddenFiles: () -> Void
    var onTogglePreviewPane: (() -> Void)? = nil
    var onCancelOperation: (() -> Void)? = nil

    @Environment(\.appTheme) private var appTheme
    @State private var showOperationPopover = false
    @State private var shareAnchorView: NSView? = nil

    private var hasSelection: Bool {
        selectionCount > 0
    }

    var body: some View {
        HStack(spacing: 4) {
            // + New Menu
            Menu {
                Button {
                    onCreateNewFolder()
                } label: {
                    Label("New Folder", systemImage: "folder.badge.plus")
                }

                Divider()

                ForEach(NewFileTemplate.allCases) { template in
                    Button {
                        onCreateNewFile(template)
                    } label: {
                        Label("New \(template.displayName)", systemImage: iconForTemplate(template))
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .semibold))
                    Text("New")
                        .font(.system(size: 12, weight: .medium))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .disabled(isVirtualFolder)
            .help("Create a new folder or file")

            stripDivider

            // File clipboard & item commands
            CommandStripButton(
                systemImage: "scissors",
                help: "Cut (⌘X)",
                isDisabled: !hasSelection,
                action: onCut
            )

            CommandStripButton(
                systemImage: "doc.on.doc",
                help: "Copy (⌘C)",
                isDisabled: !hasSelection,
                action: onCopy
            )

            CommandStripButton(
                systemImage: "doc.on.clipboard",
                help: "Paste (⌘V)",
                isDisabled: !hasPasteableFiles || isVirtualFolder,
                action: onPaste
            )

            stripDivider

            CommandStripButton(
                systemImage: "pencil",
                help: "Rename (\(shortcutStyle.renameHint))",
                isDisabled: selectionCount != 1,
                action: onRename
            )

            CommandStripButton(
                systemImage: "square.and.arrow.up",
                help: "Share (AirDrop, Mail, Messages…)",
                isDisabled: !hasSelection
            ) {
                onShare(shareAnchorView)
            }
            .background(
                AnchorViewCapture { view in
                    shareAnchorView = view
                }
            )

            CommandStripButton(
                systemImage: "trash",
                help: "Move to Trash (⌘⌫)",
                isDisabled: !hasSelection,
                action: onTrash
            )

            Spacer(minLength: 8)

            // Active background operation indicator + popover
            if let progress = operationProgress {
                Button {
                    showOperationPopover.toggle()
                } label: {
                    HStack(spacing: 5) {
                        ProgressView()
                            .controlSize(.mini)
                        Text(progress.title)
                            .font(.system(size: 11, weight: .medium))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(
                        Capsule()
                            .fill(Color.accentColor.opacity(0.14))
                    )
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showOperationPopover, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(progress.title)
                                .font(.headline)
                            Spacer()
                            if progress.canCancel, let onCancelOperation {
                                Button("Cancel", role: .cancel) {
                                    onCancelOperation()
                                }
                                .controlSize(.small)
                            }
                        }

                        if !progress.detail.isEmpty {
                            Text(progress.detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        if let fraction = progress.fractionCompleted {
                            ProgressView(value: fraction, total: 1.0)
                                .progressViewStyle(.linear)
                        } else {
                            ProgressView()
                                .progressViewStyle(.linear)
                        }
                    }
                    .padding(12)
                    .frame(width: 260)
                }

                stripDivider
            }

            // Sort Menu
            Menu {
                ForEach(SortField.allCases, id: \.self) { field in
                    Button {
                        if sortSpec.field == field {
                            sortSpec.ascending.toggle()
                        } else {
                            sortSpec.field = field
                            sortSpec.ascending = (field == .name || field == .kind)
                        }
                    } label: {
                        HStack {
                            Text(labelForSortField(field))
                            if sortSpec.field == field {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }

                Divider()

                Button {
                    sortSpec.ascending = true
                } label: {
                    HStack {
                        Text("Ascending")
                        if sortSpec.ascending {
                            Image(systemName: "checkmark")
                        }
                    }
                }

                Button {
                    sortSpec.ascending = false
                } label: {
                    HStack {
                        Text("Descending")
                        if !sortSpec.ascending {
                            Image(systemName: "checkmark")
                        }
                    }
                }

                Divider()

                Toggle("Folders on Top", isOn: $sortSpec.foldersOnTop)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 11, weight: .medium))
                    Text("Sort")
                        .font(.system(size: 12))
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Sort items")

            stripDivider

            // View Mode Picker (List / Grid)
            Picker("View Mode", selection: $viewMode) {
                Image(systemName: "list.bullet")
                    .help("List View (⌘1)")
                    .tag(ViewMode.list)
                Image(systemName: "square.grid.2x2")
                    .help("Grid View (⌘2)")
                    .tag(ViewMode.grid)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)
            .frame(width: 64)

            // Hidden files toggle
            CommandStripButton(
                systemImage: showHiddenFiles ? "eye" : "eye.slash",
                help: showHiddenFiles ? "Hide Hidden Files (⌘⇧.)" : "Show Hidden Files (⌘⇧.)",
                isActive: showHiddenFiles,
                action: onToggleHiddenFiles
            )

            // Right-side Preview Pane toggle
            if let onTogglePreviewPane {
                CommandStripButton(
                    systemImage: "sidebar.right",
                    help: isPreviewPaneVisible ? "Hide Preview Pane (⌘⇧P)" : "Show Preview Pane (⌘⇧P)",
                    isActive: isPreviewPaneVisible,
                    action: onTogglePreviewPane
                )
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(appTheme.commandStripBackground)
        .onChange(of: operationProgress != nil) { wasActive, isActive in
            if !wasActive && isActive {
                showOperationPopover = true
            } else if !isActive {
                showOperationPopover = false
            }
        }
    }

    private var stripDivider: some View {
        Divider()
            .frame(height: 15)
            .padding(.horizontal, 3)
    }

    private func labelForSortField(_ field: SortField) -> String {
        switch field {
        case .name: "Name"
        case .dateModified: "Date Modified"
        case .size: "Size"
        case .kind: "Kind"
        }
    }

    private func iconForTemplate(_ template: NewFileTemplate) -> String {
        switch template {
        case .text: "doc.plaintext"
        case .markdown: "doc.richtext"
        case .json: "curlybraces"
        case .blank: "doc"
        }
    }
}

private struct CommandStripButton: View {
    let systemImage: String
    let help: String
    var isDisabled: Bool = false
    var isActive: Bool = false
    let action: () -> Void

    @Environment(\.appTheme) private var appTheme
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12.5, weight: .regular))
                .foregroundStyle(
                    isDisabled
                        ? Color.secondary.opacity(0.38)
                        : (isActive ? appTheme.accentColor : Color.primary.opacity(0.85))
                )
                .frame(width: 26, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: appTheme.controlCornerRadius, style: .continuous)
                        .fill(
                            isActive
                                ? appTheme.selectionFill
                                : (isHovering && !isDisabled ? appTheme.hoverFill : Color.clear)
                        )
                )
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .help(help)
        .onHover { hovering in
            isHovering = hovering
        }
    }
}

private struct AnchorViewCapture: NSViewRepresentable {
    let onResolve: (NSView) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async {
            onResolve(view)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
