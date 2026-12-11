import Foundation
import ShelfCore
import SQLite3

func testCodexReader() throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let folder = home.appendingPathComponent(".codex")
    let sessions = folder.appendingPathComponent("sessions")
    try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: home) }

    func write(_ database: String, _ sql: String) throws {
        var db: OpaquePointer?
        let code = sqlite3_open(folder.appendingPathComponent(database).path, &db)
        defer { sqlite3_close(db) }
        try check(code == SQLITE_OK, "Falha ao abrir o banco de teste do Codex")
        let result = sqlite3_exec(db, sql, nil, nil, nil)
        try check(result == SQLITE_OK, "Falha na fixture do Codex: " + String(cString: sqlite3_errmsg(db)))
    }
    let state = "state_5.sqlite", history = "thread_history_1.sqlite"
    let reader = CodexReader(home: home)
    let since = Date(timeIntervalSince1970: 1_700_000_000)
    let empty = try reader.read(since: since, retaining: [])
    try check(empty.isEmpty && !FileManager.default.fileExists(atPath: folder.appendingPathComponent(state).path),
              "Não deve criar banco do Codex")
    let desktop = UUID().uuidString, cli = UUID().uuidString, legacy = UUID().uuidString
    let old = UUID().uuidString, failed = UUID().uuidString, stopped = UUID().uuidString
    let file = sessions.appendingPathComponent("rollout-\(legacy).jsonl")
    try write(state, """
        CREATE TABLE threads (id TEXT PRIMARY KEY, source TEXT, archived INTEGER, preview TEXT,
            attached_thread_parent_id TEXT, cwd TEXT, title TEXT, name TEXT, updated_at INTEGER,
            rollout_path TEXT, history_mode TEXT);
        INSERT INTO threads VALUES
            ('\(desktop)','vscode',0,'x',NULL,'/tmp/demo','fallback','Demo',1700000300,'','paginated'),
            ('\(cli)','cli',0,'x',NULL,'/tmp/demo','CLI',NULL,1700000300,'','paginated'),
            ('\(legacy)','cli',0,'x',NULL,'/tmp/demo','Legacy',NULL,1700000300,'\(file.path)','legacy'),
            ('\(old)','vscode',0,'x',NULL,'/tmp/demo','Anterior',NULL,1500000000,'','paginated'),
            ('\(failed)','vscode',0,'x',NULL,'/tmp/demo','Falha',NULL,1700000300,'','paginated'),
            ('\(stopped)','vscode',0,'x',NULL,'/tmp/demo','Parado',NULL,1700000300,'','paginated'),
            ('\(UUID())','vscode',1,'x',NULL,'/tmp','','',1700000300,'','legacy'),
            ('\(UUID())','vscode',0,'',NULL,'/tmp','','',1700000300,'','legacy'),
            ('\(UUID())','vscode',0,'x','parent','/tmp','','',1700000300,'','legacy'),
            ('\(UUID())','{"subagent":{}}',0,'x',NULL,'/tmp','','',1700000300,'','legacy');
        """)
    try write(history, """
        CREATE TABLE thread_turns (thread_id TEXT, turn_id TEXT, rollout_ordinal INTEGER, status TEXT,
            started_at INTEGER, completed_at INTEGER, final_agent_item_id TEXT, error_json TEXT);
        CREATE TABLE thread_items (thread_id TEXT, turn_id TEXT, rollout_ordinal INTEGER,
            item_type TEXT, item_id TEXT, item_json TEXT, created_at_ms INTEGER);
        INSERT INTO thread_turns VALUES
            ('\(desktop)','a',1,'completed',1700000000,1700000100,'out',NULL),
            ('\(desktop)','b',2,'inProgress',1700000200,NULL,'ask',NULL),
            ('\(cli)','c',1,'completed',1700000000,1700000200,'last',NULL),
            ('\(old)','old',1,'completed',1500000000,1500000000,'last',NULL),
            ('\(failed)','f',1,'failed',1700000000,1700000100,NULL,'{"message":"Parou"}'),
            ('\(stopped)','s',1,'interrupted',1700000200,1700000300,NULL,NULL);
        INSERT INTO thread_items VALUES
            ('\(desktop)','b',2,'agentMessage','ask','{"phase":"final_answer","questions":[{"title":"Qual opção?"}]}',1700000200000),
            ('\(desktop)','b',3,'agentMessage','update','{"phase":"commentary","text":"Trabalhando"}',1700000201000),
            ('\(cli)','c',1,'agentMessage','last','{"phase":"final_answer","text":"Revisão da PR"}',1700000200000);
        """)
    var log = """
        {"timestamp":"2023-11-14T22:15:00.000Z","type":"event_msg","payload":{"type":"task_started","turn_id":"l"}}
        {"timestamp":"2023-11-14T22:16:00Z","type":"event_msg","payload":{"type":"exec_approval_request","call_id":"approval","reason":"Posso testar?"}}
        """
    try log.write(to: file, atomically: true, encoding: .utf8)
    func read(_ retaining: Set<String> = []) throws -> [String: Session] {
        let all = try reader.read(since: since, retaining: retaining)
        try check(Set(all.map(\.externalID)).count == all.count, "Codex repetiu uma conversa")
        return Dictionary(uniqueKeysWithValues: all.map { ($0.externalID, $0) })
    }
    let first = try read()
    try check(first.count == 5 && first[old] == nil, "Mostrar só conversas recentes e visíveis do Codex")
    try check(first[desktop]?.status == .waiting && first[desktop]?.message == "Qual opção?" &&
              first[desktop]?.title == "Demo" && first[desktop]?.terminal == nil, "Pergunta assíncrona do Codex")
    try check(first[cli]?.status == .review && first[cli]?.message == "Revisão da PR" &&
              first[cli]?.terminal != nil, "Resultado da CLI paginada")
    try check(first[legacy]?.status == .waiting && first[legacy]?.terminal != nil &&
              first[legacy]?.message == "Posso testar?", "Aprovação no terminal")
    try check(first[failed]?.status == .failed && first[failed]?.message == "Parou" &&
              first[stopped]?.status == .idle, "Separar falhas de interrupções")
    try write(state, "UPDATE threads SET updated_at = 1700000700, name = 'Novo nome' WHERE id = '\(cli)';")
    try write(history, """
        INSERT INTO thread_items VALUES ('\(desktop)','b',4,'userMessage','reply','{"content":[{"type":"text","text":"Opção B"}]}',1700000210000);
        """)
    log += """

        {"timestamp":"2023-11-14T22:17:00Z","type":"response_item","payload":{"type":"function_call_output","call_id":"approval"}}
        {"timestamp":"2023-11-14T22:18:00Z","type":"event_msg","payload":{"type":"task_complete","turn_id":"l","last_agent_message":"Ok!"}}
        {"timestamp":"2023-11-14T22:19:00Z","type":"event_msg","payload":{"type":"thread_settings_applied"}}
        {"incomplete":
        """
    try log.write(to: file, atomically: true, encoding: .utf8)
    let after = try read([old])
    try check(after.count == 6 && after[old]?.status == .idle, "Reter sessão antiga somente quando solicitado")
    try check(after[desktop]?.status == .running && after[desktop]?.message == "Opção B",
              "Resposta do usuário deve liberar a pergunta anterior")
    try check(after[legacy]?.status == .review && after[legacy]?.message == "Ok!", "Última linha parcial na CLI")
    try check(after[cli]?.revision == first[cli]?.revision && after[cli]?.updatedAt == first[cli]?.updatedAt,
              "Alteração de metadados não deve reabrir a revisão")
    try write(history, """
        INSERT INTO thread_turns VALUES ('\(cli)','later',2,'completed',1700000500,1700000600,'next',NULL);
        INSERT INTO thread_items VALUES ('\(cli)','later',2,'agentMessage','next','{"phase":"final_answer","text":"Revisão da PR"}',1700000600000);
        """)
    let later = try read()
    try check(later[cli]?.revision != after[cli]?.revision, "Nova resposta idêntica deve reabrir a revisão")
}
