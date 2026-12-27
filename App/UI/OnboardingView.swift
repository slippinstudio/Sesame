import AppKit
import SwiftUI

enum OnboardingStep: Int, CaseIterable {
    case welcome
    case permissions
    case preferences
    case complete
}

struct OnboardingView: View {
    @Bindable var coordinator: AppCoordinator
    let onComplete: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showIntro = true
    @State private var introScale: CGFloat = 0.6
    @State private var introOpacity: Double = 0
    @State private var step: OnboardingStep = .welcome

    var body: some View {
        ZStack {
            if showIntro {
                introView
                    .transition(.opacity)
            } else {
                wizardView
                    .transition(.opacity)
            }
        }
        .frame(width: 440, height: 540)
        .background(Color(nsColor: .windowBackgroundColor))
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            coordinator.refreshPermissions()
        }
        .task {
            if reduceMotion {
                withAnimation(.easeOut(duration: 0.15)) {
                    introScale = 1
                    introOpacity = 1
                }
                try? await Task.sleep(nanoseconds: 300_000_000)
            } else {
                withAnimation(.spring(response: 0.55, dampingFraction: 0.72)) {
                    introScale = 1
                    introOpacity = 1
                }
                try? await Task.sleep(nanoseconds: 1_050_000_000)
            }
            withAnimation(.easeOut(duration: reduceMotion ? 0.15 : 0.35)) {
                showIntro = false
            }
        }
    }

    private var introView: some View {
        VStack {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .scaledToFit()
                .frame(width: 132, height: 132)
                .scaleEffect(introScale)
                .opacity(introOpacity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var wizardView: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 24)

            Group {
                switch step {
                case .welcome:
                    welcomeStep
                case .permissions:
                    permissionsStep
                case .preferences:
                    preferencesStep
                case .complete:
                    completeStep
                }
            }
            .padding(.horizontal, 32)
            .transition(.opacity)

            Spacer(minLength: 20)

            stepIndicator
                .padding(.bottom, 16)

            Divider()

            footerButtons
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
        }
        .animation(.easeInOut(duration: 0.2), value: step)
    }

    private var welcomeStep: some View {
        VStack(spacing: 16) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .scaledToFit()
                .frame(width: 96, height: 96)

            Text("onboarding.welcome.title")
                .font(.system(size: 28, weight: .bold))
                .multilineTextAlignment(.center)

            Text("onboarding.welcome.body")
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
        }
    }

    private var permissionsStep: some View {
        VStack(spacing: 16) {
            Text("onboarding.permissions.title")
                .font(.system(size: 24, weight: .semibold))
                .multilineTextAlignment(.center)

            Text("onboarding.permissions.body")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            VStack(spacing: 10) {
                OnboardingPermissionCard(
                    title: "settings.permissions.fda.title",
                    detail: "settings.permissions.fda.detail",
                    granted: coordinator.permissionStatus.fullDiskAccess,
                    actionTitle: "onboarding.permissions.authorize",
                    action: {
                        coordinator.openFullDiskAccessGuide()
                    }
                )

                OnboardingPermissionCard(
                    title: "settings.permissions.accessibility.title",
                    detail: "settings.permissions.accessibility.detail",
                    granted: coordinator.permissionStatus.accessibility,
                    actionTitle: "onboarding.permissions.authorize",
                    action: {
                        coordinator.openAccessibilityGuide()
                    }
                )
            }
            .padding(.top, 4)

            Button("common.refresh") {
                coordinator.refreshPermissions()
            }
            .buttonStyle(.link)
        }
    }

    private var preferencesStep: some View {
        VStack(spacing: 16) {
            Text("onboarding.preferences.title")
                .font(.system(size: 24, weight: .semibold))
                .multilineTextAlignment(.center)

            Text("onboarding.preferences.body")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            VStack(spacing: 0) {
                OnboardingToggleRow(title: "settings.listen_messages", isOn: binding(\.listenMessages))
                Divider()
                OnboardingToggleRow(title: "settings.listen_mail", isOn: binding(\.listenMail))
                Divider()
                OnboardingToggleRow(title: "settings.auto_paste", isOn: binding(\.autoPaste))
                Divider()
                OnboardingToggleRow(title: "settings.direct_input", isOn: binding(\.directInput))
                Divider()
                OnboardingToggleRow(title: "settings.auto_enter", isOn: binding(\.autoEnter))
                Divider()
                OnboardingToggleRow(title: "settings.floating_enabled", isOn: binding(\.floatingWindowEnabled))
                Divider()
                OnboardingToggleRow(
                    title: "settings.launch_at_login",
                    isOn: Binding(
                        get: { coordinator.launchAtLoginEnabled },
                        set: { coordinator.setLaunchAtLogin($0) }
                    )
                )
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(nsColor: .quaternarySystemFill))
            )
            .padding(.top, 4)
        }
    }

    private var completeStep: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 68))
                .foregroundStyle(Color.green)

            Text("onboarding.complete.title")
                .font(.system(size: 26, weight: .bold))
                .multilineTextAlignment(.center)

            Text("onboarding.complete.body")
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Button("settings.permissions.test_panel") {
                coordinator.triggerTestCode()
            }
            .padding(.top, 6)
        }
    }

    private var stepIndicator: some View {
        HStack(spacing: 8) {
            ForEach(OnboardingStep.allCases, id: \.rawValue) { candidate in
                Circle()
                    .fill(candidate == step ? Color.accentColor : Color.primary.opacity(0.18))
                    .frame(width: 7, height: 7)
            }
        }
    }

    private var footerButtons: some View {
        HStack {
            if step != .welcome {
                Button("onboarding.action.back") {
                    if let previous = OnboardingStep(rawValue: step.rawValue - 1) {
                        step = previous
                    }
                }
            }
            Spacer()
            if step == .complete {
                Button("onboarding.action.finish") {
                    onComplete()
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button(step == .welcome ? "onboarding.action.start" : "onboarding.action.continue") {
                    if let next = OnboardingStep(rawValue: step.rawValue + 1) {
                        step = next
                    }
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private func binding(_ keyPath: WritableKeyPath<AppConfig, Bool>) -> Binding<Bool> {
        Binding(
            get: { coordinator.config[keyPath: keyPath] },
            set: { newValue in
                coordinator.updateConfig { $0[keyPath: keyPath] = newValue }
            }
        )
    }
}

private struct OnboardingPermissionCard: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let granted: Bool
    let actionTitle: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: granted ? "checkmark.circle.fill" : "shield.lefthalf.filled")
                .font(.system(size: 20))
                .foregroundStyle(granted ? Color.green : Color.accentColor)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            if granted {
                Text("settings.permissions.granted")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.green)
            } else {
                Button(actionTitle, action: action)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: .quaternarySystemFill))
        )
    }
}

private struct OnboardingToggleRow: View {
    let title: String.LocalizationValue
    @Binding var isOn: Bool

    var body: some View {
        HStack {
            Text(verbatim: String(localized: title))
                .font(.system(size: 13))
            Spacer()
            MiniSwitch(isOn: $isOn, accessibilityLabel: String(localized: title))
        }
        .padding(.vertical, 6)
    }
}

private struct MiniSwitch: NSViewRepresentable {
    @Binding var isOn: Bool
    var accessibilityLabel: String?
    @Environment(\.isEnabled) private var isEnabled

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSSwitch {
        let control = NSSwitch()
        control.controlSize = .mini
        control.target = context.coordinator
        control.action = #selector(Coordinator.toggleChanged(_:))
        control.state = isOn ? .on : .off
        control.isEnabled = isEnabled
        control.setAccessibilityLabel(accessibilityLabel)
        return control
    }

    func updateNSView(_ nsView: NSSwitch, context: Context) {
        context.coordinator.parent = self
        nsView.controlSize = .mini
        nsView.isEnabled = isEnabled
        nsView.setAccessibilityLabel(accessibilityLabel)
        let targetState: NSControl.StateValue = isOn ? .on : .off
        if nsView.state != targetState {
            nsView.state = targetState
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSSwitch, context: Context) -> CGSize? {
        nsView.intrinsicContentSize
    }

    final class Coordinator: NSObject {
        var parent: MiniSwitch

        init(_ parent: MiniSwitch) {
            self.parent = parent
        }

        @objc func toggleChanged(_ sender: NSSwitch) {
            parent.isOn = sender.state == .on
            // Reconcile immediately if the backing setter rejected the change (e.g. launch at login).
            sender.state = parent.isOn ? .on : .off
        }
    }
}
