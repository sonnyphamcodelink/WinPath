import AppKit
import Foundation
import MacExplorerCore
import SwiftUI

struct GetInfoSheetView: View {
    let item: FileItem
    let currentTags: [FinderTag]
    let accessManager: AccessManager
    let onToggleTag: (FinderTag) -> Void
    let onDismiss: () -> Void

    @State private var copiedPath = false
    @State private var loadedMetadata: FileInfoDetails?
    @State private var computedFolderStats: FolderSizeStats?
    @State private var isCalculatingFolderSize = false

    private var metadata: FileInfoDetails {
        loadedMetadata ?? FileInfoDetails.placeholder(for: item)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Header: Icon + Name + Kind
            HStack(spacing: 14) {
                Image(nsImage: metadata.icon)
                    .resizable()
                    .frame(width: 48, height: 48)

                VStack(alignment: .leading, spacing: 3) {
                    Text(item.name)
                        .font(.title3.weight(.semibold))
                        .lineLimit(2)
                        .truncationMode(.middle)

                    Text(metadata.kind)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer()
            }

            Divider()

            // Path with 1-click Copy button
            VStack(alignment: .leading, spacing: 6) {
                Text("Path")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)

                HStack(spacing: 8) {
                    Text(metadata.posixPath)
                        .font(.system(size: 11.5, design: .monospaced))
                        .textSelection(.enabled)
                        .lineLimit(2)
                        .truncationMode(.middle)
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
                        copyPath()
                    } label: {
                        Label(
                            copiedPath ? "Copied" : "Copy",
                            systemImage: copiedPath ? "checkmark" : "doc.on.doc"
                        )
                    }
                    .controlSize(.small)
                }
            }

            // Metadata Grid
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
                GridRow {
                    Text("Kind")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .gridColumnAlignment(.trailing)
                    Text(metadata.kind)
                        .font(.callout)
                        .gridColumnAlignment(.leading)
                }

                GridRow {
                    Text("Size")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    sizeValueView
                }

                GridRow {
                    Text("Created")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Text(metadata.createdDateString)
                        .font(.callout)
                        .monospacedDigit()
                }

                GridRow {
                    Text("Modified")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Text(metadata.modifiedDateString)
                        .font(.callout)
                        .monospacedDigit()
                }

                GridRow {
                    Text("Permissions")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Text(metadata.permissionsString)
                        .font(.system(size: 12, design: .monospaced))
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
            )

            // Interactive Finder Color Tags
            VStack(alignment: .leading, spacing: 8) {
                Text("Finder Tags")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)

                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 94), spacing: 8)],
                    alignment: .leading,
                    spacing: 8
                ) {
                    ForEach(FinderTag.allCases) { tag in
                        let isSelected = currentTags.contains(tag)
                        Button {
                            onToggleTag(tag)
                        } label: {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(Color(nsColor: tag.nsColor))
                                    .overlay(
                                        Circle()
                                            .strokeBorder(Color.primary.opacity(0.2), lineWidth: 0.5)
                                    )
                                    .frame(width: 10, height: 10)

                                Text(tag.finderName)
                                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                                    .foregroundStyle(.primary)

                                Spacer(minLength: 2)

                                if isSelected {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(
                                        isSelected
                                            ? Color.accentColor.opacity(0.15)
                                            : Color(nsColor: .controlBackgroundColor)
                                    )
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(
                                        isSelected
                                            ? Color.accentColor.opacity(0.5)
                                            : Color(nsColor: .separatorColor).opacity(0.55),
                                        lineWidth: 1
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Divider()

            HStack {
                Spacer()
                Button("Done") {
                    onDismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 460)
        .task(id: item.url) {
            loadedMetadata = FileInfoDetails.load(for: item, accessManager: accessManager)
            await computeFolderSizeIfNeeded()
        }
    }

    @ViewBuilder
    private var sizeValueView: some View {
        if item.isDirectory {
            if let stats = computedFolderStats {
                let formatted = ByteCountFormatter.string(fromByteCount: stats.totalBytes, countStyle: .file)
                let countText = stats.itemCount == 1 ? "1 item" : "\(stats.itemCount.formatted()) items"
                Text("\(formatted) (\(countText))")
                    .font(.callout)
                    .monospacedDigit()
            } else if isCalculatingFolderSize {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.mini)
                    Text("Calculating…")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("--")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        } else if let bytes = metadata.fileSizeBytes {
            let formatted = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
            Text("\(formatted) (\(bytes.formatted()) bytes)")
                .font(.callout)
                .monospacedDigit()
        } else {
            Text("--")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private func copyPath() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(metadata.posixPath, forType: .string)
        copiedPath = true
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            copiedPath = false
        }
    }

    private func computeFolderSizeIfNeeded() async {
        guard item.isDirectory else {
            computedFolderStats = nil
            isCalculatingFolderSize = false
            return
        }

        isCalculatingFolderSize = true
        computedFolderStats = nil

        let targetURL = item.url.standardizedFileURL
        let manager = accessManager
        let worker = Task.detached(priority: .utility) {
            FolderSizeCalculator.calculate(for: targetURL, accessManager: manager)
        }
        let result = await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            worker.cancel()
        }

        guard !Task.isCancelled else { return }
        computedFolderStats = result
        isCalculatingFolderSize = false
    }
}

private struct FolderSizeStats: Sendable {
    let totalBytes: Int64
    let itemCount: Int
}

private enum FolderSizeCalculator {
    static func calculate(for url: URL, accessManager: AccessManager) -> FolderSizeStats? {
        let scope = accessManager.beginAccess(to: url)
        return withExtendedLifetime(scope) {
            let keys: Set<URLResourceKey> = [
                .isRegularFileKey,
                .totalFileAllocatedSizeKey,
                .fileSizeKey
            ]

            guard let enumerator = FileManager.default.enumerator(
                at: url,
                includingPropertiesForKeys: Array(keys),
                options: [],
                errorHandler: { _, _ in true }
            ) else {
                return nil
            }

            var totalBytes: Int64 = 0
            var itemCount = 0

            for case let fileURL as URL in enumerator {
                if Task.isCancelled {
                    return nil
                }
                itemCount += 1
                if let values = try? fileURL.resourceValues(forKeys: keys),
                   values.isRegularFile == true {
                    if let size = values.fileSize {
                        totalBytes += Int64(size)
                    } else if let allocated = values.totalFileAllocatedSize {
                        totalBytes += Int64(allocated)
                    }
                }
            }

            return FolderSizeStats(totalBytes: totalBytes, itemCount: itemCount)
        }
    }
}

private struct FileInfoDetails {
    let posixPath: String
    let kind: String
    let fileSizeBytes: Int64?
    let createdDateString: String
    let modifiedDateString: String
    let permissionsString: String
    let icon: NSImage

    static func placeholder(for item: FileItem) -> FileInfoDetails {
        let path = item.url.canonicalFilePath
        let modifiedString = item.modifiedDate?.formatted(date: .abbreviated, time: .shortened) ?? "--"
        let icon = NSImage(
            systemSymbolName: item.isDirectory ? "folder" : "doc",
            accessibilityDescription: nil
        ) ?? NSImage(size: NSSize(width: 48, height: 48))
        return FileInfoDetails(
            posixPath: path,
            kind: item.kindDescription.isEmpty ? "Item" : item.kindDescription,
            fileSizeBytes: item.isDirectory ? nil : item.size,
            createdDateString: "--",
            modifiedDateString: modifiedString,
            permissionsString: "--",
            icon: icon
        )
    }

    static func load(for item: FileItem, accessManager: AccessManager) -> FileInfoDetails {
        let standardized = item.url.standardizedFileURL
        let path = standardized.canonicalFilePath
        let scope = accessManager.beginAccess(to: standardized)

        return withExtendedLifetime(scope) {
            let keys: Set<URLResourceKey> = [
                .creationDateKey,
                .contentModificationDateKey,
                .fileSizeKey
            ]
            let values = try? standardized.resourceValues(forKeys: keys)
            let localizedType = (try? standardized.resourceValues(forKeys: [.localizedTypeDescriptionKey]))?.localizedTypeDescription

            let createdString = values?.creationDate?.formatted(date: .abbreviated, time: .shortened) ?? "--"
            let modifiedDate = values?.contentModificationDate ?? item.modifiedDate
            let modifiedString = modifiedDate?.formatted(date: .abbreviated, time: .shortened) ?? "--"

            let sizeBytes: Int64?
            if item.isDirectory {
                sizeBytes = nil
            } else if let diskSize = values?.fileSize {
                sizeBytes = Int64(diskSize)
            } else {
                sizeBytes = item.size
            }

            let permissions = formatPermissions(atPath: path)

            let icon = NSWorkspace.shared.icon(forFile: path)
            icon.size = NSSize(width: 48, height: 48)

            let kind = localizedType ?? (item.kindDescription.isEmpty ? "Item" : item.kindDescription)

            return FileInfoDetails(
                posixPath: path,
                kind: kind,
                fileSizeBytes: sizeBytes,
                createdDateString: createdString,
                modifiedDateString: modifiedString,
                permissionsString: permissions,
                icon: icon
            )
        }
    }

    private static func formatPermissions(atPath path: String) -> String {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let modeNumber = attrs[.posixPermissions] as? NSNumber else {
            return "--"
        }

        let mode = modeNumber.uint16Value & 0o7777
        let symbolic = symbolicPermissions(for: mode)
        let octal = String(format: "%04o", mode)

        var components = ["\(symbolic) (\(octal))"]
        if let owner = attrs[.ownerAccountName] as? String,
           let group = attrs[.groupOwnerAccountName] as? String {
            components.append("\(owner):\(group)")
        }
        return components.joined(separator: "  ")
    }

    private static func symbolicPermissions(for mode: UInt16) -> String {
        let bits: [(UInt16, Character)] = [
            (0o400, "r"), (0o200, "w"), (0o100, "x"),
            (0o040, "r"), (0o020, "w"), (0o010, "x"),
            (0o004, "r"), (0o002, "w"), (0o001, "x")
        ]
        return String(bits.map { (mask, char) in (mode & mask) != 0 ? char : "-" })
    }
}
