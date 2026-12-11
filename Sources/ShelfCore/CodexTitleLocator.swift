import Foundation

/// Opt-in fallback for Codex clients sharing a daemon. With /title app-name
/// thread-id, the TUI publishes the UUID as a title field, currently shortened
/// to 29 characters plus three periods. Do not inspect the terminal buffer.
public enum CodexTitleLocator {
    public static func script(for session: Session, processes: String) -> String? {
        guard session.provider == .codex, session.terminal != nil,
              let uuid = UUID(uuidString: session.externalID) else { return nil }
        let id = uuid.uuidString.lowercased()
        var rows = [Int32: TerminalLocator.ProcessRow]()
        for line in processes.split(separator: "\n") {
            let fields = line.split(maxSplits: 3, whereSeparator: { $0.isWhitespace })
            guard fields.count == 4, let pid = Int32(fields[0]), pid > 0,
                  let parent = Int32(fields[1]) else { continue }
            rows[pid] = .init(parent: parent, tty: String(fields[2]), name: String(fields[3]))
        }
        var devices = Set<String>()
        for row in rows.values where row.name == "codex" {
            guard row.tty.hasPrefix("ttys"), row.tty.count > 4,
                  row.tty.dropFirst(4).utf8.allSatisfy({ (48...57).contains($0) }) else { continue }
            var parent = row.parent
            for _ in 0..<24 {
                guard let ancestor = rows[parent] else { break }
                if ancestor.name == TerminalHost.iTerm.rawValue {
                    devices.insert("/dev/" + row.tty)
                    break
                }
                if ancestor.name == TerminalHost.apple.rawValue { break }
                parent = ancestor.parent
            }
        }
        guard !devices.isEmpty else { return nil }
        let allowed = devices.sorted().map { "\"\($0)\"" }.joined(separator: ", ")
        return """
        if not (application id "com.googlecode.iterm2" is running) then return false
        set allowedDevices to {\(allowed)}
        set matchedPane to missing value
        tell application id "com.googlecode.iterm2"
          repeat with w from 1 to count of windows
            set win to window w
            repeat with t from 1 to count of tabs of win
              set tb to tab t of win
              repeat with p from 1 to count of sessions of tb
                set pane to session p of tb
                if (tty of pane) is in allowedDevices then
                  tell pane
                    set currentJob to variable named "session.jobName"
                    set rawTitle to variable named "session.terminalWindowName"
                  end tell
                  if currentJob is "codex" and rawTitle is not missing value then
                    set paddedTitle to " | " & rawTitle & " | "
                    if paddedTitle contains " | \(id) | " or paddedTitle contains " | \(id.prefix(29))... | " then
                      if matchedPane is not missing value then return false
                      set matchedWin to win
                      set matchedTab to tb
                      set matchedPane to pane
                    end if
                  end if
                end if
              end repeat
            end repeat
          end repeat
          if matchedPane is missing value then return false
          select matchedWin
          select matchedTab
          select matchedPane
          activate
          return true
        end tell
        """
    }
}
