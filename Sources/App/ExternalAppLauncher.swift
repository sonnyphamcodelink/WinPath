import AppKit
import Foundation

enum ExternalAppLauncherError: LocalizedError {
    case unavailableInAppStoreBuild
    case commandFailed(exitCode: Int32, message: String)

    var errorDescription: String? {
        switch self {
        case .unavailableInAppStoreBuild:
            return "Setting WinPath as the default file viewer automatically is not available in the sandboxed environment."
        case let .commandFailed(exitCode, message):
            let details = message.trimmingCharacters(in: .whitespacesAndNewlines)
            if details.isEmpty {
                return "Command failed with exit code \(exitCode)."
            }
            return "Command failed (\(exitCode)): \(details)"
        }
    }
}

struct ExternalAppLauncher {
    private static let fallbackBundleIdentifier = "com.sonnypham.WinPath"

    private static var currentBundleIdentifier: String {
        Bundle.main.bundleIdentifier ?? fallbackBundleIdentifier
    }

    @discardableResult
    static func openFolder(_ url: URL, inAppWithBundleID bundleID: String) -> Bool {
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return false
        }
        let configuration = NSWorkspace.OpenConfiguration()
        NSWorkspace.shared.open([url], withApplicationAt: appURL, configuration: configuration)
        return true
    }

    static func openFile(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    static func isDefaultFileViewer() -> Bool {
        CFPreferencesAppSynchronize(kCFPreferencesAnyApplication)
        let configuredViewer = CFPreferencesCopyAppValue(
            "NSFileViewer" as CFString,
            kCFPreferencesAnyApplication
        ) as? String
        return configuredViewer == currentBundleIdentifier
    }

    static func setAsDefaultFileViewer(_ enabled: Bool) throws {
        #if DIRECT_BUILD
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        if enabled {
            process.arguments = ["write", "-g", "NSFileViewer", "-string", currentBundleIdentifier]
        } else {
            process.arguments = ["delete", "-g", "NSFileViewer"]
        }

        let stderrPipe = Pipe()
        process.standardError = stderrPipe
        process.standardOutput = Pipe()

        try process.run()
        process.waitUntilExit()

        if process.terminationStatus != 0 {
            let errorData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            let errorMessage = String(data: errorData, encoding: .utf8) ?? ""
            // Deleting an already-absent NSFileViewer key is not an error.
            if !enabled && errorMessage.localizedCaseInsensitiveContains("not found") {
                return
            }
            throw ExternalAppLauncherError.commandFailed(
                exitCode: process.terminationStatus,
                message: errorMessage
            )
        }
        #else
        throw ExternalAppLauncherError.unavailableInAppStoreBuild
        #endif
    }

    static var manualFileViewerCommand: String {
        "defaults write -g NSFileViewer -string \(currentBundleIdentifier)"
    }
}
