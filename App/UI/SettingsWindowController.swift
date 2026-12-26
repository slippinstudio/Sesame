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
}

@MainActor
final class SettingsWindowController: NSWindowController, NSToolbarDelegate {
    private let coordinator: AppCoordinator
    private let navigation = SettingsNavigationState()
    private let toolbar = NSToolbar(identifier: "sesame-settings-toolbar")

    init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
        let rootView = SettingsContentView(coordinator: coordinator, navigation: navigation)
        let hostingController = NSHostingController(rootView: rootView)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 540),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.contentViewController = hostingController
        window.setContentSize(NSSize(width: 420, height: 540))
        window.title = ""
        window.titleVisibility = .visible
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true

        super.init(window: window)
        shouldCascadeWindows = false
        configureToolbar(for: window)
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
        NSApp.activate(ignoringOtherApps: true)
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
        )?.withSymbolConfiguration(.init(pointSize: 16, weight: .regular))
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
