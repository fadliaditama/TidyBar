import AppKit
import Foundation

@main
@MainActor
final class TidyBarApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let reopenNotification = Notification.Name("com.tidybar.app.openSettings")

    private var settings: AppSettings?
    private var menuBarController: MenuBarController?
    private var hotKeyManager: GlobalHotKeyManager?
    private var settingsWindowController: SettingsWindowController?
    private var distributedObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if activateExistingInstanceIfRunning() {
            NSApp.terminate(nil)
            return
        }

        let settings = AppSettings()
        let hotKeyManager = GlobalHotKeyManager()

        let menuBarController = MenuBarController(settings: settings) { [weak self] in
            self?.openSettings()
        }

        let settingsWindowController = SettingsWindowController(
            settings: settings,
            controller: menuBarController
        )

        settings.onSettingsChanged = { [weak menuBarController] in
            menuBarController?.applySettings()
        }

        settings.onHotKeyChanged = { [weak hotKeyManager, weak settings, weak menuBarController] in
            guard let settings else { return }
            hotKeyManager?.configure(
                enabled: settings.hotKeyEnabled,
                preset: settings.hotKeyPreset
            ) {
                menuBarController?.toggle()
            }
        }

        hotKeyManager.configure(
            enabled: settings.hotKeyEnabled,
            preset: settings.hotKeyPreset
        ) { [weak menuBarController] in
            menuBarController?.toggle()
        }

        self.settings = settings
        self.menuBarController = menuBarController
        self.hotKeyManager = hotKeyManager
        self.settingsWindowController = settingsWindowController

        listenForReopenRequests()

        if !settings.hasOpenedOnce {
            settings.hasOpenedOnce = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                self?.openSettings()
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let distributedObserver {
            DistributedNotificationCenter.default().removeObserver(distributedObserver)
            self.distributedObserver = nil
        }
        hotKeyManager?.teardown()
        menuBarController?.tearDown()
    }

    private func openSettings() {
        settingsWindowController?.show()
    }

    private func activateExistingInstanceIfRunning() -> Bool {
        guard let bundleID = Bundle.main.bundleIdentifier else { return false }
        let currentPID = ProcessInfo.processInfo.processIdentifier
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { $0.processIdentifier != currentPID }

        guard !running.isEmpty else { return false }

        DistributedNotificationCenter.default().postNotificationName(
            Self.reopenNotification,
            object: nil,
            userInfo: nil,
            deliverImmediately: true
        )
        return true
    }

    private func listenForReopenRequests() {
        distributedObserver = DistributedNotificationCenter.default().addObserver(
            forName: Self.reopenNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.openSettings()
            }
        }
    }
}
