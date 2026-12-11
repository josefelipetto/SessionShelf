import AppKit
import ShelfCore
import SwiftUI

@MainActor
func diagnose() -> Int32 {
    let selected = AppLanguage(rawValue: UserDefaults.standard.string(forKey: "language") ?? "") ?? .system
    Localization.language = selected
    print("Idioma · \(selected.rawValue) → \(selected.resolved().rawValue) · \(Stage.running.label)")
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
    try checkPanelDrag()
    let store = Store(demo: true)
    func snapshot(_ name: String) throws {
        let size = store.expanded ? ShelfView.large : ShelfView.small
        let host = NSHostingView(rootView: ShelfView(store: store))
        let frame = NSRect(origin: .zero, size: size)
        let win = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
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
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try snapshot("expanded")
    store.setExpanded(false)
    try snapshot("compact")
    store.setExpanded(true)
    precondition(store.processingCount == 1 && store.rows[0].priority == .urgent)
    let tagged = store.rows[1]
    store.select(tagged)
    for language in [AppLanguage.en, .es, .pt] {
        store.language = language
        precondition(store.localeID == language.rawValue && store.selection?.tags == ["PR", "API"])
        precondition(Stage.running.label == [.en: "Running", .es: "En curso", .pt: "Processando"][language])
        try snapshot("labels-" + language.rawValue)
    }
    store.toggleProcessing()
    precondition(store.rows.count == 1 && store.rows[0].stage == .running)
    try snapshot("processing")
    store.setExpanded(false)
    precondition(!store.processingOnly && store.pending == 2)
    store.setExpanded(true)
    store.sort = .tag
    precondition(store.rows.first?.id == tagged.id)
    store.sort = .priority
    precondition(store.rows.first?.priority == .urgent)
    store.area = .work
    store.privacy = true
    try snapshot("private")
    precondition(store.rows.count == 2 && store.pending == 2)
    store.privacy = false
    let row = store.rows[1]
    store.open(row)
    precondition(store.pending == 2)
    store.apply(.take, to: row)
    precondition(store.rows.contains { $0.stage == .mine })
    store.apply(.resolve, to: row)
    precondition(store.pending == 1)
    store.showResolved = true
    precondition(store.rows.contains { $0.stage == .resolved })
    store.apply(.reopen, to: row)
    precondition(store.pending == 2)
    store.area = .personal
    precondition(store.pending == 0 && store.globalPending.count == 2)
    let busy = (0..<16).map { n in
        Session(provider: n % 2 == 0 ? .codex : .claude, externalID: UUID().uuidString,
                title: "Conferir a revisão de uma mudança de integração em uma PR muito longa",
                directory: "/tmp/Example", message: "Texto de demonstração para conferir o painel com várias sessões abertas.",
                status: .review, updatedAt: Date().addingTimeInterval(-Double(n) * 4000), revision: "example")
    }
    store.loadPreview(busy)
    precondition(store.pages == 4 && store.pending == 16)
    store.changePage(1)
    precondition(store.cards.first?.session == busy[4])
    try snapshot("many")
    store.setExpanded(false)
    try snapshot("many-compact")
    let active = Demo.sessions[2]
    store.loadPreview(busy + [active])
    precondition(store.processingCount == 1 && store.pending == 16 && store.pages == 5)
    try snapshot("processing-compact")
    store.setExpanded(true)
    store.apply(.priority(.urgent), to: store.rows.last!)
    store.apply(.tags(["Uma etiqueta de teste muito longa", "um", "dois"]), to: store.rows.first!)
    precondition(store.rows.first?.session == active)
    for language in [AppLanguage.en, .es, .pt] {
        store.language = language
        try snapshot("busy-" + language.rawValue)
    }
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
        let size = expanded ? ShelfView.large : ShelfView.small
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
        precondition(!(host.hitTest(NSPoint(x: 65, y: grab.y)) is ShelfDragRegion.Region))
        precondition(!(host.hitTest(NSPoint(x: size.width - 20, y: grab.y)) is ShelfDragRegion.Region))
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
        panel.place(size: expanded ? ShelfView.small : ShelfView.large)
        precondition(panel.frame.size == size && defaults.data(forKey: "shelfPosition") == nil)
        let target = NSScreen.screens.last ?? primary
        let bounds = target.visibleFrame
        let destination = NSPoint(x: bounds.minX + 75, y: bounds.minY + 120)
        let end = NSPoint(x: destination.x + grab.x, y: destination.y + grab.y)
        try send(.leftMouseDragged, at: end)
        try send(.leftMouseUp, at: end)
        precondition(!panel.isDragging && panel.screenID == target.shelfID && panel.frame.origin == destination)

        let restored = ShelfPanel(defaults: defaults)
        restored.place(size: expanded ? ShelfView.small : ShelfView.large)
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
