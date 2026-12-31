import AppKit
import Combine
import OnboardKit

@MainActor
final class OnboardingWindowController {
    private let coordinator: AppCoordinator
    private let onFinished: () -> Void
    private var keyWindowObserver: AnyCancellable?

    private lazy var windowController = OnboardWindowController(
        steps: steps,
        configuration: configuration,
        windowTitle: "Sesame",
        onCompleted: { [weak self] in
            self?.endPresentation()
            self?.onFinished()
        },
        onDismissed: { [weak self] in
            self?.endPresentation()
        }
    )

    init(coordinator: AppCoordinator, onFinished: @escaping () -> Void) {
        self.coordinator = coordinator
        self.onFinished = onFinished
    }

    func present() {
        refreshPermissions()
        if let window = windowController.window {
            keyWindowObserver = NotificationCenter.default
                .publisher(for: NSWindow.didBecomeKeyNotification, object: window)
                .sink { [weak self] _ in self?.refreshPermissions() }
        }
        windowController.present()
    }

    private func endPresentation() {
        keyWindowObserver = nil
        coordinator.closePermissionGuides(for: .onboarding)
    }

    private func refreshPermissions() {
        coordinator.refreshPermissions()
        windowController.update(steps: steps)
    }

    private func permissionGranted() {
        windowController.update(steps: steps)
        windowController.bringToFront()
    }

    private var configuration: OnboardConfiguration {
        let locale = Bundle.main.preferredLocalizations.first.flatMap(OnboardLocale.init(rawValue:)) ?? .en
        var copy = OnboardChromeCopy.resolved(for: locale)
        copy.back = String(localized: "onboarding.action.back")
        copy.next = String(localized: "onboarding.action.continue")
        copy.start = String(localized: "onboarding.action.start")
        copy.finish = String(localized: "onboarding.action.finish")
        copy.grant = String(localized: "onboarding.permissions.authorize")
        copy.granted = String(localized: "settings.permissions.granted")
        copy.requiredBadge = String(localized: "onboarding.permissions.required")
        copy.optionalBadge = String(localized: "onboarding.permissions.optional")
        copy.stepCounterFormat = { current, total in
            String(localized: "onboarding.step_counter", defaultValue: "Step \(current) of \(total)")
        }
        #if DEBUG
        let showsRestartButton = true
        #else
        let showsRestartButton = false
        #endif
        return OnboardConfiguration(
            showsRestartButton: showsRestartButton,
            locale: locale,
            chromeCopy: copy
        )
    }

    private var steps: [OnboardStep] {
        [
            .welcome(.init(
                title: String(localized: "onboarding.welcome.title"),
                subtitle: String(localized: "onboarding.welcome.body")
            )),
            .permissions(permissions),
            .preferences(
                id: "automationPreferences",
                .init(
                    title: String(localized: "onboarding.preferences.title"),
                    subtitle: String(localized: "onboarding.preferences.body"),
                    items: automationPreferenceItems
                )
            ),
            .preferences(
                id: "generalPreferences",
                .init(
                    title: String(localized: "onboarding.general.title"),
                    subtitle: String(localized: "onboarding.general.body"),
                    items: generalPreferenceItems
                )
            ),
            .complete(.init(
                title: String(localized: "onboarding.complete.title"),
                subtitle: String(localized: "onboarding.complete.body")
            )),
        ]
    }

    private var permissions: OnboardPermissionsContent {
        OnboardPermissionsContent(
            title: String(localized: "onboarding.permissions.title"),
            subtitle: String(localized: "onboarding.permissions.body"),
            items: [
                .init(
                    id: "fullDiskAccess",
                    icon: .system("internaldrive"),
                    title: String(localized: "settings.permissions.fda.title"),
                    description: String(localized: "settings.permissions.fda.detail"),
                    isRequired: true,
                    status: coordinator.permissionStatus.fullDiskAccess ? .granted : .notGranted,
                    onRequest: { [weak self] in
                        self?.coordinator.openFullDiskAccessGuide(owner: .onboarding) { [weak self] in
                            self?.permissionGranted()
                        }
                    }
                ),
                .init(
                    id: "accessibility",
                    icon: .system("accessibility"),
                    title: String(localized: "settings.permissions.accessibility.title"),
                    description: String(localized: "settings.permissions.accessibility.detail"),
                    isRequired: false,
                    status: coordinator.permissionStatus.accessibility ? .granted : .notGranted,
                    onRequest: { [weak self] in
                        self?.coordinator.openAccessibilityGuide(owner: .onboarding) { [weak self] in
                            self?.permissionGranted()
                        }
                    }
                ),
            ],
            allowsContinueWithoutRequired: true,
            onRefresh: { [weak self] in self?.refreshPermissions() }
        )
    }

    private var automationPreferenceItems: [OnboardPreferenceItem] {
        [
            preference(id: "listenMessages", "settings.listen_messages", \.listenMessages),
            preference(id: "listenMail", "settings.listen_mail", \.listenMail),
            preference(id: "autoPaste", "settings.auto_paste", \.autoPaste),
            preference(id: "directInput", "settings.direct_input", \.directInput),
            preference(id: "autoEnter", "settings.auto_enter", \.autoEnter),
            preference(id: "floatingWindowEnabled", "settings.floating_enabled", \.floatingWindowEnabled),
        ]
    }

    private var generalPreferenceItems: [OnboardPreferenceItem] {
        var items: [OnboardPreferenceItem] = [
            .toggle(
                id: "launchAtLogin",
                title: String(localized: "settings.launch_at_login"),
                isOn: coordinator.launchAtLoginEnabled,
                onChange: { [weak self] enabled in
                    guard let self else { return }
                    coordinator.setLaunchAtLogin(enabled)
                    // Reconcile the kit's toggle override if macOS rejects the change.
                    if coordinator.launchAtLoginEnabled != enabled {
                        windowController.update(steps: steps)
                    }
                }
            ),
            .picker(
                id: "language",
                title: String(localized: "settings.language"),
                subtitle: coordinator.languageController.selectedLanguage != coordinator.languageController.initialLanguage
                    ? String(localized: "settings.language.relaunch_message")
                    : nil,
                options: ApplicationLanguage.allCases.map {
                    OnboardPickerOption(id: $0.rawValue, title: $0.displayName)
                },
                selection: coordinator.languageController.selectedLanguage.rawValue,
                onChange: { [weak self] rawValue in
                    guard let self, let language = ApplicationLanguage(rawValue: rawValue) else { return }
                    coordinator.languageController.selectLanguage(language)
                    windowController.update(steps: steps)
                }
            ),
        ]

        guard coordinator.updateController.isConfigured else { return items }

        items.append(
            .picker(
                id: "updateCheckSchedule",
                title: String(localized: "settings.updates.schedule.title"),
                options: UpdateCheckSchedule.allCases.map {
                    OnboardPickerOption(id: $0.rawValue, title: $0.localizedTitle)
                },
                selection: coordinator.updateCheckSchedule.rawValue,
                onChange: { [weak self] rawValue in
                    guard let self, let schedule = UpdateCheckSchedule(rawValue: rawValue) else { return }
                    let wasNever = coordinator.updateCheckSchedule == .never
                    coordinator.setUpdateCheckSchedule(schedule)
                    if wasNever != (schedule == .never) {
                        windowController.update(steps: steps)
                    }
                }
            )
        )

        if coordinator.updateCheckSchedule != .never {
            items.append(
                .toggle(
                    id: "automaticallyInstallsUpdates",
                    title: String(localized: "settings.updates.auto_install"),
                    isOn: coordinator.automaticallyInstallsUpdates,
                    onChange: { [weak self] enabled in
                        self?.coordinator.setAutomaticallyInstallsUpdates(enabled)
                    }
                )
            )
        }

        return items
    }

    private func preference(
        id: String,
        _ title: String.LocalizationValue,
        _ keyPath: WritableKeyPath<AppConfig, Bool>
    ) -> OnboardPreferenceItem {
        .toggle(
            id: id,
            title: String(localized: title),
            isOn: coordinator.config[keyPath: keyPath],
            onChange: { [weak self] enabled in
                self?.coordinator.updateConfig { $0[keyPath: keyPath] = enabled }
            }
        )
    }
}
