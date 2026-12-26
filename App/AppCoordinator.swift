import AppKit
import Foundation
import Observation

struct ApplicationMetadata: Sendable {
    let name: String
    let version: String
    let build: String
    let copyright: String

    init(bundle: Bundle = .main) {
        self.name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? "Sesame"
        self.version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
        self.build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        self.copyright = "© 2026 SlippinDylan Studio"
    }

    var versionAndBuild: String {
        "Version \(version) (\(build))"
    }
}

@MainActor
@Observable
final class AppCoordinator {
    var config: AppConfig
    var recentEvents: [VerificationCodeEvent] = []
    var permissionStatus: PermissionStatus = .unknown
    var launchAtLoginEnabled: Bool = LaunchAtLoginService.isEnabled
    var isMonitoringPaused = false
    var canCheckForUpdates = false

    let metadata = ApplicationMetadata()
    let languageController = ApplicationLanguageController()
    let updateController: any ApplicationUpdating
    let permissionGuidance = PermissionGuidanceService()

    private static let onboardingCompletedKey = "hasCompletedOnboarding"

    var hasCompletedOnboarding: Bool {
        get { UserDefaults.standard.bool(forKey: Self.onboardingCompletedKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.onboardingCompletedKey) }
    }

    var onOpenOnboarding: (() -> Void)?

    private let configStore = ConfigStore()
    private let inputService = ClipboardAndInputService()
    private var messageMonitor: MessageMonitorService?
    private var mailMonitor: MailMonitorService?
    private var floatingPanelController: FloatingCodePanelController?
    private var lastEventByCode: [String: Date] = [:]

    private static let dedupeWindowSeconds: TimeInterval = 10
    private static let maxRecentEvents = 20

    init(updateController: (any ApplicationUpdating)? = nil) {
        let loadedConfig: AppConfig
        do {
            loadedConfig = try configStore.load()
        } catch {
            AppLogger.shared.warning("Failed to load config, using defaults: \(error.localizedDescription)")
            loadedConfig = .default
        }
        let resolvedUpdater = updateController ?? ApplicationUpdateController()
        self.config = loadedConfig
        self.updateController = resolvedUpdater
        self.canCheckForUpdates = resolvedUpdater.canCheckForUpdates
        self.permissionStatus = PermissionManager.currentStatus()
        self.launchAtLoginEnabled = LaunchAtLoginService.isEnabled

        resolvedUpdater.onCanCheckForUpdatesChanged = { [weak self] canCheck in
            self?.canCheckForUpdates = canCheck
        }
    }

    func start() {
        AppLogger.shared.info("Sesame starting (macOS \(ProcessInfo.processInfo.operatingSystemVersionString))")
        refreshPermissions()
        syncMonitors()
    }

    func stop() {
        let messages = messageMonitor
        let mail = mailMonitor
        messageMonitor = nil
        mailMonitor = nil
        Task {
            await messages?.stop()
            await mail?.stop()
        }
        floatingPanelController?.dismiss()
    }

    func refreshPermissions() {
        let previous = permissionStatus
        let updated = PermissionManager.currentStatus()
        permissionStatus = updated
        // SMAppService is the single source of truth for Login Items.
        launchAtLoginEnabled = LaunchAtLoginService.isEnabled

        if !previous.fullDiskAccess && updated.fullDiskAccess {
            let messages = messageMonitor
            let mail = mailMonitor
            Task {
                await messages?.refreshBaselineIfNeeded()
                await mail?.start()
            }
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        _ = LaunchAtLoginService.setEnabled(enabled)
        let actual = LaunchAtLoginService.isEnabled
        launchAtLoginEnabled = actual
        updateConfig { $0.launchAtLogin = actual }
    }

    func openFullDiskAccessGuide() {
        permissionGuidance.openFullDiskAccessGuide { [weak self] in
            self?.refreshPermissions()
        }
    }

    func openAccessibilityGuide() {
        permissionGuidance.openAccessibilityGuide { [weak self] in
            self?.refreshPermissions()
        }
    }

    func closePermissionGuides() {
        permissionGuidance.close()
    }

    func reopenOnboarding() {
        onOpenOnboarding?()
    }

    func toggleMonitoringPaused() {
        isMonitoringPaused.toggle()
        syncMonitors()
    }

    func checkForUpdates() {
        updateController.checkForUpdates()
    }

    func updateConfig(_ mutate: (inout AppConfig) -> Void) {
        var updated = config
        mutate(&updated)
        config = updated

        do {
            try configStore.save(updated)
        } catch {
            AppLogger.shared.error("Failed to save config: \(error.localizedDescription)")
        }

        let messages = messageMonitor
        let mail = mailMonitor
        Task {
            await messages?.updateConfig(updated)
            await mail?.updateConfig(updated)
        }
        syncMonitors()
    }

    func copyCode(_ code: String) {
        inputService.copy(code)
    }

    func clearHistory() {
        recentEvents.removeAll()
    }

    func openLogFile() {
        let url = AppLogger.shared.logFileURL
        if !FileManager.default.fileExists(atPath: url.path) {
            AppLogger.shared.info("Log file opened")
        }
        NSWorkspace.shared.open(url)
    }

    func triggerTestCode() {
        let event = VerificationCodeEvent(
            code: "482916",
            source: .test,
            sender: "Sesame",
            preview: "Your test verification code is 482916.",
            receivedAt: Date()
        )
        showFloatingPanel(for: event)
    }

    private func syncMonitors() {
        if !isMonitoringPaused && config.listenMessages {
            if messageMonitor == nil {
                let monitor = MessageMonitorService(config: config) { [weak self] event in
                    Task { @MainActor in
                        self?.handleDetectedEvent(event)
                    }
                }
                messageMonitor = monitor
                Task { await monitor.start() }
            }
        } else if let existing = messageMonitor {
            messageMonitor = nil
            Task { await existing.stop() }
        }

        if !isMonitoringPaused && config.listenMail {
            if mailMonitor == nil {
                let monitor = MailMonitorService(config: config) { [weak self] event in
                    Task { @MainActor in
                        self?.handleDetectedEvent(event)
                    }
                }
                mailMonitor = monitor
                Task { await monitor.start() }
            }
        } else if let existing = mailMonitor {
            mailMonitor = nil
            Task { await existing.stop() }
        }
    }

    private func handleDetectedEvent(_ event: VerificationCodeEvent) {
        let now = Date()
        if let previous = lastEventByCode[event.code],
           now.timeIntervalSince(previous) < Self.dedupeWindowSeconds {
            return
        }
        lastEventByCode[event.code] = now
        lastEventByCode = lastEventByCode.filter { now.timeIntervalSince($0.value) < 60 }

        AppLogger.shared.info("Detected code from \(event.source.rawValue) (\(event.sender))")

        recentEvents.insert(event, at: 0)
        if recentEvents.count > Self.maxRecentEvents {
            recentEvents.removeLast(recentEvents.count - Self.maxRecentEvents)
        }

        guard !inputService.isFrontmostAppIgnored(ignoredBundleIDs: config.ignoredBundleIDs) else {
            AppLogger.shared.info("Frontmost app is in ignoredBundleIDs, skipping automation")
            return
        }

        let canAutoPaste = config.autoPaste && PermissionManager.hasAccessibilityAccess(prompt: false)
        if canAutoPaste {
            performAutoInput(for: event.code)
        } else if config.autoCopy {
            inputService.copy(event.code, restoreAfter: nil)
        }

        if config.floatingWindowEnabled && !canAutoPaste {
            showFloatingPanel(for: event)
        }
    }

    private func performAutoInput(for code: String) {
        let directInput = config.directInput
        let autoCopy = config.autoCopy
        let restoreClipboard = config.restoreClipboard
        let autoEnter = config.autoEnter

        Task { @MainActor in
            if directInput {
                if autoCopy {
                    self.inputService.copy(code, restoreAfter: nil)
                }
                await self.inputService.typeTextDirectly(code)
            } else {
                // Always snapshot when restoreClipboard is enabled so autoCopy=true still restores cleanly.
                let restoreDelay: TimeInterval? = restoreClipboard ? 1.5 : nil
                self.inputService.copy(code, restoreAfter: restoreDelay)
                try? await Task.sleep(nanoseconds: 35_000_000)
                self.inputService.pasteCommandV()
            }

            if autoEnter {
                try? await Task.sleep(nanoseconds: 220_000_000)
                self.inputService.pressReturn()
            }
        }
    }

    private func showFloatingPanel(for event: VerificationCodeEvent) {
        if floatingPanelController == nil {
            floatingPanelController = FloatingCodePanelController()
        }

        let timeout = TimeInterval(max(5, config.floatingWindowTimeoutSeconds))
        floatingPanelController?.show(
            event: event,
            timeout: timeout,
            onCopy: { [weak self] in
                self?.inputService.copy(event.code)
            },
            onFill: { [weak self] in
                guard let self else { return }
                guard PermissionManager.hasAccessibilityAccess(prompt: true) else {
                    self.inputService.copy(event.code)
                    return
                }
                let directInput = self.config.directInput
                let restoreClipboard = self.config.restoreClipboard
                let autoEnter = self.config.autoEnter
                Task { @MainActor in
                    if directInput {
                        await self.inputService.typeTextDirectly(event.code)
                    } else {
                        self.inputService.copy(event.code, restoreAfter: restoreClipboard ? 1.5 : nil)
                        try? await Task.sleep(nanoseconds: 35_000_000)
                        self.inputService.pasteCommandV()
                    }
                    if autoEnter {
                        try? await Task.sleep(nanoseconds: 220_000_000)
                        self.inputService.pressReturn()
                    }
                }
            }
        )
    }
}
