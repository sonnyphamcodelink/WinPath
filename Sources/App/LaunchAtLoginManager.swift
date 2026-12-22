import Foundation
import ServiceManagement

@MainActor
final class LaunchAtLoginManager {
    static let shared = LaunchAtLoginManager()

    private static let defaultConfiguredKey = "WinPath.hasConfiguredDefaultLaunchAtLogin"
    private let userDefaults: UserDefaults

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
    }

    var status: SMAppService.Status {
        SMAppService.mainApp.status
    }

    var isEnabled: Bool {
        switch SMAppService.mainApp.status {
        case .enabled, .requiresApproval:
            return true
        case .notRegistered, .notFound:
            return false
        @unknown default:
            return false
        }
    }

    var requiresApproval: Bool {
        SMAppService.mainApp.status == .requiresApproval
    }

    /// Registers WinPath to open at login by default on first launch.
    /// Once configured (or toggled by the user), subsequent launches respect the user's preference.
    func enableDefaultIfNeeded() {
        guard !userDefaults.bool(forKey: Self.defaultConfiguredKey) else {
            return
        }
        userDefaults.set(true, forKey: Self.defaultConfiguredKey)

        if SMAppService.mainApp.status == .notRegistered {
            try? SMAppService.mainApp.register()
        }
    }

    func setEnabled(_ enabled: Bool) throws {
        userDefaults.set(true, forKey: Self.defaultConfiguredKey)
        if enabled {
            if SMAppService.mainApp.status != .enabled {
                try SMAppService.mainApp.register()
            }
        } else {
            if SMAppService.mainApp.status == .enabled || SMAppService.mainApp.status == .requiresApproval {
                try SMAppService.mainApp.unregister()
            }
        }
    }

    func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
