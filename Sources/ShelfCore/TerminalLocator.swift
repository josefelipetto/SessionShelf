import Foundation

public enum TerminalHost: String, Sendable {
    case iTerm = "iTerm2"
    case apple = "Terminal"
}

public struct TerminalTarget: Equatable, Sendable {
    public let host: TerminalHost
    public let tty: String

    // A TTY is the only dynamic input inserted in the script. No file paths or
    // conversation text are ever sent as Apple Events or typed into a shell.
    public var focusScript: String {
        switch host {
        case .iTerm:
            return """
            tell application id "com.googlecode.iterm2"
              repeat with win in windows
                repeat with tb in tabs of win
                  repeat with pane in sessions of tb
                    if tty of pane is "\(tty)" then
                      select win
                      select tb
                      select pane
                      activate
                      return true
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
    }

    // Never use a directory, title or tab position as an identifier. A shared
    // app-server may own rollouts from many TTYs, all under a single PID.
    public static func locate(_ session: Session, processes: String, files: String) -> TerminalTarget? {
        guard let connection = session.terminal, session.resumeCommand != nil else { return nil }
        var table: [Int32: ProcessRow] = [:]
        for line in processes.split(separator: "\n") {
            let fields = line.split(maxSplits: 3, whereSeparator: { $0.isWhitespace })
            guard fields.count == 4, let pid = Int32(fields[0]), let parent = Int32(fields[1]) else { continue }
            table[pid] = ProcessRow(parent: parent, tty: String(fields[2]), name: String(fields[3]))
        }
        var owners = [Int32: Set<String>]()
        var current: Int32?
        if session.provider == .codex {
            for line in files.split(separator: "\n") {
                if line.first == "p" { current = Int32(line.dropFirst()); continue }
                guard let pid = current, line.first == "n", line.hasSuffix(".jsonl"),
                      let name = line.split(separator: "/").last, name.hasPrefix("rollout-") else { continue }
                let candidate = String(name.dropLast(6).suffix(36))
                if UUID(uuidString: candidate) != nil { owners[pid, default: []].insert(candidate.lowercased()) }
            }
        }
        let pids: [Int32]
        if let pid = connection.pid { pids = [pid] }
        else { pids = owners.compactMap { $0.value == [session.externalID.lowercased()] ? $0.key : nil } }
        let targets = pids.compactMap { pid -> TerminalTarget? in
            guard let source = table[pid], source.tty.range(of: "^ttys[0-9]+$", options: .regularExpression) != nil,
                  source.name.lowercased().hasPrefix(session.provider.rawValue) else { return nil }
            var next = source.parent
            for _ in 0..<24 {
                guard let parent = table[next] else { break }
                if let host = TerminalHost(rawValue: parent.name) {
                    return TerminalTarget(host: host, tty: "/dev/" + source.tty)
                }
                next = parent.parent
            }
            return nil
        }
        return targets.count == 1 ? targets.first : nil
    }

    public static func focusScript(for session: Session) -> String? {
        guard let terminal = session.terminal else { return nil }
        if session.provider == .claude, let pid = terminal.pid {
            let path = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent(".claude/sessions/\(pid).json")
            guard let data = try? Data(contentsOf: path),
                  let record = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  record["sessionId"] as? String == session.externalID else { return nil }
        }
        let files = session.provider == .codex && terminal.pid == nil
            ? output("/usr/sbin/lsof", ["-nP", "-w", "-c", "codex", "-Fpn"]) : ""
        let processes = output("/bin/ps", ["-Aco", "pid=,ppid=,tty=,comm="])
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
