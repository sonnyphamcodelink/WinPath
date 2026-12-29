import AppKit
import Foundation
import MacExplorerCore
import Quartz
import QuickLookThumbnailing
import SwiftUI

struct FileGridView: NSViewRepresentable {
    let items: [FileItem]
    @Binding var selection: Set<URL>
    let currentDirectory: URL
    let cutURLs: Set<URL>
    let iconSize: Double
    let hasPasteableFiles: Bool
    @Binding var renameRequestURL: URL?
    let themeStyle: AppThemeStyle
    let isPinned: (URL) -> Bool
    let actions: FileBrowserActions

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder

        let layout = NSCollectionViewFlowLayout()
        layout.minimumInteritemSpacing = 12
        layout.minimumLineSpacing = 14
        layout.sectionInset = NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)

        let collectionView = KeyHandlingCollectionView()
        collectionView.collectionViewLayout = layout
        collectionView.isSelectable = true
        collectionView.allowsMultipleSelection = true
        collectionView.allowsEmptySelection = true
        collectionView.backgroundColors = [.controlBackgroundColor]
        collectionView.register(FileGridItemView.self, forItemWithIdentifier: FileGridItemView.identifier)

        collectionView.delegate = context.coordinator
        collectionView.dataSource = context.coordinator

        collectionView.registerForDraggedTypes([.fileURL])
        collectionView.setDraggingSourceOperationMask([.copy, .move], forLocal: true)
        collectionView.setDraggingSourceOperationMask([.copy, .move], forLocal: false)

        let coordinator = context.coordinator
        coordinator.collectionView = collectionView

        collectionView.onKeyDown = { [weak coordinator] event in
            coordinator?.handleKeyDown(event) ?? false
        }
        collectionView.contextMenuProvider = { [weak coordinator] event in
            coordinator?.makeContextMenu(for: event)
        }
        collectionView.onDoubleClickAtPoint = { [weak coordinator] point in
            coordinator?.handleDoubleClick(at: point)
        }

        scrollView.documentView = collectionView
        coordinator.update(from: self, collectionView: collectionView)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let collectionView = scrollView.documentView as? KeyHandlingCollectionView else { return }
        context.coordinator.update(from: self, collectionView: collectionView)
    }

    @MainActor
    final class Coordinator: NSObject, NSCollectionViewDataSource, NSCollectionViewDelegate, NSTextFieldDelegate {
        private var parent: FileGridView
        weak var collectionView: KeyHandlingCollectionView?

        private var items: [FileItem] = []
        private var urlToIndex: [String: Int] = [:]
        private var syncedSelectionPaths: Set<String> = []
        private var hasDeferredReload = false
        private var cutPaths: Set<String> = []
        private var lastIconSize: Double = 0
        private var lastThemeStyle: AppThemeStyle?

        private var isUpdatingSelection = false

        private var renamingItem: FileItem?
        private weak var renamingTextField: NSTextField?
        private var isFinishingRename = false

        private let thumbnailCache = GridThumbnailCache()

        init(parent: FileGridView) {
            self.parent = parent
        }

        func update(from newParent: FileGridView, collectionView: KeyHandlingCollectionView) {
            let oldItems = items
            let oldCutPaths = cutPaths
            self.parent = newParent

            let clampedIconSize = min(max(newParent.iconSize, 32), 160)
            let iconSizeChanged = abs(clampedIconSize - lastIconSize) > 0.5
            if iconSizeChanged {
                lastIconSize = clampedIconSize
                if let layout = collectionView.collectionViewLayout as? NSCollectionViewFlowLayout {
                    layout.itemSize = Self.cellSize(for: clampedIconSize)
                    layout.invalidateLayout()
                }
            }

            let canonicalCut = Set(newParent.cutURLs.map(\.canonicalFilePath))
            let change = ItemListChange(from: oldItems, to: newParent.items, renaming: renamingItem?.url)
            hasDeferredReload = change == .afterRename
            let cutChanged = oldCutPaths != canonicalCut
            let themeChanged = lastThemeStyle != newParent.themeStyle
            if themeChanged {
                lastThemeStyle = newParent.themeStyle
            }

            if change == .all || (themeChanged && change != .afterRename) {
                items = newParent.items
                var map: [String: Int] = [:]
                map.reserveCapacity(items.count)
                for (index, item) in items.enumerated() {
                    map[item.url.canonicalFilePath] = index
                }
                urlToIndex = map
                cutPaths = canonicalCut
                collectionView.reloadData()
            } else if case let .rows(changedRows) = change {
                items = newParent.items
                cutPaths = canonicalCut
                // Reconfiguring visible cells, unlike reloading them, keeps a rename in progress.
                let cutRows = oldCutPaths.symmetricDifference(canonicalCut).compactMap { urlToIndex[$0] }
                reconfigureVisibleItems(at: changedRows.union(IndexSet(cutRows)), in: collectionView, iconSize: clampedIconSize)
            } else if cutChanged {
                cutPaths = canonicalCut
                let changedPaths = oldCutPaths.symmetricDifference(canonicalCut)
                var indexPaths = Set<IndexPath>()
                for path in changedPaths {
                    if let idx = urlToIndex[path] {
                        indexPaths.insert(IndexPath(item: idx, section: 0))
                    }
                }
                if !indexPaths.isEmpty {
                    collectionView.reloadItems(at: indexPaths)
                }
            } else if iconSizeChanged {
                reconfigureVisibleItems(at: IndexSet(items.indices), in: collectionView, iconSize: clampedIconSize)
            }

            syncSelection(newParent.selection, on: collectionView)

            if let requestedURL = newParent.renameRequestURL {
                let target = requestedURL.standardizedFileURL
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.parent.renameRequestURL = nil
                    self.beginInlineRename(for: target)
                }
            }
        }

        private static func cellSize(for iconSize: Double) -> NSSize {
            let width = max(iconSize + 34, 88)
            let height = iconSize + 52
            return NSSize(width: width, height: height)
        }

        private func reconfigureVisibleItems(
            at indexes: IndexSet,
            in collectionView: NSCollectionView,
            iconSize: Double
        ) {
            for visibleItem in collectionView.visibleItems() {
                if let gridItem = visibleItem as? FileGridItemView,
                   let indexPath = collectionView.indexPath(for: gridItem),
                   indexes.contains(indexPath.item),
                   indexPath.item < items.count {
                    configure(gridItem: gridItem, with: items[indexPath.item], iconSize: iconSize)
                }
            }
        }

        private func syncSelection(_ selection: Set<URL>, on collectionView: NSCollectionView) {
            var desired = Set<IndexPath>()
            for url in selection {
                if let idx = urlToIndex[url.canonicalFilePath] {
                    desired.insert(IndexPath(item: idx, section: 0))
                }
            }

            // Scroll to the selection only when it changes, not when a reload moves or clears it.
            let selectedPaths = Set(desired.map { items[$0.item].url.canonicalFilePath })
            let selectionChanged = selectedPaths != syncedSelectionPaths
            syncedSelectionPaths = selectedPaths

            if collectionView.selectionIndexPaths != desired {
                isUpdatingSelection = true
                collectionView.selectionIndexPaths = desired
                isUpdatingSelection = false
                if selectionChanged, let firstPath = desired.sorted().first {
                    collectionView.scrollToItems(
                        at: [firstPath],
                        scrollPosition: [.nearestVerticalEdge, .nearestHorizontalEdge]
                    )
                }
            }
        }

        private func selectedItems() -> [FileItem] {
            guard let collectionView else { return [] }
            let sortedPaths = collectionView.selectionIndexPaths.sorted()
            return sortedPaths.compactMap { path in
                guard path.item >= 0, path.item < items.count else { return nil }
                return items[path.item]
            }
        }

        private func configure(gridItem: FileGridItemView, with item: FileItem, iconSize: Double) {
            let isCut = cutPaths.contains(item.url.canonicalFilePath)
            if item.isNavigableDirectory, parent.themeStyle != .macOS {
                let themedIcon = ThemedIconProvider.shared.icon(
                    for: item,
                    theme: parent.themeStyle,
                    size: CGFloat(iconSize)
                )
                gridItem.configure(
                    item: item,
                    icon: themedIcon,
                    iconSize: CGFloat(iconSize),
                    isCut: isCut
                )
                return
            }

            let fallbackIcon = NSWorkspace.shared.icon(forFile: item.url.path(percentEncoded: false))
            gridItem.configure(
                item: item,
                icon: fallbackIcon,
                iconSize: CGFloat(iconSize),
                isCut: isCut
            )

            let scale = collectionView?.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
            let targetSize = CGSize(width: iconSize, height: iconSize)
            let targetURL = item.url

            if let cached = thumbnailCache.cachedThumbnail(for: targetURL, size: targetSize, scale: scale) {
                gridItem.updateIcon(cached, for: targetURL)
            } else {
                thumbnailCache.loadThumbnail(for: targetURL, size: targetSize, scale: scale) { [weak gridItem] image in
                    gridItem?.updateIcon(image, for: targetURL)
                }
            }
        }

        // MARK: - NSCollectionViewDataSource

        func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
            items.count
        }

        func collectionView(
            _ collectionView: NSCollectionView,
            itemForRepresentedObjectAt indexPath: IndexPath
        ) -> NSCollectionViewItem {
            guard let gridItem = collectionView.makeItem(
                withIdentifier: FileGridItemView.identifier,
                for: indexPath
            ) as? FileGridItemView else {
                return NSCollectionViewItem()
            }

            if indexPath.item >= 0, indexPath.item < items.count {
                configure(gridItem: gridItem, with: items[indexPath.item], iconSize: lastIconSize > 0 ? lastIconSize : 64)
            }
            return gridItem
        }

        // MARK: - Selection

        func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) {
            propagateSelection(from: collectionView)
        }

        func collectionView(_ collectionView: NSCollectionView, didDeselectItemsAt indexPaths: Set<IndexPath>) {
            propagateSelection(from: collectionView)
        }

        private func propagateSelection(from collectionView: NSCollectionView) {
            guard !isUpdatingSelection else { return }
            let newSelection = Set(
                collectionView.selectionIndexPaths.compactMap { path -> URL? in
                    guard path.item >= 0, path.item < items.count else { return nil }
                    return items[path.item].url.standardizedFileURL
                }
            )
            if parent.selection != newSelection {
                parent.selection = newSelection
            }
            QuickLookCoordinator.shared.updateSelection(urls: selectedItems().map(\.url))
        }

        // MARK: - Keyboard, Double Click & Context Menu

        func handleDoubleClick(at point: NSPoint) {
            guard let collectionView,
                  let indexPath = collectionView.indexPathForItem(at: point),
                  indexPath.item >= 0, indexPath.item < items.count else {
                return
            }
            let targets = selectedItems()
            if targets.isEmpty {
                parent.actions.openItems([items[indexPath.item]])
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
                    self?.collectionView?.selectAll(nil)
                }
            )
        }

        func makeContextMenu(for event: NSEvent) -> NSMenu? {
            guard let collectionView else { return nil }
            let point = collectionView.convert(event.locationInWindow, from: nil)

            let targets: [FileItem]
            if let indexPath = collectionView.indexPathForItem(at: point),
               indexPath.item >= 0, indexPath.item < items.count {
                if !collectionView.selectionIndexPaths.contains(indexPath) {
                    isUpdatingSelection = true
                    collectionView.selectionIndexPaths = [indexPath]
                    isUpdatingSelection = false
                    parent.selection = [items[indexPath.item].url.standardizedFileURL]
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
                anchorView: collectionView
            )
        }

        // MARK: - Inline Rename

        func beginInlineRename(for url: URL) {
            guard let collectionView,
                  let idx = urlToIndex[url.canonicalFilePath],
                  idx >= 0, idx < items.count else {
                return
            }

            let indexPath = IndexPath(item: idx, section: 0)
            let item = items[idx]

            if !collectionView.selectionIndexPaths.contains(indexPath) {
                isUpdatingSelection = true
                collectionView.selectionIndexPaths = [indexPath]
                isUpdatingSelection = false
                parent.selection = [item.url.standardizedFileURL]
            }

            collectionView.scrollToItems(
                at: [indexPath],
                scrollPosition: [.nearestVerticalEdge, .nearestHorizontalEdge]
            )
            collectionView.layoutSubtreeIfNeeded()

            guard let gridItem = collectionView.item(at: indexPath) as? FileGridItemView else {
                return
            }

            let textField = gridItem.nameField
            renamingItem = item
            renamingTextField = textField
            isFinishingRename = false

            textField.stringValue = item.name
            textField.maximumNumberOfLines = 1
            textField.usesSingleLineMode = true
            textField.isEditable = true
            textField.isBezeled = true
            textField.drawsBackground = true
            textField.delegate = self

            collectionView.window?.makeFirstResponder(textField)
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
            textField.usesSingleLineMode = false
            textField.maximumNumberOfLines = 2
            textField.delegate = nil

            renamingItem = nil
            renamingTextField = nil

            if let collectionView {
                collectionView.window?.makeFirstResponder(collectionView)
            }

            if hasDeferredReload {
                hasDeferredReload = false
                DispatchQueue.main.async { [weak self] in
                    guard let self, let collectionView = self.collectionView else { return }
                    self.update(from: self.parent, collectionView: collectionView)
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

        func collectionView(_ collectionView: NSCollectionView, canDragItemsAt indexPaths: Set<IndexPath>, with event: NSEvent) -> Bool {
            !indexPaths.isEmpty
        }

        func collectionView(
            _ collectionView: NSCollectionView,
            pasteboardWriterForItemAt indexPath: IndexPath
        ) -> (any NSPasteboardWriting)? {
            guard indexPath.item >= 0, indexPath.item < items.count else { return nil }
            return items[indexPath.item].url as NSURL
        }

        func collectionView(
            _ collectionView: NSCollectionView,
            validateDrop draggingInfo: any NSDraggingInfo,
            proposedIndexPath proposedDropIndexPath: AutoreleasingUnsafeMutablePointer<NSIndexPath>,
            dropOperation proposedDropOperation: UnsafeMutablePointer<NSCollectionView.DropOperation>
        ) -> NSDragOperation {
            let urls = extractDraggedFileURLs(from: draggingInfo.draggingPasteboard)
            guard !urls.isEmpty else { return [] }

            let mask = draggingInfo.draggingSourceOperationMask
            let isCopy = NSEvent.modifierFlags.contains(.option)
                || (!mask.contains(.move) && mask.contains(.copy))

            let proposed = proposedDropIndexPath.pointee as IndexPath
            if proposedDropOperation.pointee == .on,
               proposed.item >= 0, proposed.item < items.count,
               items[proposed.item].isNavigableDirectory {
                let destination = items[proposed.item].url.standardizedFileURL
                let destPath = destination.canonicalFilePath
                if urls.contains(where: { $0.canonicalFilePath == destPath }) {
                    return []
                }
                return isCopy ? .copy : .move
            }

            proposedDropOperation.pointee = .before
            let destination = parent.currentDirectory.standardizedFileURL
            let destPath = destination.canonicalFilePath
            if !isCopy && urls.allSatisfy({ $0.deletingLastPathComponent().canonicalFilePath == destPath }) {
                return []
            }
            return isCopy ? .copy : .move
        }

        func collectionView(
            _ collectionView: NSCollectionView,
            acceptDrop draggingInfo: any NSDraggingInfo,
            indexPath: IndexPath,
            dropOperation: NSCollectionView.DropOperation
        ) -> Bool {
            let urls = extractDraggedFileURLs(from: draggingInfo.draggingPasteboard)
            guard !urls.isEmpty else { return false }

            let destination: URL
            if dropOperation == .on,
               indexPath.item >= 0, indexPath.item < items.count,
               items[indexPath.item].isNavigableDirectory {
                destination = items[indexPath.item].url.standardizedFileURL
            } else {
                destination = parent.currentDirectory.standardizedFileURL
            }

            let mask = draggingInfo.draggingSourceOperationMask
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
    }
}

final class KeyHandlingCollectionView: NSCollectionView {
    var onKeyDown: ((NSEvent) -> Bool)?
    var contextMenuProvider: ((NSEvent) -> NSMenu?)?
    var onDoubleClickAtPoint: ((NSPoint) -> Void)?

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

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        if event.clickCount == 2 {
            let point = convert(event.locationInWindow, from: nil)
            onDoubleClickAtPoint?(point)
        }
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

private final class FileGridItemView: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("FileGridItemView")

    let iconImageView = NSImageView()
    let nameField = NSTextField(wrappingLabelWithString: "")
    let tagDotsView = TagDotsView()

    private var iconWidthConstraint: NSLayoutConstraint?
    private var iconHeightConstraint: NSLayoutConstraint?
    private var representedURL: URL?

    override var isSelected: Bool {
        didSet {
            updateSelectionAppearance()
        }
    }

    override func loadView() {
        let container = NSView()
        container.wantsLayer = true
        container.layer?.cornerRadius = 8
        self.view = container

        iconImageView.translatesAutoresizingMaskIntoConstraints = false
        iconImageView.imageScaling = .scaleProportionallyUpOrDown

        tagDotsView.translatesAutoresizingMaskIntoConstraints = false

        nameField.translatesAutoresizingMaskIntoConstraints = false
        nameField.isEditable = false
        nameField.isSelectable = false
        nameField.isBordered = false
        nameField.drawsBackground = false
        nameField.alignment = .center
        nameField.font = .systemFont(ofSize: 11.5)
        nameField.lineBreakMode = .byTruncatingMiddle
        nameField.maximumNumberOfLines = 2

        container.addSubview(iconImageView)
        container.addSubview(tagDotsView)
        container.addSubview(nameField)

        let widthConstraint = iconImageView.widthAnchor.constraint(equalToConstant: 64)
        let heightConstraint = iconImageView.heightAnchor.constraint(equalToConstant: 64)
        self.iconWidthConstraint = widthConstraint
        self.iconHeightConstraint = heightConstraint

        NSLayoutConstraint.activate([
            iconImageView.topAnchor.constraint(equalTo: container.topAnchor, constant: 6),
            iconImageView.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            widthConstraint,
            heightConstraint,

            tagDotsView.topAnchor.constraint(equalTo: iconImageView.bottomAnchor, constant: 3),
            tagDotsView.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            tagDotsView.heightAnchor.constraint(equalToConstant: 8),

            nameField.topAnchor.constraint(equalTo: tagDotsView.bottomAnchor, constant: 2),
            nameField.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 4),
            nameField.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -4),
            nameField.bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor, constant: -4)
        ])
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        representedURL = nil
        iconImageView.image = nil
        if !nameField.isEditable {
            nameField.stringValue = ""
        }
        tagDotsView.configure(tags: [])
        view.alphaValue = 1.0
        updateSelectionAppearance()
    }

    func configure(item: FileItem, icon: NSImage, iconSize: CGFloat, isCut: Bool) {
        representedURL = item.url
        iconImageView.image = icon
        iconWidthConstraint?.constant = iconSize
        iconHeightConstraint?.constant = iconSize
        if !nameField.isEditable {
            nameField.stringValue = item.name
        }
        tagDotsView.configure(tags: item.tags)
        view.alphaValue = isCut ? 0.5 : 1.0
        updateSelectionAppearance()
    }

    func updateIcon(_ image: NSImage, for url: URL) {
        guard representedURL?.canonicalFilePath == url.canonicalFilePath else { return }
        iconImageView.image = image
    }

    private func updateSelectionAppearance() {
        if isSelected {
            view.layer?.backgroundColor = NSColor.selectedContentBackgroundColor.withAlphaComponent(0.28).cgColor
        } else {
            view.layer?.backgroundColor = NSColor.clear.cgColor
        }
    }
}

@MainActor
private final class GridThumbnailCache {
    private let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 512
        return c
    }()

    private func keyString(for url: URL, size: CGSize, scale: CGFloat) -> String {
        let pixelDim = Int((max(size.width, size.height) * scale).rounded())
        return "\(url.path)|\(pixelDim)"
    }

    func cachedThumbnail(for url: URL, size: CGSize, scale: CGFloat) -> NSImage? {
        cache.object(forKey: keyString(for: url, size: size, scale: scale) as NSString)
    }

    func loadThumbnail(
        for url: URL,
        size: CGSize,
        scale: CGFloat,
        completion: @escaping @MainActor (NSImage) -> Void
    ) {
        let keyStr = keyString(for: url, size: size, scale: scale)
        if let existing = cache.object(forKey: keyStr as NSString) {
            completion(existing)
            return
        }

        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: size,
            scale: scale,
            representationTypes: .thumbnail
        )
        let cacheBox = UncheckedCacheBox(cache: cache)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { representation, _ in
            guard let nsImage = representation?.nsImage else { return }
            let imageBox = UncheckedImageBox(image: nsImage)
            Task { @MainActor in
                cacheBox.cache.setObject(imageBox.image, forKey: keyStr as NSString)
                completion(imageBox.image)
            }
        }
    }
}

private final class UncheckedCacheBox: @unchecked Sendable {
    let cache: NSCache<NSString, NSImage>
    init(cache: NSCache<NSString, NSImage>) { self.cache = cache }
}

private final class UncheckedImageBox: @unchecked Sendable {
    let image: NSImage
    init(image: NSImage) { self.image = image }
}
