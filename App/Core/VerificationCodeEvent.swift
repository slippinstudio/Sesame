import Foundation

public enum MessageSource: String, Codable, Sendable, CaseIterable {
    case messages
    case mail
    case test

    public var displayName: String {
        switch self {
        case .messages: return "信息"
        case .mail: return "邮件"
        case .test: return "测试"
        }
    }

    public var systemImageName: String {
        switch self {
        case .messages: return "message.fill"
        case .mail: return "envelope.fill"
        case .test: return "sparkles"
        }
    }
}

public struct VerificationCodeEvent: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let code: String
    public let source: MessageSource
    public let sender: String
    public let preview: String
    public let receivedAt: Date

    public init(
        id: UUID = UUID(),
        code: String,
        source: MessageSource,
        sender: String,
        preview: String,
        receivedAt: Date = Date()
    ) {
        self.id = id
        self.code = code
        self.source = source
        self.sender = sender
        self.preview = preview
        self.receivedAt = receivedAt
    }
}
