import Darwin
import Foundation

/// A serial, read-only snapshot of local Claude Code sessions. The desktop ID
/// opens the Code tab. Its CLI UUID is only the key for the underlying transcript.
public final class ClaudeReader {
    private let desktopRoot: URL
    private let registryRoot: URL
    private let projectsRoot: URL
    private let fm = FileManager.default
    private var desktops = [URL: Cached<Desktop>]()
    private var processes = [URL: Cached<Live>]()
    private var tails = [URL: Cached<Event>]()
    private var folders = [URL: Cached<[URL]>]()

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        desktopRoot = home.appendingPathComponent("Library/Application Support/Claude/claude-code-sessions")
        registryRoot = home.appendingPathComponent(".claude/sessions")
        projectsRoot = home.appendingPathComponent(".claude/projects")
    }

    public func read(since: Date, retaining: Set<String>) throws -> [Session] {
        let registry = Set(try files(in: registryRoot).filter { $0.pathExtension == "json" })
        processes = processes.filter { registry.contains($0.key) }
        var hosts = [String: Live](), terminals = [String: Live]()
        var excludedFromCLI = Set<String>()
        func include(_ row: Session, live: Live?) -> Bool {
            row.updatedAt >= since || retaining.contains(row.externalID)
                || (live?.isActive == true && (row.status == .waiting || row.status == .running))
        }
        for file in registry {
            guard let live = Self.decode(file, cache: &processes, limit: 128 * 1024),
                  UUID(uuidString: live.sessionId) != nil else { continue }
            guard live.kind == "interactive", live.agentId == nil, live.parentSessionId == nil else {
                excludedFromCLI.insert(live.sessionId)
                continue
            }
            if let host = live.hostSessionId, host.hasPrefix("local_") {
                excludedFromCLI.insert(live.sessionId)
                if live.isAlive { hosts[host] = live }
            } else if live.hostSessionId == nil && (live.entrypoint == "cli" || live.entrypoint == nil) {
                if live.isAlive { terminals[live.sessionId] = live }
            } else {
                excludedFromCLI.insert(live.sessionId)
            }
        }

        let transcripts = try transcriptIndex()
        var results = [String: Session]()
        var present = Set<URL>()
        // Desktop keeps one folder per account, then one per organization.
        for account in try directories(in: desktopRoot) {
            for organization in try directories(in: account) {
                for file in try files(in: organization) where file.pathExtension == "json"
                    && file.lastPathComponent.hasPrefix("local_") {
                    present.insert(file)
                    let host = file.deletingPathExtension().lastPathComponent
                    let live = hosts.removeValue(forKey: host)
                    guard let doc = Self.decode(file, cache: &desktops, limit: 4 * 1024 * 1024),
                          doc.sessionId == host, doc.recordKind == nil || doc.recordKind == "ccd" else { continue }
                    excludedFromCLI.insert(doc.cliSessionId)
                    if let previous = doc.lastAssistantCliSessionId { excludedFromCLI.insert(previous) }
                    guard doc.isArchived != true, doc.agentId == nil, doc.parentSessionId == nil else { continue }
                    let cli = live?.sessionId ?? doc.cliSessionId
                    let url = transcripts[cli] ?? doc.lastAssistantCliSessionId.flatMap { transcripts[$0] }
                    let event = url.flatMap { tail($0) }
                    let row = session(id: host, desktop: doc, live: live, event: event)
                    if include(row, live: live) {
                        results[host] = row
                    }
                }
            }
        }
        desktops = desktops.filter { present.contains($0.key) }
        // A new Code tab can register its process before Desktop persists the tab.
        for (host, live) in hosts {
            let value = session(id: host, live: live, event: transcripts[live.sessionId].flatMap { tail($0) })
            if include(value, live: live) { results[host] = value }
        }

        for (id, live) in terminals where !excludedFromCLI.contains(id) {
            let event = transcripts[id].flatMap { tail($0) }
            let row = session(id: id, live: live, event: event)
            if include(row, live: live) { results[id] = row }
        }
        // Only top-level, recently changed transcript files are candidates.
        // SDK, editor, cloud and Desktop transcripts never become terminal rows.
        for (id, url) in transcripts where !excludedFromCLI.contains(id) && results[id] == nil {
            guard let stamp = Stamp(url), retaining.contains(id) || stamp.modified >= since,
                  let event = tail(url, stamp: stamp), event.entrypoint == "cli",
                  let date = event.date, date >= since || retaining.contains(id) else { continue }
            results[id] = session(id: id, event: event)
        }
        let available = Set(transcripts.values)
        tails = tails.filter { available.contains($0.key) }
        return results.values.sorted { $0.updatedAt > $1.updatedAt }
    }

    private struct Live: Decodable {
        let sessionId: String
        let hostSessionId, entrypoint, kind, status, waitingFor, name, cwd, agentId, parentSessionId: String?
        let pid: Int32?
        let statusUpdatedAt, updatedAt, startedAt: Double?
        var date: Date? { dateFromNumber(statusUpdatedAt ?? updatedAt ?? startedAt) }
        var isActive: Bool { status == "busy" || status == "waiting" }
        var isAlive: Bool {
            guard let pid else { return true }
            // Signal 0 only checks whether the PID exists. No signal is delivered.
            return pid > 0 && (Darwin.kill(pid, 0) == 0 || errno == EPERM)
        }
    }

    private struct Desktop: Decodable {
        let sessionId, cliSessionId: String
        let recordKind, agentId, parentSessionId, cwd, title, lastAssistantUuid, lastAssistantCliSessionId: String?
        let isArchived: Bool?
        let lastTurnEdgeAt, latestUserFrameAt, lastActivityAt, createdAt: Double?
        let postTurnSummary: Summary?
        let postTurnSummaryFor: String?
        struct Summary: Decodable {
            let status_category, status_detail, summarizes_uuid, needs_action: String?
            let asks_user: Bool?
        }
        var summary: Summary? {
            if let sent = latestUserFrameAt, let finished = lastTurnEdgeAt, sent > finished { return nil }
            guard let lastAssistantUuid, let summary = postTurnSummary,
                  (summary.summarizes_uuid ?? postTurnSummaryFor) == lastAssistantUuid else { return nil }
            return summary
        }
        var activity: Date? {
            dateFromNumber(max(lastTurnEdgeAt ?? 0, latestUserFrameAt ?? 0)) ?? dateFromNumber(lastActivityAt ?? createdAt)
        }
    }

    private struct Event {
        let entrypoint, cwd, title, uuid: String?
        let date: Date?
        let status: SessionStatus
        let text: String
        let assistantErrorWithText: Bool
    }

    private func session(id: String, desktop doc: Desktop? = nil, live: Live? = nil, event transcript: Event?) -> Session {
        let isDesktop = id.hasPrefix("local_")
        let directory = doc?.cwd ?? live?.cwd ?? transcript?.cwd ?? ""
        let title = doc?.title ?? live?.name ?? transcript?.title ?? (directory as NSString).lastPathComponent
        // Desktop can record the user's answer before the transcript and live
        // process marker catch up. Their older question belongs to the previous turn.
        let input = Self.dateFromNumber(doc?.latestUserFrameAt) ?? .distantPast
        let transcriptDate = transcript?.date ?? Self.dateFromNumber(doc?.lastTurnEdgeAt) ?? .distantPast
        let event = transcriptDate < input ? nil : transcript
        let summary = event == nil || event?.uuid == doc?.lastAssistantUuid ? doc?.summary : nil
        let date = max(event?.date ?? .distantPast, doc?.activity ?? .distantPast)
        let completed = event?.status == .review || event?.status == .failed || event?.status == .idle
        let hasNewerResult = completed && (event?.date ?? .distantPast) > (live?.date ?? .distantFuture)
        var message = event?.text ?? ""
        var updated = date == .distantPast ? (live?.date ?? .distantPast) : date
        var revision = event?.uuid ?? doc?.lastAssistantUuid ?? String(updated.timeIntervalSince1970)
        let status: SessionStatus
        if let live, live.isActive && !hasNewerResult {
            // A resumed process can report busy before the answer to an
            // AskUserQuestion is appended to the transcript.
            let pendingQuestion = event?.status == .waiting
                && (event?.date ?? .distantFuture) >= (live.date ?? .distantPast)
            let liveWaiting = live.status == "waiting" && (live.date ?? .distantPast) >= input
            status = liveWaiting || pendingQuestion ? .waiting : .running
            updated = max(updated, live.date ?? .distantPast)
            if status == .waiting && event?.status != .waiting {
                message = live.waitingFor == "permission prompt" ? L("Aguardando aprovação") : L("Aguardando sua resposta")
                revision += ":wait:\(live.date?.timeIntervalSince1970 ?? 0)"
            } else if status == .running && (completed || event?.status == .waiting) {
                message = ""
            }
        } else if event?.status == .failed {
            status = .failed
        } else if event?.status == .idle {
            status = .idle
        } else if summary?.asks_user == true || (summary?.asks_user == nil && summary?.status_category == "blocked"
                   && summary?.needs_action?.isEmpty == false) {
            status = .waiting
            if let action = summary?.needs_action, !action.isEmpty { message = action }
        } else if summary?.status_category == "failed" {
            status = .failed
        } else if live == nil, let doc, let event, event.status == .waiting,
                  let uuid = event.uuid, !uuid.isEmpty, uuid == doc.lastAssistantUuid, summary?.asks_user != false {
            // Desktop can persist the active question or plan before registering
            // its process. Only trust the exact assistant event still on that tab.
            status = .waiting
        } else if event?.status == .review || (event == nil && summary != nil) {
            status = .review
        } else {
            // Without a live process, a stray tool call is not evidence of work.
            status = .idle
        }
        let authoredFailure = status == .failed &&
            (event?.assistantErrorWithText == true || event?.status == .review)
        if message.isEmpty && status != .running {
            message = summary?.status_detail ?? (status == .failed ? L("Erro na resposta do Claude") : "")
        }
        return Session(provider: .claude, externalID: id, title: title.isEmpty ? "Claude Code" : title,
                       directory: directory, message: message, status: status, updatedAt: updated,
                       revision: revision, terminal: isDesktop ? nil : TerminalInfo(pid: live?.pid),
                       hasAssistantMessage: authoredFailure || (status == .review && !message.isEmpty) ||
                         (status == .waiting && event?.status == .review))
    }

    private func transcriptIndex() throws -> [String: URL] {
        var paths = [String: URL]()
        let dirs = Set(try directories(in: projectsRoot))
        folders = folders.filter { dirs.contains($0.key) }
        for dir in dirs {
            guard let stamp = Stamp(dir) else { continue }
            if folders[dir]?.stamp != stamp {
                let listed = try files(in: dir).filter {
                    $0.pathExtension == "jsonl" && UUID(uuidString: $0.deletingPathExtension().lastPathComponent) != nil
                }
                folders[dir] = Cached(stamp: stamp, value: listed)
            }
            for file in folders[dir]?.value ?? [] { paths[file.deletingPathExtension().lastPathComponent] = file }
        }
        return paths
    }

    private func directories(in directory: URL) throws -> [URL] {
        try files(in: directory).filter { $0.hasDirectoryPath }
    }

    private func files(in directory: URL) throws -> [URL] {
        do {
            return try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isSymbolicLinkKey],
                                              options: .skipsHiddenFiles).filter {
                (try? $0.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false
            }
        } catch CocoaError.fileReadNoSuchFile { return [] }
    }

    private struct Stamp: Equatable {
        let modified: Date
        let size: Int
        init?(_ url: URL) {
            // Use the path to avoid stale URL resource caches across polls.
            guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
                  attrs[.type] as? FileAttributeType != .typeSymbolicLink,
                  let modified = attrs[.modificationDate] as? Date, let size = attrs[.size] as? Int else { return nil }
            self.modified = modified
            self.size = size
        }
    }

    private struct Cached<T> {
        let stamp: Stamp
        let value: T?
    }

    private static func decode<T: Decodable>(_ url: URL, cache: inout [URL: Cached<T>], limit: Int) -> T? {
        guard let stamp = Stamp(url), stamp.size <= limit else { return nil }
        if let prior = cache[url], prior.stamp == stamp { return prior.value }
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        let value = try? JSONDecoder().decode(T.self, from: data)
        cache[url] = Cached(stamp: stamp, value: value)
        return value
    }

    private func tail(_ url: URL, stamp known: Stamp? = nil) -> Event? {
        guard let stamp = known ?? Stamp(url) else { return nil }
        if let previous = tails[url], previous.stamp == stamp { return previous.value }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        let limit = 256 * 1024
        let offset = max(0, stamp.size - limit)
        guard (try? handle.seek(toOffset: UInt64(offset))) != nil,
              let data = try? handle.read(upToCount: limit) else { return nil }
        let lines = data.split(separator: 10, omittingEmptySubsequences: false).dropFirst(offset > 0 ? 1 : 0)
        var event: Event?
        var title: String?
        for line in lines.reversed() where !line.isEmpty {
            guard let row = (try? JSONSerialization.jsonObject(with: line)) as? Object,
                  row["isSidechain"] as? Bool != true, row["agentId"] == nil else { continue }
            if row["type"] as? String == "custom-title" { title = title ?? row["customTitle"] as? String }
            guard let result = Self.outcome(row) else { continue }
            event = Event(entrypoint: row["entrypoint"] as? String, cwd: row["cwd"] as? String, title: title,
                          uuid: row["uuid"] as? String, date: dateFromStamp(row["timestamp"]),
                          status: result.0, text: String(result.1.prefix(2400)),
                          assistantErrorWithText: row["type"] as? String == "assistant" && result.0 == .failed && !result.1.isEmpty)
            break
        }
        tails[url] = Cached(stamp: stamp, value: event)
        return event
    }

    private typealias Object = [String: Any]

    private static func outcome(_ row: Object) -> (SessionStatus, String)? {
        let message = row["message"] as? Object
        let content = message?["content"]
        let blocks = content as? [Object] ?? []
        let text = (content as? String) ?? blocks.compactMap {
            $0["type"] as? String == "text" ? $0["text"] as? String : nil
        }.joined(separator: " ")
        switch row["type"] as? String {
        case "assistant":
            if row["isApiErrorMessage"] as? Bool == true || message?["stop_reason"] as? String == "error" {
                return (.failed, text)
            }
            for block in blocks where block["type"] as? String == "tool_use" {
                if block["name"] as? String == "AskUserQuestion" {
                    let input = block["input"] as? Object
                    let question = (input?["questions"] as? [Object])?.first?["question"] as? String
                    return (.waiting, question ?? L("Aguardando sua resposta"))
                }
                if block["name"] as? String == "ExitPlanMode" { return (.waiting, L("Aguardando aprovação do plano")) }
            }
            // Claude can write text and a tool invocation in separate rows
            // sharing stop_reason=tool_use. Only the latter contains a tool block.
            let stop = message?["stop_reason"] as? String
            if stop == "tool_use" || stop == "pause_turn" || message?["stop_reason"] is NSNull
                || blocks.contains(where: { $0["type"] as? String == "tool_use" }) {
                return (.running, text)
            }
            if !text.isEmpty { return (.review, text) }
        case "user":
            if text.hasPrefix("[Request interrupted by user") { return (.idle, L("Interrompido")) }
            guard row["isMeta"] as? Bool != true else { return nil }
            return (.running, text)
        case "system":
            switch row["subtype"] as? String {
            case "api_error":
                if let delay = row["retryInMs"] as? Double, delay > 0,
                   let attempt = row["retryAttempt"] as? Int, let limit = row["maxRetries"] as? Int, attempt < limit {
                    return (.running, L("Aguardando nova tentativa"))
                }
                return (.failed, L("Erro ao consultar o Claude"))
            case "interrupted": return (.idle, L("Interrompido"))
            default: break
            }
        default: break
        }
        return nil
    }

    private static func dateFromNumber(_ number: Double?) -> Date? {
        guard let number, number > 0 else { return nil }
        return Date(timeIntervalSince1970: number > 100_000_000_000 ? number / 1000 : number)
    }

    private let preciseTime: ISO8601DateFormatter = {
        let format = ISO8601DateFormatter()
        format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return format
    }()
    private let time = ISO8601DateFormatter()
    private func dateFromStamp(_ value: Any?) -> Date? {
        if let string = value as? String { return preciseTime.date(from: string) ?? time.date(from: string) }
        return Self.dateFromNumber(value as? Double)
    }
}
