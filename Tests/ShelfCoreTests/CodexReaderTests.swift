import Foundation
import ShelfCore
import SQLite3

func testCodexReader() throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("Codex ?# " + UUID().uuidString)
    let folder = home.appendingPathComponent(".codex")
    let sessions = folder.appendingPathComponent("sessions")
    try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: home) }

    func write(_ database: String, _ sql: String, whileOpen: () throws -> Void = {}) throws {
        var db: OpaquePointer?
        let code = sqlite3_open(folder.appendingPathComponent(database).path, &db)
        defer { sqlite3_close(db) }
        try check(code == SQLITE_OK, "Falha ao abrir o banco de teste do Codex")
        let result = sqlite3_exec(db, sql, nil, nil, nil)
        try check(result == SQLITE_OK, "Falha na fixture do Codex: " + String(cString: sqlite3_errmsg(db)))
        // Mirror a writer that removes its WAL at close, regardless of the macOS default.
        var persistWAL: Int32 = 0
        sqlite3_file_control(db, "main", SQLITE_FCNTL_PERSIST_WAL, &persistWAL)
        try whileOpen()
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
    var receipts = QueueState()
    if let initial = first[cli], let diagnostic = first[failed] {
        try check(receipts.rows([diagnostic]).first?.activity == nil, "Erro do próprio Codex não é mensagem não lida")
        receipts.apply(.markRead, to: initial)
        let rescan = try read()
        try check(rescan[cli].map { receipts.rows([$0]).first?.activity == nil } == true,
                  "Consulta repetida reconhece o mesmo item de resposta do Codex")
    } else { throw CheckFailure(description: "Faltam fixtures de leitura do Codex") }
    try check(first.count == 5 && first[old] == nil, "Mostrar só conversas recentes e visíveis do Codex")
    try check(first[desktop]?.status == .waiting && first[desktop]?.message == "Qual opção?" &&
              first[desktop]?.title == "Demo" && first[desktop]?.terminal == nil, "Pergunta assíncrona do Codex")
    try check(first[cli]?.status == .review && first[cli]?.message == "Revisão da PR" &&
              first[cli]?.terminal != nil, "Resultado da CLI paginada")
    try check(first[legacy]?.status == .waiting && first[legacy]?.terminal != nil &&
              first[legacy]?.message == "Posso testar?", "Aprovação no terminal")
    try check(first[failed]?.status == .failed && first[failed]?.message == "Parou" &&
              first[stopped]?.status == .idle, "Separar falhas de interrupções")
    try write(history, """
        WITH RECURSIVE comments(n) AS (SELECT 4 UNION ALL SELECT n+1 FROM comments WHERE n < 27)
        INSERT INTO thread_items SELECT '\(desktop)','b',n,'agentMessage','progress-' || n,
            '{"phase":"commentary","text":"Atualização"}',1700000201000+n FROM comments;
        """)
    let busy = try read()
    try check(busy[desktop]?.status == .waiting && busy[desktop]?.revision == first[desktop]?.revision,
              "Muitos comentários de progresso não ocultam a pergunta pendente")
    try write(state, "UPDATE threads SET updated_at = 1700000700, name = 'Novo nome' WHERE id = '\(cli)';")
    try write(history, """
        INSERT INTO thread_items VALUES ('\(desktop)','b',28,'userMessage','reply','{"content":[{"type":"text","text":"Opção B"}]}',1700000210000);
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
    try write(history, """
        WITH RECURSIVE comments(n) AS (SELECT 29 UNION ALL SELECT n+1 FROM comments WHERE n < 52)
        INSERT INTO thread_items SELECT '\(desktop)','b',n,'agentMessage','progress-' || n,
            '{"phase":"commentary","text":"Em andamento"}',1700000210000+n FROM comments;
        """)
    let busyAfterReply = try read()
    try check(busyAfterReply[desktop]?.status == .running && busyAfterReply[desktop]?.message == "Em andamento",
              "Comentários posteriores à resposta não reativam a pergunta antiga")
    try check(after[legacy]?.status == .review && after[legacy]?.message == "Ok!", "Última linha parcial na CLI")
    try check(after[cli]?.revision == first[cli]?.revision && after[cli]?.updatedAt == first[cli]?.updatedAt,
              "Alteração de metadados não deve reabrir a revisão")
    try write(history, """
        INSERT INTO thread_turns VALUES ('\(cli)','later',2,'completed',1700000500,1700000600,'next',NULL);
        INSERT INTO thread_items VALUES ('\(cli)','later',2,'agentMessage','next','{"phase":"final_answer","text":"Revisão da PR"}',1700000600000);
        """)
    let later = try read()
    try check(later[cli]?.revision != after[cli]?.revision, "Nova resposta idêntica deve reabrir a revisão")

    // A completed turn wins over older in-progress records, even after a clock change.
    try write(history, """
        INSERT INTO thread_turns VALUES ('\(cli)','stale',0,'inProgress',1700000900,NULL,NULL,NULL);
        INSERT INTO thread_turns VALUES ('\(desktop)','d',8,'inProgress',1700000400,NULL,NULL,NULL);
        """)
    let active = try read()
    try check(active[desktop]?.status == .running && active[desktop]?.message == "" &&
              active[cli]?.status == .review, "Usar somente o turno mais recente, sem misturar mensagens antigas")
    try write(history, """
        INSERT INTO thread_items VALUES ('\(desktop)','d',20,'agentMessage','done','{"phase":"final_answer","text":"Final"}',1700000410000);
        """)
    let streaming = try read()
    try check(streaming[desktop]?.status == .running, "Mensagem final ainda não encerra turno em andamento")
    try write(history, """
        UPDATE thread_turns SET status='completed', completed_at=1700000420, final_agent_item_id='done'
        WHERE thread_id='\(desktop)' AND turn_id='d';
        """)
    let complete = try read()
    try check(complete[desktop]?.status == .review && complete[desktop]?.message == "Final",
              "Fim do processamento do Codex Desktop")
    func appendAndRead(_ entry: String) throws -> Session? {
        log += "\n" + entry
        try log.write(to: file, atomically: true, encoding: .utf8)
        return try read()[legacy]
    }
    let auxiliary = try appendAndRead("""
        {"timestamp":"2023-11-14T22:20:00Z","type":"response_item","payload":{"type":"function_call","name":"cleanup"}}
        """)
    try check(auxiliary == after[legacy], "Atividade posterior ao fim não reativa a CLI")
    let newTurn = try appendAndRead("""
        {"timestamp":"2023-11-14T22:21:00Z","type":"event_msg","payload":{"type":"task_started","turn_id":"next"}}
        {"timestamp":"2023-11-14T22:21:01Z","type":"event_msg","payload":{"type":"task_complete","turn_id":"l","last_agent_message":"Anterior"}}
        """)
    try check(newTurn?.status == .running && newTurn?.message == "", "Ignorar fim atrasado de outro turno")
    let request = try appendAndRead("""
        {"timestamp":"2023-11-14T22:22:00Z","type":"event_msg","payload":{"type":"request_user_input","call_id":"req","questions":[{"question":"Continuar?"}]}}
        {"timestamp":"2023-11-14T22:22:01Z","type":"response_item","payload":{"type":"reasoning"}}
        """)
    try check(request?.status == .waiting && request?.message == "Continuar?", "Preservar pedido pendente")
    let resumed = try appendAndRead("""
        {"timestamp":"2023-11-14T22:23:00Z","type":"response_item","payload":{"type":"function_call_output","call_id":"req"}}
        {"timestamp":"2023-11-14T22:23:01Z","type":"event_msg","payload":{"type":"agent_message","phase":"final_answer","message":"Feito"}}
        """)
    try check(resumed?.status == .running && resumed.map { receipts.rows([$0]).first?.activity == .running } == true,
              "Resposta a um pedido do Codex retira a sessão da contagem de perguntas")
    let finished = try appendAndRead("""
        {"timestamp":"2023-11-14T22:23:02Z","type":"event_msg","payload":{"type":"task_complete","turn_id":"next"}}
        """)
    try check(finished?.status == .review && finished?.message == "Feito", "CLI encerrou o turno")
    let aborted = try appendAndRead("""
        {"timestamp":"2023-11-14T22:25:00Z","type":"event_msg","payload":{"type":"task_started"}}
        {"timestamp":"2023-11-14T22:26:00Z","type":"event_msg","payload":{"type":"turn_aborted","turn_id":"end"}}
        {"timestamp":"2023-11-14T22:27:00Z","type":"response_item","payload":{"type":"reasoning"}}
        """)
    try check(aborted?.status == .idle, "Interrupção da CLI encerra o processamento")

    let asyncRequest = try appendAndRead(#"""
        {"timestamp":"2023-11-14T22:28:00Z","type":"event_msg","payload":{"type":"task_started","turn_id":"async"}}
        {"timestamp":"2023-11-14T22:28:01Z","type":"response_item","payload":{"type":"function_call","name":"request_user_input_async","arguments":"{\"questions\":[{\"title\":\"Qual opção?\"}]}","call_id":"async1"}}
        {"timestamp":"2023-11-14T22:28:02Z","type":"response_item","payload":{"type":"function_call_output","call_id":"async1","output":"{\"accepted\":true}"}}
        """#)
    try check(asyncRequest?.status == .waiting && asyncRequest?.message == "Qual opção?",
              "Entrega da pergunta assíncrona não equivale a resposta do usuário")
    let asyncReply = try appendAndRead("""
        {"timestamp":"2023-11-14T22:28:03Z","type":"event_msg","payload":{"type":"item_completed","item":{"type":"UserMessage","content":[{"text":"A"}]}}}
        {"timestamp":"2023-11-14T22:28:04Z","type":"event_msg","payload":{"type":"agent_message","message":"Outra alternativa?"}}
        """)
    try check(asyncReply?.status == .running, "Após a resposta, uma interrogação comum não gera alerta")
    let rejected = try appendAndRead(#"""
        {"timestamp":"2023-11-14T22:28:05Z","type":"response_item","payload":{"type":"function_call","name":"request_user_input_async","arguments":"{\"questions\":[{\"title\":\"Outra?\"}]}","call_id":"async2"}}
        {"timestamp":"2023-11-14T22:28:06Z","type":"response_item","payload":{"type":"function_call_output","call_id":"async2","output":"{\"accepted\":false}"}}
        """#)
    try check(rejected?.status == .running, "Pergunta recusada pelo aplicativo não fica pendente")

    guard let gui = first[desktop], let terminal = first[cli] else {
        throw CheckFailure(description: "Sessões necessárias para testar o foco")
    }
    try check(terminal.terminalFocusCandidate == terminal && gui.terminalFocusCandidate == nil,
              "Apenas a CLI procura um terminal quando o marcador da TUI está ausente")
    let markers = folder.appendingPathComponent("tui-thread-reference-capabilities", isDirectory: true)
    let marker = markers.appendingPathComponent(desktop.lowercased(), isDirectory: false)
    try FileManager.default.createDirectory(at: markers, withIntermediateDirectories: true)
    try Data().write(to: marker)
    let candidate = gui.terminalFocusCandidate
    try check(candidate?.id == gui.id && candidate?.message == gui.message &&
              candidate?.revision == gui.revision && candidate?.resumeCommand == "codex resume " + desktop &&
              gui.terminal == nil && gui.deepLink?.absoluteString == "codex://threads/" + desktop,
              "O marcador permite tentar o terminal sem alterar a origem ou o link da sessão")
    try write(state, "UPDATE threads SET source='{\"custom\":\"atlas\"}' WHERE id='\(desktop)';")
    let atlas = try read()[desktop]
    try check(atlas?.deepLink == gui.deepLink && atlas?.terminalFocusCandidate == nil,
              "Uma sessão Atlas mantém o destino desktop mesmo com marcador homônimo")
    try Data([1]).write(to: marker)
    try check(gui.terminalFocusCandidate == nil, "Um arquivo com conteúdo não é o marcador da TUI")
    try FileManager.default.removeItem(at: marker)
    let emptyFile = home.appendingPathComponent("empty")
    try Data().write(to: emptyFile)
    try FileManager.default.createSymbolicLink(at: marker, withDestinationURL: emptyFile)
    try check(gui.terminalFocusCandidate == nil, "Ignorar links simbólicos para marcadores")
    try FileManager.default.removeItem(at: marker)
    try Data().write(to: marker)
    let moved = home.appendingPathComponent("moved", isDirectory: true)
    try FileManager.default.moveItem(at: markers, to: moved)
    try FileManager.default.createSymbolicLink(at: markers, withDestinationURL: moved)
    try check(gui.terminalFocusCandidate == nil, "Ignorar diretório de marcadores redirecionado")

    // Codex closes the two databases independently. A clean shutdown removes both sidecars.
    func checkClosed(_ database: String, line: Int = #line) throws {
        for suffix in ["-wal", "-shm"] {
            let path = folder.appendingPathComponent(database + suffix).path
            try check(!FileManager.default.fileExists(atPath: path), "Arquivo auxiliar inesperado: \(database)\(suffix) (linha \(line))")
        }
    }
    for database in [state, history] {
        try write(database, "PRAGMA journal_mode=WAL;")
        try checkClosed(database)
    }
    let closed = try read()
    try check(closed[cli]?.title == "Novo nome" && closed[cli]?.message == "Revisão da PR",
              "Ler os bancos WAL do Codex após o fechamento")
    try checkClosed(state)
    try checkClosed(history)

    try write(state, """
        PRAGMA wal_autocheckpoint=0;
        UPDATE threads SET name='Título no WAL' WHERE id='\(cli)';
        """) {
        let mixed = try read()
        try check(mixed[cli]?.title == "Título no WAL" && mixed[cli]?.message == "Revisão da PR",
                  "Combinar índice com WAL ativo e histórico fechado")
        try checkClosed(history)
        try write(history, """
            PRAGMA wal_autocheckpoint=0;
            INSERT INTO thread_turns VALUES ('\(cli)','new',3,'completed',1700000700,1700000800,'out',NULL);
            INSERT INTO thread_items VALUES ('\(cli)','new',1,'agentMessage','out','{"text":"Resposta no WAL"}',1700000800000);
            """) {
            for database in [state, history] {
                let wal = folder.appendingPathComponent(database + "-wal")
                let size = try wal.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                try check(size > 32, "A fixture deve conter páginas no WAL de \(database)")
            }
            let active = try read()
            try check(active[cli]?.title == "Título no WAL" && active[cli]?.message == "Resposta no WAL",
                      "Usar as novas páginas dos dois WALs ativos")
        }
    }
    try checkClosed(state)
    try checkClosed(history)
    let checkpointed = try read()
    try check(checkpointed[cli]?.title == "Título no WAL" && checkpointed[cli]?.message == "Resposta no WAL",
              "Manter os dados novos após o checkpoint e o fechamento do Codex")
}
