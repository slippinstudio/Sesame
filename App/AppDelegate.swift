import AppKit
import Foundation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let coordinator = AppCoordinator()
    private lazy var settingsController = SettingsWindowController(coordinator: coordinator)
    private lazy var onboardingController = OnboardingWindowController(coordinator: coordinator) { [weak self] in
        self?.coordinator.hasCompletedOnboarding = true
    }
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        coordinator.onOpenOnboarding = { [weak self] in
            self?.onboardingController.present()
        }

        createStatusItem()
        coordinator.start()

        if !coordinator.hasCompletedOnboarding {
            onboardingController.present()
        } else if !coordinator.permissionStatus.fullDiskAccess {
            settingsController.selectCategory(.permissions)
            settingsController.show()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        coordinator.stop()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settingsController.show()
        return true
    }

    private func createStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            let image = NSImage(
                systemSymbolName: "checkmark.message",
                accessibilityDescription: "Sesame"
            )
            image?.isTemplate = true
            button.image = image
            // Intentionally do NOT set button.toolTip to prevent AppKit from
            // leaving an orphaned NSToolTipPanel floating near the center of the screen.
        }

        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        coordinator.refreshPermissions()

        if !coordinator.permissionStatus.fullDiskAccess {
            menu.addItem(makeItem(
                title: String(localized: "menu.permission_missing"),
                symbol: "exclamationmark.triangle",
                action: #selector(openPermissionSettings)
            ))
            menu.addItem(.separator())
        }

        if let latest = coordinator.recentEvents.first {
            let prefix = String(localized: "menu.copy_latest")
            menu.addItem(makeItem(
                title: "\(prefix): \(latest.code)",
                symbol: "doc.on.doc",
                action: #selector(copyLatestCode)
            ))
            menu.addItem(.separator())
        }

        let pauseTitle = coordinator.isMonitoringPaused
            ? String(localized: "menu.resume_monitoring")
            : String(localized: "menu.pause_monitoring")
        let pauseSymbol = coordinator.isMonitoringPaused ? "play.circle" : "pause.circle"
        menu.addItem(makeItem(title: pauseTitle, symbol: pauseSymbol, action: #selector(toggleMonitoringPaused)))

        menu.addItem(.separator())

        menu.addItem(makeItem(
            title: String(localized: "menu.settings"),
            symbol: "gearshape",
            action: #selector(openSettings),
            keyEquivalent: ","
        ))

        menu.addItem(.separator())

        menu.addItem(makeItem(
            title: String(localized: "menu.quit"),
            symbol: "power",
            action: #selector(quitApp),
            keyEquivalent: "q"
        ))
    }

    private func makeItem(
        title: String,
        symbol: String,
        action: Selector,
        keyEquivalent: String = ""
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        item.target = self
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        image?.isTemplate = true
        item.image = image
        return item
    }

    @objc private func copyLatestCode() {
        guard let latest = coordinator.recentEvents.first else { return }
        coordinator.copyCode(latest.code)
    }

    @objc private func toggleMonitoringPaused() {
        coordinator.toggleMonitoringPaused()
    }

    @objc private func openPermissionSettings() {
        settingsController.selectCategory(.permissions)
        settingsController.show()
    }

    @objc private func openSettings() {
        settingsController.show()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}
