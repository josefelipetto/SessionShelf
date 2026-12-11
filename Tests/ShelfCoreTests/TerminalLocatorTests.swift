import Foundation
import ShelfCore

func testTerminalLocator() throws {
    let id = "00000000-0000-4000-a000-000000000001"
    let other = "00000000-0000-4000-a000-000000000002"
    func session(_ provider: Provider = .codex, pid: Int32? = nil) -> Session {
        Session(provider: provider, externalID: id, title: "", directory: "/Work/example", message: "",
                status: .running, updatedAt: Date(), revision: "", terminal: .init(pid: pid))
    }
    // Darwin's ps pads columns. The reparented iTermServer below has no GUI ancestor.
    let processes = """
       10     1 ??            /Applications/iTerm Preview.app/Contents/MacOS/iTermServer-3.7.9
       11    10 ttys003       /usr/bin/login
       12    11 ttys003       -zsh
       13    12 ttys003       /opt/bin/codex-aarch64-apple-darwin
       14    13 ttys003       codex
       15    12 ttys003       /Users/example/.local/share/claude/versions/2.1.332
       16    12 ttys003       /opt/bin/node
       21    10 ttys004       /opt/bin/codex
       22    10 ??            /opt/bin/codex
       23    10 ttys123"      /opt/bin/codex
       24    10 ttys003       /opt/bin/codex-helper
       30     1 ??            Terminal
       31    30 /dev/ttys005  /opt/bin/codex-x86_64-apple-darwin
       35    36 ttys006       /opt/bin/codex
       36    35 ttys006       /bin/zsh
    """
    let lock = "n/Users/example/.codex/thread-writer-locks/\(id).lock"
    let rollout = "n/Users/example/.codex/sessions/2026/12/11/rollout-2026-12-11-\(id).jsonl"
    let transcript = "n/Users/example/.claude/projects/-Work-example/\(id).jsonl"
    func find(_ files: String, _ provider: Provider = .codex, pid: Int32? = nil) -> TerminalTarget? {
        TerminalLocator.locate(session(provider, pid: pid), processes: processes, files: files)
    }

    let first = find("p13\n\(lock)")
    try check(first?.host == .iTerm && first?.tty == "/dev/ttys003",
              "iTerm2 restaurado • ps alinhado, binário nativo do Codex e lock da sessão")
    try check(find("p13\n\(rollout)\np14\n\(lock)") == first,
              "iTerm2 • dois processos no mesmo painel ainda identificam uma aba única")
    try check(find("p13\n\(rollout)\np21\n\(lock)") == nil,
              "iTerm2 • a mesma conversa aparece em duas abas distintas")
    try check(find("p13\n\(rollout)\nn/Users/example/.codex/thread-writer-locks/\(other).lock") == nil,
              "iTerm2 • descartar dono de múltiplas conversas")
    try check(find("p31\n\(lock)")?.host == .apple && find("p31\n\(lock)")?.tty == "/dev/ttys005",
              "Terminal • caminho de dispositivo canônico e binário Intel")
    try check(find("p22\n\(lock)") == nil && find("p23\n\(lock)") == nil && find("p35\n\(lock)") == nil,
              "iTerm2 • rejeitar TTY ausente, malformado e árvore inválida")
    try check(find("p24\n\(lock)") == nil && find("p13\nn/tmp/thread-writer-locks/\(id).lock") == nil,
              "iTerm2 • nomes parecidos e locks de outro programa")
    try check(find("", .claude, pid: 15)?.tty == "/dev/ttys003" &&
              find("", .claude, pid: 16)?.tty == "/dev/ttys003",
              "Claude CLI • binário por versão e processo registrado do Node")
    try check(find("p15\n\(transcript)", .claude)?.tty == "/dev/ttys003" &&
              find("p15\nn/tmp/\(id).jsonl", .claude) == nil,
              "Claude CLI • associar transcrição aberta na pasta de projetos")
    let original = "   100     1 ??       iTerm2\n   101   100 ttys001  codex"
    try check(TerminalLocator.locate(session(), processes: original, files: "p101\n\(rollout)")?.tty == "/dev/ttys001",
              "iTerm2 • nomes de comandos após os espaços de alinhamento de ps -Aco")
}
