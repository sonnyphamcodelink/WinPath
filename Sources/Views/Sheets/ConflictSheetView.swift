import AppKit
import Foundation
import MacExplorerCore
import SwiftUI

struct ConflictPrompt: Identifiable, Sendable {
    let id = UUID()
    let sourceURL: URL
    let destinationURL: URL
}

struct ConflictSheetView: View {
    let prompt: ConflictPrompt
    let accessManager: AccessManager
    let onResolve: (ConflictDecision) -> Void

    @State private var applyToAll = false
    @State private var loadedSourceMeta: ConflictItemMetadata?
    @State private var loadedDestinationMeta: ConflictItemMetadata?

    private var sourceMeta: ConflictItemMetadata {
        loadedSourceMeta ?? ConflictItemMetadata.placeholder(for: prompt.sourceURL)
    }

    private var destinationMeta: ConflictItemMetadata {
        loadedDestinationMeta ?? ConflictItemMetadata.placeholder(for: prompt.destinationURL)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(.orange)

                VStack(alignment: .leading, spacing: 4) {
                    Text("An item named \"\(prompt.destinationURL.lastPathComponent)\" already exists.")
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)

                    Text("Choose how to handle the conflict in \"\(prompt.destinationURL.deletingLastPathComponent().lastPathComponent)\".")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack(alignment: .top, spacing: 12) {
                ConflictItemCard(title: "Incoming Item", metadata: sourceMeta)
                ConflictItemCard(title: "Existing Item", metadata: destinationMeta)
            }

            Toggle("Apply to all remaining conflicts", isOn: $applyToAll)
                .toggleStyle(.checkbox)

            Divider()

            HStack(spacing: 10) {
                Button("Skip") {
                    onResolve(ConflictDecision(action: .skip, applyToAll: applyToAll))
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button("Replace", role: .destructive) {
                    onResolve(ConflictDecision(action: .replace, applyToAll: applyToAll))
                }

                Button("Keep Both") {
                    onResolve(ConflictDecision(action: .keepBoth, applyToAll: applyToAll))
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520)
        .interactiveDismissDisabled(true)
        .task(id: prompt.id) {
            loadedSourceMeta = ConflictItemMetadata.load(for: prompt.sourceURL, accessManager: accessManager)
            loadedDestinationMeta = ConflictItemMetadata.load(for: prompt.destinationURL, accessManager: accessManager)
        }
    }
}

private struct ConflictItemCard: View {
    let title: String
    let metadata: ConflictItemMetadata

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            HStack(spacing: 8) {
                Image(nsImage: metadata.icon)
                    .resizable()
                    .frame(width: 32, height: 32)

                VStack(alignment: .leading, spacing: 2) {
                    Text(metadata.name)
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Text(metadata.parentPath)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.head)
                }
            }

            Divider()

            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 4) {
                GridRow {
                    Text("Kind:")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(metadata.kind)
                        .font(.caption)
                        .lineLimit(1)
                }

                GridRow {
                    Text("Size:")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(metadata.formattedSize)
                        .font(.caption)
                        .monospacedDigit()
                }

                GridRow {
                    Text("Modified:")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(metadata.formattedModifiedDate)
                        .font(.caption)
                        .monospacedDigit()
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.65), lineWidth: 1)
        )
    }
}

private struct ConflictItemMetadata {
    let name: String
    let parentPath: String
    let kind: String
    let formattedSize: String
    let formattedModifiedDate: String
    let icon: NSImage

    static func placeholder(for url: URL) -> ConflictItemMetadata {
        let standardized = url.standardizedFileURL
        let icon = NSImage(systemSymbolName: "doc", accessibilityDescription: nil)
            ?? NSImage(size: NSSize(width: 32, height: 32))
        return ConflictItemMetadata(
            name: standardized.lastPathComponent,
            parentPath: standardized.deletingLastPathComponent().canonicalFilePath,
            kind: "Item",
            formattedSize: "--",
            formattedModifiedDate: "--",
            icon: icon
        )
    }

    static func load(for url: URL, accessManager: AccessManager) -> ConflictItemMetadata {
        let standardized = url.standardizedFileURL
        let scope = accessManager.beginAccess(to: standardized)

        return withExtendedLifetime(scope) {
            let keys: Set<URLResourceKey> = [
                .isDirectoryKey,
                .isPackageKey,
                .fileSizeKey,
                .contentModificationDateKey
            ]
            let values = try? standardized.resourceValues(forKeys: keys)
            let localizedType = (try? standardized.resourceValues(forKeys: [.localizedTypeDescriptionKey]))?.localizedTypeDescription
            let isDirectory = (values?.isDirectory ?? false) && !(values?.isPackage ?? false)

            let formattedSize: String
            if isDirectory {
                formattedSize = "Folder"
            } else if let byteCount = values?.fileSize {
                formattedSize = ByteCountFormatter.string(fromByteCount: Int64(byteCount), countStyle: .file)
            } else {
                formattedSize = "--"
            }

            let formattedDate: String
            if let modified = values?.contentModificationDate {
                formattedDate = modified.formatted(date: .abbreviated, time: .shortened)
            } else {
                formattedDate = "--"
            }

            let icon = NSWorkspace.shared.icon(forFile: standardized.canonicalFilePath)
            icon.size = NSSize(width: 32, height: 32)

            return ConflictItemMetadata(
                name: standardized.lastPathComponent,
                parentPath: standardized.deletingLastPathComponent().canonicalFilePath,
                kind: localizedType ?? (isDirectory ? "Folder" : "Document"),
                formattedSize: formattedSize,
                formattedModifiedDate: formattedDate,
                icon: icon
            )
        }
    }
}
