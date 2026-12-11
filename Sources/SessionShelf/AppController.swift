import AppKit
import SwiftUI
import ShelfCore

final class ShelfPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class AppController: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let store = Store()
    private var item: NSStatusItem!
    private var panel: ShelfPanel!
    private var hoverJob: DispatchWorkItem?
    private var handlingMenu = false
    private var menuDepth = 0
    private let defaults = UserDefaults.standard
    private var screenID: UInt32 {
        get { UInt32(clamping: defaults.integer(forKey: "screen")) }
        set { defaults.set(Int(newValue), forKey: "screen") }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName: "rectangle.stack.fill", accessibilityDescription: "SessionShelf")
        item.button?.imagePosition = .imageLeading
        item.button?.target = self
        item.button?.action = #selector(statusClick)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        item.button?.toolTip = "SessionShelf · Clique para fixar ou recolher. Botão direito para opções."
        panel = ShelfPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered, defer: false)
        panel.title = "SessionShelf"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovable = false
        panel.acceptsMouseMovedEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let view = NSHostingView(rootView: ShelfView(store: store).onHover { [weak self] entered in
            self?.hover(entered)
        })
        view.sizingOptions = []
        panel.contentView = view
        store.layoutChanged = { [weak self] in self?.placePanel() }
        store.updateBadge = { [weak self] in self?.badge() }
        store.menu = { [weak self] in self?.showOptions(fromShelf: true) }
        for (action, name) in [
            (#selector(placePanel), NSApplication.didChangeScreenParametersNotification),
            (#selector(menuBegan), NSMenu.didBeginTrackingNotification),
            (#selector(menuEnded), NSMenu.didEndTrackingNotification)
        ] { NotificationCenter.default.addObserver(self, selector: action, name: name, object: nil) }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(wake),
                                                          name: NSWorkspace.didWakeNotification, object: nil)
        placePanel()
        store.start()
    }

    @objc private func wake() { store.refresh(); placePanel() }
    @objc private func menuBegan() { menuDepth += 1; hoverJob?.cancel() }
    @objc private func menuEnded() {
        menuDepth = max(0, menuDepth - 1)
        if menuDepth == 0 && !inside() { hover(false) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        store.hidden = false
        store.pinned = true
        store.setExpanded(true)
        placePanel()
        return true
    }

    private func badge() {
        let n = store.globalPending.count
        item.button?.title = n > 0 ? " \(n)" : ""
        item.button?.contentTintColor = store.globalPending.first.map { NSColor($0.stage.color) }
    }

    private func displayNumber(_ screen: NSScreen) -> UInt32 {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    @objc private func placePanel() {
        guard let panel else { return }
        if store.hidden { panel.orderOut(nil); return }
        let monitors = NSScreen.screens
        guard let screen = monitors.first(where: { displayNumber($0) == screenID }) ?? monitors.first else { return }
        let rect = screen.visibleFrame
        let size = store.expanded ? ShelfView.large : ShelfView.small
        let frame = NSRect(x: round(rect.midX - size.width / 2), y: rect.maxY - size.height - 4,
                           width: size.width, height: size.height)
        panel.setFrame(frame, display: true, animate: false)
        panel.orderFrontRegardless()
    }

    private func inside() -> Bool { panel.frame.contains(NSEvent.mouseLocation) }

    private func hover(_ inside: Bool) {
        hoverJob?.cancel()
        guard !store.pinned, !store.hidden, !handlingMenu, menuDepth == 0 else { return }
        let job = DispatchWorkItem { [weak self] in
            guard let self, !self.store.pinned, !self.store.hidden, !self.handlingMenu, self.menuDepth == 0,
                  self.inside() == inside else { return }
            self.store.setExpanded(inside)
        }
        hoverJob = job
        DispatchQueue.main.asyncAfter(deadline: .now() + (inside ? 0.20 : 0.47), execute: job)
    }

    @objc private func statusClick() {
        if NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true {
            showOptions(fromShelf: false)
        } else {
            hoverJob?.cancel()
            if store.hidden { store.toggleHidden() }
            store.pinned = !store.pinned
            store.setExpanded(store.pinned)
        }
    }

    private func showOptions(fromShelf: Bool) {
        let menu = NSMenu()
        func option(_ title: String, _ command: String, check: Bool = false, tag: Int = 0) {
            let item = NSMenuItem(title: title, action: #selector(choose(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = command
            item.tag = tag
            item.state = check ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.sectionHeader(title: "SessionShelf"))
        option(store.hidden ? "Mostrar faixa" : "Ocultar faixa", "hidden")
        option("Manter painel aberto", "pin", check: store.pinned)
        option("Modo privado", "privacy", check: store.privacy)
        option("Mostrar resolvidas", "resolved", check: store.showResolved)
        option("Atualizar agora", "refresh")
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "Atividade recente"))
        for (hours, title) in [(8, "Últimas 8 horas"), (24, "Últimas 24 horas"), (72, "Últimos 3 dias"), (168, "Últimos 7 dias")] {
            option(title, "hours", check: store.hours == hours, tag: hours)
        }
        if NSScreen.screens.count > 1 || screenID != 0 {
            menu.addItem(.separator())
            menu.addItem(.sectionHeader(title: "Tela"))
            option("Principal", "display", check: screenID == 0)
            for screen in NSScreen.screens {
                let id = displayNumber(screen)
                option(screen.localizedName, "display", check: id == screenID, tag: Int(id))
            }
        }
        menu.addItem(.separator())
        option("Sair do SessionShelf", "quit")
        handlingMenu = true
        hoverJob?.cancel()
        if fromShelf {
            menu.popUp(positioning: nil, at: NSPoint(x: panel.frame.maxX - 190, y: panel.frame.maxY - 32), in: nil)
        } else if let button = item.button {
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.minY - 4), in: button)
        }
        handlingMenu = false
        if !inside() { hover(false) }
    }

    @objc private func choose(_ item: NSMenuItem) {
        switch item.representedObject as? String {
        case "hidden": store.toggleHidden()
        case "pin":
            if store.hidden { store.toggleHidden() }
            store.togglePin()
        case "privacy": store.privacy.toggle()
        case "resolved": store.showResolved.toggle()
        case "refresh": store.refresh()
        case "hours": store.hours = item.tag
        case "display": screenID = UInt32(item.tag); placePanel()
        case "quit": NSApp.terminate(nil)
        default: break
        }
    }
}
