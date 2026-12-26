import Foundation

public struct AppConfig: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public static let defaultKeywords: [String] = [
        "验证码",
        "动态密码",
        "验证",
        "代码",
        "verification code",
        "captcha code",
        "verification",
        "captcha",
        "code",
        "인증",
    ]

    public static let defaultCodeRegex = #"(?=[a-zA-Z0-9-]*[0-9])[a-zA-Z0-9-]{4,9}"#

    public static let `default` = AppConfig()

    public var schemaVersion: Int
    public var autoCopy: Bool
    public var autoPaste: Bool
    public var autoEnter: Bool
    public var directInput: Bool
    public var restoreClipboard: Bool
    public var floatingWindowEnabled: Bool
    public var floatingWindowTimeoutSeconds: Int
    public var listenMessages: Bool
    public var listenMail: Bool
    public var customMailDirectory: String?
    public var launchAtLogin: Bool
    public var keywords: [String]
    public var codeRegex: String
    public var senderAllowlist: [String]
    public var senderBlocklist: [String]
    public var ignoredBundleIDs: [String]

    public init(
        schemaVersion: Int = AppConfig.currentSchemaVersion,
        autoCopy: Bool = true,
        autoPaste: Bool = false,
        autoEnter: Bool = false,
        directInput: Bool = false,
        restoreClipboard: Bool = false,
        floatingWindowEnabled: Bool = false,
        floatingWindowTimeoutSeconds: Int = 60,
        listenMessages: Bool = true,
        listenMail: Bool = false,
        customMailDirectory: String? = nil,
        launchAtLogin: Bool = true,
        keywords: [String] = AppConfig.defaultKeywords,
        codeRegex: String = AppConfig.defaultCodeRegex,
        senderAllowlist: [String] = [],
        senderBlocklist: [String] = [],
        ignoredBundleIDs: [String] = []
    ) {
        self.schemaVersion = schemaVersion
        self.autoCopy = autoCopy
        self.autoPaste = autoPaste
        self.autoEnter = autoEnter
        self.directInput = directInput
        self.restoreClipboard = restoreClipboard
        self.floatingWindowEnabled = floatingWindowEnabled
        self.floatingWindowTimeoutSeconds = floatingWindowTimeoutSeconds
        self.listenMessages = listenMessages
        self.listenMail = listenMail
        self.customMailDirectory = customMailDirectory
        self.launchAtLogin = launchAtLogin
        self.keywords = keywords
        self.codeRegex = codeRegex
        self.senderAllowlist = senderAllowlist
        self.senderBlocklist = senderBlocklist
        self.ignoredBundleIDs = ignoredBundleIDs
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = AppConfig.default
        self.schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? defaults.schemaVersion
        self.autoCopy = try container.decodeIfPresent(Bool.self, forKey: .autoCopy) ?? defaults.autoCopy
        self.autoPaste = try container.decodeIfPresent(Bool.self, forKey: .autoPaste) ?? defaults.autoPaste
        self.autoEnter = try container.decodeIfPresent(Bool.self, forKey: .autoEnter) ?? defaults.autoEnter
        self.directInput = try container.decodeIfPresent(Bool.self, forKey: .directInput) ?? defaults.directInput
        self.restoreClipboard = try container.decodeIfPresent(Bool.self, forKey: .restoreClipboard) ?? defaults.restoreClipboard
        self.floatingWindowEnabled = try container.decodeIfPresent(Bool.self, forKey: .floatingWindowEnabled) ?? defaults.floatingWindowEnabled
        self.floatingWindowTimeoutSeconds = try container.decodeIfPresent(Int.self, forKey: .floatingWindowTimeoutSeconds) ?? defaults.floatingWindowTimeoutSeconds
        self.listenMessages = try container.decodeIfPresent(Bool.self, forKey: .listenMessages) ?? defaults.listenMessages
        self.listenMail = try container.decodeIfPresent(Bool.self, forKey: .listenMail) ?? defaults.listenMail
        self.customMailDirectory = try container.decodeIfPresent(String.self, forKey: .customMailDirectory)
        self.launchAtLogin = try container.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? defaults.launchAtLogin
        self.keywords = try container.decodeIfPresent([String].self, forKey: .keywords) ?? defaults.keywords
        self.codeRegex = try container.decodeIfPresent(String.self, forKey: .codeRegex) ?? defaults.codeRegex
        self.senderAllowlist = try container.decodeIfPresent([String].self, forKey: .senderAllowlist) ?? defaults.senderAllowlist
        self.senderBlocklist = try container.decodeIfPresent([String].self, forKey: .senderBlocklist) ?? defaults.senderBlocklist
        self.ignoredBundleIDs = try container.decodeIfPresent([String].self, forKey: .ignoredBundleIDs) ?? defaults.ignoredBundleIDs
    }

    public var effectiveMailDirectory: URL {
        if let custom = customMailDirectory?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            return URL(fileURLWithPath: (custom as NSString).expandingTildeInPath, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Mail", isDirectory: true)
    }
}

public struct ConfigStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL = ConfigStore.defaultFileURL) {
        self.fileURL = fileURL
    }

    public static var defaultFileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("Sesame", isDirectory: true)
            .appendingPathComponent("config.json", isDirectory: false)
    }

    public func load() throws -> AppConfig {
        let fm = FileManager.default
        guard fm.fileExists(atPath: fileURL.path) else {
            return .default
        }
        let data = try Data(contentsOf: fileURL)
        let decoder = JSONDecoder()
        return try decoder.decode(AppConfig.self, from: data)
    }

    public func save(_ config: AppConfig) throws {
        let fm = FileManager.default
        let directory = fileURL.deletingLastPathComponent()
        if !fm.fileExists(atPath: directory.path) {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(config)
        try data.write(to: fileURL, options: .atomic)
    }
}
