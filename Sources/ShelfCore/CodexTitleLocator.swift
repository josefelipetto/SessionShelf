import Foundation

/// Opt-in fallback for Codex clients sharing a daemon. With /title app-name
/// thread-id, the TUI publishes the UUID as a title field, currently shortened
/// to 29 characters plus three periods. Do not inspect the terminal buffer.
public enum CodexTitleLocator {
    // Codex usually uses a pipe between fields, but joins its activity
    // indicator to the adjacent field with just a space.
    package static func titleMatcher(for uuid: UUID) -> String {
        let id = uuid.uuidString.lowercased()
        return """
        on matchesThreadTitle(rawTitle)
          set paddedTitle to " | " & rawTitle & " | "
          repeat with token in {"\(id)", "\(id.prefix(29))..."}
            if paddedTitle contains (" | " & token & " | ") then return true
            repeat with mark in {"⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏", "●"}
              if paddedTitle contains (" | " & token & " " & mark & " ") then return true
              if paddedTitle contains (" " & mark & " " & token & " | ") then return true
            end repeat
          end repeat
          return false
        end matchesThreadTitle
        """
    }

    public static func script(for session: Session, processes: String) -> String? {
        guard session.provider == .codex, session.terminal != nil,
              let uuid = UUID(uuidString: session.externalID) else { return nil }
        let rows = TerminalLocator.processTable(processes)
        let devices = Set(rows.compactMap { pid, row -> String? in
            guard row.isCodex, let target = TerminalLocator.target(for: pid, in: rows),
                  target.host == .iTerm else { return nil }
            return target.tty
        })
        guard !devices.isEmpty else { return nil }
        let allowed = devices.sorted().map { "\"\($0)\"" }.joined(separator: ", ")
        let jobs = TerminalLocator.ProcessRow.codexNames.map { "\"\($0)\"" }.joined(separator: ", ")
        return """
        \(titleMatcher(for: uuid))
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
                  if currentJob is in {\(jobs)} and rawTitle is not missing value then
                    if my matchesThreadTitle(rawTitle) then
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
          \(TerminalTarget.revealITermPane)
        end tell
        """
    }
}
