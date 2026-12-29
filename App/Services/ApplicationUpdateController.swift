import AppKit
import Foundation
import Sparkle
import SwiftUI

enum UpdateCheckSchedule: String, CaseIterable, Identifiable, Sendable {
    case onLaunch
    case daily
    case weekly
    case monthly
    case never

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .onLaunch: "settings.updates.schedule.on_launch"
        case .daily: "settings.updates.schedule.daily"
        case .weekly: "settings.updates.schedule.weekly"
        case .monthly: "settings.updates.schedule.monthly"
        case .never: "settings.updates.schedule.never"
        }
    }

    var localizedTitle: String {
        switch self {
        case .onLaunch: String(localized: "settings.updates.schedule.on_launch")
        case .daily: String(localized: "settings.updates.schedule.daily")
        case .weekly: String(localized: "settings.updates.schedule.weekly")
        case .monthly: String(localized: "settings.updates.schedule.monthly")
        case .never: String(localized: "settings.updates.schedule.never")
        }
    }
}

struct UpdateCheckConfiguration: Equatable, Sendable {
    let automaticallyChecksForUpdates: Bool
    let automaticallyDownloadsUpdates: Bool
    let automaticallyInstallsUpdates: Bool
    let updateCheckInterval: TimeInterval?
    let checksInBackgroundOnLaunch: Bool
}

@MainActor
protocol ApplicationUpdating: AnyObject {
    var isConfigured: Bool { get }
    var canCheckForUpdates: Bool { get }
    var updateCheckSchedule: UpdateCheckSchedule { get }
    var automaticallyInstallsUpdates: Bool { get }
    var onCanCheckForUpdatesChanged: ((Bool) -> Void)? { get set }
    var onAutomaticallyInstallsUpdatesChanged: ((Bool) -> Void)? { get set }

    func performLaunchCheckIfNeeded()
    func checkForUpdates()
    func setUpdateCheckSchedule(_ schedule: UpdateCheckSchedule)
    func setAutomaticallyInstallsUpdates(_ enabled: Bool)
}

@MainActor
final class ApplicationUpdateController: NSObject, ApplicationUpdating, SPUUpdaterDelegate {
    static let scheduleDefaultsKey = "SesameUpdateCheckSchedule"
    static let autoInstallDefaultsKey = "SesameUpdateAutomaticallyInstalls"
    private static let dailyInterval: TimeInterval = 86_400
    private static let weeklyInterval: TimeInterval = 604_800
    private static let monthlyInterval: TimeInterval = 2_592_000

    let isConfigured: Bool
    private let allowedUpdateChannels: Set<String>
    private let userDefaults: UserDefaults
    private var updaterController: SPUStandardUpdaterController?
    private var canCheckForUpdatesObservation: NSKeyValueObservation?
    private var automaticallyDownloadsObservation: NSKeyValueObservation?
    private var isApplyingPreferences = false
    private var didPerformLaunchCheck = false
    private(set) var updateCheckSchedule: UpdateCheckSchedule
    private(set) var automaticallyInstallsUpdates: Bool
    var onCanCheckForUpdatesChanged: ((Bool) -> Void)?
    var onAutomaticallyInstallsUpdatesChanged: ((Bool) -> Void)?

    init(
        updaterEnabled: Bool = ApplicationUpdateController.readUpdaterEnabled(),
        publicKey: String = (Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines),
        updateChannel: String = Bundle.main.object(forInfoDictionaryKey: "SesameUpdateChannel") as? String ?? "beta",
        userDefaults: UserDefaults = .standard
    ) {
        allowedUpdateChannels = Self.allowedChannels(for: updateChannel)
        self.userDefaults = userDefaults
        let initial = Self.loadInitialPreferences(from: userDefaults)
        updateCheckSchedule = initial.schedule
        automaticallyInstallsUpdates = initial.autoInstall
        let ready = updaterEnabled && !publicKey.isEmpty
        self.isConfigured = ready
        super.init()

        if ready {
            let controller = SPUStandardUpdaterController(
                startingUpdater: false,
                updaterDelegate: self,
                userDriverDelegate: nil
            )
            applyPreferences(to: controller.updater)
            controller.startUpdater()
            updaterController = controller
            canCheckForUpdatesObservation = controller.updater.observe(
                \.canCheckForUpdates,
                options: [.initial, .new]
            ) { [weak self] updater, _ in
                let canCheck = updater.canCheckForUpdates
                Task { @MainActor [weak self] in
                    self?.onCanCheckForUpdatesChanged?(canCheck)
                }
            }
            automaticallyDownloadsObservation = controller.updater.observe(
                \.automaticallyDownloadsUpdates,
                options: [.new]
            ) { [weak self] _, change in
                guard let enabled = change.newValue else { return }
                if Thread.isMainThread {
                    MainActor.assumeIsolated {
                        self?.handleUpdaterAutomaticallyDownloadsChange(enabled)
                    }
                } else {
                    Task { @MainActor [weak self] in
                        self?.handleUpdaterAutomaticallyDownloadsChange(enabled)
                    }
                }
            }
        }
    }

    func performLaunchCheckIfNeeded() {
        guard !didPerformLaunchCheck, let updaterController else { return }
        didPerformLaunchCheck = true
        if Self.configuration(
            for: updateCheckSchedule,
            automaticallyInstallsUpdates: automaticallyInstallsUpdates
        ).checksInBackgroundOnLaunch {
            updaterController.updater.checkForUpdatesInBackground()
        }
    }

    var canCheckForUpdates: Bool {
        isConfigured && updaterController?.updater.canCheckForUpdates == true
    }

    func checkForUpdates() {
        guard canCheckForUpdates, let updaterController else { return }
        NSApplication.shared.activate()
        updaterController.checkForUpdates(nil)
    }

    func setUpdateCheckSchedule(_ schedule: UpdateCheckSchedule) {
        updateCheckSchedule = schedule
        userDefaults.set(schedule.rawValue, forKey: Self.scheduleDefaultsKey)
        if let updater = updaterController?.updater {
            applyPreferences(to: updater)
        }
    }

    func setAutomaticallyInstallsUpdates(_ enabled: Bool) {
        automaticallyInstallsUpdates = enabled
        userDefaults.set(enabled, forKey: Self.autoInstallDefaultsKey)
        if let updater = updaterController?.updater {
            applyPreferences(to: updater)
        }
    }

    nonisolated func allowedChannels(for updater: SPUUpdater) -> Set<String> {
        allowedUpdateChannels
    }

    static func configuration(
        for schedule: UpdateCheckSchedule,
        automaticallyInstallsUpdates: Bool
    ) -> UpdateCheckConfiguration {
        let effectiveInstall = schedule != .never && automaticallyInstallsUpdates
        switch schedule {
        case .onLaunch:
            return UpdateCheckConfiguration(
                automaticallyChecksForUpdates: false,
                automaticallyDownloadsUpdates: effectiveInstall,
                automaticallyInstallsUpdates: effectiveInstall,
                updateCheckInterval: nil,
                checksInBackgroundOnLaunch: true
            )
        case .daily:
            return UpdateCheckConfiguration(
                automaticallyChecksForUpdates: true,
                automaticallyDownloadsUpdates: effectiveInstall,
                automaticallyInstallsUpdates: effectiveInstall,
                updateCheckInterval: dailyInterval,
                checksInBackgroundOnLaunch: false
            )
        case .weekly:
            return UpdateCheckConfiguration(
                automaticallyChecksForUpdates: true,
                automaticallyDownloadsUpdates: effectiveInstall,
                automaticallyInstallsUpdates: effectiveInstall,
                updateCheckInterval: weeklyInterval,
                checksInBackgroundOnLaunch: false
            )
        case .monthly:
            return UpdateCheckConfiguration(
                automaticallyChecksForUpdates: true,
                automaticallyDownloadsUpdates: effectiveInstall,
                automaticallyInstallsUpdates: effectiveInstall,
                updateCheckInterval: monthlyInterval,
                checksInBackgroundOnLaunch: false
            )
        case .never:
            return UpdateCheckConfiguration(
                automaticallyChecksForUpdates: false,
                automaticallyDownloadsUpdates: false,
                automaticallyInstallsUpdates: false,
                updateCheckInterval: nil,
                checksInBackgroundOnLaunch: false
            )
        }
    }

    static func loadInitialPreferences(
        from defaults: UserDefaults
    ) -> (schedule: UpdateCheckSchedule, autoInstall: Bool) {
        let rawSchedule = defaults.string(forKey: scheduleDefaultsKey)

        let schedule: UpdateCheckSchedule
        if let rawSchedule, let parsed = UpdateCheckSchedule(rawValue: rawSchedule) {
            schedule = parsed
        } else if let automaticChecks = defaults.object(forKey: "SUEnableAutomaticChecks") as? Bool,
                  !automaticChecks {
            schedule = .never
        } else {
            schedule = .weekly
        }

        // SUAutomaticallyUpdate is intentionally not migrated because auto-install is opt-in (default false).
        let autoInstall: Bool
        if defaults.object(forKey: autoInstallDefaultsKey) != nil {
            autoInstall = defaults.bool(forKey: autoInstallDefaultsKey)
        } else {
            autoInstall = false
        }

        return (schedule, autoInstall)
    }

    private func handleUpdaterAutomaticallyDownloadsChange(_ enabled: Bool) {
        guard !isApplyingPreferences else { return }
        if updateCheckSchedule == .never {
            if enabled, let updater = updaterController?.updater {
                isApplyingPreferences = true
                defer { isApplyingPreferences = false }
                updater.automaticallyDownloadsUpdates = false
            }
            return
        }
        guard enabled != automaticallyInstallsUpdates else { return }
        automaticallyInstallsUpdates = enabled
        userDefaults.set(enabled, forKey: Self.autoInstallDefaultsKey)
        onAutomaticallyInstallsUpdatesChanged?(enabled)
    }

    private func applyPreferences(to updater: SPUUpdater) {
        isApplyingPreferences = true
        defer { isApplyingPreferences = false }
        let config = Self.configuration(
            for: updateCheckSchedule,
            automaticallyInstallsUpdates: automaticallyInstallsUpdates
        )
        updater.automaticallyChecksForUpdates = config.automaticallyChecksForUpdates
        updater.automaticallyDownloadsUpdates = config.automaticallyDownloadsUpdates
        if let interval = config.updateCheckInterval {
            updater.updateCheckInterval = interval
        }
    }

    private static func readUpdaterEnabled() -> Bool {
        let raw = Bundle.main.object(forInfoDictionaryKey: "AppUpdaterEnabled")
        if let boolValue = raw as? Bool { return boolValue }
        if let stringValue = raw as? String {
            return stringValue.localizedCaseInsensitiveCompare("YES") == .orderedSame
                || stringValue.localizedCaseInsensitiveCompare("true") == .orderedSame
        }
        return false
    }

    static func allowedChannels(for updateChannel: String) -> Set<String> {
        switch updateChannel.lowercased() {
        case "stable": []
        case "beta": ["beta"]
        case "alpha": ["alpha", "beta"]
        default: ["beta"]
        }
    }
}
