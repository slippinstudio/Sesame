import Foundation
import Sparkle

@MainActor
protocol ApplicationUpdating: AnyObject {
    var isConfigured: Bool { get }
    var canCheckForUpdates: Bool { get }
    var automaticallyChecksForUpdates: Bool { get set }
    var automaticallyDownloadsUpdates: Bool { get set }
    var onCanCheckForUpdatesChanged: ((Bool) -> Void)? { get set }

    func checkForUpdates()
}

@MainActor
final class ApplicationUpdateController: NSObject, ApplicationUpdating, SPUUpdaterDelegate {
    let isConfigured: Bool
    private let allowedUpdateChannels: Set<String>
    private var updaterController: SPUStandardUpdaterController?
    private var canCheckForUpdatesObservation: NSKeyValueObservation?
    var onCanCheckForUpdatesChanged: ((Bool) -> Void)?

    init(
        updaterEnabled: Bool = ApplicationUpdateController.readUpdaterEnabled(),
        publicKey: String = (Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines),
        updateChannel: String = Bundle.main.object(forInfoDictionaryKey: "SesameUpdateChannel") as? String ?? "beta"
    ) {
        allowedUpdateChannels = Self.allowedChannels(for: updateChannel)
        let ready = updaterEnabled && !publicKey.isEmpty
        self.isConfigured = ready
        super.init()

        if ready {
            let controller = SPUStandardUpdaterController(
                startingUpdater: true,
                updaterDelegate: self,
                userDriverDelegate: nil
            )
            updaterController = controller
            canCheckForUpdatesObservation = controller.updater.observe(
                \.canCheckForUpdates,
                options: [.new]
            ) { [weak self] _, change in
                guard let canCheck = change.newValue else { return }
                Task { @MainActor [weak self] in
                    self?.onCanCheckForUpdatesChanged?(canCheck)
                }
            }
        }
    }

    var canCheckForUpdates: Bool {
        isConfigured && updaterController?.updater.canCheckForUpdates == true
    }

    var automaticallyChecksForUpdates: Bool {
        get { updaterController?.updater.automaticallyChecksForUpdates ?? false }
        set { updaterController?.updater.automaticallyChecksForUpdates = newValue }
    }

    var automaticallyDownloadsUpdates: Bool {
        get { updaterController?.updater.automaticallyDownloadsUpdates ?? false }
        set { updaterController?.updater.automaticallyDownloadsUpdates = newValue }
    }

    func checkForUpdates() {
        guard canCheckForUpdates else { return }
        updaterController?.checkForUpdates(nil)
    }

    nonisolated func allowedChannels(for updater: SPUUpdater) -> Set<String> {
        allowedUpdateChannels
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
