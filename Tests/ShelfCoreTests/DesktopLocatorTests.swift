import Foundation
import ShelfCore

func testDesktopLocator() throws {
    typealias Window = DesktopLocator.Window
    let id = "00000000-0000-4000-a000-000000000001"
    let other = "00000000-0000-4000-a000-000000000002"
    let title = "Review PR #482"

    func session(_ provider: Provider, _ externalID: String, _ name: String,
                 terminal: TerminalInfo? = nil) -> Session {
        Session(provider: provider, externalID: externalID, title: name, directory: "/Work/checkout",
                message: "", status: .review, updatedAt: Date(timeIntervalSince1970: 50),
                revision: "review", terminal: terminal)
    }

    func expect(_ target: Session, _ windows: [Window], _ match: DesktopLocator.Match,
                _ reason: String, others: [Session] = []) throws {
        let locator = DesktopLocator(session: target, known: [target] + others)
        try check(locator?.match(windows) == match, reason)
    }

    let codex = session(.codex, id, title)
    let claude = session(.claude, "local_" + id, title)
    let exact = Window(title: title)
    try expect(codex, [], .missing, "Nenhuma janela disponível")
    try expect(claude, [Window(title: "Review PR #4820"), exact], .window(1),
               "Claude • usar o título completo, sem aceitar um prefixo")
    try expect(claude, [Window(title: title + " — Claude")], .window(0),
               "Claude • título com sufixo do aplicativo")
    try expect(codex, [Window(title: "  Review   PR\t#482 - Codex  ")], .window(0),
               "Codex • normalizar espaços e o sufixo do aplicativo")

    let thread = Window(title: "Codex", document: "codex://threads/" + id)
    let continuation = Window(title: "Claude", document: "claude://code/continue?session=local_" + id)
    try expect(codex, [exact, thread], .window(1), "Codex • ID do documento prevalece sobre o título")
    try expect(claude, [exact, continuation], .window(1), "Claude • ID da sessão prevalece sobre o título")
    try expect(claude, [Window(title: title, document: "claude://code/continue?session=local_" + other)],
               .missing, "Claude • título igual com ID de outra conversa")
    try expect(codex, [Window(title: title, document: "codex://threads/" + other)], .missing,
               "Codex • título igual com ID de outra conversa")
    try expect(codex, [Window(title: title, document: "about:blank", url: "codex://threads/" + other)],
               .missing, "Um documento genérico não esconde a URL de outra sessão")
    try expect(claude, [Window(title: "Claude", document: "", url: claude.deepLink?.absoluteString)],
               .window(0), "Um documento vazio não esconde a URL do Claude")
    try expect(codex, [Window(title: title, document: codex.deepLink?.absoluteString, identifier: other)],
               .missing, "IDs conflitantes na mesma janela")
    for target in [claude, codex] {
        try expect(target, [Window(title: "", identifier: target.externalID)], .window(0),
                   "O identificador exato dispensa o título da janela")
        try expect(target, [exact, exact], .ambiguous, "Duas janelas com o mesmo título")
    }

    try expect(claude, [Window(title: title, identifier: other)], .window(0),
               "Claude • o UUID da janela é distinto do identificador local da sessão")
    let lookup = DesktopLocator(session: claude, known: [claude])!
    let options = "More options for " + title
    func sidebar(_ name: String, _ menu: String? = nil, url: String? = nil, id: String? = nil) -> Window? {
        lookup.sidebarItem(label: name, options: menu, url: url, identifier: id)
    }
    let named = sidebar(title)!
    let active = sidebar(title + " Running", options)!
    let linked = sidebar("Renamed", url: claude.deepLink?.absoluteString)!
    try check(lookup.match([active]) == .window(0), "Claude • status na barra lateral")
    try check(lookup.match([named, active]) == .ambiguous, "Claude • duas linhas com o mesmo título")
    try check(lookup.match([named, linked]) == .window(1), "Claude • ID da sessão distingue o título")
    try check(sidebar(title + " checkout · Merged", "Mais opções para " + title) != nil,
              "Claude • sessão fixada com projeto e status")
    try check(sidebar(title + "0", options) == nil && sidebar(title + " Running") == nil,
              "Claude • não aceitar prefixo ou adivinhar sufixo")
    try check(sidebar(title, id: "local_" + other) == nil &&
              sidebar(title, url: "claude://code/continue?session=local_" + other) == nil,
              "Claude • recusar ID conflitante na lateral")
    try check(sidebar(title, url: "https://example.org") == nil &&
              sidebar(title, url: "claude://code/continue?session=local_" + id + "&session=local_" + other) == nil,
              "Claude • recusar destino externo ou ambíguo")
    let sameName = session(.claude, "local_" + other, title)
    let ambiguous = DesktopLocator(session: claude, known: [claude, sameName])!
    try check(ambiguous.sidebarItem(label: title, options: options, url: nil, identifier: nil) == nil,
              "Claude • não abrir outra sessão conhecida de mesmo título")

    let duplicate = session(.codex, other, title)
    try expect(codex, [exact], .ambiguous, "Duas sessões conhecidas com o mesmo título", others: [duplicate])
    try expect(codex, [thread], .window(0), "O ID distingue sessões homônimas", others: [duplicate])
    for name in ["Codex", "checkout", String(repeating: "A", count: 160)] {
        let target = session(.codex, id, name)
        try expect(target, [Window(title: target.title)], .missing,
                   "Ignorar título genérico, nome da pasta ou título truncado")
    }
    for invalid in [session(.codex, "invalid", title), session(.claude, "local_bad?x", title),
                    session(.codex, id, title, terminal: TerminalInfo(pid: nil)),
                    session(.claude, id, title, terminal: TerminalInfo(pid: 42))] {
        try check(DesktopLocator(session: invalid, known: [invalid]) == nil,
                  "Preservar o caminho do terminal e rejeitar links inválidos")
    }
}
