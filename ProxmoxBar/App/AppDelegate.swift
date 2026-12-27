import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let services = AppServices()

    private let welcome = WelcomePresenter()

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !isHostingTests else { return }
        services.notifications.configure()
        welcome.presentIfNeeded()
        services.watcher.start()
    }

    // Unit tests run inside the app, which must not poll servers or publish widget data meanwhile.
    private var isHostingTests: Bool {
        #if DEBUG
            ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        #else
            false
        #endif
    }

    func applicationWillTerminate(_ notification: Notification) {
        services.watcher.stop()
    }

    nonisolated func applicationShouldTerminateAfterLastWindowClosed(
        _ sender: NSApplication
    ) -> Bool {
        false
    }
}
