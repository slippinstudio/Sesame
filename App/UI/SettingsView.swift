import AppKit
import SwiftUI

struct SettingsContentView: View {
    @Bindable var coordinator: AppCoordinator
    @Bindable var navigation: SettingsNavigationState

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            Group {
                switch navigation.selectedCategory {
                case .general:
                    GeneralSettingsSection(coordinator: coordinator, onHeightChange: { navigation.onPreferredHeightChange?($0) })
                case .automation:
                    AutomationSettingsSection(coordinator: coordinator, onHeightChange: { navigation.onPreferredHeightChange?($0) })
                case .rules:
                    RulesSettingsSection(coordinator: coordinator, onHeightChange: { navigation.onPreferredHeightChange?($0) })
                case .permissions:
                    PermissionsSettingsSection(coordinator: coordinator, onHeightChange: { navigation.onPreferredHeightChange?($0) })
                case .history:
                    HistorySettingsSection(coordinator: coordinator)
                        .onAppear {
                            navigation.onPreferredHeightChange?(SettingsWindowController.minimumContentHeight)
                        }
                case .about:
                    AboutSettingsSection(coordinator: coordinator)
                        .onAppear {
                            navigation.onPreferredHeightChange?(SettingsWindowController.minimumContentHeight)
                        }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: SettingsWindowController.contentWidth)
    }
}

private struct SettingsCard<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 4)

            VStack(spacing: 0) {
                content
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(nsColor: .quaternarySystemFill))
            )
        }
    }
}

private struct SettingsRow<Control: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let control: Control

    var body: some View {
        HStack {
            Text(title)
                .font(.system(size: 13))
            Spacer(minLength: 12)
            control
        }
        .padding(.vertical, 7)
    }
}

private struct GeneralSettingsSection: View {
    @Bindable var coordinator: AppCoordinator
    var onHeightChange: ((CGFloat) -> Void)? = nil
    @State private var selectedLanguage: ApplicationLanguage = .system
    @State private var showRelaunchAlert = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SettingsCard(title: "settings.section.startup") {
                    SettingsRow(title: "settings.launch_at_login") {
                        Toggle("", isOn: Binding(
                            get: { coordinator.launchAtLoginEnabled },
                            set: { coordinator.setLaunchAtLogin($0) }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                    }
                    Divider()
                    SettingsRow(title: "settings.language") {
                        Picker("", selection: $selectedLanguage) {
                            ForEach(ApplicationLanguage.allCases) { language in
                                Text(language.displayName).tag(language)
                            }
                        }
                        .labelsHidden()
                        .fixedSize()
                        .onChange(of: selectedLanguage) { oldValue, newValue in
                            guard oldValue != newValue,
                                  newValue != coordinator.languageController.selectedLanguage else { return }
                            coordinator.languageController.selectLanguage(newValue)
                            showRelaunchAlert = true
                        }
                    }
                }

                SettingsCard(title: "settings.section.updates") {
                    SettingsRow(title: "settings.updates.schedule.title") {
                        Picker("settings.updates.schedule.title", selection: Binding(
                            get: { coordinator.updateCheckSchedule },
                            set: { coordinator.setUpdateCheckSchedule($0) }
                        )) {
                            Text(UpdateCheckSchedule.onLaunch.title).tag(UpdateCheckSchedule.onLaunch)
                            Divider()
                            Text(UpdateCheckSchedule.daily.title).tag(UpdateCheckSchedule.daily)
                            Text(UpdateCheckSchedule.weekly.title).tag(UpdateCheckSchedule.weekly)
                            Text(UpdateCheckSchedule.monthly.title).tag(UpdateCheckSchedule.monthly)
                            Divider()
                            Text(UpdateCheckSchedule.never.title).tag(UpdateCheckSchedule.never)
                        }
                        .labelsHidden()
                        .fixedSize()
                        .disabled(!coordinator.updateController.isConfigured)
                    }
                    Divider()
                    SettingsRow(title: "settings.updates.auto_install") {
                        Toggle("settings.updates.auto_install", isOn: Binding(
                            get: {
                                coordinator.updateCheckSchedule != .never
                                    && coordinator.automaticallyInstallsUpdates
                            },
                            set: { coordinator.setAutomaticallyInstallsUpdates($0) }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .disabled(!coordinator.updateController.isConfigured || coordinator.updateCheckSchedule == .never)
                    }
                }

                if !coordinator.updateController.isConfigured {
                    Text("settings.about.updates_unavailable")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                }
            }
            .padding(16)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { onHeightChange?($0 + 1) }
        }
        .onAppear {
            selectedLanguage = coordinator.languageController.selectedLanguage
        }
        .alert("settings.language.relaunch_title", isPresented: $showRelaunchAlert) {
            Button("settings.language.relaunch_now") {
                coordinator.languageController.relaunchApplication()
            }
            Button("common.later", role: .cancel) {}
        } message: {
            Text("settings.language.relaunch_message")
        }
    }
}

private struct AutomationSettingsSection: View {
    @Bindable var coordinator: AppCoordinator
    var onHeightChange: ((CGFloat) -> Void)? = nil

    private static let presetTimeoutSeconds = [10, 15, 30, 60, 120, 180, 300]

    private var timeoutOptions: [Int] {
        let current = coordinator.config.floatingWindowTimeoutSeconds
        return Self.presetTimeoutSeconds.contains(current)
            ? Self.presetTimeoutSeconds
            : (Self.presetTimeoutSeconds + [current]).sorted()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SettingsCard(title: "settings.section.monitors") {
                    SettingsRow(title: "settings.listen_messages") {
                        Toggle("", isOn: binding(\.listenMessages))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                    }
                    Divider()
                    SettingsRow(title: "settings.listen_mail") {
                        Toggle("", isOn: binding(\.listenMail))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                    }
                    Divider()
                    SettingsRow(title: "settings.custom_mail_dir") {
                        let displayedPath = coordinator.config.customMailDirectory
                            ?? coordinator.config.effectiveMailDirectory.path
                        HStack(spacing: 6) {
                            Text(displayedPath)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .help(displayedPath)
                                .frame(maxWidth: .infinity, alignment: .trailing)
                            Button("common.choose") {
                                chooseMailDirectory()
                            }
                            .controlSize(.small)
                            if coordinator.config.customMailDirectory != nil {
                                Button("common.reset") {
                                    coordinator.updateConfig { $0.customMailDirectory = nil }
                                }
                                .controlSize(.small)
                            }
                        }
                    }
                }

                SettingsCard(title: "settings.section.automation") {
                    SettingsRow(title: "settings.auto_copy") {
                        Toggle("", isOn: binding(\.autoCopy))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                    }
                    Divider()
                    SettingsRow(title: "settings.auto_paste") {
                        Toggle("", isOn: binding(\.autoPaste))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                    }
                    Divider()
                    SettingsRow(title: "settings.direct_input") {
                        Toggle("", isOn: binding(\.directInput))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                    }
                    Divider()
                    SettingsRow(title: "settings.restore_clipboard") {
                        Toggle("", isOn: binding(\.restoreClipboard))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                    }
                    Divider()
                    SettingsRow(title: "settings.auto_enter") {
                        Toggle("", isOn: binding(\.autoEnter))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                    }
                }

                SettingsCard(title: "settings.section.floating") {
                    SettingsRow(title: "settings.floating_enabled") {
                        Toggle("", isOn: binding(\.floatingWindowEnabled))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                    }
                    Divider()
                    SettingsRow(title: "settings.floating_timeout") {
                        Picker("", selection: binding(\.floatingWindowTimeoutSeconds)) {
                            ForEach(timeoutOptions, id: \.self) { seconds in
                                Text("\(seconds)s").tag(seconds)
                            }
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                }
            }
            .padding(16)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { onHeightChange?($0 + 1) }
        }
    }

    private func binding<T>(_ keyPath: WritableKeyPath<AppConfig, T>) -> Binding<T> {
        Binding(
            get: { coordinator.config[keyPath: keyPath] },
            set: { newValue in
                coordinator.updateConfig { $0[keyPath: keyPath] = newValue }
            }
        )
    }

    private func chooseMailDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            coordinator.updateConfig { $0.customMailDirectory = url.path }
        }
    }
}

private struct KeywordDraftItem: Identifiable, Equatable {
    let id: UUID
    var text: String

    init(id: UUID = UUID(), text: String) {
        self.id = id
        self.text = text
    }
}

private struct RulesSettingsSection: View {
    @Bindable var coordinator: AppCoordinator
    var onHeightChange: ((CGFloat) -> Void)? = nil

    @State private var keywordItems: [KeywordDraftItem] = []
    @State private var selectedKeywordID: UUID?
    @FocusState private var focusedKeywordID: UUID?
    @State private var regexText = ""
    @State private var allowlistText = ""
    @State private var blocklistText = ""
    @State private var ignoredAppsText = ""
    @State private var sampleMessage = "【Sesame】用户15670006000登录验证码为：809198，5分钟内有效。"
    @State private var sampleSender = ""
    @State private var testerResult: String?
    @State private var keywordSaveTask: Task<Void, Never>?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SettingsCard(title: "settings.rules.extraction") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("settings.rules.keywords")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        VStack(spacing: 0) {
                            ForEach($keywordItems) { $item in
                                HStack(spacing: 8) {
                                    TextField("settings.rules.add_keyword_placeholder", text: $item.text)
                                        .textFieldStyle(.plain)
                                        .font(.system(size: 13))
                                        .focused($focusedKeywordID, equals: item.id)
                                        .onSubmit {
                                            commitKeywords()
                                        }
                                        .onChange(of: item.text) { _, _ in
                                            scheduleKeywordCommit()
                                        }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(
                                    selectedKeywordID == item.id
                                        ? Color.accentColor.opacity(0.16)
                                        : Color.clear
                                )
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    selectedKeywordID = item.id
                                    focusedKeywordID = item.id
                                }

                                Divider()
                            }

                            HStack(spacing: 0) {
                                Button {
                                    addKeywordRow()
                                } label: {
                                    Image(systemName: "plus")
                                        .font(.system(size: 12, weight: .medium))
                                        .frame(width: 28, height: 24)
                                }
                                .buttonStyle(.plain)

                                Divider()
                                    .frame(height: 14)

                                Button {
                                    removeSelectedKeyword()
                                } label: {
                                    Image(systemName: "minus")
                                        .font(.system(size: 12, weight: .medium))
                                        .frame(width: 28, height: 24)
                                }
                                .buttonStyle(.plain)
                                .disabled(selectedKeywordID == nil)

                                Spacer()

                                Button("common.reset") {
                                    resetRules()
                                }
                                .buttonStyle(.borderless)
                                .font(.caption)
                                .padding(.trailing, 8)
                            }
                            .frame(height: 28)
                        }
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color(nsColor: .textBackgroundColor).opacity(0.6))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(Color.primary.opacity(0.12), lineWidth: 1)
                        )

                        Text("settings.rules.regex")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.top, 4)
                        TextEditor(text: $regexText)
                            .font(.system(size: 12, design: .monospaced))
                            .scrollContentBackground(.hidden)
                            .padding(6)
                            .frame(height: 58)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color(nsColor: .textBackgroundColor).opacity(0.6))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(Color.primary.opacity(0.12), lineWidth: 1)
                            )
                            .onChange(of: regexText) { _, newValue in
                                let sanitized = newValue.replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: "")
                                if sanitized != newValue {
                                    regexText = sanitized
                                }
                            }
                        if let regexError = VerificationCodeParser.validateRegex(regexText) {
                            Text("settings.rules.invalid_regex")
                                .font(.caption)
                                .foregroundStyle(.red)
                                .help(regexError)
                        }
                    }
                    .padding(.vertical, 8)
                }

                SettingsCard(title: "settings.rules.filters") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("settings.rules.allowlist").font(.caption).foregroundStyle(.secondary)
                                TextEditor(text: $allowlistText)
                                    .font(.system(.caption, design: .monospaced))
                                    .scrollContentBackground(.hidden)
                                    .padding(4)
                                    .frame(height: 54)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(Color(nsColor: .textBackgroundColor).opacity(0.6))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .stroke(Color.primary.opacity(0.12), lineWidth: 1)
                                    )
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text("settings.rules.blocklist").font(.caption).foregroundStyle(.secondary)
                                TextEditor(text: $blocklistText)
                                    .font(.system(.caption, design: .monospaced))
                                    .scrollContentBackground(.hidden)
                                    .padding(4)
                                    .frame(height: 54)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(Color(nsColor: .textBackgroundColor).opacity(0.6))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .stroke(Color.primary.opacity(0.12), lineWidth: 1)
                                    )
                            }
                        }

                        Text("settings.rules.ignored_apps").font(.caption).foregroundStyle(.secondary)
                        TextEditor(text: $ignoredAppsText)
                            .font(.system(.caption, design: .monospaced))
                            .scrollContentBackground(.hidden)
                            .padding(4)
                            .frame(height: 44)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color(nsColor: .textBackgroundColor).opacity(0.6))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(Color.primary.opacity(0.12), lineWidth: 1)
                            )
                    }
                    .padding(.vertical, 8)
                }

                HStack {
                    Spacer()
                    Button("common.save") {
                        saveRules()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(VerificationCodeParser.validateRegex(regexText) != nil)
                }

                SettingsCard(title: "settings.rules.tester") {
                    VStack(alignment: .leading, spacing: 8) {
                        TextField("settings.rules.sample_sender", text: $sampleSender)
                        TextField("settings.rules.sample_message", text: $sampleMessage)
                        HStack {
                            Text("settings.rules.result")
                                .foregroundStyle(.secondary)
                            if let testerResult {
                                Text(testerResult)
                                    .font(.system(.body, design: .monospaced).bold())
                                    .foregroundStyle(.green)
                            } else {
                                Text("settings.rules.no_match")
                                    .foregroundStyle(.orange)
                            }
                            Spacer()
                        }
                    }
                    .padding(.vertical, 8)
                }
            }
            .padding(16)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { onHeightChange?($0 + 1) }
        }
        .task(id: testerTaskKey) {
            // Debounce and run regex evaluation off the main actor to avoid UI freezes on custom regexes.
            try? await Task.sleep(nanoseconds: 200_000_000)
            guard !Task.isCancelled else { return }
            let message = sampleMessage
            let sender = sampleSender.isEmpty ? nil : sampleSender
            let snapshot = draftConfig()
            let extracted = await Task.detached(priority: .userInitiated) {
                VerificationCodeParser.extractCode(from: message, sender: sender, config: snapshot)
            }.value
            guard !Task.isCancelled else { return }
            testerResult = extracted
        }
        .onAppear {
            keywordItems = coordinator.config.keywords.map { KeywordDraftItem(text: $0) }
            regexText = coordinator.config.codeRegex
            allowlistText = coordinator.config.senderAllowlist.joined(separator: "\n")
            blocklistText = coordinator.config.senderBlocklist.joined(separator: "\n")
            ignoredAppsText = coordinator.config.ignoredBundleIDs.joined(separator: "\n")
        }
        .onChange(of: focusedKeywordID) { _, newValue in
            if let newValue {
                selectedKeywordID = newValue
            }
        }
    }

    private func addKeywordRow() {
        let newItem = KeywordDraftItem(text: "")
        keywordItems.append(newItem)
        selectedKeywordID = newItem.id
        focusedKeywordID = newItem.id
    }

    private func removeSelectedKeyword() {
        guard let selectedKeywordID,
              let index = keywordItems.firstIndex(where: { $0.id == selectedKeywordID }) else {
            return
        }
        keywordItems.remove(at: index)
        if keywordItems.isEmpty {
            self.selectedKeywordID = nil
        } else {
            let nextIndex = min(index, keywordItems.count - 1)
            self.selectedKeywordID = keywordItems[nextIndex].id
        }
        commitKeywords()
    }

    private func resetRules() {
        keywordItems = AppConfig.defaultKeywords.map { KeywordDraftItem(text: $0) }
        selectedKeywordID = nil
        regexText = AppConfig.defaultCodeRegex
        coordinator.updateConfig { config in
            config.keywords = AppConfig.defaultKeywords
            config.codeRegex = AppConfig.defaultCodeRegex
        }
    }

    private func scheduleKeywordCommit() {
        keywordSaveTask?.cancel()
        keywordSaveTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            commitKeywords()
        }
    }

    private func commitKeywords() {
        keywordSaveTask?.cancel()
        keywordSaveTask = nil
        var seen = Set<String>()
        var cleaned: [String] = []
        for item in keywordItems {
            let trimmed = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let key = trimmed.lowercased()
            if seen.insert(key).inserted {
                cleaned.append(trimmed)
            }
        }
        coordinator.updateConfig { $0.keywords = cleaned }
    }

    private var testerTaskKey: String {
        "\(sampleSender)|\(sampleMessage)|\(regexText)|\(coordinator.config.keywords.joined(separator: ","))|\(allowlistText)|\(blocklistText)"
    }

    private func draftConfig() -> AppConfig {
        var copy = coordinator.config
        copy.codeRegex = regexText
        copy.senderAllowlist = splitLines(allowlistText)
        copy.senderBlocklist = splitLines(blocklistText)
        copy.ignoredBundleIDs = splitLines(ignoredAppsText)
        return copy
    }

    private func saveRules() {
        guard VerificationCodeParser.validateRegex(regexText) == nil else { return }
        commitKeywords()
        let draft = draftConfig()
        let normalizedRegex = draft.codeRegex.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? AppConfig.defaultCodeRegex
            : draft.codeRegex.trimmingCharacters(in: .whitespacesAndNewlines)
        coordinator.updateConfig { config in
            config.codeRegex = normalizedRegex
            config.senderAllowlist = draft.senderAllowlist
            config.senderBlocklist = draft.senderBlocklist
            config.ignoredBundleIDs = draft.ignoredBundleIDs
        }
        regexText = normalizedRegex
    }

    private func splitLines(_ text: String) -> [String] {
        text.split(whereSeparator: { $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}

private struct PermissionsSettingsSection: View {
    @Bindable var coordinator: AppCoordinator
    var onHeightChange: ((CGFloat) -> Void)? = nil

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SettingsCard(title: "settings.permissions.title") {
                    PermissionItemRow(
                        title: "settings.permissions.fda.title",
                        detail: "settings.permissions.fda.detail",
                        granted: coordinator.permissionStatus.fullDiskAccess,
                        action: { coordinator.openFullDiskAccessGuide() }
                    )
                    Divider()
                    PermissionItemRow(
                        title: "settings.permissions.accessibility.title",
                        detail: "settings.permissions.accessibility.detail",
                        granted: coordinator.permissionStatus.accessibility,
                        action: { coordinator.openAccessibilityGuide() }
                    )
                }

                HStack {
                    Button("common.refresh") {
                        coordinator.refreshPermissions()
                    }
                    Button("onboarding.reopen") {
                        coordinator.reopenOnboarding()
                    }
                    Spacer()
                    Button("settings.permissions.test_panel") {
                        coordinator.triggerTestCode()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(16)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { onHeightChange?($0 + 1) }
        }
        .onAppear {
            coordinator.refreshPermissions()
        }
    }
}

private struct PermissionItemRow: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let granted: Bool
    let action: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(granted ? Color.green : Color.orange)
                .font(.system(size: 18))

            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }

            Spacer()

            if granted {
                Text("settings.permissions.granted")
                    .font(.caption)
                    .foregroundStyle(.green)
            } else {
                Button("common.open_settings", action: action)
            }
        }
        .padding(.vertical, 8)
    }
}

private struct HistorySettingsSection: View {
    @Bindable var coordinator: AppCoordinator

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("settings.history.title")
                    .font(.headline)
                Spacer()
                Button("settings.history.open_logs") {
                    coordinator.openLogFile()
                }
                Button("common.clear") {
                    coordinator.clearHistory()
                }
                .disabled(coordinator.recentEvents.isEmpty)
            }

            if coordinator.recentEvents.isEmpty {
                ContentUnavailableView(
                    "settings.history.empty_title",
                    systemImage: "tray",
                    description: Text("settings.history.empty_detail")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(coordinator.recentEvents) { event in
                    HStack {
                        Image(systemName: event.source.systemImageName)
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 20)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(event.code)
                                .font(.system(.body, design: .monospaced).bold())
                            Text("\(event.sender) · \(event.receivedAt.formatted(date: .omitted, time: .shortened))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("common.copy") {
                            coordinator.copyCode(event.code)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(16)
    }
}

private struct AboutSettingsSection: View {
    @Bindable var coordinator: AppCoordinator

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            VStack(spacing: 10) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 112, height: 112)
                    .accessibilityLabel(coordinator.metadata.name)

                Text(coordinator.metadata.name)
                    .font(.system(size: 30, weight: .bold))

                Text(coordinator.metadata.versionAndBuild)
                    .font(.system(size: 13))
                    .padding(.horizontal, 12)
                    .frame(height: 22)
                    .background(
                        Color(nsColor: .quaternarySystemFill),
                        in: RoundedRectangle(cornerRadius: 10)
                    )
                    .padding(.bottom, 6)

                Button("settings.about.check_updates") {
                    coordinator.checkForUpdates()
                }
                .disabled(!coordinator.canCheckForUpdates)

                if !coordinator.updateController.isConfigured {
                    Text("settings.about.updates_unavailable")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Text(coordinator.metadata.copyright)
                .font(.system(size: 12))
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
    }
}
