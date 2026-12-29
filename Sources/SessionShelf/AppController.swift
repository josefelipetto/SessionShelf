import AppKit
import ServiceManagement
import SwiftUI
import ShelfCore

@MainActor
final class AppController: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let store: Store
    private let panelDefaults: UserDefaults
    private(set) var item: NSStatusItem!
    private(set) var panel: ShelfPanel!
    private(set) var statusPopover: StatusShelfPopover?
    private var hoverJob: DispatchWorkItem?
    private var handlingMenu = false
    private var menuDepth = 0
    private var overCompactControl = false

    init(store: Store, panelDefaults: UserDefaults = .standard) {
        self.store = store
        self.panelDefaults = panelDefaults
        super.init()
    }

    override convenience init() { self.init(store: Store()) }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName: SessionShelfSymbol.stack, accessibilityDescription: nil)
        item.button?.imagePosition = .imageLeading
        item.button?.target = self
        item.button?.action = #selector(statusClick)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        if let button = item.button {
            statusPopover = StatusShelfPopover(store: store, anchor: button, canPresent: { [weak self] in
                guard let self else { return false }
                return !self.handlingMenu && self.menuDepth == 0 && NSApp.modalWindow == nil
            }, showOptions: { [weak self] in
                // Finish the gear's button action before entering the menu's tracking loop.
                DispatchQueue.main.async { self?.showOptions(fromShelf: false) }
            })
        }
        store.presentationChanged = { [weak self] in self?.updatePresentation() }
        store.notifyAttention = { [weak self] row in self?.statusPopover?.showAttention(row) }
        store.languageChanged = { [weak self] in self?.updateStatusButton() }
        panel = ShelfPanel(defaults: panelDefaults)
        panel.title = L("SessionShelf")
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.dragChanged = { [weak self] in
            guard let self else { return }
            self.hoverJob?.cancel()
            if !self.panel.isDragging {
                self.placePanel()
                if !self.inside() { self.hover(false) }
            }
        }
        let shelf = ShelfView(store: store, compactControlHover: { [weak self] entered in
            guard let self, self.store.presentationMode == .floating else { return }
            self.overCompactControl = entered
            if entered { self.hoverJob?.cancel() }
            else if self.inside() { self.hover(true) }
        })
        let view = NSHostingView(rootView: shelf.onHover { [weak self] entered in
            self?.hover(entered)
        })
        view.sizingOptions = []
        panel.contentView = view
        store.layoutChanged = { [weak self] in self?.placePanel() }
        store.updateBadge = { [weak self] in self?.badge() }
        store.menu = { [weak self] in self?.showOptions(fromShelf: true) }
        store.editTags = { [weak self] row in
            DispatchQueue.main.async { self?.editTags(row) }
        }
        for (action, name) in [
            (#selector(placePanel), NSApplication.didChangeScreenParametersNotification),
            (#selector(systemLocaleChanged), NSLocale.currentLocaleDidChangeNotification),
            (#selector(menuBegan), NSMenu.didBeginTrackingNotification),
            (#selector(menuEnded), NSMenu.didEndTrackingNotification)
        ] { NotificationCenter.default.addObserver(self, selector: action, name: name, object: nil) }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(wake),
                                                          name: NSWorkspace.didWakeNotification, object: nil)
        placePanel()
        badge()
        store.start()
    }

    private func updateStatusButton() {
        guard let button = item.button else { return }
        let counts = store.menuCounts
        let locale = Locale(identifier: store.localeID)
        let title = NSMutableAttributedString()
        var descriptions: [String] = []
        for kind in ActivityKind.allCases where counts[kind] > 0 {
            if title.length > 0 { title.append(NSAttributedString(string: " ")) }
            let number = counts[kind].formatted(.number.locale(locale))
            title.append(NSAttributedString(attachment: kind.statusAttachment))
            title.append(NSAttributedString(string: " " + number, attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
                .foregroundColor: kind.tint
            ]))
            descriptions.append(kind.countLabel(counts[kind]))
        }
        button.attributedTitle = title
        let label = L("SessionShelf") + " · " + (descriptions.isEmpty ? L("Em dia") : descriptions.joined(separator: ", "))
        let help = store.presentationMode == .menuBarOnly
            ? L("Passe o mouse ou clique para ver as sessões. Botão direito para opções.")
            : L("Clique para fixar ou recolher. Botão direito para opções.")
        button.toolTip = label + "\n" + help
        button.setAccessibilityLabel(label)
        button.setAccessibilityHelp(help)
    }

    private func updatePresentation() {
        hoverJob?.cancel()
        overCompactControl = false
        badge()
        placePanel()
    }

    @objc private func systemLocaleChanged() {
        if store.language == .system { store.refreshLanguage() }
    }

    @objc private func wake() { store.refresh(); placePanel() }
    @objc private func menuBegan() { menuDepth += 1; hoverJob?.cancel() }
    @objc private func menuEnded() {
        menuDepth = max(0, menuDepth - 1)
        guard menuDepth == 0 else { return }
        statusPopover?.scheduleHoverDismissal()
        if !inside() { hover(false) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if store.presentationMode == .menuBarOnly {
            statusPopover?.showList()
            return true
        }
        store.hidden = false
        store.pinned = true
        store.setExpanded(true)
        placePanel()
        return true
    }

    private func badge() {
        statusPopover?.update()
        updateStatusButton()
    }

    private func editTags(_ row: Row) {
        guard !store.privacy else { return }
        handlingMenu = true
        hoverJob?.cancel()
        if let tags = TagEditor.edit(row.tags) {
            store.apply(.tags(tags), to: row)
        }
        handlingMenu = false
        if !inside() { hover(false) }
    }

    private func editFolderRules() {
        handlingMenu = true
        hoverJob?.cancel()
        let editor = FolderSettingsPanel(rules: store.folderRules, privacy: store.privacy)
        if let changes = editor.edit() { store.setFolderRules(changes) }
        handlingMenu = false
        if !inside() { hover(false) }
    }

    @objc private func placePanel() {
        guard let panel else { return }
        guard store.presentationMode == .floating, !store.hidden else {
            if panel.isVisible { panel.orderOut(nil) }
            return
        }
        guard !panel.isDragging else { return }
        if store.expanded { overCompactControl = false }
        if let screen = panel.placementScreen { store.updateVisibleSize(screen.visibleFrame.size) }
        panel.place(size: store.expanded ? store.expandedSize : ShelfView.compactSize(for: store))
        panel.orderFrontRegardless()
    }

    private func inside() -> Bool { panel.isVisible && panel.frame.contains(NSEvent.mouseLocation) }

    private func hover(_ inside: Bool) {
        hoverJob?.cancel()
        if !inside { overCompactControl = false }
        guard store.presentationMode == .floating, !panel.isDragging, !overCompactControl, !store.pinned, !store.hidden, !handlingMenu, menuDepth == 0 else { return }
        let job = DispatchWorkItem { [weak self] in
            guard let self, self.store.presentationMode == .floating, !self.panel.isDragging, !self.overCompactControl,
                  !self.store.pinned, !self.store.hidden, !self.handlingMenu, self.menuDepth == 0,
                  self.inside() == inside else { return }
            self.store.setExpanded(inside)
        }
        hoverJob = job
        DispatchQueue.main.asyncAfter(deadline: .now() + (inside ? 0.20 : 0.47), execute: job)
    }

    @objc private func statusClick() {
        if NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true {
            showOptions(fromShelf: false, at: NSEvent.mouseLocation)
        } else if store.presentationMode == .menuBarOnly {
            let point = NSApp.currentEvent?.type == .leftMouseUp ? NSEvent.mouseLocation : nil
            statusPopover?.toggle(at: point)
        } else {
            hoverJob?.cancel()
            if store.hidden { store.toggleHidden() }
            store.pinned = !store.pinned
            store.setExpanded(store.pinned)
        }
    }

    func makeOptionsMenu() -> NSMenu {
        let menu = NSMenu()
        func option(_ title: String, _ command: String, check: Bool = false, tag: Int = 0) {
            let item = NSMenuItem(title: title, action: #selector(choose(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = command
            item.tag = tag
            item.state = check ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.sectionHeader(title: L("SessionShelf")))
        let presentation = NSMenu(title: L("Exibição"))
        let displayItem = NSMenuItem(title: presentation.title, action: nil, keyEquivalent: "")
        displayItem.submenu = presentation
        menu.addItem(displayItem)
        for mode in [PresentationMode.floating, .menuBarOnly] {
            let title = mode == .floating ? L("Faixa flutuante") : L("Somente na barra de menus")
            let choice = presentation.addItem(withTitle: title, action: #selector(choosePresentation(_:)), keyEquivalent: "")
            choice.target = self
            choice.representedObject = mode
            choice.state = store.presentationMode == mode ? .on : .off
        }
        if store.presentationMode == .floating {
            option(store.hidden ? L("Mostrar faixa") : L("Ocultar faixa"), "hidden")
            option(L("Manter painel aberto"), "pin", check: store.pinned)
            option(L("Voltar ao topo central"), "resetPosition")
        } else {
            option(L("Avisar sobre pedidos de resposta e novas mensagens nas favoritas"), "menuBarAlerts", check: store.menuBarAlertsEnabled)
        }
        option(L("Modo privado"), "privacy", check: store.privacy)
        option(L("Mostrar fechadas"), "resolved", check: store.showResolved)
        if !DesktopFocus.hasAccess { option(L("Permitir foco de janelas…"), "windowFocus") }
        option(L("Grupos por pasta…"), "folderRules")
        if store.presentationMode == .floating {
            let pageTitle = L("Sessões por página")
            let pageItem = NSMenuItem(title: pageTitle, action: nil, keyEquivalent: "")
            let sizes = NSMenu(title: pageTitle)
            for value in Store.pageSizes {
                let item = sizes.addItem(withTitle: String(value), action: #selector(choose(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = "pageSize"
                item.tag = value
                item.state = value == store.pageSize ? .on : .off
            }
            pageItem.submenu = sizes
            menu.addItem(pageItem)
        }
        menu.addItem(languageMenuItem())
        let login = SMAppService.mainApp.status
        let loginTitle = login == .requiresApproval ? L("Abrir ao iniciar sessão (requer aprovação)…") : L("Abrir ao iniciar sessão")
        option(loginTitle, "login", check: login == .enabled)
        option(L("Atualizar agora"), "refresh")
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: L("Atividade recente")))
        for (hours, title) in [(8, "Últimas 8 horas"), (24, "Últimas 24 horas"), (72, "Últimos 3 dias"), (168, "Últimos 7 dias")] {
            option(L(title), "hours", check: store.hours == hours, tag: hours)
        }
        if store.presentationMode == .floating && (NSScreen.screens.count > 1 || panel.screenID != 0) {
            menu.addItem(.separator())
            menu.addItem(.sectionHeader(title: L("Tela")))
            option(L("Principal"), "display", check: panel.screenID == 0)
            for screen in NSScreen.screens {
                let id = screen.shelfID
                option(screen.localizedName, "display", check: id == panel.screenID, tag: Int(id))
            }
        }
        menu.addItem(.separator())
        option(L("Sair do SessionShelf"), "quit")
        return menu
    }

    private func showOptions(fromShelf: Bool, at point: NSPoint? = nil) {
        guard !handlingMenu else { return }
        handlingMenu = true
        hoverJob?.cancel()
        // Closing the key popover first can deactivate the app and immediately
        // dismiss the menu. Keep it alive until AppKit finishes tracking.
        let menu = makeOptionsMenu()
        if fromShelf {
            menu.popUp(positioning: nil, at: NSPoint(x: panel.frame.maxX - 190, y: panel.frame.maxY - 32), in: nil)
        } else if let origin = statusPopover?.optionsPoint(at: point) {
            menu.popUp(positioning: nil, at: origin, in: nil)
        }
        statusPopover?.close()
        handlingMenu = false
        if !inside() { hover(false) }
    }

    private func languageMenuItem() -> NSMenuItem {
        let title = L("Idioma")
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: "globe", accessibilityDescription: title)
        let languages = NSMenu(title: title)
        for language in AppLanguage.allCases {
            let choice = NSMenuItem(title: language.displayName, action: #selector(chooseLanguage(_:)), keyEquivalent: "")
            choice.target = self
            choice.representedObject = language
            choice.state = store.language == language ? .on : .off
            languages.addItem(choice)
        }
        item.submenu = languages
        return item
    }

    @objc private func choosePresentation(_ item: NSMenuItem) {
        guard let mode = item.representedObject as? PresentationMode, mode != store.presentationMode else { return }
        if mode == .floating {
            store.hidden = false
            store.setExpanded(store.pinned)
        }
        store.presentationMode = mode
    }

    @objc private func chooseLanguage(_ item: NSMenuItem) {
        guard let language = item.representedObject as? AppLanguage else { return }
        store.language = language
    }

    private func setOpenAtLogin(_ enabled: Bool) {
        do {
            let status = try SMAppService.mainApp.setOpenAtLogin(enabled)
            if enabled && status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        } catch {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = L("Não foi possível alterar o início automático.")
            let help = L("Nos Itens de Início, use + para adicionar o SessionShelf ou − para removê-lo.")
            alert.informativeText = error is LoginItemError ? help : help + "\n\n" + error.localizedDescription
            alert.addButton(withTitle: L("Abrir Itens de Início"))
            alert.addButton(withTitle: L("Cancelar")).keyEquivalent = "\u{1b}"
            alert.window.level = .modalPanel
            alert.window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            NSApp.activate()
            if alert.runModal() == .alertFirstButtonReturn { SMAppService.openSystemSettingsLoginItems() }
        }
    }

    @objc private func choose(_ item: NSMenuItem) {
        switch item.representedObject as? String {
        case "hidden": store.toggleHidden()
        case "pin":
            if store.hidden { store.toggleHidden() }
            store.togglePin()
        case "privacy": store.privacy.toggle()
        case "resolved": store.showResolved.toggle()
        case "pageSize": store.pageSize = item.tag
        case "windowFocus": DesktopFocus.requestAccess()
        case "folderRules": DispatchQueue.main.async { [weak self] in self?.editFolderRules() }
        case "login":
            let enable = item.state != .on
            DispatchQueue.main.async { [weak self] in self?.setOpenAtLogin(enable) }
        case "menuBarAlerts": store.menuBarAlertsEnabled.toggle()
        case "refresh": store.refresh()
        case "hours": store.hours = item.tag
        case "display": panel.screenID = UInt32(item.tag); placePanel()
        case "resetPosition": panel.resetPosition(); placePanel()
        case "quit": NSApp.terminate(nil)
        default: break
        }
    }
}

private extension ActivityKind {
    /// Draw at the menu bar's scale. The digit and its mark share the same
    /// appearance-aware color, while the base stack remains a template image.
    var statusAttachment: NSTextAttachment {
        let attachment = NSTextAttachment()
        switch self {
        case .reply, .unread:
            let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(paletteColors: [tint]))
            image?.isTemplate = false
            attachment.image = image
            attachment.bounds = self == .reply
                ? NSRect(x: 0, y: -2, width: 14, height: 13)
                : NSRect(x: 0, y: 1, width: 8, height: 8)
        case .running:
            attachment.image = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
                let arc = NSBezierPath()
                arc.appendArc(withCenter: NSPoint(x: rect.midX, y: rect.midY),
                              radius: 4.8, startAngle: 48, endAngle: 350)
                arc.lineWidth = 1.8
                arc.lineCapStyle = .round
                self.tint.setStroke()
                arc.stroke()
                return true
            }
            attachment.bounds = NSRect(x: 0, y: -2, width: 12, height: 12)
        }
        return attachment
    }
}
