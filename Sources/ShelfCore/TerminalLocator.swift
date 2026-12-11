import Foundation

public enum TerminalHost: String, Sendable {
    case iTerm = "iTerm2"
    case apple = "Terminal"
}

public struct TerminalTarget: Equatable, Sendable {
    public let host: TerminalHost
    public let tty: String

    // The window, tab and split each have their own selection. In iTerm2,
    // selecting the session in a minimized window can succeed while it stays hidden.
    static let revealITermPane = """
    set expectedPaneID to id of matchedPane
    if miniaturized of matchedWin then set miniaturized of matchedWin to false
    if is hotkey window of matchedWin then tell matchedWin to reveal hotkey window
    select matchedTab
    select matchedPane
    select matchedWin
    activate
    repeat 20 times
      if (id of current session of current window is expectedPaneID) and (not (miniaturized of current window)) then return true
      delay 0.05
    end repeat
    return false
    """

    // A TTY is the only dynamic input inserted in the script. No file paths or
    // conversation text are ever sent as Apple Events or typed into a shell.
    public var focusScript: String {
        switch host {
        case .iTerm:
            return """
            if not (application id "com.googlecode.iterm2" is running) then return false
            tell application id "com.googlecode.iterm2"
              repeat with matchedWin in windows
                repeat with matchedTab in tabs of matchedWin
                  repeat with matchedPane in sessions of matchedTab
                    if tty of matchedPane is "\(tty)" then
                      \(Self.revealITermPane)
                    end if
                  end repeat
                end repeat
              end repeat
              return false
            end tell
            """
        case .apple:
            return """
            tell application id "com.apple.Terminal"
              repeat with win in windows
                repeat with tb in tabs of win
                  if tty of tb is "\(tty)" then
                    set selected of tb to true
                    set miniaturized of win to false
                    set index of win to 1
                    activate
                    return true
                  end if
                end repeat
              end repeat
              return false
            end tell
            """
        }
    }
}

public enum TerminalLocator {
    struct ProcessRow {
        let parent: Int32
        let tty: String
        let name: String

        static let codexNames = ["codex", "codex-aarch64-apple-darwin", "codex-x86_64-apple-darwin"]
        var isCodex: Bool { Self.codexNames.contains(name) }

        var host: TerminalHost? {
            // With session restoration, iTerm's server can survive the GUI
            // and be reparented to launchd while its PTY and jobs stay alive.
            if name == "iTermServer" || name.hasPrefix("iTermServer-") { return .iTerm }
            return TerminalHost(rawValue: name)
        }
    }

    static func processTable(_ text: String) -> [Int32: ProcessRow] {
        var table: [Int32: ProcessRow] = [:]
        for line in text.split(separator: "\n") {
            let fields = line.split(maxSplits: 3, whereSeparator: { $0.isWhitespace })
            guard fields.count == 4, let pid = Int32(fields[0]), pid > 0,
                  let parent = Int32(fields[1]) else { continue }
            // ps pads the TTY column; the last split can begin with spaces.
            let executable = fields[3].trimmingCharacters(in: .whitespaces)
            let name = (executable as NSString).lastPathComponent
            let isVersionedClaude = executable.contains("/claude/versions/") &&
                name.range(of: #"^\d+\.\d+\.\d+([+-].+)?$"#, options: .regularExpression) != nil
            table[pid] = ProcessRow(parent: parent, tty: String(fields[2]), name: isVersionedClaude ? "claude" : name)
        }
        return table
    }

    static func target(for pid: Int32, in table: [Int32: ProcessRow]) -> TerminalTarget? {
        guard let source = table[pid] else { return nil }
        let tty = source.tty.hasPrefix("/dev/") ? String(source.tty.dropFirst(5)) : source.tty
        guard tty.range(of: #"^ttys[0-9]+$"#, options: .regularExpression) != nil else { return nil }
        var parent = source.parent
        var visited: Set<Int32> = [pid]
        while visited.insert(parent).inserted, let row = table[parent] {
            if let host = row.host { return TerminalTarget(host: host, tty: "/dev/" + tty) }
            parent = row.parent
        }
        return nil
    }

    private static func openThreadID(path: Substring, provider: Provider) -> String? {
        guard let name = path.split(separator: "/").last else { return nil }
        let id: Substring
        switch provider {
        case .codex:
            if name.hasPrefix("rollout-") && name.hasSuffix(".jsonl") {
                id = name.dropLast(6).suffix(36)
            } else if name.hasSuffix(".lock"),
                      path.dropLast(name.count).hasSuffix("/.codex/thread-writer-locks/") {
                id = name.dropLast(5)
            } else { return nil }
        case .claude:
            guard path.contains("/.claude/projects/"), name.hasSuffix(".jsonl") else { return nil }
            id = name.dropLast(6)
        }
        return UUID(uuidString: String(id))?.uuidString.lowercased()
    }

    // A local server may hold many sessions. Each candidate process must own
    // only this session, and all qualifying processes must lead to one pane.
    public static func locate(_ session: Session, processes: String, files: String) -> TerminalTarget? {
        guard let connection = session.terminal, let id = UUID(uuidString: session.externalID) else { return nil }
        let table = processTable(processes)
        if let pid = connection.pid {
            guard let source = table[pid] else { return nil }
            // Claude also runs via Node or Bun. focusScript revalidates its
            // PID registration, including the process's start time, on click.
            let providerMatches = session.provider == .codex ? source.isCodex :
                ["claude", "node", "bun"].contains(source.name)
            return providerMatches ? target(for: pid, in: table) : nil
        }

        var owners = [Int32: Set<String>]()
        var current: Int32?
        for line in files.split(separator: "\n") {
            if line.first == "p" { current = Int32(line.dropFirst()); continue }
            guard let pid = current, line.first == "n",
                  let found = openThreadID(path: line.dropFirst(), provider: session.provider) else { continue }
            owners[pid, default: []].insert(found)
        }
        let requested = id.uuidString.lowercased()
        var match: TerminalTarget?
        for (pid, ids) in owners where ids.contains(requested) {
            guard let row = table[pid],
                  session.provider == .codex ? row.isCodex : row.name == "claude",
                  let candidate = target(for: pid, in: table) else { continue }
            guard ids.count == 1, match == nil || match == candidate else { return nil }
            match = candidate
        }
        return match
    }

    private static func hasLiveRegistration(_ id: String, pid: Int32) -> Bool {
        guard pid > 0 else { return false }
        let path = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude/sessions/\(pid).json")
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout.size(ofValue: info))
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size,
              let date = try? path.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
              date.timeIntervalSince1970 >= Double(info.pbi_start_tvsec),
              let data = try? Data(contentsOf: path),
              let record = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let recordedID = record["sessionId"] as? String else { return false }
        return recordedID.caseInsensitiveCompare(id) == .orderedSame
    }

    public static func focusScript(for session: Session) -> String? {
        guard let terminal = session.terminal, session.resumeCommand != nil else { return nil }
        if session.provider == .claude, let pid = terminal.pid, !hasLiveRegistration(session.externalID, pid: pid) {
            return nil
        }
        // comm returns executable paths without command-line arguments. This
        // preserves paths to versioned Claude binaries and iTerm helper names.
        let processes = output("/bin/ps", ["-Ao", "pid=,ppid=,tty=,comm="])
        var files = ""
        if terminal.pid == nil {
            let table = processTable(processes)
            let candidates = table.compactMap { pid, row -> String? in
                guard session.provider == .codex ? row.isCodex : row.name == "claude",
                      target(for: pid, in: table) != nil else { return nil }
                return String(pid)
            }
            if !candidates.isEmpty {
                files = output("/usr/sbin/lsof", ["-nP", "-w", "-p", candidates.joined(separator: ","), "-Fpn"])
            }
        }
        return locate(session, processes: processes, files: files)?.focusScript
            ?? CodexTitleLocator.script(for: session, processes: processes)
    }

    private static func output(_ binary: String, _ args: [String]) -> String {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: binary)
        process.arguments = args
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
}
