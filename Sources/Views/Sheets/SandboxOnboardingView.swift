import Foundation
import SwiftUI

struct SandboxOnboardingView: View {
    let errorMessage: String?
    let onGrantHomeFolder: () -> Void
    let onChooseCustomFolder: () -> Void
    let onDismiss: () -> Void

    private var homePath: String {
        FileManager.default.homeDirectoryForCurrentUser.path(percentEncoded: false)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.accentColor.opacity(0.14))
                        .frame(width: 48, height: 48)

                    Image(systemName: "folder.badge.person.crop")
                        .font(.system(size: 24, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Welcome to MacExplorer")
                        .font(.title3.weight(.semibold))

                    Text("Grant folder access to start browsing your files.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Because this is the Mac App Store sandboxed build, macOS asks you to approve the folders MacExplorer can read and manage.")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)

                Text("Granting access to your Home folder (\(homePath)) lets you browse Desktop, Documents, Downloads, and project folders seamlessly. Your permissions are stored locally as security-scoped bookmarks and can be managed anytime in Settings → System Integration.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
            )

            if let errorMessage, !errorMessage.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.orange.opacity(0.12))
                )
            }

            Divider()

            HStack(spacing: 10) {
                Button("Not Now") {
                    onDismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button("Choose Custom Folder…") {
                    onChooseCustomFolder()
                }

                Button("Grant Home Folder (~)") {
                    onGrantHomeFolder()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 480)
    }
}
