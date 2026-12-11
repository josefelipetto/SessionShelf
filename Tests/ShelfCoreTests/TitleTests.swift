import Foundation
import ShelfCore

func testTitles() throws {
    let id = "ba67f91c-60bd-495c-a1d5-605f77b04d42"
    func sample(_ provider: Provider = .codex, _ key: String = "", _ cli: Bool = true) -> Session {
        Session(provider: provider, externalID: key.isEmpty ? id : key, title: "PRIVATE_TITLE",
                directory: "PRIVATE_DIR", message: "PRIVATE_TEXT", status: .running,
                updatedAt: Date(), revision: "r", terminal: cli ? .init(pid: nil) : nil)
    }
    let ps = """
    10 1 ?? iTerm2
    11 10 ttys001 -zsh
    12 11 ttys001 codex
    13 11 ttys002 codex
    14 11 ?? codex
    15 11 ttys003 claude
    16 11 ttys004" codex
    17 1 ?? Terminal
    18 17 ttys005 codex
    19 11 ttys006 codex-helper
    """
    func script(_ s: Session, _ processes: String = ps) -> String? {
        CodexTitleLocator.script(for: s, processes: processes)
    }
    try check(script(sample(.claude)) == nil && script(sample(.codex, "", false)) == nil, "Só Codex CLI")
    try check(script(sample(.codex, "bad\"id")) == nil, "IDs inseguros no título")
    try check(script(sample(), "10 1 ?? iTerm2\n11 10 ?? codex") == nil, "Daemon sem TTY")
    try check(script(sample(), "10 1 ?? Terminal\n11 10 ttys001 codex") == nil, "Somente iTerm2")
    guard let source = script(sample()) else { try check(false, "Sem script para iTerm2"); return }
    try check(source.contains("{\"/dev/ttys001\", \"/dev/ttys002\"}"), "Somente TTYs elegíveis")
    let truncated = String(id.prefix(29)) + "..."
    let matcher = CodexTitleLocator.titleMatcher(for: UUID(uuidString: id)!)
    for (title, expected) in [(id, true), ("codex | " + truncated, true),
                              ("codex | " + truncated + " ⠹ Working", true),
                              ("● ⠸ " + id + " | Working", true), ("wrong-" + id, false),
                              (id + "0", false), ("note " + id + " inside project", false),
                              ("see " + id, false), (id + " is mentioned in a PR", false),
                              ("other | issue-" + truncated, false)] {
        let code = matcher + "\nreturn matchesThreadTitle(\"\(title)\")"
        var error: NSDictionary?
        let result = NSAppleScript(source: code)?.executeAndReturnError(&error)
        try check(error == nil && result?.booleanValue == expected, "Limites do identificador no título do Codex")
    }
    try check(source.contains("if matchedPane is not missing value then return false"), "Recusar ambiguidade")
    try check(!["PRIVATE_", "contents of", "write text", "do shell script"].contains(where: source.contains), "Sem mensagens ou comandos")
    if FileManager.default.fileExists(atPath: "/Applications/iTerm.app") {
        var error: NSDictionary?
        let compiled = NSAppleScript(source: source)?.compileAndReturnError(&error)
        try check(compiled == true, "Compilação do AppleScript do iTerm2: \(String(describing: error))")
    }
}
