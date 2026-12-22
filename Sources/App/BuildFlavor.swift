import Darwin
import Foundation
import MacExplorerCore

enum BuildFlavor {
    static var isAppStore: Bool {
        #if APPSTORE_BUILD
        return true
        #else
        return false
        #endif
    }

    static func makeAccessManager() -> AccessManager {
        #if APPSTORE_BUILD
        return SandboxedAccessManager()
        #else
        let home = realUserHomeDirectoryURL
        let protectedRoots = [
            home.appendingPathComponent("Desktop", isDirectory: true),
            home.appendingPathComponent("Documents", isDirectory: true),
            home.appendingPathComponent("Downloads", isDirectory: true),
            home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        ]
        return DirectAccessManager(
            protectedRoots: protectedRoots,
            protectExternalVolumes: true
        )
        #endif
    }

    /// Returns the real user home directory (`/Users/<username>`), even inside an App Sandbox
    /// where `FileManager.default.homeDirectoryForCurrentUser` points to the app container.
    static var realUserHomeDirectoryURL: URL {
        if let pw = getpwuid(getuid()), let dirPtr = pw.pointee.pw_dir {
            let path = String(cString: dirPtr)
            if !path.isEmpty {
                return URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
            }
        }
        return FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL
    }
}
