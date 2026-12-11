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
    q.apply(.take, to: original)
    try check(q.retaining(.codex) == [uuid] && q.retaining(.claude).isEmpty, "Retenção independente")
    try check(q.stage(original) == .mine && q.stage(updated) == .mine, "Retenção entre turnos")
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
    try q.save(file)
    let bytes = try String(contentsOf: file, encoding: .utf8)
    try check(!["first", "Private", "Secret", "/Projects"].contains(where: bytes.contains), "Nenhum texto salvo")
    let copy = try QueueState.load(file)
    try check(copy == q, "Persistência")
    q.apply(.reopen, to: original)
    try check(q.stage(original) == .review, "Reabertura")
    let claude = sample(.waiting, "a", .claude, id: "local_" + uuid)
    try check(q.rows([original, claude]).first?.id == claude.id, "Prioridade de pergunta")
    try check(Stage.running.label == L("Processando") && !Stage.running.pending, "Em execução não é pendência")
    let oldJSON = #"{"records":{"codex:old":{"mine":true,"group":"Trabalho","resolution":"previous"}}}"#
    let legacy = try JSONDecoder().decode(QueueState.self, from: Data(oldJSON.utf8))
    let old = sample(id: "old")
    let oldRow = legacy.rows([old]).first
    try check(oldRow?.mine == true && oldRow?.group == .work && oldRow?.priority == .normal &&
              oldRow?.tags.isEmpty == true && legacy.records[old.id]?.resolution == "previous", "Migrar fila anterior")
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
