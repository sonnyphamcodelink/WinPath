import AppKit
import Foundation
import MacExplorerCore
import Quartz
import SwiftUI

struct FileListView: NSViewRepresentable {
    let items: [FileItem]
    @Binding var selection: Set<URL>
    @Binding var sortSpec: SortSpec
    let currentDirectory: URL
    let cutURLs: Set<URL>
    let hasPasteableFiles: Bool
    @Binding var renameRequestURL: URL?
    let themeStyle: AppThemeStyle
    let iconSize: Double
    let isPinned: (URL) -> Bool
    let actions: FileBrowserActions

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder

        let tableView = KeyHandlingTableView()
        tableView.style = .inset
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.allowsMultipleSelection = true
        tableView.allowsEmptySelection = true
        tableView.allowsColumnReordering = true
        tableView.allowsColumnResizing = true
        tableView.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        tableView.rowHeight = 24
        tableView.intercellSpacing = NSSize(width: 8, height: 2)
        tableView.focusRingType = .none

        configureColumns(on: tableView)

        tableView.delegate = context.coordinator
        tableView.dataSource = context.coordinator
        tableView.target = context.coordinator
        tableView.doubleAction = #selector(Coordinator.handleDoubleClick(_:))

        tableView.registerForDraggedTypes([.fileURL])
        tableView.setDraggingSourceOperationMask([.copy, .move], forLocal: true)
        tableView.setDraggingSourceOperationMask([.copy, .move], forLocal: false)

        let coordinator = context.coordinator
        coordinator.tableView = tableView

        tableView.onKeyDown = { [weak coordinator] event in
            coordinator?.handleKeyDown(event) ?? false
        }
        tableView.contextMenuProvider = { [weak coordinator] event in
            coordinator?.makeContextMenu(for: event)
        }

        scrollView.documentView = tableView
        coordinator.update(from: self, tableView: tableView)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let tableView = scrollView.documentView as? KeyHandlingTableView else { return }
        context.coordinator.update(from: self, tableView: tableView)
    }

    private func configureColumns(on tableView: NSTableView) {
        let nameColumn = NSTableColumn(identifier: ColumnID.name)
        nameColumn.title = "Name"
        nameColumn.width = 320
        nameColumn.minWidth = 160
        nameColumn.resizingMask = [.autoresizingMask, .userResizingMask]
        nameColumn.sortDescriptorPrototype = NSSortDescriptor(key: SortKey.name, ascending: true)
        tableView.addTableColumn(nameColumn)

        let dateColumn = NSTableColumn(identifier: ColumnID.dateModified)
        dateColumn.title = "Date Modified"
        dateColumn.width = 160
        dateColumn.minWidth = 110
        dateColumn.resizingMask = .userResizingMask
        dateColumn.sortDescriptorPrototype = NSSortDescriptor(key: SortKey.dateModified, ascending: false)
        tableView.addTableColumn(dateColumn)

        let sizeColumn = NSTableColumn(identifier: ColumnID.size)
        sizeColumn.title = "Size"
        sizeColumn.width = 90
        sizeColumn.minWidth = 70
        sizeColumn.resizingMask = .userResizingMask
        sizeColumn.headerCell.alignment = .right
        sizeColumn.sortDescriptorPrototype = NSSortDescriptor(key: SortKey.size, ascending: false)
        tableView.addTableColumn(sizeColumn)

        let kindColumn = NSTableColumn(identifier: ColumnID.kind)
        kindColumn.title = "Kind"
        kindColumn.width = 160
        kindColumn.minWidth = 100
        kindColumn.resizingMask = .userResizingMask
        kindColumn.sortDescriptorPrototype = NSSortDescriptor(key: SortKey.kind, ascending: true)
        tableView.addTableColumn(kindColumn)
    }

    enum ColumnID {
        static let name = NSUserInterfaceItemIdentifier("name")
        static let dateModified = NSUserInterfaceItemIdentifier("dateModified")
        static let size = NSUserInterfaceItemIdentifier("size")
        static let kind = NSUserInterfaceItemIdentifier("kind")
    }

    enum SortKey {
        static let name = "name"
        static let dateModified = "dateModified"
        static let size = "size"
        static let kind = "kind"
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
        private var parent: FileListView
        weak var tableView: KeyHandlingTableView?

        private var items: [FileItem] = []
        private var urlToRow: [String: Int] = [:]
        private var syncedSelectionPaths: Set<String> = []
        private var hasDeferredReload = false
        private var cutPaths: Set<String> = []
        private var lastSortSpec: SortSpec?
        private var lastThemeStyle: AppThemeStyle?
        private var lastIconSize: Double = 0

        private var isUpdatingSelection = false
        private var isUpdatingSort = false

        private var renamingItem: FileItem?
        private weak var renamingTextField: NSTextField?
        private var isFinishingRename = false

        private let iconCache: NSCache<NSString, NSImage> = {
            let cache = NSCache<NSString, NSImage>()
            cache.countLimit = 1024
            return cache
        }()

        private static let dateFormatter: DateFormatter = {
            let formatter = DateFormatter()
            formatter.dateStyle = .medium
            formatter.timeStyle = .short
            return formatter
        }()

        private static let byteFormatter: ByteCountFormatter = {
            let formatter = ByteCountFormatter()
            formatter.countStyle = .file
            return formatter
        }()

        init(parent: FileListView) {
            self.parent = parent
        }

        func update(from newParent: FileListView, tableView: KeyHandlingTableView) {
            let oldItems = items
            let oldCutPaths = cutPaths
            self.parent = newParent

            let canonicalCut = Set(newParent.cutURLs.map(\.canonicalFilePath))
            let change = ItemListChange(from: oldItems, to: newParent.items, renaming: renamingItem?.url)
            hasDeferredReload = change == .afterRename
            let cutChanged = oldCutPaths != canonicalCut
            let clampedIconSize = AppPreferences.clampListIconSize(newParent.iconSize)
            let iconSizeChanged = abs(clampedIconSize - lastIconSize) > 0.25
            let themeChanged = lastThemeStyle != newParent.themeStyle
            if themeChanged || iconSizeChanged {
                lastThemeStyle = newParent.themeStyle
                lastIconSize = clampedIconSize
                tableView.rowHeight = max(24, CGFloat(clampedIconSize) + 8)
                iconCache.removeAllObjects()
            }

            if change == .all || ((themeChanged || iconSizeChanged) && change != .afterRename) {
                items = newParent.items
                var map: [String: Int] = [:]
                map.reserveCapacity(items.count)
                for (index, item) in items.enumerated() {
                    map[item.url.canonicalFilePath] = index
                }
                urlToRow = map
                cutPaths = canonicalCut
                tableView.reloadData()
            } else if case let .rows(rowIndexes) = change {
                items = newParent.items
                cutPaths = canonicalCut
                reloadDetails(of: rowIndexes.union(rows(for: oldCutPaths.symmetricDifference(canonicalCut))), on: tableView)
            } else if cutChanged {
                cutPaths = canonicalCut
                let changedPaths = oldCutPaths.symmetricDifference(canonicalCut)
                var rowIndexes = IndexSet()
                for path in changedPaths {
                    if let row = urlToRow[path] {
                        rowIndexes.insert(row)
                    }
                }
                if !rowIndexes.isEmpty {
                    let allCols = IndexSet(integersIn: 0..<tableView.numberOfColumns)
                    tableView.reloadData(forRowIndexes: rowIndexes, columnIndexes: allCols)
                }
            }

            syncSelection(newParent.selection, on: tableView)
            syncSortDescriptor(newParent.sortSpec, on: tableView)

            if let requestedURL = newParent.renameRequestURL {
                let target = requestedURL.standardizedFileURL
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.parent.renameRequestURL = nil
                    self.beginInlineRename(for: target)
                }
            }
        }

        private func rows(for paths: Set<String>) -> IndexSet {
            IndexSet(paths.compactMap { urlToRow[$0] })
        }

        /// Refreshes rows in place. AppKit ends an inline rename if any cell of its row is reloaded,
        /// so that row's detail cells are updated directly and its name cell is left alone.
        private func reloadDetails(of rowIndexes: IndexSet, on tableView: NSTableView) {
            var others = rowIndexes
            if let renamingURL = renamingItem?.url,
               let renamingRow = urlToRow[renamingURL.canonicalFilePath],
               others.remove(renamingRow) != nil {
                let item = items[renamingRow]
                let alpha: CGFloat = cutPaths.contains(item.url.canonicalFilePath) ? 0.5 : 1.0
                for (index, column) in tableView.tableColumns.enumerated() {
                    let cell = tableView.view(atColumn: index, row: renamingRow, makeIfNecessary: false)
                    (cell as? FileTextCellView)?.configure(text: detailText(for: item, column: column.identifier), alpha: alpha)
                }
            }
            tableView.reloadData(
                forRowIndexes: others,
                columnIndexes: IndexSet(integersIn: 0..<tableView.numberOfColumns)
            )
        }

        private func detailText(for item: FileItem, column: NSUserInterfaceItemIdentifier) -> String {
            switch column {
            case ColumnID.dateModified:
                return item.modifiedDate.map { Self.dateFormatter.string(from: $0) } ?? "--"
            case ColumnID.size:
                guard !item.isNavigableDirectory, let size = item.size else { return "--" }
                return Self.byteFormatter.string(fromByteCount: size)
            default:
                return item.kindDescription
            }
        }

        private func syncSelection(_ selection: Set<URL>, on tableView: NSTableView) {
            var desiredIndexes = IndexSet()
            for url in selection {
                if let row = urlToRow[url.canonicalFilePath] {
                    desiredIndexes.insert(row)
                }
            }

            // Scroll to the selection only when it changes, not when a reload moves its rows.
            let selectedPaths = Set(desiredIndexes.map { items[$0].url.canonicalFilePath })
            let selectionChanged = selectedPaths != syncedSelectionPaths
            syncedSelectionPaths = selectedPaths

            if tableView.selectedRowIndexes != desiredIndexes {
                isUpdatingSelection = true
                tableView.selectRowIndexes(desiredIndexes, byExtendingSelection: false)
                isUpdatingSelection = false
                if selectionChanged, let firstRow = desiredIndexes.first {
                    tableView.scrollRowToVisible(firstRow)
                }
            }
        }

        private func syncSortDescriptor(_ sortSpec: SortSpec, on tableView: NSTableView) {
            guard lastSortSpec != sortSpec else { return }
            lastSortSpec = sortSpec

            let key: String
            switch sortSpec.field {
            case .name: key = SortKey.name
            case .dateModified: key = SortKey.dateModified
            case .size: key = SortKey.size
            case .kind: key = SortKey.kind
            }
            let descriptor = NSSortDescriptor(key: key, ascending: sortSpec.ascending)

            if tableView.sortDescriptors.first?.key != descriptor.key ||
                tableView.sortDescriptors.first?.ascending != descriptor.ascending {
                isUpdatingSort = true
                tableView.sortDescriptors = [descriptor]
                isUpdatingSort = false
            }
        }

        private func selectedItems() -> [FileItem] {
            guard let tableView else { return [] }
            return tableView.selectedRowIndexes.compactMap { row in
                guard row >= 0, row < items.count else { return nil }
                return items[row]
            }
        }

        // MARK: - NSTableViewDataSource

        func numberOfRows(in tableView: NSTableView) -> Int {
            items.count
        }

        func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
            guard !isUpdatingSort, let primary = tableView.sortDescriptors.first, let key = primary.key else {
                return
            }
            let field: SortField
            switch key {
            case SortKey.name: field = .name
            case SortKey.dateModified: field = .dateModified
            case SortKey.size: field = .size
            case SortKey.kind: field = .kind
            default: return
            }

            var updated = parent.sortSpec
            updated.field = field
            updated.ascending = primary.ascending
            lastSortSpec = updated
            parent.sortSpec = updated
        }

        // MARK: - NSTableViewDelegate

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard row >= 0, row < items.count, let columnID = tableColumn?.identifier else {
                return nil
            }
            let item = items[row]
            let isCut = cutPaths.contains(item.url.canonicalFilePath)
            let alpha: CGFloat = isCut ? 0.5 : 1.0

            switch columnID {
            case ColumnID.name:
                let cell = (tableView.makeView(withIdentifier: ColumnID.name, owner: self) as? FileNameCellView)
                    ?? FileNameCellView(identifier: ColumnID.name)
                let iconSize = CGFloat(AppPreferences.clampListIconSize(parent.iconSize))
                let icon = cachedIcon(for: item, size: iconSize)
                cell.configure(name: item.name, icon: icon, iconSize: iconSize, tags: item.tags, alpha: alpha)
                return cell

            case ColumnID.dateModified:
                let cell = (tableView.makeView(withIdentifier: ColumnID.dateModified, owner: self) as? FileTextCellView)
                    ?? FileTextCellView(identifier: ColumnID.dateModified, alignment: .left)
                cell.configure(text: detailText(for: item, column: columnID), alpha: alpha)
                return cell

            case ColumnID.size:
                let cell = (tableView.makeView(withIdentifier: ColumnID.size, owner: self) as? FileTextCellView)
                    ?? FileTextCellView(identifier: ColumnID.size, alignment: .right)
                cell.configure(text: detailText(for: item, column: columnID), alpha: alpha)
                return cell

            case ColumnID.kind:
                let cell = (tableView.makeView(withIdentifier: ColumnID.kind, owner: self) as? FileTextCellView)
                    ?? FileTextCellView(identifier: ColumnID.kind, alignment: .left)
                cell.configure(text: detailText(for: item, column: columnID), alpha: alpha)
                return cell

            default:
                return nil
            }
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !isUpdatingSelection, let tableView else { return }
            let newSelection = Set(
                tableView.selectedRowIndexes.compactMap { row -> URL? in
                    guard row >= 0, row < items.count else { return nil }
                    return items[row].url.standardizedFileURL
                }
            )
            if parent.selection != newSelection {
                parent.selection = newSelection
            }
            QuickLookCoordinator.shared.updateSelection(urls: selectedItems().map(\.url))
        }

        // MARK: - Actions & Keyboard

        @objc func handleDoubleClick(_ sender: Any?) {
            guard let tableView else { return }
            let clickedRow = tableView.clickedRow
            guard clickedRow >= 0, clickedRow < items.count else { return }
            let targets = selectedItems()
            if targets.isEmpty {
                parent.actions.openItems([items[clickedRow]])
            } else {
                parent.actions.openItems(targets)
            }
        }

        func handleKeyDown(_ event: NSEvent) -> Bool {
            FileBrowserKeyHandler.handleKeyDown(
                event,
                selectedItems: selectedItems(),
                currentDirectory: parent.currentDirectory,
                actions: parent.actions,
                onStartInlineRename: { [weak self] in
                    guard let self, let single = self.selectedItems().first else { return }
                    self.beginInlineRename(for: single.url.standardizedFileURL)
                },
                onSelectAll: { [weak self] in
                    self?.tableView?.selectAll(nil)
                }
            )
        }

        func makeContextMenu(for event: NSEvent) -> NSMenu? {
            guard let tableView else { return nil }
            let point = tableView.convert(event.locationInWindow, from: nil)
            let clickedRow = tableView.row(at: point)

            let targets: [FileItem]
            if clickedRow >= 0, clickedRow < items.count {
                if !tableView.selectedRowIndexes.contains(clickedRow) {
                    isUpdatingSelection = true
                    tableView.selectRowIndexes(IndexSet(integer: clickedRow), byExtendingSelection: false)
                    isUpdatingSelection = false
                    let url = items[clickedRow].url.standardizedFileURL
                    parent.selection = [url]
                }
                targets = selectedItems()
            } else {
                targets = []
            }

            return ContextMenuBuilder.makeMenu(
                targetItems: targets,
                currentDirectory: parent.currentDirectory,
                hasPasteableFiles: parent.hasPasteableFiles,
                isPinned: parent.isPinned,
                actions: parent.actions,
                anchorView: tableView
            )
        }

        // MARK: - Inline Rename

        func beginInlineRename(for url: URL) {
            guard let tableView,
                  let row = urlToRow[url.canonicalFilePath],
                  row >= 0, row < items.count else {
                return
            }

            let item = items[row]
            if !tableView.selectedRowIndexes.contains(row) {
                isUpdatingSelection = true
                tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
                isUpdatingSelection = false
                parent.selection = [item.url.standardizedFileURL]
            }

            tableView.scrollRowToVisible(row)
            tableView.layoutSubtreeIfNeeded()

            let nameColumn = tableView.column(withIdentifier: ColumnID.name)
            guard nameColumn >= 0,
                  let cell = tableView.view(atColumn: nameColumn, row: row, makeIfNecessary: true) as? FileNameCellView else {
                return
            }

            let textField = cell.nameField
            renamingItem = item
            renamingTextField = textField
            isFinishingRename = false

            textField.stringValue = item.name
            textField.isEditable = true
            textField.isBezeled = true
            textField.drawsBackground = true
            textField.delegate = self

            tableView.window?.makeFirstResponder(textField)
            if let editor = textField.currentEditor() {
                editor.selectedRange = RenameSelectionHelper.stemRange(
                    for: item.name,
                    isDirectory: item.isNavigableDirectory
                )
            }
        }

        private func commitInlineRename() {
            guard !isFinishingRename, let item = renamingItem, let textField = renamingTextField else {
                return
            }
            isFinishingRename = true

            let newName = textField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            endInlineRenameUI(textField: textField, restoreName: newName.isEmpty ? item.name : newName)

            if !newName.isEmpty, newName != item.name {
                parent.actions.renameItem(item, newName)
            }
        }

        private func cancelInlineRename() {
            guard !isFinishingRename, let item = renamingItem, let textField = renamingTextField else {
                return
            }
            isFinishingRename = true
            endInlineRenameUI(textField: textField, restoreName: item.name)
        }

        private func endInlineRenameUI(textField: NSTextField, restoreName: String) {
            textField.stringValue = restoreName
            textField.isEditable = false
            textField.isBezeled = false
            textField.drawsBackground = false
            textField.delegate = nil

            renamingItem = nil
            renamingTextField = nil

            if let tableView {
                tableView.window?.makeFirstResponder(tableView)
            }

            if hasDeferredReload {
                hasDeferredReload = false
                DispatchQueue.main.async { [weak self] in
                    guard let self, let tableView = self.tableView else { return }
                    self.update(from: self.parent, tableView: tableView)
                }
            }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                commitInlineRename()
                return true
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                cancelInlineRename()
                return true
            }
            return false
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            if !isFinishingRename {
                commitInlineRename()
            }
        }

        // MARK: - Drag & Drop

        func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
            guard row >= 0, row < items.count else { return nil }
            return items[row].url as NSURL
        }

        func tableView(
            _ tableView: NSTableView,
            validateDrop info: any NSDraggingInfo,
            proposedRow row: Int,
            proposedDropOperation dropOperation: NSTableView.DropOperation
        ) -> NSDragOperation {
            let urls = extractDraggedFileURLs(from: info.draggingPasteboard)
            guard !urls.isEmpty else { return [] }

            let mask = info.draggingSourceOperationMask
            let isCopy = NSEvent.modifierFlags.contains(.option)
                || (!mask.contains(.move) && mask.contains(.copy))

            let destination: URL
            if dropOperation == .on, row >= 0, row < items.count, items[row].isNavigableDirectory {
                destination = items[row].url.standardizedFileURL
                let destPath = destination.canonicalFilePath
                if urls.contains(where: { $0.canonicalFilePath == destPath }) {
                    return []
                }
            } else {
                tableView.setDropRow(-1, dropOperation: .on)
                destination = parent.currentDirectory.standardizedFileURL
                let destPath = destination.canonicalFilePath
                if !isCopy && urls.allSatisfy({ $0.deletingLastPathComponent().canonicalFilePath == destPath }) {
                    return []
                }
            }

            return isCopy ? .copy : .move
        }

        func tableView(
            _ tableView: NSTableView,
            acceptDrop info: any NSDraggingInfo,
            row: Int,
            dropOperation: NSTableView.DropOperation
        ) -> Bool {
            let urls = extractDraggedFileURLs(from: info.draggingPasteboard)
            guard !urls.isEmpty else { return false }

            let destination: URL
            if dropOperation == .on, row >= 0, row < items.count, items[row].isNavigableDirectory {
                destination = items[row].url.standardizedFileURL
            } else {
                destination = parent.currentDirectory.standardizedFileURL
            }

            let mask = info.draggingSourceOperationMask
            let isCopy = NSEvent.modifierFlags.contains(.option)
                || (!mask.contains(.move) && mask.contains(.copy))

            parent.actions.dropURLsOntoFolder(urls, destination, isCopy)
            return true
        }

        private func extractDraggedFileURLs(from pasteboard: NSPasteboard) -> [URL] {
            let options: [NSPasteboard.ReadingOptionKey: Any] = [
                .urlReadingFileURLsOnly: true
            ]
            return (pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL]) ?? []
        }

        private func cachedIcon(for item: FileItem, size: CGFloat) -> NSImage {
            let bucket = Int(size.rounded())
            let key = "\(parent.themeStyle.rawValue):\(bucket):\(item.url.path)" as NSString
            if let cached = iconCache.object(forKey: key) {
                return cached
            }
            let icon = ThemedIconProvider.shared.icon(for: item, theme: parent.themeStyle, size: size)
            iconCache.setObject(icon, forKey: key)
            return icon
        }
    }
}

final class KeyHandlingTableView: NSTableView {
    var onKeyDown: ((NSEvent) -> Bool)?
    var contextMenuProvider: ((NSEvent) -> NSMenu?)?

    override func keyDown(with event: NSEvent) {
        if window?.firstResponder is NSTextView {
            super.keyDown(with: event)
            return
        }
        if onKeyDown?(event) == true {
            return
        }
        super.keyDown(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        contextMenuProvider?(event)
    }

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        true
    }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        guard let panel else { return }
        MainActor.assumeIsolated {
            QuickLookCoordinator.shared.attach(to: panel)
        }
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        guard let panel else { return }
        MainActor.assumeIsolated {
            QuickLookCoordinator.shared.detach(from: panel)
        }
    }
}

private final class FileNameCellView: NSTableCellView {
    let iconView = NSImageView()
    let nameField = NSTextField(labelWithString: "")
    let tagDotsView = TagDotsView()

    private let iconWidthConstraint: NSLayoutConstraint
    private let iconHeightConstraint: NSLayoutConstraint

    init(identifier: NSUserInterfaceItemIdentifier) {
        self.iconWidthConstraint = iconView.widthAnchor.constraint(equalToConstant: 16)
        self.iconHeightConstraint = iconView.heightAnchor.constraint(equalToConstant: 16)
        super.init(frame: .zero)
        self.identifier = identifier

        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.imageScaling = .scaleProportionallyUpOrDown

        nameField.translatesAutoresizingMaskIntoConstraints = false
        nameField.isEditable = false
        nameField.isSelectable = false
        nameField.isBordered = false
        nameField.drawsBackground = false
        nameField.lineBreakMode = .byTruncatingMiddle
        nameField.usesSingleLineMode = true
        nameField.font = .systemFont(ofSize: 13)
        nameField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        nameField.setContentHuggingPriority(.defaultLow, for: .horizontal)

        tagDotsView.translatesAutoresizingMaskIntoConstraints = false
        tagDotsView.setContentCompressionResistancePriority(.required, for: .horizontal)
        tagDotsView.setContentHuggingPriority(.required, for: .horizontal)

        addSubview(iconView)
        addSubview(nameField)
        addSubview(tagDotsView)

        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconWidthConstraint,
            iconHeightConstraint,

            nameField.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 7),
            nameField.centerYAnchor.constraint(equalTo: centerYAnchor),

            tagDotsView.leadingAnchor.constraint(greaterThanOrEqualTo: nameField.trailingAnchor, constant: 6),
            tagDotsView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            tagDotsView.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(name: String, icon: NSImage, iconSize: CGFloat, tags: [FinderTag], alpha: CGFloat) {
        if !nameField.isEditable {
            nameField.stringValue = name
        }
        if abs(iconWidthConstraint.constant - iconSize) > 0.25 {
            iconWidthConstraint.constant = iconSize
            iconHeightConstraint.constant = iconSize
        }
        iconView.image = icon
        tagDotsView.configure(tags: tags)
        alphaValue = alpha
    }
}

private final class FileTextCellView: NSTableCellView {
    let labelField = NSTextField(labelWithString: "")

    init(identifier: NSUserInterfaceItemIdentifier, alignment: NSTextAlignment) {
        super.init(frame: .zero)
        self.identifier = identifier

        labelField.translatesAutoresizingMaskIntoConstraints = false
        labelField.isEditable = false
        labelField.isSelectable = false
        labelField.isBordered = false
        labelField.drawsBackground = false
        labelField.lineBreakMode = .byTruncatingTail
        labelField.usesSingleLineMode = true
        labelField.alignment = alignment
        labelField.font = .systemFont(ofSize: 12)
        labelField.textColor = .secondaryLabelColor

        addSubview(labelField)

        NSLayoutConstraint.activate([
            labelField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            labelField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            labelField.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(text: String, alpha: CGFloat) {
        labelField.stringValue = text
        alphaValue = alpha
    }
}
