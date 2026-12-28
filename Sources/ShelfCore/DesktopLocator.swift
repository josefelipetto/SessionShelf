import Foundation

/// Matches window metadata and navigation labels owned by the selected desktop app.
/// A title is weaker evidence than an ID. Never search the conversation text.
public struct DesktopLocator: Sendable {
    public struct Window: Sendable {
        let title: String
        let document: String?
        let url: String?
        let identifier: String?

        public init(title: String, document: String? = nil, url: String? = nil, identifier: String? = nil) {
            self.title = title
            self.document = document
            self.url = url
            self.identifier = identifier
        }
    }

    public enum Match: Equatable { case window(Int), missing, ambiguous }

    private let provider: Provider
    private let id: String
    private let title: String
    private let duplicateTitle: Bool

    public init?(session: Session, known: [Session]) {
        guard session.deepLink != nil else { return nil }
        provider = session.provider
        id = session.externalID
        let name = Self.clean(session.title)
        let folder = (session.directory as NSString).lastPathComponent
        let generic = ["Claude", "Claude Code", "Codex", "ChatGPT", folder]
        title = generic.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame })
            || name.hasSuffix("…") || name.hasSuffix("...") ? "" : name
        duplicateTitle = known.contains {
            $0.provider == session.provider && $0.terminal == nil && $0.id != session.id
                && Self.clean($0.title) == name
        }
    }

    private static func clean(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    private func titleMatches(_ text: String) -> Bool {
        guard !title.isEmpty else { return false }
        let actual = Self.clean(text)
        if actual == title { return true }
        let names = provider == .claude ? ["Claude", "Claude Code"] : ["Codex", "ChatGPT"]
        return names.contains { name in
            [" — ", " – ", " - "].contains { separator in
                actual == title + separator + name || actual == name + separator + title
            }
        }
    }

    private func sessionID(_ value: String?) -> String? {
        guard let value, !value.isEmpty else { return nil }
        // Claude Desktop IDs always start with local_. A bare window UUID is unrelated.
        if value.hasPrefix("local_") || (provider == .codex && UUID(uuidString: value) != nil) { return value }
        guard let url = URLComponents(string: value) else { return nil }
        switch (url.scheme, url.host) {
        case ("claude", "code") where url.path == "/continue":
            let ids = (url.queryItems ?? []).filter { $0.name == "session" }
            return ids.count == 1 ? ids.first?.value : nil
        case ("codex", "threads"):
            let parts = url.path.split(separator: "/")
            return parts.count == 1 ? String(parts[0]) : nil
        default:
            return nil
        }
    }

    /// Claude labels a sidebar link with its title plus optional project or status text.
    /// Only its adjacent options button can disambiguate a decorated label.
    public func sidebarItem(label: String, options: String?, url: String?, identifier: String?) -> Window? {
        guard provider == .claude else { return nil }
        if let url, !url.isEmpty {
            // Never activate an arbitrary external link, even if its text matches the title.
            guard let parts = URLComponents(string: url), parts.scheme == "claude", parts.host == "code",
                  parts.path == "/continue", sessionID(url) == id else { return nil }
        }
        let text = Self.clean(label)
        let prefixes = ["More options for ", "Mais opções para ", "Más opciones para "]
        var name = text
        if let options = options.map(Self.clean), let prefix = prefixes.first(where: { options.hasPrefix($0) }) {
            let base = String(options.dropFirst(prefix.count))
            guard !base.isEmpty, text == base || text.hasPrefix(base + " ") else { return nil }
            name = base
        }
        // A sidebar label is a session name. Do not strip window-title decorations here.
        let candidate = Window(title: name == title ? name : "", url: url, identifier: identifier)
        return match([candidate]) == .window(0) ? candidate : nil
    }

    public func match(_ windows: [Window]) -> Match {
        var exact = [Int](), named = [Int]()
        for (index, window) in windows.enumerated() {
            let ids = [window.document, window.url, window.identifier].compactMap(sessionID)
            if !ids.isEmpty {
                if ids.allSatisfy({ provider == .codex ? id.caseInsensitiveCompare($0) == .orderedSame : id == $0 }) {
                    exact.append(index)
                }
            } else if titleMatches(window.title) {
                named.append(index)
            }
        }
        if let index = exact.first { return .window(index) }
        guard let index = named.first else { return .missing }
        return named.count == 1 && !duplicateTitle ? .window(index) : .ambiguous
    }
}
