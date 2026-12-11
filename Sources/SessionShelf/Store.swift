import AppKit
import SwiftUI
import ShelfCore

typealias Area = ShelfCore.Group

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
    @Published private(set) var globalPending: [Row] = []
    @Published private(set) var processingCount = 0
    @Published private(set) var processingOnly = false
    @Published private(set) var sort: ShelfSort = .priority
    @Published var selectedID: String?
    @Published var expanded = false
    @Published var pinned = false
    @Published var hidden = false
    @Published var loading = true
    @Published var notice: String?
    @Published var errors: [Provider] = []
    @Published var area: Area? { didSet { processingOnly = false; selectFirst() } }
    @Published private(set) var hasOther = false
    private(set) var folderRules = FolderRules()
    @Published var showResolved = false { didSet { selectFirst() } }
    @Published var privacy = false { didSet { if !demo { defaults.set(privacy, forKey: "privacy") } } }
    @Published var hours = 24 { didSet { if !demo { defaults.set(hours, forKey: "hours"); refresh() } } }
    @Published var showResume = false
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
    private var polling = false
    private var timer: Timer?
    private let worker = DispatchQueue(label: "SessionShelf.scan", qos: .utility)
    private let stateURL: URL
    private var maySave = true
    private var feedback: DispatchWorkItem?
    private var openRequest = UUID()
    private let demo: Bool
    var layoutChanged: () -> Void = {}
    var updateBadge: () -> Void = {}
    var menu: () -> Void = {}
    var editTags: (Row) -> Void = { _ in }
    var languageChanged: () -> Void = {}

    var selection: Row? { rows.first { $0.id == selectedID } ?? rows.first }
    var pending: Int { rows.filter { $0.stage.pending }.count }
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
            let scan = scanner.read(hours: hours, queue: snapshot)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.polling = false
                if self.hours != hours || self.state != snapshot || self.scanner !== scanner { self.refresh(); return }
                self.receive(scan)
            }
        }
    }

    func receive(_ scan: Scan) {
        if loading { loading = false }
        if errors != scan.errors { errors = scan.errors }
        guard items != scan.sessions else { return }
        items = scan.sessions
        if sort == .manual {
            let all = state.rows(items, showResolved: true, sort: .manual, rules: folderRules)
            _ = rememberManualOrder(all)
        }
        rebuild()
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
        let oldSize = expandedSize
        let all = state.rows(items, showResolved: true, rules: folderRules)
        let ungrouped = all.contains { $0.group == .other }
        if hasOther != ungrouped { hasOther = ungrouped }
        let allPending = all.filter { $0.stage.pending }
        if globalPending != allPending { globalPending = allPending }
        let scoped = state.rows(items, group: area, showResolved: showResolved, sort: sort, rules: folderRules)
        let running = scoped.filter { $0.stage == .running }
        if processingCount != running.count { processingCount = running.count }
        if processingOnly && running.isEmpty { processingOnly = false }
        let visible = processingOnly ? running : scoped
        if rows != visible { rows = visible }
        if !visible.contains(where: { $0.id == selectedID }) || !expanded {
            selectedID = visible.first?.id
            showResume = false
        }
        updateBadge()
        if expanded && expandedSize != oldSize { layoutChanged() }
    }

    private func selectFirst() {
        selectedID = nil
        showResume = false
        rebuild()
    }

    func toggleProcessing() {
        guard processingCount > 0 else { return }
        processingOnly.toggle()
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

    func apply(_ action: QueueState.Action, to row: Row) {
        var next = state
        next.apply(action, to: row.session)
        guard save(next) else { return }
        if case .priority = action { selectedID = row.id }
        rebuild()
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
            if processingOnly { toggleProcessing() }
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

    func open(_ row: Row) {
        let token = UUID()
        openRequest = token
        select(row)
        let item = row.session
        guard !demo else { return }
        if let candidate = item.terminalFocusCandidate {
            DispatchQueue.global(qos: .userInitiated).async {
                let script = TerminalLocator.focusScript(for: candidate)
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.openRequest == token else { return }
                    if let message = TerminalFocusResult.run(script).failureMessage {
                        // A Codex thread can have both a TUI history and a desktop link.
                        if item.deepLink != nil { self.openDesktop(item, request: token); return }
                        guard self.rows.contains(where: { $0.id == item.id }) else { return }
                        self.select(row)
                        self.showResume = true
                        self.setExpanded(true)
                        self.flash(message)
                    } else if !self.pinned {
                        self.setExpanded(false)
                    }
                }
            }
        } else {
            openDesktop(item, request: token)
        }
    }

    private func openDesktop(_ item: Session, request token: UUID) {
        if let url = item.deepLink,
           let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: item.provider.bundleID) {
            NSWorkspace.shared.open([url], withApplicationAt: app, configuration: .init()) { [weak self] _, error in
                DispatchQueue.main.async {
                    guard self?.openRequest == token else { return }
                    if error != nil { self?.flash(L("Não foi possível abrir a conversa.")) }
                    else if self?.pinned == false { self?.setExpanded(false) }
                }
            }
        } else { flash(L("O aplicativo ou o link desta conversa não está disponível.")) }
    }

    func copy(_ row: Row) {
        guard let command = row.session.resumeCommand else { return }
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
