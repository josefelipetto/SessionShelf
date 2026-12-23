import Foundation
import SQLite3

/// Reads Codex's local projections. Calls are serialized by the shelf's polling queue.
public final class CodexReader {
    private let base: URL
    private var tails: [String: (key: String, result: Snapshot)] = [:]

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        base = home.appendingPathComponent(".codex", isDirectory: true)
    }

    public func read(since: Date, retaining: Set<String>) throws -> [Session] {
        do {
            return try readSnapshot(since: since, retaining: retaining)
        } catch let failure as Database.Failure where failure.code == SQLITE_CANTOPEN || failure.code == SQLITE_BUSY {
            // Codex can open or close either WAL between discovery and the first query.
            return try readSnapshot(since: since, retaining: retaining)
        }
    }

    private func readSnapshot(since: Date, retaining: Set<String>) throws -> [Session] {
        guard let state = try Database(base.appendingPathComponent("state_5.sqlite")) else { return [] }
        let history = try Database(base.appendingPathComponent("thread_history_1.sqlite"))
        // Keep turn and item reads on one consistent, read-only WAL snapshot.
        _ = try history?.query("BEGIN DEFERRED")
        var sessions: [Session] = []
        // Older CLI versions predate name, preview, attached threads and paginated history.
        let columns = Set(try state.query("PRAGMA table_info(threads)").map { $0[1] })
        let name = columns.contains("name") ? "NULLIF(name, '')," : ""
        let visible = columns.contains("preview") ? "AND preview <> ''" : ""
        let root = columns.contains("attached_thread_parent_id") ? "AND attached_thread_parent_id IS NULL" : ""
        let mode = columns.contains("history_mode") ? "history_mode" : "'legacy'"
        let retained = retaining.isEmpty ? "" : "OR id IN (" + retaining.map { _ in "?" }.joined(separator: ",") + ")"
        let rows = try state.query("""
            SELECT id, source, cwd, COALESCE(\(name) title, ''), updated_at, rollout_path, \(mode)
            FROM threads
            WHERE archived = 0 \(visible) \(root)
              AND source IN ('cli', 'vscode', '{"custom":"atlas"}', '{"custom":"chatgpt"}')
              AND (updated_at >= ? \(retained))
            ORDER BY updated_at DESC
            """, [String(Int64(since.timeIntervalSince1970.rounded(.down)))] + Array(retaining))
        for row in rows {
            let id = row[0]
            guard let uuid = UUID(uuidString: id) else { continue }
            let fallback = Date(timeIntervalSince1970: Double(row[4]) ?? 0)
            var snapshot: Snapshot?
            if row[6] == "paginated", let history {
                snapshot = try projectedThread(id, db: history)
            }
            if snapshot == nil {
                snapshot = tail(id: id, path: row[5], fallback: fallback)
            }
            let result = snapshot ?? Snapshot(date: fallback)
            // A settings change can bump threads.updated_at months after the last real turn.
            guard result.date >= since || retaining.contains(id) else { continue }
            var session = Session(provider: .codex, externalID: id,
                title: row[3].isEmpty ? URL(fileURLWithPath: row[2]).lastPathComponent : row[3],
                directory: row[2], message: result.message, status: result.status,
                updatedAt: result.date, revision: result.revision,
                terminal: row[1] == "cli" ? TerminalInfo(pid: nil) : nil,
                hasAssistantMessage: result.status == .review || (result.status == .failed && result.hasAssistantErrorMessage))
            if row[1] == "vscode" {
                session.codexTUIMarker = base.appendingPathComponent("tui-thread-reference-capabilities", isDirectory: true)
                    .appendingPathComponent(uuid.uuidString.lowercased(), isDirectory: false)
            }
            sessions.append(session)
        }
        try state.validateSnapshot()
        try history?.validateSnapshot()
        let present = Set(sessions.map(\.externalID))
        tails = tails.filter { present.contains($0.key) }
        return sessions
    }

    private struct Snapshot {
        var date: Date
        var status: SessionStatus = .idle
        var message = ""
        var turn = ""
        var item = ""
        var hasAssistantErrorMessage = false
        var revision: String { "\(turn):\(status.rawValue):\(item)" }
    }

    private typealias Object = [String: Any]
    private static func json(_ text: String) -> Object {
        (try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? Object) ?? [:]
    }

    private static func question(_ item: Object) -> String? {
        guard let question = (item["questions"] as? [Object])?.first else { return nil }
        return question["title"] as? String ?? question["question"] as? String
    }

    private func projectedThread(_ id: String, db: Database) throws -> Snapshot? {
        guard let turn = try db.query("""
            SELECT turn_id, status, started_at, completed_at, final_agent_item_id, error_json
            FROM thread_turns WHERE thread_id = ? ORDER BY rollout_ordinal DESC LIMIT 1
            """, [id]).first else { return nil }
        let when = Double(turn[3]) ?? Double(turn[2]) ?? 0
        var result = Snapshot(date: Date(timeIntervalSince1970: when), turn: turn[0], item: turn[4])
        switch turn[1] {
        case "failed":
            result.status = .failed
            result.message = Self.json(turn[5])["message"] as? String ?? L("Falha no Codex")
            if !turn[4].isEmpty, let final = try db.query("""
                SELECT item_json FROM thread_items WHERE thread_id = ? AND turn_id = ?
                AND item_id = ? AND item_type = 'agentMessage' LIMIT 1
                """, [id, turn[0], turn[4]]).first,
               let text = Self.json(final[0])["text"] as? String, !text.isEmpty {
                result.message = text
                result.hasAssistantErrorMessage = true
            }
            return result
        case "interrupted", "cancelled", "aborted": return result
        case "inProgress", "in_progress":
            result.status = .running
            // Avoid using the thread's metadata timestamp for liveness.
            let last = try db.query("""
                SELECT created_at_ms FROM thread_items WHERE thread_id = ? AND turn_id = ?
                ORDER BY rollout_ordinal DESC LIMIT 1
                """, [id, turn[0]]).first
            if let last, let ms = Double(last[0]) {
                result.date = max(result.date, Date(timeIntervalSince1970: ms / 1000))
            }
        case "completed": break
        default: return result
        }

        // A question may be followed by tool calls or progress updates in the same turn.
        // Only a newer user message or a final answer supersedes it.
        var messages = try db.query("""
            SELECT item_type, item_id, CASE
                WHEN item_type <> 'userMessage' THEN item_json
                WHEN json_valid(item_json) THEN substr(json_extract(item_json, '$.content[0].text'), 1, 800)
                END, rollout_ordinal
            FROM thread_items WHERE thread_id = ? AND turn_id = ?
              AND item_type IN ('userMessage','agentMessage','requestUserInput','approvalRequest')
            ORDER BY rollout_ordinal DESC LIMIT 24
            """, [id, turn[0]])
        if result.status == .running, messages.count == 24, let oldest = messages.last,
           !messages.contains(where: { $0[0] == "userMessage" || $0[1] == turn[4] }) {
            // A long stream of commentary can fill the preview. Seek back to just
            // the previous request or boundary without loading the rest of the turn.
            messages += try db.query("""
                SELECT item_type, item_id, CASE WHEN item_type <> 'userMessage' THEN item_json END
                FROM thread_items WHERE thread_id = ? AND turn_id = ? AND rollout_ordinal < ?
                  AND item_type IN ('userMessage','agentMessage','requestUserInput','approvalRequest')
                  AND (item_type = 'userMessage' OR item_id = ? OR CASE WHEN json_valid(item_json) THEN
                    CASE WHEN item_type = 'agentMessage' THEN
                      json_array_length(item_json, '$.questions') > 0 OR json_extract(item_json, '$.phase') = 'final_answer'
                    ELSE COALESCE(json_extract(item_json, '$.status'), '') IN ('pending','inProgress','') END
                  END)
                ORDER BY rollout_ordinal DESC LIMIT 1
                """, [id, turn[0], oldest[3], turn[4]])
        }
        for row in messages {
            if row[0] == "userMessage" {
                if result.status == .running && result.message.isEmpty { result.message = row[2] }
                break
            }
            let data = Self.json(row[2])
            let text = data["text"] as? String ?? ""
            if (row[0] == "approvalRequest" || row[0] == "requestUserInput"),
               !["pending", "inProgress", ""].contains(data["status"] as? String ?? "") { continue }
            if Self.question(data) != nil || row[0] == "approvalRequest" || row[0] == "requestUserInput" {
                result.status = .waiting
                result.message = Self.question(data) ?? data["message"] as? String ?? text
                result.item = row[1]
                break
            }
            if result.message.isEmpty { result.message = text }
            if (data["phase"] as? String) == "final_answer" || row[1] == turn[4] {
                if turn[1] == "completed", !text.isEmpty {
                    result.status = .review
                    result.message = text
                    result.item = row[1]
                }
                break
            }
        }
        return result
    }

    // Legacy CLI sessions have no projection. Never scan an entire conversation on each poll.
    private func tail(id: String, path: String, fallback: Date) -> Snapshot? {
        guard path.hasSuffix(".jsonl") else { return nil }
        let file = URL(fileURLWithPath: path).resolvingSymlinksInPath()
        let sessions = base.appendingPathComponent("sessions").resolvingSymlinksInPath()
        guard file.path.hasPrefix(sessions.path + "/"),
              let info = try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]),
              info.isRegularFile == true, let size = info.fileSize, let modified = info.contentModificationDate else { return nil }
        let key = "\(file.path):\(size):\(modified.timeIntervalSince1970)"
        if let cached = tails[id], cached.key == key { return cached.result }
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        let limit = 512 * 1024
        do {
            try handle.seek(toOffset: UInt64(max(0, size - limit)))
            guard let bytes = try handle.read(upToCount: limit) else { return nil }
            var result = Snapshot(date: fallback)
            var pendingID: String?
            var asyncQuestion = false
            var activeID: String?
            var started = false
            var finished = false
            var finalReply: String?
            for line in bytes.split(separator: 10) {
                guard let event = try? JSONSerialization.jsonObject(with: line) as? Object,
                      let payload = event["payload"] as? Object,
                      let kind = payload["type"] as? String else { continue }
                let timestamp = event["timestamp"] as? String ?? ""
                let date = (try? Date(timestamp, strategy: .iso8601.time(includingFractionalSeconds: true)))
                    ?? (try? Date(timestamp, strategy: .iso8601)) ?? fallback
                let eventTurn = payload["turn_id"] as? String
                let turn = eventTurn ?? result.turn
                let callID = payload["call_id"] as? String
                let item = payload["item"] as? Object ?? payload
                let itemType = item["type"] as? String ?? ""
                let key = item["id"] as? String ?? callID ?? timestamp
                let source = event["type"] as? String
                let start = source == "event_msg" && (kind == "task_started" || kind == "turn_started")
                let user = source == "event_msg" && (kind == "user_message" ||
                    (kind == "item_completed" && itemType == "UserMessage"))
                // Auxiliary calls may be appended after completion. Late events from the
                // previous turn must not revive it or stop the next turn either.
                if !start, !finished, let eventTurn, let activeID, eventTurn != activeID { continue }
                if start || user {
                    let prompt = item["message"] as? String ?? (item["content"] as? [Object])?.first?["text"] as? String
                    activeID = eventTurn ?? (start || finished ? nil : activeID)
                    result = Snapshot(date: date, status: .running, message: prompt ?? "",
                                      turn: activeID ?? timestamp, item: key)
                    started = true
                    finished = false
                    finalReply = nil
                    pendingID = nil
                    continue
                }
                if finished { continue }
                switch (source, kind) {
                case ("event_msg", "task_complete"), ("event_msg", "turn_complete"):
                    let final = payload["last_agent_message"] as? String
                    result.message = final ?? finalReply ?? ""
                    result.status = result.message.isEmpty ? .idle : .review
                    finished = true
                    result.item = key
                    pendingID = nil
                case ("event_msg", "turn_aborted"), ("event_msg", "task_aborted"):
                    result = Snapshot(date: date, turn: turn, item: key)
                    finished = true
                    pendingID = nil
                case ("event_msg", "error"), ("event_msg", "turn_failed"):
                    result = Snapshot(date: date, status: .failed,
                        message: payload["message"] as? String ?? L("Falha no Codex"), turn: turn, item: key)
                    if let finalReply, !finalReply.isEmpty {
                        result.message = finalReply
                        result.hasAssistantErrorMessage = true
                    }
                    finished = kind == "turn_failed"
                    pendingID = nil
                case ("event_msg", "exec_approval_request"), ("event_msg", "apply_patch_approval_request"),
                     ("event_msg", "request_user_input"), ("event_msg", "request_permissions"),
                     ("response_item", "function_call") where ["request_user_input", "request_user_input_async", "request_permissions"].contains(payload["name"] as? String ?? ""):
                    let args = Self.json(payload["arguments"] as? String ?? "")
                    let question = Self.question(payload) ?? Self.question(args)
                    let asynchronous = payload["name"] as? String == "request_user_input_async"
                    if asynchronous && question == nil { continue }
                    asyncQuestion = asynchronous
                    result.status = .waiting
                    result.message = question ?? payload["reason"] as? String ?? L("Aguardando aprovação")
                    result.item = key
                    pendingID = callID
                case ("response_item", "function_call_output") where callID != nil && callID == pendingID:
                    pendingID = nil
                    // An async tool acknowledges delivery before a human answers.
                    if asyncQuestion, Self.json(payload["output"] as? String ?? "")["accepted"] as? Bool == true { continue }
                    result = Snapshot(date: date, status: .running, turn: turn, item: key)
                case ("response_item", "function_call"), ("response_item", "custom_tool_call"),
                     ("response_item", "reasoning"):
                    // Large tool results can push the turn-start event out of the bounded tail.
                    if result.status != .waiting { result.status = .running }
                case ("event_msg", "agent_message"),
                     ("event_msg", "item_completed") where itemType == "AgentMessage",
                     ("response_item", "message") where payload["role"] as? String == "assistant":
                    let parts = (item["content"] as? [Object])?.compactMap { $0["text"] as? String }
                    let text = item["message"] as? String ?? parts?.joined(separator: " ") ?? ""
                    if let question = Self.question(item) {
                        result.message = question
                        result.status = .waiting
                    } else if (item["phase"] as? String) == "final_answer" {
                        finalReply = text
                        result.message = text
                        // With a known turn start, only its completion closes the run.
                        result.status = started ? .running : .review
                    } else if result.status != .waiting {
                        result.message = text
                        result.status = .running
                    } else { continue }
                    result.item = key
                default: continue
                }
                result.date = date
                result.turn = turn.isEmpty ? result.turn : turn
            }
            tails[id] = (key, result)
            return result
        } catch { return nil }
    }
}

private final class Database {
    private let handle: OpaquePointer
    private let file: URL
    private let checkpoint: Checkpoint?

    // After a clean shutdown macOS SQLite can refuse a read-only WAL database
    // whose -wal and -shm files have been removed. Only use the main file alone
    // while it stays unchanged and no journal or WAL is present.
    private struct Checkpoint: Equatable {
        let device: dev_t
        let inode: ino_t
        let size: off_t
        let modified: Int
        let nanoseconds: Int

        init?(_ file: URL) {
            let path = file.path
            var info = stat()
            guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
            device = info.st_dev
            inode = info.st_ino
            size = info.st_size
            modified = info.st_mtimespec.tv_sec
            nanoseconds = info.st_mtimespec.tv_nsec
            for suffix in ["-wal", "-shm", "-journal"] {
                guard lstat(path + suffix, &info) == -1, errno == ENOENT else { return nil }
            }
            // SQLite header bytes 18 and 19 are both 2 for WAL databases.
            // Leave rollback-journal databases on SQLite's normal locking path.
            guard let source = try? FileHandle(forReadingFrom: file) else { return nil }
            defer { try? source.close() }
            guard let header = try? source.read(upToCount: 20), header.count == 20,
                  header[18] == 2, header[19] == 2 else { return nil }
        }
    }

    init?(_ file: URL) throws {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        self.file = file
        checkpoint = Checkpoint(file)
        var filename = file.path
        var flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX
        if checkpoint != nil {
            filename = file.absoluteString + "?immutable=1"
            flags |= SQLITE_OPEN_URI
        }
        var connection: OpaquePointer?
        let result = sqlite3_open_v2(filename, &connection, flags, nil)
        guard result == SQLITE_OK, let connection else {
            sqlite3_close(connection)
            throw Failure(code: result)
        }
        handle = connection
        sqlite3_busy_timeout(handle, 100)
    }

    deinit { sqlite3_close(handle) }

    func validateSnapshot() throws {
        if let checkpoint, Checkpoint(file) != checkpoint {
            throw Failure(code: SQLITE_BUSY)
        }
    }

    func query(_ sql: String, _ arguments: [String] = []) throws -> [[String]] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw Failure(code: sqlite3_errcode(handle))
        }
        defer { sqlite3_finalize(statement) }
        for (index, arg) in arguments.enumerated() {
            let code = sqlite3_bind_text(statement, Int32(index + 1), arg, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            guard code == SQLITE_OK else { throw Failure(code: code) }
        }
        var rows: [[String]] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW:
                rows.append((0..<sqlite3_column_count(statement)).map {
                    sqlite3_column_text(statement, $0).map { String(cString: $0) } ?? ""
                })
            case SQLITE_DONE: return rows
            default: throw Failure(code: sqlite3_errcode(handle))
            }
        }
    }

    struct Failure: LocalizedError {
        let code: Int32
        var errorDescription: String? { L("Não foi possível ler as sessões do Codex (SQLite %d).", code) }
    }
}
