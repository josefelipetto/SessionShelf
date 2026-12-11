import Foundation
import CryptoKit

public enum Group: String, Codable, CaseIterable, Sendable {
    case work = "Trabalho", personal = "Pessoal", other = "Sem grupo"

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
    case waiting, failed, mine, review, running, idle, resolved
    public static func < (lhs: Stage, rhs: Stage) -> Bool { lhs.rawValue < rhs.rawValue }
    public var pending: Bool { self <= .review }
    public var label: String {
        switch self {
        case .waiting: return "Responder"
        case .failed: return "Falhou"
        case .mine: return "Comigo"
        case .review: return "Revisar"
        case .running: return "Em curso"
        case .idle: return "Em pausa"
        case .resolved: return "Resolvida"
        }
    }
}

public struct ShelfRecord: Codable, Equatable, Sendable {
    public var group: Group?
    public var mine = false
    public var resolution: String?
    public init() {}
}

public struct QueueState: Codable, Equatable, Sendable {
    public private(set) var records: [String: ShelfRecord] = [:]
    public init() {}

    public func group(_ session: Session) -> Group {
        records[session.id]?.group ?? Group.infer(from: session.directory)
    }

    // Hash the revision to avoid persisting any part of a conversation.
    private func fingerprint(_ session: Session) -> String {
        let value = session.status.rawValue + "|" + session.revision
        return Data(SHA256.hash(data: Data(value.utf8))).base64EncodedString()
    }

    public func stage(_ session: Session) -> Stage {
        let entry = records[session.id]
        if session.status == .running { return .running }
        if entry?.resolution == fingerprint(session) { return .resolved }
        switch session.status {
        case .waiting: return .waiting
        case .failed: return .failed
        case .running: return .running
        case .review: return entry?.mine == true ? .mine : .review
        case .idle: return entry?.mine == true ? .mine : .idle
        }
    }

    public func retaining(_ provider: Provider) -> Set<String> {
        let prefix = provider.rawValue + ":"
        return Set(records.compactMap { key, record in
            guard record.mine, key.hasPrefix(prefix) else { return nil }
            return String(key.dropFirst(prefix.count))
        })
    }

    public enum Action { case resolve, reopen, take, release, assign(Group?) }
    public mutating func apply(_ action: Action, to session: Session) {
        var record = records[session.id] ?? ShelfRecord()
        switch action {
        case .resolve:
            guard session.status != .running else { return }
            record.resolution = fingerprint(session)
            record.mine = false
        case .reopen: record.resolution = nil
        case .take:
            record.resolution = nil
            record.mine = true
        case .release: record.mine = false
        case let .assign(group): record.group = group
        }
        records[session.id] = record == ShelfRecord() ? nil : record
    }

    public func rows(_ sessions: [Session], group: Group? = nil, showResolved: Bool = false) -> [Row] {
        var seen = Set<String>()
        return sessions.sorted { $0.updatedAt > $1.updatedAt }.compactMap { item -> Row? in
            guard seen.insert(item.id).inserted else { return nil }
            let area = self.group(item)
            guard group == nil || group == area else { return nil }
            let stage = self.stage(item)
            if !showResolved && stage == .resolved { return nil }
            return Row(session: item, stage: stage, group: area, mine: records[item.id]?.mine == true)
        }.sorted {
            if $0.stage != $1.stage { return $0.stage < $1.stage }
            if $0.session.updatedAt != $1.session.updatedAt { return $0.session.updatedAt > $1.session.updatedAt }
            return $0.id < $1.id
        }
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
    public let mine: Bool
    public var id: String { session.id }
}
