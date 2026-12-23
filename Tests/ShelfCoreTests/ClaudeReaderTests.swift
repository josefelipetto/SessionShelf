import Foundation
import ShelfCore

func testClaudeReader() throws {
    let fm = FileManager.default
    let home = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try fm.createDirectory(at: home, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: home) }
    let reader = ClaudeReader(home: home)
    let cutoff = Date().addingTimeInterval(-3600)
    let now = floor(Date().timeIntervalSince1970 - 10)
    let ms = now * 1000
    let oldMS = ms - 86_400_000
    let host = "local_" + UUID().uuidString
    let cli = UUID().uuidString
    let terminalID = UUID().uuidString
    let pid = ProcessInfo.processInfo.processIdentifier
    let org = home.appendingPathComponent("Library/Application Support/Claude/claude-code-sessions/account/org")
    let registry = home.appendingPathComponent(".claude/sessions")
    let project = home.appendingPathComponent(".claude/projects/-tmp-example")
    let metadata = org.appendingPathComponent(host + ".json")
    let live = registry.appendingPathComponent("1.json")
    let log = project.appendingPathComponent(cli + ".jsonl")
    let terminalLog = project.appendingPathComponent(terminalID + ".jsonl")
    typealias Object = [String: Any]
    func store(_ row: Object, _ url: URL) throws {
        try JSONSerialization.data(withJSONObject: row).write(to: url, options: .atomic)
    }
    func transcript(_ rows: [Object], _ url: URL, prefix: String = "") throws {
        var data = Data(prefix.utf8)
        for row in rows {
            data.append(try JSONSerialization.data(withJSONObject: row))
            data.append(10)
        }
        try data.write(to: url, options: .atomic)
    }
    func snapshot(_ retained: Set<String> = []) throws -> [Session] {
        try reader.read(since: cutoff, retaining: retained)
    }
    let empty = try snapshot()
    try check(empty.isEmpty, "Claude • sem instalação deve produzir lista vazia")
    for folder in [org, registry, project] { try fm.createDirectory(at: folder, withIntermediateDirectories: true) }

    var doc: Object = ["sessionId": host, "cliSessionId": cli, "title": "Exemplo", "cwd": "/tmp/example",
                       "isArchived": false, "recordKind": "ccd", "lastTurnEdgeAt": ms,
                       "lastActivityAt": ms, "lastAssistantUuid": "answer-1"]
    var process: Object = ["hostSessionId": host, "sessionId": cli, "kind": "interactive",
                           "entrypoint": "claude-desktop", "pid": pid, "status": "busy", "updatedAt": ms - 1000]
    let answer: Object = ["type": "assistant", "entrypoint": "claude-desktop", "uuid": "answer-1",
                          "timestamp": ms, "message": ["stop_reason": "end_turn",
                          "content": [["type": "thinking", "thinking": "Interno"], ["type": "text", "text": "Resultado final"]]]]
    try store(doc, metadata)
    try store(process, live)
    try transcript([answer, ["type": "assistant", "isSidechain": true, "message": ["content": "Oculto"]],
                    ["type": "custom-title", "customTitle": "Outro título"]], log,
                   prefix: String(repeating: "x", count: 300_000) + "\n")
    var rows = try snapshot()
    try check(rows.count == 1 && rows[0].externalID == host && rows[0].terminal == nil,
              "Claude • usar o ID do Desktop sem duplicar a CLI")
    let original = rows[0]
    var receipts = QueueState()
    receipts.apply(.markRead, to: original)
    try check(original.status == .review && original.message == "Resultado final",
              "Claude • a resposta final vence um busy anterior e exclui raciocínio e subagentes")
    doc["lastFocusedAt"] = ms + 5000
    doc["lastActivityAt"] = ms + 5000
    try store(doc, metadata)
    rows = try snapshot()
    try check(rows.first?.revision == original.revision && rows.first?.updatedAt == original.updatedAt,
              "Claude • foco não reabre uma resposta resolvida")
    try check(receipts.rows(rows).first?.activity == nil, "Claude • identificar a mesma mensagem após refoco")
    let progress: Object = ["type": "assistant", "uuid": "progress", "timestamp": ms + 400,
                            "message": ["stop_reason": "tool_use", "content": [["type": "text", "text": "Verificando"]]]]
    process["statusUpdatedAt"] = ms + 200
    try store(process, live)
    try transcript([answer, progress], log)
    rows = try snapshot()
    try check(rows.first?.status == .running && rows.first?.message == "Verificando",
              "Claude • texto intermediário antes da ferramenta continua em processamento")
    let thinking: Object = ["type": "assistant", "uuid": "thinking", "timestamp": ms + 500,
                            "message": ["stop_reason": "tool_use", "content": [["type": "thinking", "thinking": "Privado"]]]]
    try transcript([answer, progress, thinking], log)
    rows = try snapshot()
    try check(rows.first?.status == .running && rows.first?.message.contains("Privado") == false,
              "Claude • pensamento não aparece na prévia nem encerra o turno")
    try transcript([["type": "system", "subtype": "api_error", "timestamp": ms + 600,
                     "retryAttempt": 1, "maxRetries": 10, "retryInMs": 2000]], log)
    rows = try snapshot()
    try check(rows.first?.status == .running, "Claude • nova tentativa agendada e processo ocupado")
    try transcript([progress], log)
    process["status"] = "waiting"
    process["waitingFor"] = "permission prompt"
    process["statusUpdatedAt"] = ms + 1000
    try store(process, live)
    rows = try snapshot()
    try check(rows.first?.status == .waiting && rows.first?.message == L("Aguardando aprovação"),
              "Claude • pedido de permissão vivo tem precedência sobre resposta anterior")
    doc["latestUserFrameAt"] = ms + 1100
    try store(doc, metadata)
    rows = try snapshot()
    try check(rows.first?.status == .running && receipts.rows(rows).first?.activity == .running,
              "Claude • entrada do usuário no Desktop supera waiting antigo mesmo antes de atualizar o registro do processo")
    doc["latestUserFrameAt"] = nil
    try store(doc, metadata)
    process["status"] = "busy"
    process["statusUpdatedAt"] = ms + 1200
    process["waitingFor"] = nil
    try store(process, live)
    rows = try snapshot()
    try check(rows.first?.status == .running, "Claude • processamento retomado após a aprovação")
    var finished = answer
    finished["timestamp"] = ms + 1400
    try transcript([finished], log)
    rows = try snapshot()
    try check(rows.first?.status == .review && rows.first?.message == "Resultado final",
              "Claude • turnos em processamento passam para revisão após resposta final")
    try fm.removeItem(at: live)
    let ask: Object = ["type": "tool_use", "name": "AskUserQuestion", "input": ["questions": [["question": "Cor?"]]]]
    let question: Object = ["type": "assistant", "uuid": "ask", "timestamp": ms + 1500, "message": ["content": [ask]]]
    var promptDoc = doc
    try transcript([question], log)
    rows = try snapshot()
    try check(rows.first?.status == .idle, "Claude • não reabrir pergunta de outro UUID sem processo ativo")
    promptDoc["lastAssistantUuid"] = "ask"
    try store(promptDoc, metadata)
    rows = try snapshot()
    try check(rows.first?.status == .waiting && rows.first?.message == "Cor?",
              "Claude • pergunta atual do Desktop antes de aparecer o registro do processo")
    promptDoc["postTurnSummary"] = ["summarizes_uuid": "ask", "asks_user": false] as Object
    try store(promptDoc, metadata)
    rows = try snapshot()
    try check(rows.first?.status == .idle, "Claude • respeitar o resumo atual que descarta o pedido de resposta")
    promptDoc["postTurnSummary"] = nil
    promptDoc["latestUserFrameAt"] = ms + 1600
    try store(promptDoc, metadata)
    rows = try snapshot()
    try check(rows.first?.status == .idle, "Claude • pergunta do Desktop já respondida sem registro de processo")
    let plan: Object = ["type": "assistant", "uuid": "plan", "timestamp": ms + 1700,
                        "message": ["content": [["type": "tool_use", "name": "ExitPlanMode"]]]]
    promptDoc["lastAssistantUuid"] = "plan"
    try store(promptDoc, metadata)
    try transcript([plan], log)
    rows = try snapshot()
    try check(rows.first?.status == .waiting && rows.first?.message == L("Aguardando aprovação do plano"),
              "Claude • aprovação de plano atual do Desktop sem registro de processo")
    try transcript([plan, ["type": "user", "timestamp": ms + 1800,
                           "message": ["content": [["type": "tool_result"]]]]], log)
    rows = try snapshot()
    try check(rows.first?.status == .idle, "Claude • resultado da ferramenta encerra a espera pela aprovação")
    try transcript([finished], log)
    doc["postTurnSummary"] = ["summarizes_uuid": "answer-1", "status_category": "blocked",
                              "asks_user": true, "needs_action": "Qual escopo?"] as Object
    try store(doc, metadata)
    rows = try snapshot()
    try check(rows.first?.status == .waiting && rows.first?.message == "Qual escopo?",
              "Claude • reconhecer pergunta final do turno atual")
    doc["postTurnSummary"] = ["summarizes_uuid": "answer-1", "status_category": "blocked",
                              "asks_user": false, "status_detail": "Dependência indisponível"] as Object
    try store(doc, metadata)
    rows = try snapshot()
    try check(rows.first?.status == .review && receipts.rows(rows).first?.activity == nil,
              "Claude • um bloqueio sem pedido de resposta não vira pergunta")
    doc["postTurnSummary"] = ["summarizes_uuid": "answer-1", "status_category": "blocked",
                              "asks_user": true, "needs_action": "Qual escopo?"] as Object
    try store(doc, metadata)
    var newAnswer = answer
    newAnswer["uuid"] = "answer-2"
    newAnswer["timestamp"] = ms + 2000
    try transcript([newAnswer], log)
    rows = try snapshot()
    try check(rows.first?.status == .review && rows.first?.revision != original.revision,
              "Claude • ignorar o resumo de pergunta antiga quando já houve outro resultado")
    try check(receipts.rows(rows).first?.activity == .unread, "Claude • um novo UUID com o mesmo texto precisa de leitura")
    try transcript([["type": "system", "subtype": "api_error", "timestamp": ms, "uuid": "api"]], log)
    rows = try snapshot()
    try check(rows.first?.status == .failed && receipts.rows(rows).first?.activity == nil,
              "Claude • detectar erro de sistema sem anunciá-lo como mensagem")
    try transcript([["type": "user", "timestamp": ms, "uuid": "stop",
                     "message": ["content": "[Request interrupted by user]"]]], log)
    rows = try snapshot()
    try check(rows.first?.status == .idle, "Claude • não solicitar revisão após uma interrupção")
    doc["lastTurnEdgeAt"] = oldMS
    try store(doc, metadata)
    newAnswer["timestamp"] = oldMS
    try transcript([newAnswer], log)
    let old = try snapshot()
    let retained = try snapshot([host])
    try check(old.isEmpty && retained.first?.externalID == host, "Claude • reter sessão antiga acompanhada")
    doc["isArchived"] = true
    try store(doc, metadata)
    let archived = try snapshot([host])
    try check(archived.isEmpty, "Claude • nunca reter uma sessão arquivada")

    let terminal = registry.appendingPathComponent("2.json")
    let cliProcess: Object = ["kind": "interactive", "entrypoint": "cli", "sessionId": terminalID,
                              "name": "Terminal", "cwd": "/tmp/example", "pid": pid, "status": "busy", "updatedAt": ms]
    try store(cliProcess, terminal)
    let backgroundID = UUID().uuidString
    try store(["kind": "background", "entrypoint": "cli", "sessionId": backgroundID, "updatedAt": ms],
              registry.appendingPathComponent("background.json"))
    try transcript([["entrypoint": "cli", "type": "assistant", "timestamp": ms,
                     "message": ["content": "Ignorar"]]], project.appendingPathComponent(backgroundID + ".jsonl"))
    try store(["kind": "interactive", "entrypoint": "sdk-cli", "sessionId": UUID().uuidString, "updatedAt": ms],
              registry.appendingPathComponent("sdk.json"))
    try transcript([["entrypoint": "sdk-cli", "type": "assistant", "timestamp": ms,
                     "message": ["content": "Ignorar"]]], project.appendingPathComponent(UUID().uuidString + ".jsonl"))
    rows = try snapshot()
    try check(rows.count == 1 && rows[0].externalID == terminalID && rows[0].terminal?.pid == pid &&
              rows[0].status == .running, "Claude • CLI interativa inclui PID e exclui SDK e tarefas de fundo")
    try transcript([["type": "assistant", "entrypoint": "cli", "timestamp": ms, "uuid": "ask",
                     "message": ["content": [ask]]]], terminalLog)
    rows = try snapshot()
    try check(rows.first?.status == .waiting && rows.first?.message == "Cor?", "Claude • pergunta no terminal")
    var resumed = cliProcess
    resumed["statusUpdatedAt"] = ms + 1000
    try store(resumed, terminal)
    rows = try snapshot()
    try check(rows.first?.status == .running && rows.first?.message != "Cor?",
              "Claude • um busy mais novo descarta a pergunta anterior no terminal")
    try check(receipts.rows(rows).first?.activity == .running,
              "Claude • pergunta respondida passa apenas ao contador de execução")
    resumed["status"] = "idle"
    resumed["statusUpdatedAt"] = ms + 2000
    try store(resumed, terminal)
    rows = try snapshot()
    try check(rows.first?.status == .idle, "Claude • terminal em pausa não continua processando")
    try fm.removeItem(at: terminal)
    rows = try snapshot()
    try check(rows.first?.status == .idle, "Claude • pergunta antiga da CLI encerrada não volta a pedir resposta")
    newAnswer["timestamp"] = ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: now))
    newAnswer["entrypoint"] = "cli"
    newAnswer["cwd"] = "/tmp/example"
    try transcript([newAnswer], terminalLog)
    rows = try snapshot()
    try check(rows.count == 1 && rows[0].terminal != nil && rows[0].terminal?.pid == nil &&
              rows[0].status == .review && rows[0].resumeCommand == "claude --resume " + terminalID,
              "Claude • CLI encerrada e recente permite retomada pelo UUID")
}
