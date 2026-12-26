import AppKit
import SwiftUI

@MainActor
final class OnboardingWindowController: NSWindowController, NSWindowDelegate {
    private let coordinator: AppCoordinator
    private let onFinished: () -> Void

    init(coordinator: AppCoordinator, onFinished: @escaping () -> Void) {
        self.coordinator = coordinator
        self.onFinished = onFinished

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 540),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Sesame"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true

        super.init(window: window)
        window.delegate = self
        shouldCascadeWindows = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    func present() {
        guard let window else { return }
        coordinator.refreshPermissions()
        let contentView = OnboardingView(coordinator: coordinator) { [weak self] in
            self?.finish()
        }
        window.contentViewController = NSHostingController(rootView: contentView)
        window.setContentSize(NSSize(width: 440, height: 540))
        window.center()
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        coordinator.closePermissionGuides()
    }

    private func finish() {
        coordinator.closePermissionGuides()
        onFinished()
        close()
    }
}
