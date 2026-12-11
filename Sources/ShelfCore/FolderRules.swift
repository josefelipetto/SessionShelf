import Foundation

/// The selected roots are preferences, separate from per-session decisions.
public struct FolderRules: Codable, Equatable, Sendable {
    public struct Rule: Identifiable, Codable, Equatable, Sendable {
        public let path: String
        public let group: Group
        public var id: String { path }
    }

    public private(set) var entries: [Rule] = []
    public var inferUnmatched = true

    public init() {}

    // Normalize paths without walking project directories or reading their files.
    private static func normalized(_ path: String) -> String? {
        guard path.hasPrefix("/") || path == "~" || path.hasPrefix("~/") else { return nil }
        let expanded = (path as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expanded, isDirectory: true).standardizedFileURL.path
    }

    public mutating func assign(_ path: String, to group: Group) {
        guard let path = Self.normalized(path), group != .other else { return }
        let rule = Rule(path: path, group: group)
        if let index = entries.firstIndex(where: { $0.path == path }) {
            entries[index] = rule
        } else {
            entries.append(rule)
        }
    }

    public mutating func remove(_ path: String) {
        guard let path = Self.normalized(path) else { return }
        entries.removeAll { $0.path == path }
    }

    public func group(for directory: String) -> Group {
        guard !entries.isEmpty, let path = Self.normalized(directory) else {
            return inferUnmatched ? Group.infer(from: directory) : .other
        }
        // The trailing slash prevents "/Code" from also matching "/CodeLabs".
        let best = entries.lazy.filter { rule in
            rule.path == "/" || rule.path == path || path.hasPrefix(rule.path + "/")
        }.max { $0.path.count < $1.path.count }
        if let best { return best.group }
        return inferUnmatched ? Group.infer(from: path) : .other
    }

    private static let key = "folderRules"

    package static func load(from defaults: UserDefaults) -> Self {
        guard let data = defaults.data(forKey: key),
              let value = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return value
    }

    package func save(to defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key) }
    }
}
