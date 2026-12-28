// From the repository root, with the debug ShelfCore target built:
//   swiftc -parse-as-library -package-name sessionshelf -I .build/debug/Modules \
//     scripts/demo-scenes.swift Sources/SessionShelf/{Store,DesktopFocus,ShelfView,ShelfPanel,SessionLabels,MenuSessionsView}.swift \
//     .build/debug/ShelfCore.build/*.swift.o -lsqlite3 -o .build/debug/demo-scenes
//   .build/debug/demo-scenes .build/movie/assets
// scripts/render-demo-video.sh composites the shelf snapshots under <output>/{en,pt}/.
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
                    ? localized("A retry can charge the same order twice.",
                                "Uma nova tentativa pode cobrar o mesmo pedido duas vezes.")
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
            let counts = store.shelfCounts
            precondition(counts.reply + counts.unread == pending && counts.running == running, name)
            precondition(store.menuCounts == counts && store.activityFilter == nil, name)
            try snapshot(store, to: folder.appendingPathComponent(name + ".png"))
        }

        try save("working", ids, stages: [.waiting, .running, .running, .running],
                 selected: ids[0], pending: 1, running: 3)

        let ready = fixtures(language: language, now: now, reviewReady: true)
        try favoriteAlertSequence(store, ready: ready.map(\.session), in: folder)
        store.loadPreview(ready.map(\.session))
        let readyStages: [Stage] = [.waiting, .review, .running, .running]
        try save("ready", ids, stages: readyStages, selected: ids[0], pending: 2, running: 2)

        precondition(store.menuCounts.reply == 1 && store.menuCounts.unread == 1 && store.menuCounts.running == 2)
        try snapshot(store, to: folder.appendingPathComponent("statusList.png"), statusList: true)
        store.setExpanded(false)
        try save("compactMixed", ids, stages: readyStages, selected: ids[0], pending: 2, running: 2, expanded: false)
        store.setExpanded(true)

        let review = store.rows[1]
        store.select(review)
        try save("selected", ids, stages: readyStages, selected: ids[1], pending: 2, running: 2)
        store.apply(.setFavorite(true), to: review)
        let starred = [ids[1], ids[0], ids[2], ids[3]]
        let stages: [Stage] = [.review, .waiting, .running, .running]
        precondition(store.rows[0].isFavorite)
        try save("favorite", starred, stages: stages, selected: ids[1], pending: 2, running: 2)
        try snapshot(store, to: folder.appendingPathComponent("menu.png"), menu: .card)
        try snapshot(store, to: folder.appendingPathComponent("priority.png"), menu: .priority)

        let tag = language == .pt ? "Pagamentos" : "Payments"
        store.apply(.priority(.urgent), to: review)
        precondition(store.rows[0].priority == .urgent && store.rows[0].tags == ["PR", tag])
        try save("organized", starred, stages: stages, selected: ids[1], pending: 2, running: 2)
        store.open(review)
        store.setExpanded(false)
        try save("compact", starred, stages: stages, selected: ids[1], pending: 1, running: 2, expanded: false)
        store.setExpanded(true)
        try save("read", starred, stages: stages, selected: ids[1], pending: 1, running: 2)
        store.apply(.resolve, to: review)
        try save("closed", [ids[0], ids[2], ids[3]], stages: [.waiting, .running, .running],
                 selected: ids[0], pending: 1, running: 2)

        let original = review.session
        let followUp = Session(provider: original.provider, externalID: original.externalID,
            title: original.title, directory: original.directory,
            message: language == .pt ? "O teste passou. Cada pedido é cobrado uma vez."
                                     : "The test passed. Each order is charged once.",
            status: .review, updatedAt: now, revision: "second-reply", terminal: original.terminal)
        let projects = [("Search", "Busca"), ("Billing", "Faturas"), ("Export", "Exportar"), ("Docs", "Docs"),
                        ("Calendar", "Agenda"), ("Sync", "Sincronizar"), ("Profile", "Perfil"), ("Reports", "Relatórios")]
        let extraStatuses: [SessionStatus] = [.review, .waiting, .running, .idle, .running, .failed, .review, .running]
        let extra = projects.enumerated().map { i, name in
            Session(provider: i.isMultiple(of: 2) ? .codex : .claude,
                    externalID: String(format: "00000000-0000-4000-8000-%012d", 10 + i),
                    title: language == .pt ? name.1 : name.0, directory: "/Work/demo",
                    message: "", status: extraStatuses[i], updatedAt: now.addingTimeInterval(-60 * Double(6 + i)),
                    revision: "sample", terminal: TerminalInfo(pid: nil))
        }
        store.loadPreview([followUp, ready[0].session, ready[2].session, ready[3].session] + extra)
        store.select(store.rows[0])
        precondition(store.page == 0 && store.pages == 3 && store.cards.count == 4 && store.selection?.id == followUp.id)
        try snapshot(store, to: folder.appendingPathComponent("backlog.png"))
        store.updateVisibleSize(NSSize(width: 1440, height: 900))
        store.pageSize = 12
        precondition(store.cards.count == 12 && store.pages == 1 && store.rows[0].session == followUp)
        precondition(store.rows[0].isFavorite && store.rows[0].priority == .urgent && store.rows[0].tags == ["PR", tag])
        precondition(store.expandedSize == NSSize(width: 1440, height: 278))
        try snapshot(store, to: folder.appendingPathComponent("wide.png"))
    }

    // Use the app's real alert callback, so a changed rule cannot silently produce
    // a demonstration of an alert the app would never display.
    private static func favoriteAlertSequence(_ store: Store, ready: [Session], in folder: URL) throws {
        store.presentationMode = .menuBarOnly
        var alerts = [String]()
        store.notifyAttention = { alerts.append($0.id) }
        let review = store.menuRows[1]
        precondition(review.id == ready[1].id && !review.isFavorite && review.activity == .running)
        try snapshot(store, to: folder.appendingPathComponent("menuWorking.png"), statusList: true)
        try snapshot(store, to: folder.appendingPathComponent("menuStar.png"), menu: .favorite, statusList: true)
        store.apply(.setFavorite(true), to: review)
        precondition(store.menuRows.first?.id == review.id && store.menuRows[0].isFavorite && alerts.isEmpty)
        try snapshot(store, to: folder.appendingPathComponent("menuStarred.png"), statusList: true)
        store.loadPreview(ready)
        precondition(alerts == [review.id] && store.menuRows[0].activity == .unread)
        try snapshot(store, to: folder.appendingPathComponent("favoriteAlert.png"),
                     statusList: true, attentionID: alerts[0])
        precondition(store.menuRows[0].isFavorite && store.menuCounts.unread == 1)
        try snapshot(store, to: folder.appendingPathComponent("menuUnread.png"), statusList: true)
        store.notifyAttention = { _ in }
        store.presentationMode = .floating
        store.apply(.setFavorite(false), to: store.menuRows[0])
    }

    private enum MenuState { case card, priority, favorite }

    // Read the actual right-click menu from the shelf. Drawing its rows offscreen avoids
    // opening a menu on the user's desktop or requiring Screen Recording permission.
    private static func contextMenu(in host: NSView, window: NSWindow, y: CGFloat = 90) throws -> NSMenu {
        let point = NSPoint(x: 140, y: host.bounds.height - y)
        guard let event = NSEvent.mouseEvent(with: .rightMouseDown, location: point, modifierFlags: [],
            timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
        else { throw CocoaError(.coderInvalidValue) }
        var view = host.hitTest(host.convert(point, from: nil))
        while let current = view {
            if let menu = current.menu(for: event), !menu.items.isEmpty { return menu }
            view = current.superview
        }
        throw CocoaError(.coderValueNotFound)
    }

    private static func addMenu(_ menu: NSMenu, to container: NSView, origin: CGPoint,
                                width: CGFloat, highlighted: String? = nil) {
        let panel = VStack(alignment: .leading, spacing: 0) {
            ForEach(menu.items.indices, id: \.self) { i in
                let item = menu.items[i]
                if item.isSeparatorItem {
                    Divider().padding(.horizontal, 6).frame(height: 7)
                } else {
                    HStack(spacing: 7) {
                        if let image = item.image {
                            Image(nsImage: image).resizable().scaledToFit().frame(width: 15, height: 15)
                        } else { Color.clear.frame(width: 15, height: 1) }
                        Text(verbatim: item.title)
                        Spacer(minLength: 4)
                        if item.submenu != nil {
                            Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                        }
                    }
                    .padding(.horizontal, 6).frame(height: 21)
                    .background(item.title == highlighted ? Color.accentColor : .clear,
                                in: RoundedRectangle(cornerRadius: 5))
                }
            }
        }
        .font(Font(NSFont.menuFont(ofSize: 13))).foregroundStyle(.white)
        .padding(5).frame(width: width)
        .background(Color(nsColor: .init(white: 0.17, alpha: 1)), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.white.opacity(0.22)))
        .environment(\.colorScheme, .dark)
        let view = NSHostingView(rootView: panel)
        let height = view.fittingSize.height
        view.frame = NSRect(x: origin.x, y: container.bounds.height - origin.y - height, width: width, height: height)
        container.addSubview(view)
        view.layoutSubtreeIfNeeded()
    }

    private static func snapshot(_ store: Store, to file: URL, menu: MenuState? = nil,
                                 statusList: Bool = false, attentionID: String? = nil) throws {
        let size: NSSize
        let host: NSView
        if statusList {
            size = MenuSessionsView.size(for: store, attentionID: attentionID)
            let list = MenuSessionsView(store: store, attentionID: attentionID,
                                        openSession: { _ in }, showOptions: {}, showAll: {})
            host = NSHostingView(rootView: list.background(Color(nsColor: .windowBackgroundColor)))
        } else {
            size = store.expanded ? store.expandedSize : ShelfView.compactSize(for: store)
            host = NSHostingView(rootView: ShelfView(store: store))
        }
        let frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        if statusList { window.appearance = NSAppearance(named: .darkAqua) }
        window.backgroundColor = .clear
        window.isOpaque = false
        let container = NSView(frame: frame)
        window.contentView = container
        container.addSubview(host)
        host.frame = frame
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        if menu == .favorite {
            let context = try contextMenu(in: host, window: window, y: 118)
            let favorite = L("Adicionar aos favoritos")
            guard context.item(withTitle: favorite) != nil else { throw CocoaError(.coderValueNotFound) }
            addMenu(context, to: container, origin: CGPoint(x: 120, y: 130), width: 210, highlighted: favorite)
        } else if let menu {
            let context = try contextMenu(in: host, window: window)
            let priority = L("Prioridade")
            guard let submenu = context.item(withTitle: priority)?.submenu,
                  context.item(withTitle: L("Editar etiquetas…")) != nil,
                  context.item(withTitle: L("Remover dos favoritos")) != nil,
                  submenu.items.map(\.title) == Priority.allCases.map(\.label)
            else { throw CocoaError(.coderValueNotFound) }
            let origin = CGPoint(x: 141, y: 60)
            addMenu(context, to: container, origin: origin, width: 230,
                    highlighted: menu == .priority ? priority : nil)
            if menu == .priority {
                addMenu(submenu, to: container, origin: CGPoint(x: 370, y: 130), width: 135,
                        highlighted: L("Urgente"))
            }
        }
        // Capture one turn of the running indicator used on session cards.
        let start = Date()
        let folder = file.deletingPathExtension()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for index in 0..<16 {
            RunLoop.main.run(until: start.addingTimeInterval(Double(index) * 1.15 / 16))
            host.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            try autoreleasepool {
                guard let bitmap = container.bitmapImageRepForCachingDisplay(in: frame) else { throw CocoaError(.fileWriteUnknown) }
                container.cacheDisplay(in: frame, to: bitmap)
                guard let png = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
                try png.write(to: folder.appendingPathComponent("\(index).png"), options: .atomic)
            }
        }
    }
}
