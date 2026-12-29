import AppKit
import SwiftUI
import ShelfCore

typealias Area = ShelfCore.Group

enum PresentationMode: String, CaseIterable {
    case floating, menuBarOnly
}

extension Row {
    var qualifiesForMenuAlert: Bool {
        activity == .reply || (isFavorite && activity == .unread)
    }
}

enum TerminalFocusResult {
    case opened, noMatch, automationDenied, failed

    @MainActor
    static func run(_ source: String?) -> Self {
        guard let source else { return .noMatch }
        guard let script = NSAppleScript(source: source) else { return .failed }
        var error: NSDictionary?
        let reply = script.executeAndReturnError(&error)
        if let error {
            let code = error[NSAppleScript.errorNumber] as? NSNumber
            return code?.intValue == errAEEventNotPermitted ? .automationDenied : .failed
        }
        return reply.booleanValue ? .opened : .noMatch
    }

    var failureMessage: String? {
        switch self {
        case .opened: return nil
        case .noMatch: return L("Não localizei a aba exata. Você pode copiar o comando de retomada.")
        case .automationDenied: return L("Permita que o SessionShelf controle o terminal em Ajustes do Sistema → Privacidade e Segurança → Automação.")
        case .failed: return L("O terminal não conseguiu abrir a aba. Tente novamente ou copie o comando de retomada.")
        }
    }
}

struct Scan: Sendable {
    var sessions: [Session] = []
    var errors: [Provider] = []
}

final class Scanner: @unchecked Sendable {
    private let lock = NSLock()
    private let claude = ClaudeReader()
    private let codex = CodexReader()
    private var previous = [Provider: [Session]]()

    func read(hours: Int, queue: QueueState) -> Scan {
        lock.lock()
        defer { lock.unlock() }
        let since = Date().addingTimeInterval(-3600 * Double(hours))
        var result = Scan()
        for provider in Provider.allCases {
            let keep = queue.retaining(provider)
            do {
                previous[provider] = try provider == .codex
                    ? codex.read(since: since, retaining: keep)
                    : claude.read(since: since, retaining: keep)
            } catch {
                result.errors.append(provider)
            }
            result.sessions += previous[provider] ?? []
        }
        return result
    }
}

@MainActor
final class Store: ObservableObject {
    @Published private(set) var rows: [Row] = []
    @Published private(set) var menuRows: [Row] = []
    @Published private(set) var menuResumeID: String?
    @Published private(set) var menuCounts = ActivityCounts()
    @Published private(set) var shelfCounts = ActivityCounts()
    @Published private(set) var activityFilter: ActivityKind?
    @Published private(set) var sort: ShelfSort = .priority
    @Published var selectedID: String?
    @Published var expanded = false
    @Published var pinned = false
    @Published var hidden = false
    @Published var loading = true
    @Published var notice: String?
    @Published var errors: [Provider] = []
    @Published var area: Area? { didSet { activityFilter = nil; selectFirst() } }
    @Published private(set) var hasOther = false
    private(set) var folderRules = FolderRules()
    @Published var showResolved = false { didSet { selectFirst() } }
    @Published var privacy = false { didSet { if !demo { defaults.set(privacy, forKey: "privacy") } } }
    @Published var hours = 24 {
        didSet {
            guard hours != oldValue else { return }
            alertBaselines.removeAll()
            if !demo { defaults.set(hours, forKey: "hours"); refresh() }
        }
    }
    @Published var showResume = false
    @Published var presentationMode: PresentationMode = .floating {
        didSet {
            guard presentationMode != oldValue else { return }
            if !demo { defaults.set(presentationMode.rawValue, forKey: "presentationMode") }
            presentationChanged()
        }
    }
    @Published var menuBarAlertsEnabled = true {
        didSet {
            guard menuBarAlertsEnabled != oldValue else { return }
            if !demo { defaults.set(menuBarAlertsEnabled, forKey: "menuBarAlertsEnabled") }
            presentationChanged()
        }
    }
    @Published private(set) var localeID = "en"
    @Published var language: AppLanguage = .system {
        didSet {
            if !demo { defaults.set(language.rawValue, forKey: "language") }
            refreshLanguage()
        }
    }

    static let pageSizes = 1...12
    @Published private var preferredPageSize = 4
    @Published private var visibleSize = NSScreen.main?.visibleFrame.size ?? ShelfView.large
    private let defaults: UserDefaults
    private var state = QueueState()
    private var items = [Session]()
    private var scanner = Scanner()
    private struct AlertSnapshot {
        let waiting: Bool
        let messageID: String?
        var messageAnnounced: Bool
    }
    private struct AlertBaseline {
        let time: Date
        var sessions = [String: AlertSnapshot]()
    }
    private var alertBaselines = [Provider: AlertBaseline]()
    private var polling = false
    private var timer: Timer?
    private let worker = DispatchQueue(label: "SessionShelf.scan", qos: .utility)
    private let stateURL: URL
    private var maySave = true
    private var feedback: DispatchWorkItem?
    private var openRequest = UUID()
    private var openingID: String?
    private var focusTask: Task<Void, Never>?
    var focusWindow = DesktopFocus.focus
    var sendDesktopLink = DesktopFocus.openLink
    private var fallbackResumeCommand: String?
    private let demo: Bool
    var layoutChanged: () -> Void = {}
    var updateBadge: () -> Void = {}
    var menu: () -> Void = {}
    var editTags: (Row) -> Void = { _ in }
    var languageChanged: () -> Void = {}
    var presentationChanged: () -> Void = {}
    var notifyAttention: (Row) -> Void = { _ in }

    var selection: Row? { rows.first { $0.id == selectedID } ?? rows.first }
    var pageSize: Int {
        get { preferredPageSize }
        set {
            let size = min(Self.pageSizes.upperBound, max(Self.pageSizes.lowerBound, newValue))
            guard preferredPageSize != size else { return }
            preferredPageSize = size
            if !demo { defaults.set(size, forKey: "pageSize") }
            layoutChanged()
        }
    }
    var expandedSize: NSSize {
        // Use the fullest page so advancing to a shorter last page keeps the
        // controls in place. Four standard cards fit the original 748pt panel.
        let count = CGFloat(max(4, min(pageSize, rows.count)))
        let desiredWidth = 24 + 175 * count + 8 * (count - 1)
        return NSSize(width: min(desiredWidth, visibleSize.width),
                      height: min(ShelfView.large.height, visibleSize.height))
    }
    var page: Int { (rows.firstIndex { $0.id == selectedID } ?? 0) / pageSize }
    var pages: Int { max(1, (rows.count + pageSize - 1) / pageSize) }
    var cards: [Row] { Array(rows.dropFirst(page * pageSize).prefix(pageSize)) }
    var saveError: Bool { !maySave }
    var readWarning: String? {
        guard !errors.isEmpty else { return nil }
        let names = errors.map(\.name).joined(separator: L(" e "))
        if items.contains(where: { errors.contains($0.provider) }) {
            return L("Dados de %@ podem estar desatualizados. Tentando novamente…", names)
        }
        return L("Falha na leitura de %@", names)
    }

    init(demo: Bool = false, defaults: UserDefaults = .standard,
         stateURL: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SessionShelf/decisions.json")) {
        self.demo = demo
        self.defaults = defaults
        self.stateURL = stateURL
        language = demo ? .pt : AppLanguage(rawValue: defaults.string(forKey: "language") ?? "") ?? .system
        Localization.language = language
        localeID = language.resolved().rawValue
        if demo {
            items = Demo.sessions
            state.apply(.priority(.urgent), to: items[0])
            state.apply(.tags(["QA"]), to: items[0])
            state.apply(.priority(.high), to: items[1])
            state.apply(.tags(["PR", "API"]), to: items[1])
            state.apply(.tags(["Vídeo"]), to: items[2])
            state.apply(.priority(.low), to: items[3])
            expanded = true
            loading = false
            rebuild()
        } else {
            presentationMode = PresentationMode(rawValue: defaults.string(forKey: "presentationMode") ?? "") ?? .floating
            menuBarAlertsEnabled = defaults.object(forKey: "menuBarAlertsEnabled") as? Bool ?? true
            let savedSize = defaults.integer(forKey: "pageSize")
            if Self.pageSizes.contains(savedSize) { preferredPageSize = savedSize }
            folderRules = FolderRules.load(from: defaults)
            sort = ShelfSort(rawValue: defaults.string(forKey: "sort") ?? "") ?? .priority
            privacy = defaults.bool(forKey: "privacy")
            let h = defaults.integer(forKey: "hours")
            hours = [8, 24, 72, 168].contains(h) ? h : 24
            do { state = try QueueState.load(stateURL) }
            catch { maySave = false }
        }
    }

    func updateVisibleSize(_ size: NSSize) {
        if size.width > 0 && size.height > 0 && size != visibleSize { visibleSize = size }
    }

    func refreshLanguage() {
        Localization.language = language
        localeID = language.resolved().rawValue
        notice = nil
        languageChanged()
        // Discard localized fallback messages cached by the readers.
        if !demo {
            scanner = Scanner()
            refresh()
        }
    }

    func start() {
        guard !demo else { return }
        refresh()
        let timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        timer.tolerance = 0.3
        self.timer = timer
    }

    func refresh() {
        guard !polling && !demo else { return }
        polling = true
        let hours = self.hours, snapshot = state, scanner = self.scanner
        worker.async {
            let startedAt = Date()
            let scan = scanner.read(hours: hours, queue: snapshot)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.polling = false
                if self.hours != hours || self.state != snapshot || self.scanner !== scanner { self.refresh(); return }
                self.receive(scan, at: startedAt)
            }
        }
    }

    func receive(_ scan: Scan, at scanTime: Date = Date()) {
        if loading { loading = false }
        if errors != scan.errors { errors = scan.errors }
        let changed = updateAlertBaselines(scan, at: scanTime)
        if items != scan.sessions {
            items = scan.sessions
            if sort == .manual {
                let all = state.rows(items, showResolved: true, sort: .manual, rules: folderRules)
                _ = rememberManualOrder(all)
            }
            rebuild()
        }
        guard !changed.isEmpty else { return }
        for row in menuRows where changed.contains(row.id) {
            announce(row)
        }
    }

    private func announce(_ row: Row) {
        guard presentationMode == .menuBarOnly, menuBarAlertsEnabled, row.qualifiesForMenuAlert else { return }
        if row.activity == .unread {
            let provider = row.session.provider
            guard alertBaselines[provider]?.sessions[row.id]?.messageAnnounced != true else { return }
            alertBaselines[provider]?.sessions[row.id]?.messageAnnounced = true
        }
        notifyAttention(row)
    }

    // A failed read only returns cached rows. Keep each provider's last good
    // snapshot, including the time of an unchanged scan, until its next success.
    private func updateAlertBaselines(_ scan: Scan, at time: Date) -> Set<String> {
        var changed = Set<String>()
        for provider in Provider.allCases where !scan.errors.contains(provider) {
            let previous = alertBaselines[provider]
            // Some sources round timestamps to seconds.
            var current = AlertBaseline(time: Date(timeIntervalSince1970: floor(time.timeIntervalSince1970)))
            for session in scan.sessions where session.provider == provider {
                let old = previous?.sessions[session.id]
                let waiting = session.status == .waiting
                // A Claude question can also contain assistant text. It is a
                // single reply request even if the text changes while waiting.
                let messageID = !waiting && session.hasAssistantMessage ? session.messageIdentity : nil
                let sameMessage = messageID == old?.messageID
                current.sessions[session.id] = AlertSnapshot(waiting: waiting, messageID: messageID,
                    messageAnnounced: sameMessage && old?.messageAnnounced == true)
                // Skip startup history and old sessions newly included in the list.
                guard let previous, old != nil || session.updatedAt >= previous.time else { continue }
                if (waiting && old?.waiting != true) || (messageID != nil && !sameMessage) {
                    changed.insert(session.id)
                }
            }
            alertBaselines[provider] = current
        }
        return changed
    }

    func setSort(_ newSort: ShelfSort) {
        guard sort != newSort else { return }
        if newSort == .manual {
            let all = state.rows(items, showResolved: true, sort: sort, rules: folderRules)
            guard rememberManualOrder(all) else { return }
        }
        sort = newSort
        if !demo { defaults.set(newSort.rawValue, forKey: "sort") }
        if newSort == .manual { rebuild() } else { selectFirst() }
    }

    private func rememberManualOrder(_ all: [Row]) -> Bool {
        var next = state
        guard next.applyManualOrder(all) else { return true }
        return save(next)
    }

    func setFolderRules(_ rules: FolderRules) {
        guard folderRules != rules else { return }
        if !demo { rules.save(to: defaults) }
        folderRules = rules
        rebuild()
    }

    private func rebuild() {
        let oldSize = expanded ? expandedSize : ShelfView.compactSize(for: self)
        let all = state.rows(items, showResolved: true, rules: folderRules)
        let ungrouped = all.contains { $0.group == .other }
        if hasOther != ungrouped { hasOther = ungrouped }
        let ordered = sort == .priority ? all : state.rows(items, showResolved: true, sort: sort, rules: folderRules)
        let eligible = showResolved ? ordered : ordered.filter { $0.stage != .resolved }
        if menuRows != eligible { menuRows = eligible }
        let counts = ActivityCounts(rows: eligible)
        if menuCounts != counts { menuCounts = counts }
        if let menuResumeID, !eligible.contains(where: { $0.id == menuResumeID }) { self.menuResumeID = nil }
        let scoped = area.map { group in eligible.filter { $0.group == group } } ?? eligible
        let scopedCounts = area == nil ? counts : ActivityCounts(rows: scoped)
        if shelfCounts != scopedCounts { shelfCounts = scopedCounts }
        if let activityFilter, scopedCounts[activityFilter] == 0 { self.activityFilter = nil }
        let visible = activityFilter.map { kind in scoped.filter { $0.activity == kind } } ?? scoped
        if rows != visible { rows = visible }
        if !visible.contains(where: { $0.id == selectedID }) || !expanded {
            selectedID = visible.first?.id
            showResume = false
        }
        updateBadge()
        if (expanded ? expandedSize : ShelfView.compactSize(for: self)) != oldSize { layoutChanged() }
    }

    private func selectFirst() {
        selectedID = nil
        showResume = false
        rebuild()
    }

    func toggleActivityFilter(_ kind: ActivityKind) {
        guard shelfCounts[kind] > 0 else { return }
        activityFilter = activityFilter == kind ? nil : kind
        selectFirst()
    }

    func loadPreview(_ examples: [Session]) {
        guard demo else { return }
        receive(Scan(sessions: examples))
        area = nil
        showResolved = false
        selectFirst()
    }

    func select(_ row: Row) {
        if selectedID != row.id { showResume = false; notice = nil }
        selectedID = row.id
    }

    func changePage(_ direction: Int) {
        let index = min(max(0, page + direction), pages - 1) * pageSize
        if rows.indices.contains(index) { select(rows[index]) }
    }

    func canMoveSession(_ sourceID: String, relativeTo targetID: String) -> Bool {
        guard sort == .manual, maySave, sourceID != targetID,
              let source = rows.first(where: { $0.id == sourceID }),
              let target = rows.first(where: { $0.id == targetID }) else { return false }
        return source.sharesManualSection(with: target)
    }

    @discardableResult
    func moveSession(_ sourceID: String, relativeTo targetID: String, after: Bool) -> Bool {
        guard sort == .manual, let source = rows.first(where: { $0.id == sourceID }) else { return false }
        var next = state
        guard next.moveSession(sourceID, relativeTo: targetID, after: after, in: rows),
              save(next) else { return false }
        select(source)
        rebuild()
        return true
    }

    private func neighbor(of row: Row, offset: Int) -> Row? {
        guard sort == .manual, maySave, offset == 1 || offset == -1,
              let index = rows.firstIndex(where: { $0.id == row.id }),
              rows.indices.contains(index + offset) else { return nil }
        let target = rows[index + offset]
        return rows[index].sharesManualSection(with: target) ? target : nil
    }

    func canMove(_ row: Row, offset: Int) -> Bool { neighbor(of: row, offset: offset) != nil }

    @discardableResult
    func move(_ row: Row, offset: Int) -> Bool {
        guard let target = neighbor(of: row, offset: offset) else { return false }
        return moveSession(row.id, relativeTo: target.id, after: offset > 0)
    }

    func markRead(_ row: Row, dismiss: Bool = true) {
        // A new message may arrive while the context menu is open or the app is launching.
        guard row.activity == .unread,
              let current = menuRows.first(where: { $0.id == row.id }),
              current.activity == .unread,
              current.session.revision == row.session.revision,
              current.session.message == row.session.message else { return }
        // Save the receipt and the dismissal together, for this revision only.
        var next = state
        next.apply(.markRead, to: current.session)
        if dismiss { next.apply(.resolve, to: current.session) }
        guard save(next) else { return }
        rebuild()
    }

    func apply(_ action: QueueState.Action, to row: Row) {
        var next = state
        next.apply(action, to: row.session)
        guard save(next) else { return }
        if case .priority = action { selectedID = row.id }
        rebuild()
        if case .setFavorite(true) = action, !row.isFavorite,
           let current = menuRows.first(where: { $0.id == row.id }), current.activity == .unread {
            announce(current)
        }
    }

    private func save(_ next: QueueState) -> Bool {
        if !demo {
            guard maySave else { flash(L("Não foi possível ler as decisões locais. Arquivo preservado.")); return false }
            do { try next.save(stateURL) }
            catch { flash(L("Erro ao salvar a decisão neste Mac.")); return false }
        }
        state = next
        return true
    }

    func togglePin() {
        pinned.toggle()
        setExpanded(true)
    }

    func setExpanded(_ enabled: Bool) {
        guard expanded != enabled else { return }
        expanded = enabled
        if !enabled {
            if activityFilter != nil {
                activityFilter = nil
                selectFirst()
            }
            showResume = false
            selectedID = rows.first?.id
        }
        layoutChanged()
    }

    func toggleHidden() {
        hidden.toggle()
        if hidden { pinned = false; setExpanded(false) }
        layoutChanged()
    }

    func flash(_ text: String) {
        notice = text
        feedback?.cancel()
        let job = DispatchWorkItem { [weak self] in self?.notice = nil }
        feedback = job
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: job)
    }

    func open(_ row: Row, completion: ((Bool) -> Void)? = nil) {
        // Coalesce double clicks while the first activation or launch is in progress.
        guard openingID != row.id else { return }
        openingID = row.id
        focusTask?.cancel()
        let token = UUID()
        openRequest = token
        let fromShelf = presentationMode == .floating
        if fromShelf { select(row) }
        notice = nil
        menuResumeID = nil
        fallbackResumeCommand = nil
        let item = row.session
        let candidate = item.terminalFocusCandidate
        let finish: (String?) -> Void = { [weak self] error in
            guard let self, self.openRequest == token else { return }
            self.openingID = nil
            self.focusTask = nil
            let useShelf = fromShelf && self.presentationMode == .floating
            if let error {
                if let command = candidate?.resumeCommand, self.menuRows.contains(where: { $0.id == row.id }) {
                    self.fallbackResumeCommand = command
                    self.menuResumeID = row.id
                }
                if useShelf, candidate != nil, self.rows.contains(where: { $0.id == row.id }) {
                    self.select(row)
                    self.showResume = self.menuResumeID == row.id
                    self.setExpanded(true)
                }
                self.flash(error)
            } else {
                self.markRead(row, dismiss: false)
                if useShelf, !self.pinned { self.setExpanded(false) }
            }
            completion?(error == nil)
        }
        guard !demo else { finish(nil); return }
        if let candidate {
            DispatchQueue.global(qos: .userInitiated).async {
                let script = TerminalLocator.focusScript(for: candidate)
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.openRequest == token else { return }
                    if let message = TerminalFocusResult.run(script).failureMessage {
                        // A Codex thread can have both a TUI history and a desktop link.
                        if item.deepLink != nil { self.openDesktop(item, finish: finish) }
                        else { finish(message) }
                    } else {
                        finish(nil)
                    }
                }
            }
        } else {
            openDesktop(item, finish: finish)
        }
    }

    private func openDesktop(_ item: Session, finish: @escaping (String?) -> Void) {
        guard let url = item.deepLink else {
            finish(L("O aplicativo ou o link desta conversa não está disponível."))
            return
        }
        // Codex routes a thread ID inside its own app, even with another chat selected.
        if item.provider == .codex {
            sendDesktopLink(.codex, url, finish)
            return
        }
        guard let locator = DesktopLocator(session: item, known: items) else {
            finish(L("Não foi possível abrir a conversa."))
            return
        }
        focusTask = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            let outcome = await self.focusWindow(item.provider, locator)
            guard !Task.isCancelled else { return }
            switch outcome {
            case .focused:
                finish(nil)
            case .notRunning:
                self.sendDesktopLink(.claude, url, finish)
            case .needsPermission:
                finish(L("Para selecionar a conversa, permita o acesso do SessionShelf em Ajustes do Sistema → Privacidade e Segurança → Acessibilidade."))
            case .notFound, .unconfirmed:
                // No match or a slow switch is not evidence that the session is closed.
                finish(L("Não foi possível confirmar a conversa. Confira a barra lateral do Claude."))
            }
        }
    }

    func copy(_ row: Row) {
        guard let command = row.session.resumeCommand ?? (menuResumeID == row.id ? fallbackResumeCommand : nil) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command, forType: .string)
        flash(L("Comando copiado. Use na pasta do projeto."))
    }
}

enum Demo {
    static let sessions: [Session] = {
        let content: [(Provider, String, SessionStatus, String, Bool)] = [
            (.claude, "Testes da PR", .waiting, "Os testes unitários passaram. Quer que eu rode também os testes de integração?", false),
            (.codex, "Revisão da PR #482", .review, "A revisão terminou. Encontrei uma condição de corrida no envio do pedido.", true),
            (.claude, "Roteiro do vídeo", .running, "Conferindo as datas e as fontes do roteiro.", true),
            (.codex, "Índice da wiki", .idle, "A sessão foi pausada.", false)
        ]
        return content.enumerated().map { index, d in
            let uuid = UUID().uuidString.lowercased()
            return Session(provider: d.0, externalID: d.0 == .claude && !d.4 ? "local_" + uuid : uuid,
                           title: d.1, directory: index < 2 ? "/Work/Checkout" : "/Personal/Studio",
                           message: d.3, status: d.2, updatedAt: Date().addingTimeInterval(-Double(index + 1) * 180),
                           revision: uuid, terminal: d.4 ? .init(pid: nil) : nil)
        }
    }()
}
