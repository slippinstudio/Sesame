import AppKit
import Foundation
import Observation

struct ApplicationMetadata: Sendable {
    let name: String
    let version: String
    let build: String
    let channel: String
    let copyright: String

    init(bundle: Bundle = .main) {
        self.name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? "Sesame"
        self.version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
        self.build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        self.channel = (bundle.object(forInfoDictionaryKey: "SesameUpdateChannel") as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let currentYear = max(2024, Calendar(identifier: .gregorian).component(.year, from: Date()))
        self.copyright = currentYear > 2024
            ? "Copyright © 2024-\(currentYear) SlippinDylan Studio"
            : "Copyright © 2024 SlippinDylan Studio"
    }

    var versionAndBuild: String {
        let displayVersion = (!channel.isEmpty && channel != "stable") ? "\(version)-\(channel)" : version
        return "\(displayVersion) (\(build))"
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
    var updateCheckSchedule: UpdateCheckSchedule = .weekly
    var automaticallyInstallsUpdates = false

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
    private var eventDispatchTask: Task<Void, Never>?
    private var testDispatchTask: Task<Void, Never>?
    private var activeInputTask: Task<Void, Never>?
    private var configSyncTask: Task<Void, Never>?
    private var configRevision: UInt64 = 0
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
        self.updateCheckSchedule = resolvedUpdater.updateCheckSchedule
        self.automaticallyInstallsUpdates = resolvedUpdater.automaticallyInstallsUpdates
        self.permissionStatus = PermissionManager.currentStatus()
        self.launchAtLoginEnabled = LaunchAtLoginService.isEnabled

        resolvedUpdater.onCanCheckForUpdatesChanged = { [weak self] canCheck in
            self?.canCheckForUpdates = canCheck
        }
        resolvedUpdater.onAutomaticallyInstallsUpdatesChanged = { [weak self] enabled in
            self?.automaticallyInstallsUpdates = enabled
        }
    }

    func start() {
        AppLogger.shared.info("Sesame starting (macOS \(ProcessInfo.processInfo.operatingSystemVersionString))")
        refreshPermissions()
        syncMonitors()
        if hasCompletedOnboarding {
            updateController.performLaunchCheckIfNeeded()
        }
    }

    func stop() {
        configRevision &+= 1
        configSyncTask?.cancel()
        configSyncTask = nil
        eventDispatchTask?.cancel()
        eventDispatchTask = nil
        testDispatchTask?.cancel()
        testDispatchTask = nil
        activeInputTask?.cancel()
        activeInputTask = nil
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
            Task { @MainActor [weak self] in
                if let self, let messages, self.messageMonitor === messages, !self.isMonitoringPaused {
                    await messages.restart()
                }
                if let self, let mail, self.mailMonitor === mail, !self.isMonitoringPaused {
                    await mail.start()
                }
            }
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        _ = LaunchAtLoginService.setEnabled(enabled)
        if enabled && LaunchAtLoginService.requiresApproval {
            LaunchAtLoginService.openSystemSettings()
        }
        let actual = LaunchAtLoginService.isEnabled
        launchAtLoginEnabled = actual
        updateConfig { $0.launchAtLogin = actual }
    }

    func openFullDiskAccessGuide(owner: PermissionGuidanceOwner = .settings, onGranted: (@MainActor () -> Void)? = nil) {
        permissionGuidance.openFullDiskAccessGuide(owner: owner) { [weak self] in
            self?.refreshPermissions()
            onGranted?()
        }
    }

    func openAccessibilityGuide(owner: PermissionGuidanceOwner = .settings, onGranted: (@MainActor () -> Void)? = nil) {
        permissionGuidance.openAccessibilityGuide(owner: owner) { [weak self] in
            self?.refreshPermissions()
            onGranted?()
        }
    }

    func closePermissionGuides(for owner: PermissionGuidanceOwner) {
        permissionGuidance.close(for: owner)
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

    func setUpdateCheckSchedule(_ schedule: UpdateCheckSchedule) {
        updateController.setUpdateCheckSchedule(schedule)
        updateCheckSchedule = updateController.updateCheckSchedule
    }

    func setAutomaticallyInstallsUpdates(_ enabled: Bool) {
        updateController.setAutomaticallyInstallsUpdates(enabled)
        automaticallyInstallsUpdates = updateController.automaticallyInstallsUpdates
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

        configRevision &+= 1
        let targetRevision = configRevision
        let previousTask = configSyncTask
        configSyncTask = Task { @MainActor [weak self] in
            await previousTask?.value
            guard let self, self.configRevision == targetRevision else { return }
            let messages = self.messageMonitor
            let mail = self.mailMonitor
            await messages?.updateConfig(updated)
            guard self.configRevision == targetRevision else { return }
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
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            let dir = url.deletingLastPathComponent()
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            fm.createFile(atPath: url.path, contents: nil)
        }
        NSWorkspace.shared.open(url)
    }

    func triggerTestCode() {
        let event = VerificationCodeEvent(
            code: "482916",
            source: .test,
            sender: "Sesame",
            preview: "482916",
            receivedAt: Date()
        )
        testDispatchTask?.cancel()
        testDispatchTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let snapshot = await FloatingCodePanelController.probeCurrentInput()
            guard !Task.isCancelled else { return }
            let currentFrontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
            let matchesFront = snapshot.targetPID != nil && snapshot.targetPID == currentFrontPID
            self.showFloatingPanel(for: event, initialAnchor: matchesFront ? snapshot.floatingAnchor : nil)
        }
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

        let wantsAutoInput = config.autoPaste || config.directInput
        let wantsFloating = config.floatingWindowEnabled
        let hasAccessibility = PermissionManager.hasAccessibilityAccess(prompt: false)

        if !wantsAutoInput && !wantsFloating {
            if config.autoCopy {
                inputService.copy(event.code, restoreAfter: nil)
            }
            return
        }

        guard hasAccessibility else {
            if config.autoCopy {
                inputService.copy(event.code, restoreAfter: nil)
            }
            if wantsFloating {
                showFloatingPanel(for: event, initialAnchor: nil)
            }
            return
        }

        testDispatchTask?.cancel()
        testDispatchTask = nil
        eventDispatchTask?.cancel()
        eventDispatchTask = Task { @MainActor [weak self] in
            let snapshot = await FloatingCodePanelController.probeCurrentInput()
            guard !Task.isCancelled, let self else { return }
            guard !self.inputService.isFrontmostAppIgnored(ignoredBundleIDs: self.config.ignoredBundleIDs) else {
                AppLogger.shared.info("Frontmost app switched to ignoredBundleIDs during probe, skipping automation")
                return
            }

            let currentFrontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
            let targetMatches = snapshot.targetPID != nil && snapshot.targetPID == currentFrontPID
            // Re-read config after the async probe so disabling auto-input mid-probe takes effect immediately.
            let wantsAutoInputNow = self.config.autoPaste || self.config.directInput
            let canAutoInput = wantsAutoInputNow
                && snapshot.isEligibleForAutoInput
                && targetMatches

            if canAutoInput, let currentFrontPID {
                self.performAutoInput(for: event.code, expectedPID: currentFrontPID)
            } else if self.config.autoCopy {
                self.inputService.copy(event.code, restoreAfter: nil)
            }

            if self.config.floatingWindowEnabled && !canAutoInput {
                self.showFloatingPanel(
                    for: event,
                    initialAnchor: targetMatches ? snapshot.floatingAnchor : nil
                )
            }
        }
    }

    private func performAutoInput(for code: String, expectedPID: pid_t) {
        let directInput = config.directInput
        let autoCopy = config.autoCopy
        let restoreClipboard = config.restoreClipboard
        let autoEnter = config.autoEnter

        activeInputTask?.cancel()
        activeInputTask = Task { @MainActor [weak self] in
            let isTargetStillAllowed: @MainActor () -> Bool = { [weak self] in
                guard let self else { return false }
                guard NSWorkspace.shared.frontmostApplication?.processIdentifier == expectedPID else {
                    return false
                }
                return !self.inputService.isFrontmostAppIgnored(ignoredBundleIDs: self.config.ignoredBundleIDs)
            }

            guard let self else { return }
            if directInput {
                if autoCopy {
                    self.inputService.copy(code, restoreAfter: nil)
                }
                guard isTargetStillAllowed() else { return }
                let typedAll = await self.inputService.typeTextDirectly(code, shouldContinue: isTargetStillAllowed)
                guard typedAll else { return }
            } else {
                // Always snapshot when restoreClipboard is enabled so autoCopy=true still restores cleanly.
                let restoreDelay: TimeInterval? = restoreClipboard ? 1.5 : nil
                self.inputService.copy(code, restoreAfter: restoreDelay)
                try? await Task.sleep(nanoseconds: 35_000_000)
                guard !Task.isCancelled, isTargetStillAllowed() else { return }
                self.inputService.pasteCommandV()
            }

            if autoEnter {
                try? await Task.sleep(nanoseconds: 220_000_000)
                guard !Task.isCancelled, isTargetStillAllowed() else { return }
                self.inputService.pressReturn()
            }
        }
    }

    private func showFloatingPanel(for event: VerificationCodeEvent, initialAnchor: FloatingAnchor?) {
        if floatingPanelController == nil {
            floatingPanelController = FloatingCodePanelController()
        }

        let timeout = TimeInterval(max(5, config.floatingWindowTimeoutSeconds))
        floatingPanelController?.show(
            event: event,
            timeout: timeout,
            initialAnchor: initialAnchor,
            isFrontmostAppIgnored: { [weak self] in
                guard let self else { return false }
                return self.inputService.isFrontmostAppIgnored(ignoredBundleIDs: self.config.ignoredBundleIDs)
            },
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
                self.activeInputTask?.cancel()
                self.activeInputTask = Task { @MainActor in
                    if directInput {
                        await self.inputService.typeTextDirectly(event.code)
                    } else {
                        self.inputService.copy(event.code, restoreAfter: restoreClipboard ? 1.5 : nil)
                        try? await Task.sleep(nanoseconds: 35_000_000)
                        guard !Task.isCancelled else { return }
                        self.inputService.pasteCommandV()
                    }
                    if autoEnter {
                        try? await Task.sleep(nanoseconds: 220_000_000)
                        guard !Task.isCancelled else { return }
                        self.inputService.pressReturn()
                    }
                }
            }
        )
    }
}
