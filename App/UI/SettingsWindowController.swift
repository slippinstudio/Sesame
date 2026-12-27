import AppKit
import Observation
import SwiftUI

enum SettingsCategory: Int, CaseIterable, Identifiable {
    case general
    case automation
    case rules
    case permissions
    case history
    case about

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .general: return String(localized: "settings.tab.general")
        case .automation: return String(localized: "settings.tab.automation")
        case .rules: return String(localized: "settings.tab.rules")
        case .permissions: return String(localized: "settings.tab.permissions")
        case .history: return String(localized: "settings.tab.history")
        case .about: return String(localized: "settings.tab.about")
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .automation: return "bolt"
        case .rules: return "slider.horizontal.3"
        case .permissions: return "lock.shield"
        case .history: return "clock"
        case .about: return "info.circle"
        }
    }

    var toolbarItemIdentifier: NSToolbarItem.Identifier {
        NSToolbarItem.Identifier("sesame.settings.\(rawValue)")
    }

    init?(toolbarItemIdentifier: NSToolbarItem.Identifier) {
        guard let category = Self.allCases.first(where: {
            $0.toolbarItemIdentifier == toolbarItemIdentifier
        }) else {
            return nil
        }
        self = category
    }
}

@MainActor
@Observable
final class SettingsNavigationState {
    var selectedCategory: SettingsCategory = .general
    @ObservationIgnored var onPreferredHeightChange: ((CGFloat) -> Void)?
}

@MainActor
final class SettingsWindowController: NSWindowController, NSToolbarDelegate {
    static let contentWidth: CGFloat = 420
    static let minimumContentHeight: CGFloat = 450
    private let coordinator: AppCoordinator
    private let navigation = SettingsNavigationState()
    private let toolbar = NSToolbar(identifier: "sesame-settings-toolbar")
    private var resizeGeneration = 0
    private var lastFittingHeight: CGFloat = minimumContentHeight

    init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
        let rootView = SettingsContentView(coordinator: coordinator, navigation: navigation)
        let hostingController = NSHostingController(rootView: rootView)
        hostingController.sizingOptions = []
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: Self.contentWidth, height: Self.minimumContentHeight),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.contentViewController = hostingController
        window.setContentSize(NSSize(width: Self.contentWidth, height: Self.minimumContentHeight))
        window.title = String(localized: "settings.window_title")
        window.titleVisibility = .visible
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true

        super.init(window: window)
        shouldCascadeWindows = false
        navigation.onPreferredHeightChange = { [weak self] height in
            self?.scheduleResize(toFit: height)
        }
        configureToolbar(for: window)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleWindowScreenChange(_:)),
            name: NSWindow.didChangeScreenNotification,
            object: window
        )
    }

    @objc private func handleWindowScreenChange(_ notification: Notification) {
        resizeWindow(toFit: lastFittingHeight)
    }

    private func scheduleResize(toFit fittingHeight: CGFloat) {
        resizeGeneration += 1
        let generation = resizeGeneration
        Task { @MainActor [weak self] in
            await Task.yield()
            guard let self, generation == self.resizeGeneration else { return }
            self.resizeWindow(toFit: fittingHeight)
        }
    }

    private func resizeWindow(toFit fittingHeight: CGFloat) {
        guard let window, fittingHeight.isFinite, fittingHeight > 0 else { return }
        lastFittingHeight = fittingHeight
        let visibleFrame = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame
        let chromeHeight = window.frameRect(
            forContentRect: NSRect(x: 0, y: 0, width: Self.contentWidth, height: 100)
        ).height - 100
        let maxAllowedContentHeight: CGFloat
        if let visibleFrame {
            maxAllowedContentHeight = max(0, min(720, visibleFrame.height - chromeHeight - 24))
        } else {
            maxAllowedContentHeight = 720
        }
        let effectiveMinHeight = min(Self.minimumContentHeight, maxAllowedContentHeight)
        let contentHeight = min(max(effectiveMinHeight, fittingHeight), maxAllowedContentHeight)
        let targetMinSize = NSSize(width: Self.contentWidth, height: effectiveMinHeight)
        if abs(window.contentMinSize.height - targetMinSize.height) > 0.5
            || abs(window.contentMinSize.width - targetMinSize.width) > 0.5 {
            window.contentMinSize = targetMinSize
        }

        let oldFrame = window.frame
        let contentRect = NSRect(x: 0, y: 0, width: Self.contentWidth, height: contentHeight)
        var newFrame = window.frameRect(forContentRect: contentRect)
        newFrame.origin.x = oldFrame.origin.x
        newFrame.origin.y = oldFrame.maxY - newFrame.height
        if let visibleFrame {
            if newFrame.minY < visibleFrame.minY {
                newFrame.origin.y = visibleFrame.minY
            }
            if newFrame.maxY > visibleFrame.maxY {
                newFrame.origin.y = visibleFrame.maxY - newFrame.height
            }
            if newFrame.maxX > visibleFrame.maxX {
                newFrame.origin.x = visibleFrame.maxX - newFrame.width
            }
            if newFrame.minX < visibleFrame.minX {
                newFrame.origin.x = visibleFrame.minX
            }
        }
        guard abs(oldFrame.height - newFrame.height) > 0.5
            || abs(oldFrame.origin.x - newFrame.origin.x) > 0.5
            || abs(oldFrame.origin.y - newFrame.origin.y) > 0.5 else { return }
        window.setFrame(newFrame, display: true, animate: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    func selectCategory(_ category: SettingsCategory) {
        guard navigation.selectedCategory != category else { return }
        navigation.selectedCategory = category
        toolbar.selectedItemIdentifier = category.toolbarItemIdentifier
    }

    func show() {
        guard let window else { return }
        coordinator.refreshPermissions()
        if !window.isVisible {
            window.center()
        }
        NSApplication.shared.activate()
        showWindow(nil)
        window.makeKeyAndOrderFront(nil)
    }

    private func configureToolbar(for window: NSWindow) {
        toolbar.delegate = self
        toolbar.displayMode = .iconAndLabel
        toolbar.allowsUserCustomization = false
        toolbar.autosavesConfiguration = false
        window.toolbarStyle = .preference
        window.toolbar = toolbar
        window.titlebarSeparatorStyle = .none
        toolbar.selectedItemIdentifier = navigation.selectedCategory.toolbarItemIdentifier
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        SettingsCategory.allCases.map(\.toolbarItemIdentifier)
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarAllowedItemIdentifiers(toolbar)
    }

    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarAllowedItemIdentifiers(toolbar)
    }

    func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        guard let category = SettingsCategory(toolbarItemIdentifier: itemIdentifier) else {
            return nil
        }
        let item = NSToolbarItem(itemIdentifier: itemIdentifier)
        item.label = category.title
        item.paletteLabel = category.title
        item.image = NSImage(
            systemSymbolName: category.symbol,
            accessibilityDescription: category.title
        )?.withSymbolConfiguration(.init(pointSize: 18, weight: .regular))
        item.target = self
        item.action = #selector(selectToolbarItem(_:))
        item.tag = category.rawValue
        item.isBordered = false
        return item
    }

    @objc private func selectToolbarItem(_ sender: NSToolbarItem) {
        guard let category = SettingsCategory(rawValue: sender.tag) else { return }
        selectCategory(category)
    }
}
