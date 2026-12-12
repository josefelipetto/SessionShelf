import Foundation
import ShelfCore

func testShelf() throws {
    let uuid = "ba67f91c-60bd-495c-a1d5-605f77b04d42"
    func sample(_ status: SessionStatus = .review, _ revision: String = "first", _ provider: Provider = .codex,
                id: String? = nil, terminal: TerminalInfo? = nil) -> Session {
        Session(provider: provider, externalID: id ?? uuid, title: "Secret title", directory: "/Projects/Personal/example",
                message: "Private\nmessage", status: status, updatedAt: Date(timeIntervalSince1970: 50),
                revision: revision, terminal: terminal)
    }
    let original = sample(), updated = sample(.review, "second")
    var q = QueueState()
    try check(original.message == "Private message", "Normalização")
    try check(q.stage(original) == .review && q.group(original) == .personal, "Classificação inicial")
    try check(q.rows([original, original]).count == 1, "Duplicatas")
    q.apply(.setFavorite(true), to: original)
    try check(q.retaining(.codex) == [uuid] && q.retaining(.claude).isEmpty, "Retenção independente")
    try check(q.stage(original) == .review && q.rows([updated]).first?.isFavorite == true,
              "Favorito entre turnos mantém o estado da sessão")
    try check(q.stage(sample(.idle)) == .idle && !q.stage(sample(.running)).pending,
              "Favoritar uma sessão pausada ou processando não gera pendência")
    try check(q.stage(sample(.waiting)) == .waiting, "Uma pergunta explícita tem prioridade")
    q.apply(.assign(.work), to: original)
    try check(q.group(original) == .work && q.rows([original], group: .personal).isEmpty, "Filtro por grupo")
    q.apply(.resolve, to: original)
    try check(q.stage(original) == .resolved && q.rows([original]).isEmpty, "Resolução")
    try check(q.rows([original], showResolved: true).first?.stage == .resolved, "Histórico de resolvidas")
    try check(q.stage(updated) == .review && q.stage(sample(.failed)) == .failed, "Novo turno volta para a fila")
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appendingPathComponent("state.json")
    try testActivityCounts(file: file)
    try testManualOrder(file: file)
    try q.save(file)
    let bytes = try String(contentsOf: file, encoding: .utf8)
    try check(!["first", "Private", "Secret", "/Projects"].contains(where: bytes.contains), "Nenhum texto salvo")
    let copy = try QueueState.load(file)
    try check(copy == q, "Persistência")
    q.apply(.reopen, to: original)
    try check(q.rows([original]).first?.isFavorite == true, "Fechar e reabrir preserva o favorito")
    q.apply(.setFavorite(false), to: original)
    try check(q.stage(original) == .review, "Reabertura")
    let claude = sample(.waiting, "a", .claude, id: "local_" + uuid)
    try check(q.rows([original, claude]).first?.id == claude.id, "Prioridade de pergunta")
    try check(Stage.running.label == L("Processando") && !Stage.running.pending, "Em execução não é pendência")
    let oldJSON = #"{"records":{"codex:old":{"mine":true,"group":"Trabalho","resolution":"previous"}}}"#
    let legacy = try JSONDecoder().decode(QueueState.self, from: Data(oldJSON.utf8))
    let old = sample(id: "old")
    let oldRow = legacy.rows([old]).first
    try check(oldRow?.isFavorite == true && oldRow?.stage == .review && oldRow?.activity == .unread && oldRow?.group == .work && oldRow?.priority == .normal &&
              oldRow?.tags.isEmpty == true && legacy.records[old.id]?.resolution == "previous", "Migrar fila anterior")
    // Closing a turn is local and applies to its exact status and revision.
    let running = sample(.running, "work-in-progress")
    let finished = sample(.review, "work-in-progress")
    var closed = QueueState()
    closed.apply(.resolve, to: running)
    closed.apply(.resolve, to: running)
    closed.apply(.setFavorite(true), to: running)
    try check(closed.rows([running]).isEmpty && closed.stage(running) == .resolved,
              "Ocultar revisão em andamento sem reabri-la ao favoritar")
    try closed.save(file)
    let savedClose = try QueueState.load(file)
    try check(savedClose.stage(running) == .resolved && savedClose.retaining(.codex) == [uuid],
              "A preferência e o fechamento sobrevivem à reinicialização")
    try check(savedClose.rows([sample(.running, "more-progress")]).first?.stage == .running &&
              savedClose.rows([finished]).first?.isFavorite == true && savedClose.stage(finished) == .review,
              "Nova revisão ou mudança de estado faz a sessão reaparecer")
    closed.apply(.setFavorite(false), to: running)
    try check(closed.rows([running]).isEmpty && closed.retaining(.codex).isEmpty,
              "Desfavoritar não reabre a sessão")
    closed.apply(.reopen, to: running)
    try check(closed.stage(running) == .running && closed.records[running.id] == nil,
              "Reabrir recupera o processo em andamento")

    var labels = QueueState()
    let latest = Session(provider: .claude, externalID: "local_next", title: "Test", directory: "/Work",
                         message: "Text", status: .running, updatedAt: Date(timeIntervalSince1970: 100), revision: "new")
    let high = sample(.idle, "paused", id: "paused")
    let all = [original, claude, high, latest]
    labels.apply(.priority(.urgent), to: original)
    labels.apply(.priority(.high), to: high)
    labels.apply(.priority(.low), to: claude)
    labels.apply(.tags([" PR ", "pr", "   ", "QA, QA", "Uma   coisa"]), to: original)
    try check(labels.rows(all).map(\.id) == [original.id, high.id, latest.id, claude.id], "Ordenar por prioridade")
    try check(labels.rows(all, sort: .status).first?.id == claude.id, "Ordem anterior por status")
    labels.apply(.tags(["API"]), to: latest)
    try check(labels.rows(all, sort: .tag).map(\.id) == [latest.id, original.id, high.id, claude.id],
              "Ordenar pela primeira etiqueta, deixar sem etiqueta no fim")
    try check(labels.rows(all, sort: .recent).first?.id == latest.id, "Ordenar por horário do último evento")
    try check(labels.rows(all).first?.tags == ["PR", "QA", "Uma coisa"], "Normalizar etiquetas sem duplicá-las")
    labels.apply(.setFavorite(true), to: high)
    for sort in ShelfSort.allCases {
        let favoriteRows = labels.rows(all, sort: sort)
        try check(favoriteRows.first?.id == high.id && favoriteRows.first?.stage == .idle,
                  "Favorito acima de outros cartões em cada ordenação")
    }
    labels.apply(.resolve, to: high)
    try check(!labels.rows(all).contains(where: { $0.id == high.id }) &&
              labels.rows(all, showResolved: true).first?.id == high.id,
              "Um favorito fechado aparece apenas no histórico e mantém a estrela")
    labels.apply(.setFavorite(false), to: high)
    labels.apply(.reopen, to: high)
    labels.apply(.resolve, to: original)
    try check(labels.rows(all, showResolved: true).last?.id == original.id, "Resolvidas por último")
    try labels.save(file)
    let restored = try QueueState.load(file)
    try check(restored == labels && restored.rows([updated]).first?.priority == .urgent, "Etiquetas e urgência persistem")
    try check(restored.rows([sample(.running)]).first?.stage == .running, "Processando após resolução")
    labels.apply(.tags([]), to: original)
    labels.apply(.priority(.normal), to: original)
    labels.apply(.reopen, to: original)
    try check(labels.records[original.id] == nil, "Remover etiquetas e voltar à prioridade normal")
    try check(claude.deepLink?.absoluteString == "claude://code/continue?session=local_" + uuid, "Link Claude")
    try check(original.deepLink?.absoluteString == "codex://threads/" + uuid, "Link Codex")
    try check(sample(id: "../x").deepLink == nil && sample(.review,"",.claude,id: "local_bad?").deepLink == nil, "Bloquear IDs inválidos")
    let proc = """
    10 1 ?? iTerm2
    11 10 ttys001 -zsh
    12 11 ttys001 claude
    20 1 ?? Terminal
    21 20 ttys002 login
    22 21 ttys002 codex
    23 20 ttys003 codex
    """
    let cli = sample(.running, "c", .claude, terminal: TerminalInfo(pid: 12))
    try check(cli.deepLink == nil && cli.resumeCommand == "claude --resume " + uuid, "Retomada Claude CLI")
    try check(TerminalLocator.locate(cli, processes: proc, files: "")?.tty == "/dev/ttys001", "iTerm2 por PID")
    let cli2 = sample(terminal: TerminalInfo(pid: nil))
    let files = "p22\nn/a/rollout-date-\(uuid).jsonl\np23\nn/a/rollout-date-\(UUID().uuidString).jsonl\n"
    try check(TerminalLocator.locate(cli2, processes: proc, files: files)?.tty == "/dev/ttys002", "Codex por arquivo e TTY")
    for item in [cli, cli2] {
        guard let target = TerminalLocator.locate(item, processes: proc, files: files) else {
            throw CheckFailure(description: "Aba de teste ausente")
        }
        if target.host == .iTerm && !FileManager.default.fileExists(atPath: "/Applications/iTerm.app") { continue }
        var error: NSDictionary?
        let compiled = NSAppleScript(source: target.focusScript)?.compileAndReturnError(&error)
        try check(compiled == true, "AppleScript inválido para \(target.host): \(String(describing: error))")
    }
    let shared = files + "p22\nn/a/rollout-date-\(UUID().uuidString).jsonl"
    try check(TerminalLocator.locate(cli2, processes: proc, files: shared) == nil, "Não adivinhar em servidor compartilhado")
    try check(TerminalLocator.locate(cli2, processes: proc, files: "") == nil, "Processo encerrado")
    try check(sample(id: "xx; rm", terminal: TerminalInfo(pid: nil)).resumeCommand == nil, "ID inválido no shell")
}

private func testActivityCounts(file: URL) throws {
    func sample(_ id: String, _ status: SessionStatus, revision: String = "private token",
                message: String = "Private message", date: TimeInterval = 50,
                authored: Bool? = nil) -> Session {
        Session(provider: .codex, externalID: id, title: "Secret title", directory: "/Work", message: message,
                status: status, updatedAt: Date(timeIntervalSince1970: date), revision: revision, hasAssistantMessage: authored)
    }
    var state = QueueState()
    let waiting = sample("one", .waiting, authored: true)
    let reply = sample("two", .review)
    let running = sample("three", .running)
    let failure = sample("four", .failed)
    let errorMessage = sample("five", .failed, authored: true)
    let empty = sample("six", .review, message: "  ")
    let mixed = [waiting, reply, running, failure, errorMessage, empty]
    try check(ActivityCounts(rows: state.rows(mixed)) == ActivityCounts(reply: 1, unread: 2, running: 1),
              "Perguntas têm uma categoria, erro de sistema sem mensagem não é correspondência não lida")
    state.apply(.markRead, to: waiting)
    state.apply(.markRead, to: reply)
    state.apply(.setFavorite(true), to: reply)
    state.apply(.resolve, to: running)
    try check(ActivityCounts(rows: state.rows(mixed, showResolved: true)) == ActivityCounts(reply: 1, unread: 1),
              "Pergunta persiste após leitura e fechadas ficam fora das contagens")
    try state.save(file)
    let json = try String(contentsOf: file, encoding: .utf8)
    try check(!json.contains("private token") && !json.contains("Private message") && !json.contains("/Work"),
              "A leitura só armazena uma impressão da mensagem")
    var loaded = try QueueState.load(file)
    let restored = loaded.rows([sample("two", .review, date: 99)]).first
    try check(restored?.activity == nil && restored?.isFavorite == true,
              "Uma mensagem lida permanece lida após reinício e alteração apenas de data")
    loaded.apply(.resolve, to: reply)
    loaded.apply(.reopen, to: reply)
    try check(loaded.rows([reply]).first?.activity == nil && loaded.rows([sample("two", .review, revision: "new turn")]).first?.activity == .unread,
              "Reabrir não apaga a leitura e uma nova mensagem de texto idêntico volta a contar")
    try check(loaded.rows([sample("one", .running, revision: "answered")]).first?.activity == .running,
              "Responder retira a sessão das perguntas")
}

private func testManualOrder(file: URL) throws {
    func session(_ id: String, _ time: TimeInterval, directory: String = "/Work",
                 status: SessionStatus = .review) -> Session {
        Session(provider: .codex, externalID: id, title: "Example", directory: directory,
                message: "Example message", status: status, updatedAt: Date(timeIntervalSince1970: time),
                revision: String(time))
    }
    let a = session("a", 6), personal = session("personal", 5, directory: "/Personal")
    let b = session("b", 4), closed = session("closed", 3), offline = session("offline", 2), c = session("c", 1)
    let all = [a, personal, b, closed, offline, c]
    var queue = try JSONDecoder().decode(QueueState.self, from: Data(#"{"records":{}}"#.utf8))
    let initial = queue.rows(all.reversed(), sort: .recent)
    try check(queue.applyManualOrder(initial + initial) && !queue.applyManualOrder(initial),
              "Ordem manual começa na ordem atual e ignora IDs duplicados")
    queue.apply(.resolve, to: closed)
    let visible = queue.rows(all.filter { $0.id != offline.id }, group: .work, sort: .manual)
    try check(visible.map(\.id) == [a.id, b.id, c.id], "Ordem manual com filtros")
    try check(queue.moveSession(c.id, relativeTo: a.id, after: false, in: visible),
              "Mover para antes da primeira sessão visível")
    queue.apply(.reopen, to: closed)
    let moved = [c.id, personal.id, a.id, closed.id, offline.id, b.id]
    try check(queue.rows(all, sort: .manual).map(\.id) == moved,
              "Sessões filtradas, fechadas e temporariamente ausentes conservam as posições")
    try queue.save(file)
    let reloaded = try QueueState.load(file)
    try check(reloaded == queue && reloaded.rows(all.reversed(), sort: .manual).map(\.id) == moved,
              "Ordem manual sobrevive a reinício e varredura em outra ordem")

    let laterA = session("a", 100, status: .waiting), new = session("new", 200)
    let changed = [laterA, personal, b, closed, offline, c, new]
    queue.apply(.priority(.urgent), to: b)
    let updated = queue.rows(changed, sort: .manual)
    try check(updated.map(\.id) == moved + [new.id] && queue.rows(changed, sort: .priority).first?.id == b.id,
              "Atividade e prioridade não alteram posições manuais e novas sessões aparecem no fim")
    try check(queue.applyManualOrder(updated) && !queue.applyManualOrder(updated),
              "Só grava sessões novas uma vez")

    queue.apply(.setFavorite(true), to: b)
    queue.apply(.resolve, to: c)
    let sections = queue.rows(changed, showResolved: true, sort: .manual)
    let unchanged = queue
    try check(sections.first?.id == b.id && sections.last?.id == c.id &&
              !queue.moveSession(a.id, relativeTo: b.id, after: false, in: sections) &&
              !queue.moveSession(a.id, relativeTo: c.id, after: true, in: sections),
              "Favoritos e sessões fechadas mantêm suas seções")
    try check(!queue.moveSession(new.id, relativeTo: new.id, after: true, in: sections) &&
              !queue.moveSession("missing", relativeTo: a.id, after: true, in: sections) &&
              !queue.moveSession(a.id, relativeTo: "missing", after: true, in: sections) &&
              !queue.moveSession(a.id, relativeTo: personal.id, after: true, in: sections) && queue == unchanged,
              "Destino inválido, movimento para si e posição atual não modificam a fila")
    queue.apply(.setFavorite(true), to: a)
    let favorites = queue.rows(changed, sort: .manual)
    try check(queue.moveSession(a.id, relativeTo: b.id, after: true, in: favorites) &&
              queue.rows(changed, sort: .manual).prefix(2).map(\.id) == [b.id, a.id],
              "Mover para depois de outro favorito")
}
