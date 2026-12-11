import Foundation
import CryptoKit

public enum Group: String, Codable, CaseIterable, Sendable {
    case work = "Trabalho", personal = "Pessoal", other = "Sem grupo"
    public var label: String { L(rawValue) }

    public static func infer(from path: String) -> Self {
        let parts = Set(path.lowercased().split(separator: "/").map(String.init))
        if !parts.isDisjoint(with: ["personal", "pessoal", "hobbies"]) { return .personal }
        if !parts.isDisjoint(with: ["work", "trabalho", "professional", "business", "company"]) { return .work }
        // Personal projects conventionally have their own subtree. Leave other locations unassigned.
        if let project = path.range(of: "/projects/", options: .caseInsensitive),
           !path[project.upperBound...].isEmpty { return .work }
        return .other
    }
}

public enum Stage: Int, Comparable, CaseIterable, Sendable {
    case waiting, failed, review, running, idle, resolved
    public static func < (lhs: Stage, rhs: Stage) -> Bool { lhs.rawValue < rhs.rawValue }
    public var pending: Bool { self <= .review }
    public var label: String {
        switch self {
        case .waiting: return L("Responder")
        case .failed: return L("Falhou")
        case .review: return L("Revisar")
        case .running: return L("Processando")
        case .idle: return L("Em pausa")
        case .resolved: return L("Fechada")
        }
    }
}

public enum Priority: Int, Codable, CaseIterable, Sendable {
    case urgent = 0, high = 1, normal = 2, low = 3

    public var label: String {
        switch self {
        case .urgent: return L("Urgente")
        case .high: return L("Alta")
        case .normal: return L("Normal")
        case .low: return L("Baixa")
        }
    }
}

public enum ShelfSort: String, CaseIterable, Sendable {
    case priority, tag, status, recent

    public var label: String {
        switch self {
        case .priority: return L("Prioridade")
        case .tag: return L("Etiqueta")
        case .status: return L("Status")
        case .recent: return L("Mais recentes")
        }
    }

    func precedes(_ a: Row, _ b: Row) -> Bool {
        if a.isFavorite != b.isFavorite { return a.isFavorite }
        // Within each group, keep closed revisions at the end when history is visible.
        if (a.stage == .resolved) != (b.stage == .resolved) { return b.stage == .resolved }
        if self == .tag {
            switch (a.tags.first, b.tags.first) {
            case (let left?, let right?):
                let order = left.localizedStandardCompare(right)
                if order != .orderedSame { return order == .orderedAscending }
            case (.some, nil): return true
            case (nil, .some): return false
            case (nil, nil): break
            }
        }
        if (self == .priority || self == .tag) && a.priority != b.priority { return a.priority.rawValue < b.priority.rawValue }
        if self != .recent && a.stage != b.stage { return a.stage < b.stage }
        if a.session.updatedAt != b.session.updatedAt { return a.session.updatedAt > b.session.updatedAt }
        return a.id < b.id
    }
}

public struct ShelfRecord: Codable, Equatable, Sendable {
    public var group: Group?
    // Absent in v0.1, and omitted when resetting a session to the defaults.
    public var priority: Priority?
    public var tags: [String]?
    public var isFavorite = false
    public var resolution: String?

    // Keep the on-disk key so existing “Mine” selections become favorites.
    private enum CodingKeys: String, CodingKey {
        case group, priority, tags, resolution
        case isFavorite = "mine"
    }
    public init() {}
}

public struct QueueState: Codable, Equatable, Sendable {
    public private(set) var records: [String: ShelfRecord] = [:]
    public init() {}

    public func group(_ session: Session, rules: FolderRules = FolderRules()) -> Group {
        records[session.id]?.group ?? rules.group(for: session.directory)
    }

    // Hash the revision to avoid persisting any part of a conversation.
    private func fingerprint(_ session: Session) -> String {
        let value = session.status.rawValue + "|" + session.revision
        return Data(SHA256.hash(data: Data(value.utf8))).base64EncodedString()
    }

    public func stage(_ session: Session) -> Stage {
        if let closedRevision = records[session.id]?.resolution,
           closedRevision == fingerprint(session) { return .resolved }
        switch session.status {
        case .waiting: return .waiting
        case .failed: return .failed
        case .running: return .running
        case .review: return .review
        case .idle: return .idle
        }
    }

    public func retaining(_ provider: Provider) -> Set<String> {
        let prefix = provider.rawValue + ":"
        return Set(records.compactMap { key, record in
            guard record.isFavorite, key.hasPrefix(prefix) else { return nil }
            return String(key.dropFirst(prefix.count))
        })
    }

    public enum Action {
        case resolve, reopen, setFavorite(Bool), assign(Group?), priority(Priority), tags([String])
    }

    private static func cleanTags(_ input: [String]) -> [String]? {
        var unique = Set<String>()
        let tags = input.flatMap { $0.split(separator: ",") }.compactMap { value -> String? in
            let tag = value.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            guard !tag.isEmpty, unique.insert(tag.lowercased()).inserted else { return nil }
            return tag
        }
        return tags.isEmpty ? nil : tags
    }
    public mutating func apply(_ action: Action, to session: Session) {
        var record = records[session.id] ?? ShelfRecord()
        switch action {
        case .resolve: record.resolution = fingerprint(session)
        case .reopen: record.resolution = nil
        case let .setFavorite(value): record.isFavorite = value
        case let .assign(group): record.group = group
        case let .priority(value): record.priority = value == .normal ? nil : value
        case let .tags(labels): record.tags = Self.cleanTags(labels)
        }
        records[session.id] = record == ShelfRecord() ? nil : record
    }

    public func rows(_ sessions: [Session], group: Group? = nil, showResolved: Bool = false,
                     sort: ShelfSort = .priority, rules: FolderRules = FolderRules()) -> [Row] {
        var seen = Set<String>()
        return sessions.sorted { $0.updatedAt > $1.updatedAt }.compactMap { item -> Row? in
            guard seen.insert(item.id).inserted else { return nil }
            let area = self.group(item, rules: rules)
            guard group == nil || group == area else { return nil }
            let stage = self.stage(item)
            if !showResolved && stage == .resolved { return nil }
            let record = records[item.id]
            return Row(session: item, stage: stage, group: area, hasManualGroup: record?.group != nil,
                       isFavorite: record?.isFavorite == true,
                       priority: record?.priority ?? .normal, tags: record?.tags ?? [])
        }.sorted(by: sort.precedes)
    }

    public static func load(_ url: URL) throws -> Self {
        guard FileManager.default.fileExists(atPath: url.path) else { return Self() }
        return try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
    }

    public func save(_ url: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(self).write(to: url, options: [.atomic])
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

public struct Row: Identifiable, Equatable, Sendable {
    public let session: Session
    public let stage: Stage
    public let group: Group
    public let hasManualGroup: Bool
    public let isFavorite: Bool
    public let priority: Priority
    public let tags: [String]
    public var id: String { session.id }
}
