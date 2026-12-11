import Foundation

public enum Provider: String, CaseIterable, Codable, Sendable {
    case codex, claude
    public var name: String { self == .codex ? "Codex" : "Claude Code" }
    public var bundleID: String { self == .codex ? "com.openai.codex" : "com.anthropic.claudefordesktop" }
}

public enum SessionStatus: String, Sendable, Codable {
    case waiting, running, review, failed, idle
}

public struct TerminalInfo: Equatable, Sendable {
    public let pid: Int32?
    public init(pid: Int32?) { self.pid = pid }
}

public struct Session: Identifiable, Equatable, Sendable {
    public let provider: Provider
    public let externalID: String
    public let title: String
    public let directory: String
    public let message: String
    public let status: SessionStatus
    public let updatedAt: Date
    public let revision: String
    public let terminal: TerminalInfo?
    public var id: String { provider.rawValue + ":" + externalID }

    public init(provider: Provider, externalID: String, title: String, directory: String,
                message: String, status: SessionStatus, updatedAt: Date, revision: String,
                terminal: TerminalInfo? = nil) {
        self.terminal = terminal
        self.provider = provider
        self.externalID = externalID
        self.directory = directory
        self.title = Self.clean(title, max: 150)
        self.message = Self.clean(message, max: 600)
        self.status = status
        self.updatedAt = updatedAt
        self.revision = revision
    }

    private static func clean(_ text: String, max: Int) -> String {
        let line = text.prefix(max * 4).split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return line.count > max ? String(line.prefix(max - 1)) + "…" : line
    }

    public var deepLink: URL? {
        guard terminal == nil else { return nil }
        switch provider {
        case .codex:
            guard UUID(uuidString: externalID) != nil else { return nil }
            return URL(string: "codex://threads/" + externalID)
        case .claude:
            guard externalID.hasPrefix("local_"), (7...70).contains(externalID.utf8.count),
                  externalID.dropFirst(6).utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 }) else { return nil }
            return URL(string: "claude://code/continue?session=" + externalID)
        }
    }

    public var resumeCommand: String? {
        guard terminal != nil, UUID(uuidString: externalID) != nil else { return nil }
        return (provider == .codex ? "codex resume " : "claude --resume ") + externalID
    }
}
