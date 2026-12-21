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
        return DirectAccessManager()
        #endif
    }
}
