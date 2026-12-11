// From the repository root, with the debug ShelfCore target built:
//   swiftc -parse-as-library -package-name sessionshelf -I .build/debug/Modules \
//     scripts/demo-scenes.swift Sources/SessionShelf/{Store,ShelfView,ShelfPanel,SessionLabels}.swift \
//     .build/debug/ShelfCore.build/*.swift.o -lsqlite3 -o .build/debug/demo-scenes
//   .build/debug/demo-scenes .build/movie/assets
// scripts/render-demo-video.sh consumes <output>/{en,pt}/{working,ready,selected,compact,resolved}.png.
// Requires a macOS graphical session. No windows are shown and no real sessions are read.
import AppKit
import SwiftUI
import ShelfCore

@main
@MainActor
struct DemoScenes {
    static func main() throws {
        guard CommandLine.arguments.count == 2 else {
            FileHandle.standardError.write(Data("Usage: demo-scenes <output-folder>\n".utf8))
            exit(2)
        }
        NSApplication.shared.setActivationPolicy(.accessory)
        let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let now = Date()
        for language in [AppLanguage.en, .pt] {
            let folder = output.appendingPathComponent(language.rawValue, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try render(language: language, now: now, in: folder)
        }
    }

    private struct Fixture {
        let session: Session
        let priority: Priority
        let tags: [String]
    }

    private static func fixtures(language: AppLanguage, now: Date, reviewReady: Bool) -> [Fixture] {
        func localized(_ english: String, _ portuguese: String) -> String {
            language == .pt ? portuguese : english
        }
        func make(_ index: Int, _ provider: Provider, terminal: Bool, title: String, directory: String,
                  status: SessionStatus, message: String, minutes: Int, priority: Priority, tags: [String]) -> Fixture {
            let uuid = "00000000-0000-4000-8000-00000000000" + String(index)
            let id = provider == .claude && !terminal ? "local_" + uuid : uuid
            let session = Session(provider: provider, externalID: id, title: title, directory: directory,
                message: message, status: status, updatedAt: now.addingTimeInterval(-60 * Double(minutes) - 5),
                revision: id + "-" + status.rawValue, terminal: terminal ? TerminalInfo(pid: nil) : nil)
            return Fixture(session: session, priority: priority, tags: tags)
        }
        return [
            make(1, .claude, terminal: false, title: localized("Add passkeys", "Adicionar chaves de acesso"),
                 directory: "/Work/accounts", status: .waiting,
                 message: localized("Should we keep email sign-in as a fallback?",
                                    "Devemos manter o login por e-mail como alternativa?"),
                 minutes: 2, priority: .urgent, tags: ["Auth", "Web"]),
            make(2, .codex, terminal: true, title: "PR #482 · Checkout", directory: "/Work/checkout",
                 status: reviewReady ? .review : .running,
                 message: reviewReady
                    ? localized("A retry can charge the same order twice. Add an idempotency key.",
                                "Uma nova tentativa pode cobrar o mesmo pedido duas vezes. Adicione uma chave de idempotência.")
                    : localized("Checking what happens when a payment request is retried.",
                                "Verificando o que acontece quando o pagamento é solicitado de novo."),
                 minutes: reviewReady ? 0 : 3, priority: .high, tags: ["PR", localized("Payments", "Pagamentos")]),
            make(3, .claude, terminal: true, title: localized("Test mobile login", "Testar login no celular"),
                 directory: "/Work/mobile", status: .running,
                 message: localized("Running sign-in tests on mobile browsers.",
                                    "Executando testes de login em navegadores de celular."),
                 minutes: 4, priority: .normal, tags: ["QA"]),
            make(4, .codex, terminal: false, title: localized("Index my notes", "Indexar minhas notas"),
                 directory: "/Personal/notes", status: .running,
                 message: localized("Updating the search index for renamed notes.",
                                    "Atualizando o índice de busca das notas renomeadas."),
                 minutes: 5, priority: .low, tags: [localized("Search", "Busca")])
        ]
    }

    private static func render(language: AppLanguage, now: Date, in folder: URL) throws {
        let store = Store(demo: true)
        store.language = language
        let working = fixtures(language: language, now: now, reviewReady: false)
        let ids = working.map(\.session.id)
        store.loadPreview(working.map(\.session))
        for fixture in working {
            let row = store.rows.first { $0.id == fixture.session.id }!
            store.apply(.priority(fixture.priority), to: row)
            store.apply(.tags(fixture.tags), to: row)
        }
        store.select(store.rows[0])

        func save(_ name: String, _ visible: [String], stages: [Stage], selected: String,
                  pending: Int, running: Int, expanded: Bool = true) throws {
            precondition(store.localeID == language.rawValue && !store.privacy)
            precondition(store.cards.map(\.id) == visible && store.cards.map(\.stage) == stages, name)
            precondition(store.selection?.id == selected && store.expanded == expanded, name)
            precondition(store.pending == pending && store.globalPending.count == pending, name)
            precondition(store.processingCount == running && !store.processingOnly, name)
            try snapshot(store, to: folder.appendingPathComponent(name + ".png"))
        }

        try save("working", ids, stages: [.waiting, .running, .running, .running],
                 selected: ids[0], pending: 1, running: 3)

        let ready = fixtures(language: language, now: now, reviewReady: true)
        store.loadPreview(ready.map(\.session))
        let readyStages: [Stage] = [.waiting, .review, .running, .running]
        try save("ready", ids, stages: readyStages, selected: ids[0], pending: 2, running: 2)

        let review = store.rows[1]
        // In a demo store, open selects the row without launching an outside app.
        store.open(review)
        try save("selected", ids, stages: readyStages, selected: ids[1], pending: 2, running: 2)
        store.setExpanded(false)
        try save("compact", ids, stages: readyStages, selected: ids[0], pending: 2, running: 2, expanded: false)

        store.setExpanded(true)
        store.select(review)
        store.apply(.resolve, to: review)
        try save("resolved", [ids[0], ids[2], ids[3]], stages: [.waiting, .running, .running],
                 selected: ids[0], pending: 1, running: 2)
    }

    private static func snapshot(_ store: Store, to file: URL) throws {
        let frame = CGRect(origin: .zero, size: store.expanded ? store.expandedSize : ShelfView.small)
        let host = NSHostingView(rootView: ShelfView(store: store))
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.backgroundColor = .clear
        window.isOpaque = false
        window.contentView = host
        host.frame = frame
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: frame) else { throw CocoaError(.fileWriteUnknown) }
        host.cacheDisplay(in: frame, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try png.write(to: file, options: .atomic)
    }
}
