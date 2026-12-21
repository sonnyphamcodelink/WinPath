import SwiftUI

@main
struct MacExplorerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            MainWindowView()
                .onOpenURL { url in
                    if url.scheme?.lowercased() == "macexplorer" {
                        RevealCoordinator.shared.handleRevealURLScheme(url)
                    } else if url.isFileURL {
                        RevealCoordinator.shared.reveal(urls: [url], openIfSingleDirectory: true)
                    }
                }
        }
        .handlesExternalEvents(matching: ["*"])
    }
}
