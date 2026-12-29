import AppKit
import ServiceManagement
import ShelfCore
import SwiftUI

@MainActor
func diagnose() -> Int32 {
    let selected = AppLanguage(rawValue: UserDefaults.standard.string(forKey: "language") ?? "") ?? .system
    Localization.language = selected
    print("Idioma · \(selected.rawValue) → \(selected.resolved().rawValue) · \(Stage.running.label)")
    if Bundle.main.bundleURL.pathExtension == "app" {
        switch SMAppService.mainApp.status {
        case .enabled: print("Login · enabled")
        case .requiresApproval: print("Login · requiresApproval")
        case .notRegistered: print("Login · notRegistered")
        case .notFound: print("Login · notFound")
        @unknown default: print("Login · unknown")
        }
    }
    let scanner = Scanner()
    var issues = 0
    for _ in 0..<2 {
        let start = Date()
        let scan = scanner.read(hours: 24, queue: QueueState())
        for provider in Provider.allCases {
            let sessions = scan.sessions.filter { $0.provider == provider }
            let desktop = sessions.filter { $0.terminal == nil }
            let links = desktop.compactMap(\.deepLink)
            let registered = links.filter { link in
                NSWorkspace.shared.urlsForApplications(toOpen: link).contains {
                    Bundle(url: $0)?.bundleIdentifier == provider.bundleID
                }
            }.count
            let count = sessions.filter { !$0.message.isEmpty }.count
            let states = Dictionary(grouping: sessions, by: { $0.status.rawValue }).mapValues(\.count)
            print("\(provider.name) · GUI \(desktop.count) · links registrados \(registered) · CLI \(sessions.count - desktop.count) · prévias \(count) · \(states)")
            if desktop.count != registered || scan.errors.contains(provider) { issues += 1 }
        }
        print("Leitura em \(Int(Date().timeIntervalSince(start) * 1000)) ms")
    }
    return issues == 0 ? 0 : 1
}

@MainActor
func renderDemo(to folder: URL) throws {
    // Exercise error reporting without sending events to anyone's terminal.
    precondition(TerminalFocusResult.run("return true") == .opened)
    precondition(TerminalFocusResult.run("return false") == .noMatch)
    precondition(TerminalFocusResult.run(nil) == .noMatch)
    precondition(TerminalFocusResult.run("error number -1743") == .automationDenied)
    precondition(TerminalFocusResult.run("error number -1712") == .failed)
    try checkPanelDrag()
    try checkPageSizePreference()
    try checkManualSorting()
    checkMenuBarPlacement()
    try checkMenuPresentation()
    checkWaitingAlerts()
    try checkFavoriteAlerts()
    try checkActivityCounters()
    try checkDesktopFocus()
    checkFolderFilters()
    let store = Store(demo: true)
    func render<Content: View>(_ name: String, size: NSSize, view: Content,
                               appearance: NSAppearance.Name? = nil) throws {
        let host = NSHostingView(rootView: view)
        let frame = NSRect(origin: .zero, size: size)
        let win = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        if let appearance { win.appearance = NSAppearance(named: appearance) }
        win.backgroundColor = .clear
        win.isOpaque = false
        win.contentView = host
        host.frame = frame
        host.layoutSubtreeIfNeeded()
        win.displayIfNeeded()
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: frame) else { throw CocoaError(.fileWriteUnknown) }
        host.cacheDisplay(in: frame, to: bitmap)
        guard let data = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: folder.appendingPathComponent(name + ".png"))
    }
    func snapshot(_ name: String) throws {
        try render(name, size: store.expanded ? store.expandedSize : ShelfView.compactSize(for: store), view: ShelfView(store: store))
    }
    func menuSnapshot(_ name: String) throws {
        let menu = MenuSessionsView(store: store, openSession: { _ in }, showOptions: {}, showAll: {})
        try render(name, size: MenuSessionsView.size(for: store, attentionID: nil),
                   view: menu.background(Color(nsColor: .windowBackgroundColor)), appearance: .darkAqua)
    }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let first = store.rows[0]
    store.apply(.setFavorite(true), to: first)
    try snapshot("expanded")
    try menuSnapshot("menu-bar-pt")
    store.setExpanded(false)
    try snapshot("compact")
    store.apply(.setFavorite(false), to: first)
    store.setExpanded(true)
    precondition(store.shelfCounts.running == 1 && store.rows[0].priority == .urgent)
    let tagged = store.rows[1]
    store.select(tagged)
    for language in [AppLanguage.en, .es, .pt] {
        store.language = language
        precondition(store.localeID == language.rawValue && store.selection?.tags == ["PR", "API"])
        precondition(Stage.running.label == [.en: "Running", .es: "En curso", .pt: "Processando"][language])
        try snapshot("labels-" + language.rawValue)
    }
    store.toggleActivityFilter(.running)
    precondition(store.rows.count == 1 && store.rows[0].stage == .running)
    try snapshot("processing")
    store.setExpanded(false)
    precondition(store.activityFilter == nil && store.shelfCounts.reply == 1 && store.shelfCounts.unread == 1)
    store.setExpanded(true)
    store.setSort(.tag)
    precondition(store.rows.first?.id == tagged.id)
    store.setSort(.priority)
    precondition(store.rows.first?.priority == .urgent)
    store.area = .work
    store.privacy = true
    try snapshot("private")
    precondition(store.rows.count == 2 && store.shelfCounts.reply == 1 && store.shelfCounts.unread == 1)
    store.privacy = false
    let row = store.rows[1]
    store.open(row)
    precondition(store.shelfCounts.reply == 1 && store.shelfCounts.unread == 0)
    store.apply(.setFavorite(true), to: row)
    precondition(store.rows.first?.id == row.id && store.rows.first?.isFavorite == true)
    precondition(store.rows.first?.stage == row.stage && store.shelfCounts.reply == 1 && store.shelfCounts.unread == 0)
    store.apply(.resolve, to: row)
    precondition(store.shelfCounts.reply == 1 && store.shelfCounts.unread == 0 && !store.rows.contains { $0.id == row.id })
    store.showResolved = true
    precondition(store.rows.contains { $0.stage == .resolved })
    store.apply(.reopen, to: row)
    precondition(store.shelfCounts.reply == 1 && store.shelfCounts.unread == 0 && store.rows.first?.isFavorite == true)
    store.area = .personal
    precondition(store.shelfCounts.reply == 0 && store.shelfCounts.unread == 0 && store.menuCounts.reply == 1 && store.menuCounts.unread == 0)
    let busy = (0..<16).map { n in
        Session(provider: n % 2 == 0 ? .codex : .claude, externalID: UUID().uuidString,
                title: "Conferir a revisão de uma mudança de integração em uma PR muito longa",
                directory: "/tmp/Example", message: "Texto de demonstração para conferir o painel com várias sessões abertas.",
                status: .review, updatedAt: Date().addingTimeInterval(-Double(n) * 4000), revision: "example")
    }
    store.loadPreview(busy)
    precondition(store.pages == 4 && store.shelfCounts.unread == 16)
    store.changePage(1)
    precondition(store.cards.first?.session == busy[4])
    try snapshot("many")
    store.setExpanded(false)
    try snapshot("many-compact")
    let active = Demo.sessions[2]
    store.loadPreview(busy + [active])
    precondition(store.shelfCounts.running == 1 && store.shelfCounts.unread == 16 && store.pages == 5)
    try snapshot("processing-compact")
    store.setExpanded(true)
    store.apply(.priority(.urgent), to: store.rows.last!)
    store.apply(.tags(["Uma etiqueta de teste muito longa", "um", "dois"]), to: store.rows.first!)
    precondition(store.rows.first?.session == active)
    for language in [AppLanguage.en, .es, .pt] {
        store.language = language
        try snapshot("busy-" + language.rawValue)
    }

    // Resize with a selection on the last page, then visit both ends of a large page.
    let titles = ["Checkout", "Search", "Login", "Billing", "Docs", "Calendar", "Settings",
                  "Profile", "Sync", "Export", "Reader", "Reports", "History"]
    let statuses: [SessionStatus] = [.waiting, .running, .review, .failed, .idle, .running]
    let now = Date()
    let examplesForPaging = titles.enumerated().map { index, title in
        Session(provider: index.isMultiple(of: 2) ? .codex : .claude, externalID: UUID().uuidString,
                title: title, directory: "/Work/Examples", message: "PR #\(100 + index)",
                status: statuses[index % statuses.count], updatedAt: now.addingTimeInterval(-Double(index * 60)),
                revision: "r1")
    }
    store.setSort(.recent)
    store.loadPreview(examplesForPaging)
    store.apply(.setFavorite(true), to: store.rows[0])
    store.select(store.rows.last!)
    precondition(store.page == 3)
    for (count, width) in [(10, 1280), (12, 1440)] {
        store.pageSize = count
        store.updateVisibleSize(NSSize(width: width, height: 900))
        precondition(store.page == 1 && store.pages == 2 && store.cards.count == titles.count - count)
        precondition(store.selection?.id == examplesForPaging.last?.id)
        store.changePage(-1)
        precondition(store.cards.map(\.id) == examplesForPaging.prefix(count).map(\.id))
        precondition(store.expandedSize.width <= CGFloat(width))
        for language in [AppLanguage.en, .pt] {
            store.language = language
            try snapshot("page-\(count)-" + language.rawValue)
        }
        store.select(store.rows.last!)
    }
    store.updateVisibleSize(NSSize(width: 1024, height: 700))
    store.changePage(-1)
    precondition(store.expandedSize.width <= 1024 && store.cards.count == 12)
    try snapshot("page-12-narrow")
    store.pageSize = 1
    precondition(store.pages == titles.count && store.cards.count == 1)
    store.changePage(1)
    precondition(store.cards.first?.id == examplesForPaging[1].id)
    store.pageSize = 4
    store.setSort(.priority)

    // Keep the README examples independent of the user's language and session history.
    let previousLanguage = store.language
    defer { store.language = previousLanguage }
    store.language = .en
    let examples = englishExamples()
    store.loadPreview(examples.map(\.session))
    for example in examples {
        guard let row = store.rows.first(where: { $0.id == example.session.id }) else {
            throw CocoaError(.coderInvalidValue)
        }
        store.apply(.priority(example.priority), to: row)
        store.apply(.tags(example.tags), to: row)
    }
    precondition(store.rows.map(\.stage) == [.waiting, .review, .running, .running])
    store.apply(.setFavorite(true), to: store.rows[0])
    store.select(store.rows[0])
    try snapshot("expanded-en")
    try menuSnapshot("menu-bar-en")
    store.setExpanded(false)
    try snapshot("compact-en")
    store.setExpanded(true)
    store.privacy = true
    try snapshot("private-en")
    store.privacy = false
    store.toggleActivityFilter(.running)
    precondition(store.activityFilter == .running && store.rows.count == 2)
    try snapshot("processing-en")

    func folders(_ name: String, _ rules: FolderRules, privacy: Bool = false) throws {
        let editor = FolderSettingsView(draft: rules, privacy: privacy, selectFolders: { _, _ in }, finish: { _ in })
        try render(name, size: FolderSettingsView.size, view: editor, appearance: privacy ? .darkAqua : .aqua)
    }
    try folders("folders-empty", FolderRules())
    var rules = FolderRules()
    rules.assign("~/Code", to: .work)
    rules.assign("~/Code/Hobbies", to: .personal)
    rules.assign("~/Clients/Studio", to: .work)
    for language in [AppLanguage.en, .es, .pt] {
        store.language = language
        try folders("folders-" + language.rawValue, rules)
        try folders("folders-private-" + language.rawValue, rules, privacy: true)
    }
}

@MainActor
private func checkPageSizePreference() throws {
    let suite = "SessionShelf.pageSize." + UUID().uuidString
    guard let defaults = UserDefaults(suiteName: suite) else { throw CocoaError(.fileReadUnknown) }
    defer { defaults.removePersistentDomain(forName: suite) }
    let stateURL = FileManager.default.temporaryDirectory.appendingPathComponent(suite + ".json")
    let store = Store(defaults: defaults, stateURL: stateURL)
    precondition(store.pageSize == 4)
    store.pageSize = 12
    precondition(Store(defaults: defaults, stateURL: stateURL).pageSize == 12)
    print("OK · Sessões por página e restauração da preferência")
}

private func checkMenuBarPlacement() {
    let main = NSRect(x: 0, y: 0, width: 2560, height: 1440)
    let second = NSRect(x: 2560, y: 314, width: 1512, height: 982)
    let primary = NSRect(x: 1610, y: 1410, width: 117, height: 30)
    let copy = NSRect(x: 3132, y: 1263, width: 117, height: 33)
    // The primary status window stays "visible" above the monitor in some Spaces.
    precondition(!MenuBarPlacement.isVisible(icon: primary.offsetBy(dx: 0, dy: 62), on: main))
    precondition(!MenuBarPlacement.isVisible(icon: copy, on: main))
    precondition(!MenuBarPlacement.isVisible(icon: .zero, on: main))
    // An interaction belongs to the screen *at entry*, even if the other
    // display has the only visible status window by the time the list opens.
    let parked = primary.offsetBy(dx: 0, dy: 62)
    let point = NSPoint(x: primary.midX, y: main.maxY)
    let captured = MenuBarPlacement.interactionIcon(at: point, on: main, icons: [copy, parked], barHeight: 30)
    precondition(captured?.midX == point.x && captured?.minY == primary.minY)
    precondition(MenuBarPlacement.interactionIcon(at: point, on: second, icons: [copy], barHeight: 33) == nil)
    precondition(MenuBarPlacement.interactionIcon(at: NSPoint(x: point.x, y: main.midY),
                                                  on: main, icons: [copy], barHeight: 30) == nil)
    let panel = NSRect(x: point.x - 183, y: primary.minY - 334, width: 366, height: 332)
    precondition(MenuBarPlacement.fits(panel, below: captured!, on: main))
    precondition(!MenuBarPlacement.fits(panel, below: copy, on: second))
    for (icon, display) in [(primary, main), (copy, second),
                            (copy.offsetBy(dx: -4072, dy: -640), second.offsetBy(dx: -4072, dy: -640))] {
        precondition(MenuBarPlacement.isVisible(icon: icon, on: display))
        let pointer = NSPoint(x: icon.minX + 3, y: icon.midY)
        precondition(MenuBarPlacement.interactionIcon(at: pointer, on: display, icons: [icon],
                                                      barHeight: icon.height) == icon)
        for height: CGFloat in [194, 365, 428] {
            let panel = NSRect(x: icon.midX - 183, y: icon.minY - height + 4, width: 366, height: height)
            precondition(MenuBarPlacement.fits(panel, below: icon, on: display))
            precondition(!MenuBarPlacement.fits(panel.offsetBy(dx: 0, dy: 55), below: icon, on: display))
            precondition(!MenuBarPlacement.fits(panel.offsetBy(dx: -400, dy: 0), below: icon, on: display))
        }
    }
    print("OK · Posição de lista e avisos, dois monitores, barras ocultas e telas deslocadas")
}

@MainActor
private func checkMenuPresentation() throws {
    let suite = "SessionShelf.menuPresentation." + UUID().uuidString
    guard let defaults = UserDefaults(suiteName: suite) else { throw CocoaError(.fileReadUnknown) }
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite, isDirectory: true)
    let stateURL = folder.appendingPathComponent("decisions.json")
    defer {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: folder)
    }
    let store = Store(defaults: defaults, stateURL: stateURL)
    precondition(store.presentationMode == .floating)
    store.presentationMode = .menuBarOnly
    store.menuBarAlertsEnabled = false
    let restored = Store(defaults: defaults, stateURL: stateURL)
    precondition(restored.presentationMode == .menuBarOnly && !restored.menuBarAlertsEnabled)
    store.menuBarAlertsEnabled = true

    let baseline = Date(timeIntervalSince1970: 1_800_000_000)
    func sample(_ title: String, _ status: SessionStatus, at tick: Int, personal: Bool = false) -> Session {
        Session(provider: .codex, externalID: title, title: title,
                directory: personal ? "/Personal/Notes" : "/Work/Example", message: "Example",
                status: status, updatedAt: baseline.addingTimeInterval(Double(tick)), revision: String(tick))
    }
    var alerted: [String] = []
    store.notifyAttention = { alerted.append($0.id) }
    let work = sample("Review", .waiting, at: 0)
    func scan(_ personal: Session, at tick: Int, errors: [Provider] = []) {
        store.receive(Scan(sessions: [work, personal], errors: errors), at: baseline.addingTimeInterval(Double(tick)))
    }
    scan(sample("Notes", .running, at: 0, personal: true), at: 0)
    store.area = .work
    precondition(store.rows.count == 1 && store.menuRows.count == 2 && alerted.isEmpty)
    let waiting = sample("Notes", .waiting, at: 2, personal: true)
    scan(waiting, at: 2)
    scan(waiting, at: 4)
    scan(sample("Notes", .waiting, at: 6, personal: true), at: 6)
    precondition(alerted == [waiting.id] && store.menuCounts.reply == 2 && store.menuCounts.unread == 0)
    guard let row = store.menuRows.first(where: { $0.id == waiting.id }) else { throw CocoaError(.coderInvalidValue) }
    store.apply(.setFavorite(true), to: row)
    store.apply(.tags(["QA"]), to: row)
    store.apply(.resolve, to: row)
    precondition(!store.menuRows.contains { $0.id == row.id })
    store.showResolved = true
    guard let closed = store.menuRows.first(where: { $0.id == row.id }) else { throw CocoaError(.coderInvalidValue) }
    store.apply(.reopen, to: closed)
    store.showResolved = false
    store.menuBarAlertsEnabled = false
    scan(sample("Notes", .running, at: 8, personal: true), at: 8)
    scan(sample("Notes", .waiting, at: 10, personal: true), at: 10)
    store.menuBarAlertsEnabled = true
    store.presentationMode = .floating
    scan(sample("Notes", .running, at: 12, personal: true), at: 12)
    scan(sample("Notes", .waiting, at: 14, personal: true), at: 14)
    store.presentationMode = .menuBarOnly
    precondition(alerted == [waiting.id])
    alerted.removeAll()
    let cached = sample("Notes", .running, at: 16, personal: true)
    scan(cached, at: 16, errors: [.codex])
    precondition(store.readWarning == L("Dados de %@ podem estar desatualizados. Tentando novamente…", "Codex"))
    scan(cached, at: 17)
    precondition(store.readWarning == nil)
    scan(cached, at: 17, errors: [.codex])
    scan(sample("Notes", .waiting, at: 18, personal: true), at: 18)
    precondition(alerted == [waiting.id])
    let alreadyWaiting = sample("Older", .waiting, at: -3600)
    let newlyWaiting = sample("New", .waiting, at: 21)
    let recovered = sample("Notes", .waiting, at: 18, personal: true)
    store.receive(Scan(sessions: [work, recovered, alreadyWaiting]), at: baseline.addingTimeInterval(20))
    precondition(alerted == [waiting.id])
    let withNew = Scan(sessions: [work, recovered, alreadyWaiting, newlyWaiting])
    store.receive(withNew, at: baseline.addingTimeInterval(22))
    store.receive(withNew, at: baseline.addingTimeInterval(24))
    precondition(alerted == [waiting.id, newlyWaiting.id])
    print("OK · Modos de exibição, lista global, preferências e alertas de novas respostas")
}

@MainActor
private func checkWaitingAlerts() {
    let store = Store(demo: true)
    store.presentationMode = .menuBarOnly
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    func sample(_ provider: Provider, _ id: String, _ status: SessionStatus, _ tick: Int) -> Session {
        Session(provider: provider, externalID: id, title: id, directory: "/Work", message: "Example",
                status: status, updatedAt: start.addingTimeInterval(Double(tick)), revision: String(tick))
    }
    func scan(_ tick: Int, _ sessions: [Session], errors: [Provider] = []) {
        store.receive(Scan(sessions: sessions, errors: errors), at: start.addingTimeInterval(Double(tick)))
    }
    var alerts: [String] = []
    store.notifyAttention = { alerts.append($0.id) }
    let running = sample(.claude, "A", .running, 0)
    let existing = sample(.codex, "B", .waiting, 2)
    scan(0, [running], errors: [.codex])
    scan(2, [running, existing])  // Codex's first successful read.
    scan(4, [running, existing])  // Unchanged rows still advance the baseline.
    precondition(alerts.isEmpty)

    let first = sample(.claude, "A", .waiting, 6)
    scan(6, [first, existing], errors: [.codex])
    scan(8, [first, existing], errors: [.codex])
    precondition(alerts == [first.id])
    alerts.removeAll()

    let old = sample(.codex, "Old", .waiting, 3)
    let duringFailure = sample(.codex, "C", .waiting, 5)
    let another = sample(.codex, "D", .waiting, 9)
    let unread = sample(.claude, "E", .review, 10)
    let recovered = [first, existing, old, duringFailure, another, unread]
    scan(10, recovered)
    precondition(store.menuCounts.unread == 1)
    precondition(alerts.sorted() == [duringFailure.id, another.id].sorted())
    alerts.removeAll()
    scan(12, Array(recovered.reversed()))
    scan(14, [first, existing, old, sample(.codex, "C", .waiting, 14), another, unread])
    precondition(alerts.isEmpty)

    store.hours = 72
    scan(16, [sample(.claude, "E", .waiting, 16)], errors: [.codex])
    scan(18, [sample(.claude, "E", .waiting, 16), sample(.codex, "F", .waiting, 18)])
    precondition(alerts.isEmpty)
    print("OK · Alertas simultâneos, recuperação por provedor e mudança de período")
}

@MainActor
private func checkFavoriteAlerts() throws {
    let suite = "SessionShelf.favoriteAlerts." + UUID().uuidString
    guard let defaults = UserDefaults(suiteName: suite) else { throw CocoaError(.fileReadUnknown) }
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite, isDirectory: true)
    let stateURL = folder.appendingPathComponent("decisions.json")
    defer {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: folder)
    }
    func scan(_ revision: String, _ status: SessionStatus = .review, title: String = "Review",
              authored: Bool? = nil) -> Scan {
        Scan(sessions: [Session(provider: .claude, externalID: "favorite", title: title,
                                directory: "/Work", message: "Example", status: status,
                                updatedAt: .now, revision: revision, hasAssistantMessage: authored)])
    }
    let store = Store(defaults: defaults, stateURL: stateURL)
    store.presentationMode = .menuBarOnly
    var alerts: [String] = []
    store.notifyAttention = { alerts.append($0.session.revision) }
    store.receive(scan("start", .running))
    store.receive(scan("one"))
    precondition(alerts.isEmpty && store.menuCounts.unread == 1)
    store.apply(.setFavorite(true), to: store.menuRows[0])
    precondition(alerts == ["one"] && store.menuRows[0].activity == .unread)
    store.apply(.setFavorite(true), to: store.menuRows[0])
    store.apply(.setFavorite(false), to: store.menuRows[0])
    store.apply(.setFavorite(true), to: store.menuRows[0])
    store.apply(.tags(["QA"]), to: store.menuRows[0])
    store.setSort(.recent)
    store.receive(scan("one", title: "Renamed"))
    precondition(alerts == ["one"])

    // Two consecutive unread messages can have identical text.
    let second = scan("two")
    store.receive(second)
    store.receive(second)
    precondition(alerts == ["one", "two"])
    let restored = Store(defaults: defaults, stateURL: stateURL)
    restored.notifyAttention = { alerts.append($0.session.revision) }
    restored.receive(second)
    precondition(restored.menuRows[0].isFavorite && alerts == ["one", "two"])
    restored.markRead(restored.menuRows[0])
    restored.receive(second)
    precondition(restored.menuRows.isEmpty && alerts == ["one", "two"])
    restored.receive(scan("three"))
    precondition(alerts == ["one", "two", "three"])
    restored.apply(.setFavorite(false), to: restored.menuRows[0])
    restored.receive(scan("four"))
    restored.receive(scan("question", .waiting))
    restored.apply(.setFavorite(true), to: restored.menuRows[0])
    restored.receive(scan("question-detail", .waiting, authored: true))
    precondition(restored.menuCounts.reply == 1 && restored.menuCounts.unread == 0)
    restored.menuBarAlertsEnabled = false
    restored.receive(scan("silenced"))
    restored.menuBarAlertsEnabled = true
    restored.receive(scan("silenced"))
    restored.presentationMode = .floating
    restored.receive(scan("floating"))
    precondition(alerts == ["one", "two", "three", "question"])
    print("OK · Alertas de favoritas, leitura, reinício e mensagens de texto idêntico")
}

@MainActor
private func checkActivityCounters() throws {
    let store = Store(demo: true)
    let samples = englishExamples().map(\.session)
    let mixed = ActivityCounts(reply: 1, unread: 1, running: 2)
    let runningOnly = ActivityCounts(reply: 0, unread: 0, running: 1)
    let failed = Session(provider: .codex, externalID: "system-error", title: "Failed example",
                         directory: "/Work/Example", message: "", status: .failed, updatedAt: .now, revision: "error")
    store.loadPreview(samples + [failed])
    precondition(store.menuCounts == mixed && store.shelfCounts == mixed)
    store.area = .personal
    store.privacy = true
    store.apply(.setFavorite(true), to: store.rows[0])
    precondition(store.menuCounts == mixed && store.shelfCounts == runningOnly)
    store.area = nil
    for kind in ActivityKind.allCases {
        store.toggleActivityFilter(kind)
        precondition(store.rows.count == mixed[kind] && store.rows.allSatisfy { $0.activity == kind })
        precondition(store.menuCounts == mixed && store.shelfCounts == mixed)
        store.toggleActivityFilter(kind)
        precondition(store.activityFilter == nil)
    }

    let waiting = store.menuRows.first { $0.activity == .reply }!
    let unread = store.menuRows.first { $0.activity == .unread }!
    store.presentationMode = .menuBarOnly
    store.select(unread)
    store.open(waiting)
    precondition(store.menuCounts == mixed)
    var didOpen = false
    store.open(unread) { didOpen = $0 }
    precondition(didOpen && store.menuCounts.reply == 1 && store.menuCounts.unread == 0)
    precondition(store.menuRows.contains { $0.id == unread.id && $0.stage == .review && $0.activity == nil })
    store.apply(.setFavorite(true), to: unread)
    store.receive(Scan(sessions: samples))
    precondition(store.menuCounts.unread == 0 && store.shelfCounts.unread == 0)

    let previous = unread.session
    let followUp = Session(provider: previous.provider, externalID: previous.externalID, title: previous.title,
                           directory: previous.directory, message: "I have new results.", status: .review,
                           updatedAt: .now, revision: "follow-up", terminal: previous.terminal)
    store.receive(Scan(sessions: samples.filter { $0.id != previous.id } + [followUp]))
    precondition(store.menuCounts == mixed)
    let followUpRow = store.menuRows.first { $0.id == previous.id }!
    store.apply(.resolve, to: followUpRow)
    store.showResolved = true
    precondition(store.menuCounts.unread == 0 && store.menuRows.contains { $0.stage == .resolved })
    store.loadPreview([])
    precondition(store.menuCounts == ActivityCounts() && store.shelfCounts == ActivityCounts())

    // An unavailable desktop link takes the normal failure path without opening another app.
    let suite = "SessionShelf.failedOpen." + UUID().uuidString
    guard let defaults = UserDefaults(suiteName: suite) else { throw CocoaError(.fileReadUnknown) }
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
    defer {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: folder)
    }
    let stateURL = folder.appendingPathComponent("decisions.json")
    let live = Store(defaults: defaults, stateURL: stateURL)
    let unreachable = Session(provider: .codex, externalID: "invalid-link", title: "Unreachable",
                              directory: "/Work", message: "Done.", status: .review, updatedAt: .now, revision: "r1")
    live.receive(Scan(sessions: [unreachable]))
    var opened: Bool?
    live.open(live.menuRows[0]) { opened = $0 }
    precondition(opened == false && live.menuCounts.unread == 1)

    let inbox = Scan(sessions: [unreachable, waiting.session])
    live.receive(inbox)
    live.notice = nil
    live.setExpanded(true)
    live.toggleActivityFilter(.unread)
    let original = live.rows[0]
    live.markRead(original)
    let onlyQuestion = ActivityCounts(reply: 1)
    precondition(live.menuCounts == onlyQuestion && live.shelfCounts == onlyQuestion)
    precondition(live.expanded && live.notice == nil && live.activityFilter == nil)
    precondition(live.rows.map(\.id) == [waiting.id] && live.menuRows == live.rows)

    let restored = Store(defaults: defaults, stateURL: stateURL)
    restored.presentationMode = .menuBarOnly
    restored.receive(inbox)
    restored.markRead(waiting)
    precondition(restored.menuCounts == onlyQuestion && restored.shelfCounts == onlyQuestion)
    precondition(restored.menuRows.map(\.id) == [waiting.id] && restored.rows == restored.menuRows)
    let newer = Session(provider: .codex, externalID: unreachable.externalID, title: unreachable.title,
                        directory: unreachable.directory, message: unreachable.message, status: .review,
                        updatedAt: .now, revision: "r2")
    restored.receive(Scan(sessions: [newer, waiting.session]))
    // A context menu can stay open while a new response arrives, even with identical text.
    restored.markRead(original)
    precondition(restored.menuCounts.unread == 1 && restored.shelfCounts.unread == 1)
    restored.markRead(restored.menuRows.first { $0.activity == .unread }!)
    restored.markRead(original)
    precondition(restored.menuCounts == onlyQuestion && restored.shelfCounts == onlyQuestion)
    precondition(restored.menuRows.map(\.id) == [waiting.id] && restored.rows == restored.menuRows)
    restored.showResolved = true
    let closed = restored.menuRows.first { $0.id == original.id }!
    precondition(closed.stage == .resolved && closed.session.revision == newer.revision)
    restored.apply(.reopen, to: closed)
    restored.showResolved = false
    precondition(restored.menuRows.contains { $0.id == original.id && $0.stage == .review && $0.activity == nil })
    precondition(restored.rows == restored.menuRows && restored.menuCounts == onlyQuestion)
    print("OK · Contadores, filtros, leitura ao abrir, remoção manual, persistência, nova resposta e reabertura")
}

/// Exercise the click path without requesting permission or opening a real session.
@MainActor
private func checkDesktopFocus() throws {
    let suite = "SessionShelf.desktopFocus." + UUID().uuidString
    guard let defaults = UserDefaults(suiteName: suite) else { throw CocoaError(.fileReadUnknown) }
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
    defer {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: folder)
    }
    let store = Store(defaults: defaults, stateURL: folder.appendingPathComponent("decisions.json"))
    for mode in [PresentationMode.menuBarOnly, .floating] {
        store.presentationMode = mode
        let cases: [(Provider, DesktopFocus.Result, Bool, Bool)] = [
            // provider, simulated lookup, should send link, link rejected
            (.codex, .unconfirmed, true, false), (.codex, .focused, true, true),
            (.claude, .focused, false, false), (.claude, .unconfirmed, false, false),
            (.claude, .notRunning, true, false), (.claude, .notRunning, true, true),
            (.claude, .needsPermission, false, false), (.claude, .notFound, false, false)
        ]
        for (provider, outcome, shouldLink, rejected) in cases {
            let id = (provider == .claude ? "local_" : "") + UUID().uuidString
            let item = Session(provider: provider, externalID: id, title: "Review checkout", directory: "/Work",
                               message: "Review complete", status: .review, updatedAt: .now, revision: UUID().uuidString)
            store.receive(Scan(sessions: [item]))
            let row = store.menuRows[0]
            var lookups = 0, links = 0
            store.focusWindow = { actual, locator in
                precondition(actual == .claude && locator.match([.init(title: item.title)]) == .window(0))
                lookups += 1
                return outcome
            }
            store.sendDesktopLink = { actual, url, finish in
                precondition(actual == provider && item.deepLink == url)
                links += 1
                DispatchQueue.main.async { finish(rejected ? "Rejected" : nil) }
            }
            var opened: Bool?
            precondition(store.menuCounts.unread == 1)
            store.open(row) { opened = $0 }
            store.open(row) // Coalesce clicks while waiting on either AX or the URL handler.
            let deadline = Date().addingTimeInterval(2)
            while opened == nil && Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            }
            let success = shouldLink ? !rejected : outcome == .focused
            precondition(links == (shouldLink ? 1 : 0), "Unexpected desktop link count for " + String(describing: outcome))
            precondition(opened == success && store.menuCounts.unread == (success ? 0 : 1))
            precondition(lookups == (provider == .claude ? 1 : 0))
            precondition((store.notice == nil) == success)
        }
    }
    print("OK · Codex direto, Claude aberto sem novo link, retomada com o app fechado, clique duplo e falhas nos dois modos")
}

@MainActor
private func checkManualSorting() throws {
    let suite = "SessionShelf.manualOrder." + UUID().uuidString
    guard let defaults = UserDefaults(suiteName: suite) else { throw CocoaError(.fileReadUnknown) }
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite, isDirectory: true)
    let stateURL = folder.appendingPathComponent("decisions.json")
    defer {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: folder)
    }
    let sessions = englishExamples().map(\.session)
    let store = Store(defaults: defaults, stateURL: stateURL)
    store.receive(Scan(sessions: sessions))
    store.setExpanded(true)
    store.setSort(.recent)
    store.pageSize = 2
    let original = store.rows
    let moving = original[2]
    store.select(moving)
    store.setSort(.manual)
    precondition(store.rows == original && store.page == 1)
    precondition(store.canMove(moving, offset: -1) && store.move(moving, offset: -1))
    precondition(store.page == 0 && store.selection?.id == moving.id && store.cards[1].id == moving.id)

    store.area = .work
    let work = store.rows
    precondition(work.count == 3)
    precondition(store.moveSession(work.last!.id, relativeTo: work[0].id, after: false))
    store.area = nil
    let reordered = store.rows.map(\.id)
    precondition(reordered == [work[2].id, moving.id, work[0].id, work[1].id])
    store.setSort(.recent)
    precondition(store.rows == original && !store.move(moving, offset: -1))
    store.setSort(.manual)
    let extra = Demo.sessions[0]
    let scan = Scan(sessions: [extra] + sessions.reversed())
    store.receive(scan)
    precondition(store.rows.map(\.id) == reordered + [extra.id])

    let restored = Store(defaults: defaults, stateURL: stateURL)
    restored.receive(scan)
    precondition(restored.sort == .manual && restored.rows == store.rows)
    // A failed write must leave both the selection and the displayed order intact.
    try FileManager.default.moveItem(at: stateURL, to: folder.appendingPathComponent("saved.json"))
    try FileManager.default.createDirectory(at: stateURL, withIntermediateDirectories: false)
    let selection = restored.selectedID
    precondition(!restored.move(restored.rows[1], offset: -1))
    precondition(restored.rows == store.rows && restored.selectedID == selection && restored.notice != nil)
    print("OK · Ordem manual, grupos, páginas e persistência")
}

@MainActor
private func checkFolderFilters() {
    let store = Store(demo: true)
    store.area = .work
    precondition(store.shelfCounts.reply == 1 && store.shelfCounts.unread == 1 && !store.hasOther)
    var rules = FolderRules()
    rules.assign("/Work", to: .personal)
    rules.inferUnmatched = false
    store.setFolderRules(rules)
    precondition(store.rows.isEmpty && store.hasOther && store.menuCounts.reply == 1 && store.menuCounts.unread == 1)
    precondition(store.menuRows.filter { $0.activity == .reply || $0.activity == .unread }.allSatisfy { $0.group == .personal })
    store.area = .personal
    precondition(store.shelfCounts.reply == 1 && store.shelfCounts.unread == 1 && store.shelfCounts.running == 0)
    store.area = .other
    precondition(store.shelfCounts.running == 1 && store.rows.count == 2)
    store.toggleActivityFilter(.running)
    store.setFolderRules(FolderRules())
    precondition(!store.hasOther && store.activityFilter == nil && store.rows.isEmpty)
    print("OK · Filtros, pendências e sessões em andamento após mudar as regras de pasta")
}

private func englishExamples() -> [(session: Session, priority: Priority, tags: [String])] {
    let now = Date()
    func sample(_ suffix: String, _ provider: Provider, _ status: SessionStatus, _ minutes: Int,
                _ title: String, _ project: String, _ message: String, terminal: Bool = false) -> Session {
        let prefix = provider == .claude && !terminal ? "local_" : ""
        let id = prefix + "00000000-0000-4000-8000-00000000" + suffix
        return Session(provider: provider, externalID: id, title: title, directory: project,
                       message: message, status: status, updatedAt: now.addingTimeInterval(-60 * Double(minutes)),
                       revision: id, terminal: terminal ? TerminalInfo(pid: nil) : nil)
    }
    return [
        (sample("a72f", .claude, .waiting, 2, "Handle rate limits", "/Work/billing-api",
                "The server returned HTTP 429. Should I use its Retry-After header or keep our 30-second delay?"),
         .urgent, ["API"]),
        (sample("b193", .codex, .review, 8, "PR #482 · Webhooks", "/Work/billing-api",
                "I found a race in the duplicate event check and added a test that reproduces it.", terminal: true),
         .high, ["Payments", "PR"]),
        (sample("27ce", .claude, .running, 1, "Checkout smoke tests", "/Work/storefront",
                "Guest checkout passed in Chrome and Safari. I’m testing saved cards and discount codes next.", terminal: true),
         .normal, ["QA", "Browser"]),
        (sample("9d04", .codex, .running, 4, "Rebuild search index", "/Personal/notes",
                "I’m indexing the Markdown files and checking that renamed notes still appear in search results."),
         .low, ["Search"])
    ]
}

/// Deliver local AppKit events to the real grip without displaying a window,
/// moving the user's pointer or writing to the installed app's preferences.
@MainActor
private func checkPanelDrag() throws {
    let suite = "SessionShelf.checks." + UUID().uuidString
    guard let defaults = UserDefaults(suiteName: suite), let primary = NSScreen.screens.first else {
        throw CocoaError(.fileReadUnknown)
    }
    defer { defaults.removePersistentDomain(forName: suite) }
    for expanded in [false, true] {
        let store = Store(demo: true)
        store.setExpanded(expanded)
        let size = expanded ? store.expandedSize : ShelfView.compactSize(for: store)
        let panel = ShelfPanel(defaults: defaults)
        let host = NSHostingView(rootView: ShelfView(store: store).onHover { _ in })
        host.sizingOptions = []
        panel.contentView = host
        panel.place(size: size)
        host.layoutSubtreeIfNeeded()
        panel.displayIfNeeded()
        let initial = panel.frame
        let grab = NSPoint(x: expanded ? 22 : 20, y: size.height - (expanded ? 21 : 18))
        let start = panel.convertPoint(toScreen: grab)
        precondition(panel.isDragHandle(at: grab))
        precondition(!panel.isDragHandle(at: NSPoint(x: 65, y: grab.y)))
        precondition(!panel.isDragHandle(at: NSPoint(x: size.width - 20, y: grab.y)))
        if expanded { precondition(!panel.isDragHandle(at: NSPoint(x: 30, y: size.height - 80))) }
        func checkHeaderGaps(in view: NSView) {
            if view is ShelfDragRegion.Region, !view.bounds.isEmpty {
                let middle = NSPoint(x: view.bounds.midX, y: view.bounds.midY)
                precondition(panel.isDragHandle(at: view.convert(middle, to: nil)))
            }
            view.subviews.forEach(checkHeaderGaps)
        }
        checkHeaderGaps(in: host)
        func send(_ type: NSEvent.EventType, at point: NSPoint) throws {
            guard let event = NSEvent.mouseEvent(with: type, location: panel.convertPoint(fromScreen: point),
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)
            else { throw CocoaError(.coderInvalidValue) }
            panel.sendEvent(event)
        }
        try send(.leftMouseDown, at: start)
        precondition(panel.isDragging, "A alça não recebeu o clique")
        try send(.leftMouseUp, at: start)
        precondition(!panel.isDragging && panel.frame == initial && defaults.data(forKey: "shelfPosition") == nil)
        try send(.leftMouseDown, at: start)
        try send(.leftMouseDragged, at: NSPoint(x: start.x - 30, y: start.y - 60))
        precondition(panel.frame == initial.offsetBy(dx: -30, dy: -60))
        panel.place(size: expanded ? ShelfView.compactSize(for: store) : store.expandedSize)
        precondition(panel.frame.size == size && defaults.data(forKey: "shelfPosition") == nil)
        let target = NSScreen.screens.last ?? primary
        let bounds = target.visibleFrame
        let destination = NSPoint(x: bounds.minX + 75, y: bounds.minY + 120)
        let end = NSPoint(x: destination.x + grab.x, y: destination.y + grab.y)
        try send(.leftMouseDragged, at: end)
        try send(.leftMouseUp, at: end)
        precondition(!panel.isDragging && panel.screenID == target.shelfID && panel.frame.origin == destination)

        let restored = ShelfPanel(defaults: defaults)
        restored.place(size: expanded ? ShelfView.compactSize(for: store) : store.expandedSize)
        precondition(bounds.contains(restored.frame))
        restored.place(size: size)
        precondition(restored.frame == panel.frame)
        restored.resetPosition()
        restored.place(size: size)
        precondition(abs(restored.frame.midX - bounds.midX) <= 0.5 && restored.frame.maxY == bounds.maxY - 4)
        restored.screenID = 0
    }
    print("OK · Arraste, troca de tela e restauração nos dois tamanhos")
}
