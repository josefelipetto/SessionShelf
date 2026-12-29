import AppKit
import SwiftUI
import ShelfCore

/// AppKit can leave a status window parked above a display while it reports
/// isVisible. Use the full screen frame because visibleFrame excludes the bar.
enum MenuBarPlacement {
    static func isVisible(icon: NSRect, on screen: NSRect) -> Bool {
        !icon.isEmpty && abs(icon.maxY - screen.maxY) <= 2
            && screen.insetBy(dx: -2, dy: -2).contains(icon)
    }

    // Only called for a pointer event delivered to the status item. During the
    // fullscreen menu bar animation its window can already be offscreen.
    static func interactionIcon(at point: NSPoint, on screen: NSRect, icons: [NSRect],
                                barHeight: CGFloat) -> NSRect? {
        guard point.x >= screen.minX, point.x < screen.maxX, point.y <= screen.maxY,
              point.y >= screen.maxY - barHeight - 2 else { return nil }
        if let icon = icons.first(where: {
            isVisible(icon: $0, on: screen) && $0.insetBy(dx: -2, dy: -2).contains(point)
        }) { return icon }
        let x = max(screen.minX, min(point.x - 1, screen.maxX - 2))
        return NSRect(x: x, y: screen.maxY - barHeight, width: 2, height: barHeight)
    }

    static func fits(_ panel: NSRect, below icon: NSRect, on screen: NSRect) -> Bool {
        isVisible(icon: icon, on: screen) && !panel.isEmpty
            && abs(panel.maxY - icon.minY) <= 8
            && panel.minX <= icon.midX && panel.maxX >= icon.midX
            && screen.insetBy(dx: -1, dy: -1).contains(panel)
    }
}

/// Shows the same session list for pointer, keyboard and accessibility actions.
@MainActor
final class StatusShelfPopover: NSObject, NSPopoverDelegate {
    private let store: Store
    private weak var anchor: NSStatusBarButton?
    private let canPresent: () -> Bool
    private let showOptions: () -> Void
    private let popover = NSPopover()
    private var hoverJob: DispatchWorkItem?
    private var dismissJob: DispatchWorkItem?
    private var retryJob: DispatchWorkItem?
    private var listRetry: DispatchWorkItem?
    private struct Placement {
        let display: UInt32
        let icon: NSRect
    }
    private var currentPlacement: Placement?

    // An NSPopover follows its parent window. AppKit moves the status item
    // between displays when the menu bar retracts. Keep a stationary parent
    // for the lifetime of this presentation, without intercepting any clicks.
    private lazy var attachment: NSPanel = {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        return panel
    }()
    private var pendingAlerts: [String] = []
    private var overButton = false
    private var overContent = false
    private var staysOpen = false
    private var returnFocusOnClose = false
    private(set) var attentionID: String?
    var isShown: Bool { popover.isShown }

    init(store: Store, anchor: NSStatusBarButton, canPresent: @escaping () -> Bool,
         showOptions: @escaping () -> Void) {
        self.store = store
        self.anchor = anchor
        self.canPresent = canPresent
        self.showOptions = showOptions
        super.init()
        popover.animates = false
        popover.behavior = .transient
        popover.delegate = self
        anchor.addTrackingArea(NSTrackingArea(rect: .zero,
                                              options: [.inVisibleRect, .activeAlways, .mouseEnteredAndExited],
                                              owner: self, userInfo: nil))
        for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification,
                     NSWindow.didChangeScreenNotification, NSApplication.didChangeScreenParametersNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(layoutChanged), name: name, object: nil)
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(layoutChanged), name: name, object: nil)
        }
    }

    @objc func mouseEntered(with event: NSEvent) { buttonHover(true, at: NSEvent.mouseLocation) }
    @objc func mouseExited(with event: NSEvent) { buttonHover(false) }

    func buttonHover(_ entered: Bool, at point: NSPoint? = nil) {
        overButton = entered
        hoverJob?.cancel()
        guard store.presentationMode == .menuBarOnly, canPresent() else { return }
        if entered {
            dismissJob?.cancel()
            // Capture before the delay. Never replace a disappearing local icon
            // with the copy on the other display.
            let origin = placement(at: point)
            guard !isShown || attentionID != nil || currentPlacement?.display != origin?.display else { return }
            let job = DispatchWorkItem { [weak self] in
                // The two copies can have different widths during a badge update.
                guard let self, self.overButton, let target = origin ?? self.placement(at: point) else { return }
                self.show(attentionID: nil, staysOpen: false, at: target)
            }
            hoverJob = job
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: job)
        } else {
            scheduleHoverDismissal()
        }
    }

    func contentHover(_ entered: Bool) {
        overContent = entered
        if entered { dismissJob?.cancel() }
        else { scheduleHoverDismissal() }
    }

    func toggle(at point: NSPoint? = nil) {
        let target = placement(at: point)
        if isShown && staysOpen && (point == nil || currentPlacement?.display == target?.display) {
            close()
        } else {
            showList(retries: 4, target: target, point: point)
        }
    }

    func showList() { showList(retries: 4, target: currentPlacement) }

    private func showList(retries: Int, target: Placement?, point: NSPoint? = nil) {
        listRetry?.cancel()
        listRetry = nil
        guard store.presentationMode == .menuBarOnly, canPresent() else { return }
        guard let site = target ?? placement(at: point), show(attentionID: nil, staysOpen: true, at: site) else {
            // An explicit reopen can precede the first menu bar layout on wake.
            guard retries > 0 else { return }
            let job = DispatchWorkItem { [weak self] in
                self?.showList(retries: retries - 1, target: target, point: point)
            }
            listRetry = job
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: job)
            return
        }
        // Only an explicit open takes keyboard focus. Hover and alerts leave
        // typing in the foreground app, even while the popover is visible.
        if !NSApp.isActive {
            returnFocusOnClose = true
            NSApp.activate()
        }
        popover.contentViewController?.view.window?.makeKey()
    }

    func showAttention(_ row: Row) {
        guard alertsEnabled, row.qualifiesForMenuAlert else { return }
        // The observed row refreshes in place if a new result arrives during its preview.
        if row.id == attentionID {
            if !overButton && !overContent && !staysOpen { scheduleDismissal(after: 5) }
            return
        }
        guard !pendingAlerts.contains(row.id) else { return }
        pendingAlerts.append(row.id)
        presentNextAlert()
    }

    private var alertsEnabled: Bool {
        store.presentationMode == .menuBarOnly && store.menuBarAlertsEnabled
    }

    private var visibleIcons: [NSView] {
        guard let anchor, !anchor.isHiddenOrHasHiddenAncestor, let primary = anchor.window else { return [] }
        let copies = NSApp.windows.filter {
            $0 !== primary && $0 !== attachment && $0.level == .statusBar
                && abs($0.frame.width - primary.frame.width) <= 1
        }
        return ([anchor as NSView] + copies.compactMap(\.contentView)).filter { view in
            guard let window = view.window, window.isVisible, let screen = window.screen,
                  !view.isHiddenOrHasHiddenAncestor, !view.bounds.isEmpty else { return false }
            return MenuBarPlacement.isVisible(icon: window.frame, on: screen.frame)
        }
    }

    // Alerts and keyboard reopens have no originating pointer event.
    var visibleAnchor: NSView? {
        let icons = visibleIcons
        let pointer = NSEvent.mouseLocation
        return icons.first { $0.window?.screen?.frame.contains(pointer) == true } ?? icons.first
    }

    private func placement(at point: NSPoint?) -> Placement? {
        guard let point else {
            guard let icon = visibleAnchor?.window, let screen = icon.screen else { return nil }
            return Placement(display: screen.shelfID, icon: icon.frame)
        }
        let icons = visibleIcons.compactMap { $0.window?.frame }
        for screen in NSScreen.screens {
            let height = max(NSStatusBar.system.thickness, screen.safeAreaInsets.top,
                             min(48, screen.frame.maxY - screen.visibleFrame.maxY),
                             anchor?.window?.frame.height ?? 0)
            if let rect = MenuBarPlacement.interactionIcon(at: point, on: screen.frame,
                                                          icons: icons, barHeight: height) {
                return Placement(display: screen.shelfID, icon: rect)
            }
        }
        return nil
    }

    func optionsPoint(at point: NSPoint?) -> NSPoint? {
        let site = point == nil ? (currentPlacement ?? placement(at: nil)) : placement(at: point)
        guard let icon = site?.icon else { return nil }
        return NSPoint(x: icon.minX, y: icon.minY - 4)
    }

    @objc private func layoutChanged(_ notification: Notification) {
        guard isShown else { return }
        if let window = notification.object as? NSWindow, window.level != .statusBar { return }
        // AppKit moves the status item and the popover in separate steps.
        DispatchQueue.main.async { [weak self] in self?.checkPosition() }
    }

    private func checkPosition() {
        guard isShown, canPresent() else { return }
        if let site = currentPlacement, let screen = screen(for: site),
           let frame = popover.contentViewController?.view.window?.frame {
            if MenuBarPlacement.fits(frame, below: site.icon, on: screen.frame) { return }
            if position(at: site) { return }
        }
        // No usable icon during a display transition. Keep an outstanding
        // alert queued until the menu bar returns.
        if let id = attentionID, !pendingAlerts.contains(id) { pendingAlerts.insert(id, at: 0) }
        close()
    }

    private func screen(for site: Placement) -> NSScreen? {
        NSScreen.screens.first {
            $0.shelfID == site.display && MenuBarPlacement.isVisible(icon: site.icon, on: $0.frame)
        }
    }

    private func position(at site: Placement) -> Bool {
        guard let screen = screen(for: site), let view = attachment.contentView else { return false }
        currentPlacement = site
        let frame = NSRect(x: site.icon.midX - 1, y: site.icon.minY - 2, width: 2, height: 2)
        if attachment.frame != frame { attachment.setFrame(frame, display: false) }
        if !attachment.isVisible { attachment.orderFrontRegardless() }
        popover.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
        guard isShown, let panel = popover.contentViewController?.view.window?.frame else { return false }
        return MenuBarPlacement.fits(panel, below: site.icon, on: screen.frame)
    }

    private func presentNextAlert() {
        guard !pendingAlerts.isEmpty, !isShown, retryJob == nil, alertsEnabled else { return }
        // A failed scan retains cached rows. Wait for fresh data from that
        // provider without holding up requests from the other one.
        let ready = Set(store.menuRows.lazy.filter {
            $0.qualifiesForMenuAlert && !self.store.errors.contains($0.session.provider)
        }.map(\.id))
        guard !overButton, listRetry == nil, canPresent(),
              let id = pendingAlerts.first(where: ready.contains) else {
            // Visibility can change without a new session update.
            scheduleNextAlert(after: 1)
            return
        }
        guard let site = placement(at: nil), show(attentionID: id, staysOpen: false, at: site) else {
            attentionID = nil
            scheduleNextAlert(after: 1)
            return
        }
        pendingAlerts.removeAll { $0 == id }
        scheduleDismissal(after: 5)
    }

    private func scheduleNextAlert(after delay: TimeInterval) {
        guard !pendingAlerts.isEmpty, retryJob == nil else { return }
        let job = DispatchWorkItem { [weak self] in
            self?.retryJob = nil
            self?.presentNextAlert()
        }
        retryJob = job
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: job)
    }

    @discardableResult
    private func show(attentionID: String?, staysOpen: Bool, at site: Placement) -> Bool {
        guard store.presentationMode == .menuBarOnly, canPresent() else { return false }
        hoverJob?.cancel()
        dismissJob?.cancel()
        self.staysOpen = staysOpen
        if !isShown || self.attentionID != attentionID {
            self.attentionID = attentionID
            let view = MenuSessionsView(store: store, attentionID: attentionID,
                                        openSession: { [weak self] row in self?.open(row) },
                                        showOptions: { [weak self] in self?.showOptions() },
                                        showAll: { [weak self] in self?.showList() },
                                        sizeChanged: { [weak self] size in self?.resize(size) })
                .onHover { [weak self] entered in self?.contentHover(entered) }
                .onExitCommand { [weak self] in self?.close() }
            let host = NSHostingController(rootView: view)
            host.sizingOptions = []
            popover.contentViewController = host
        }
        popover.contentSize = MenuSessionsView.size(for: store, attentionID: attentionID)
        guard position(at: site) else {
            close()
            return false
        }
        return true
    }

    private func open(_ row: Row) {
        // Keep the copy/resume fallback reachable after a failed jump.
        staysOpen = true
        dismissJob?.cancel()
        store.open(row) { [weak self] opened in
            if opened {
                self?.pendingAlerts.removeAll { $0 == row.id }
                self?.close()
            } else { self?.update() }
        }
    }

    func update() {
        if !alertsEnabled {
            pendingAlerts.removeAll()
            retryJob?.cancel()
            retryJob = nil
        } else if !pendingAlerts.isEmpty {
            // Drop answered requests, read messages and removed favorites.
            let eligible = Set(store.menuRows.filter(\.qualifiesForMenuAlert).map(\.id))
            pendingAlerts.removeAll { !eligible.contains($0) }
        }
        guard isShown else { return }
        guard store.presentationMode == .menuBarOnly else { close(); return }
        if let attentionID, !alertsEnabled || !store.menuRows.contains(where: { $0.id == attentionID && $0.qualifiesForMenuAlert }) {
            close()
            return
        }
        resize(MenuSessionsView.size(for: store, attentionID: attentionID))
    }

    private func resize(_ size: NSSize) {
        if isShown && popover.contentSize != size { popover.contentSize = size }
    }

    func scheduleHoverDismissal() {
        guard isShown, !overButton, !overContent, !staysOpen else { return }
        // A brief gap lets the pointer cross the menu bar and the popover arrow.
        scheduleDismissal(after: attentionID == nil ? 0.45 : 5)
    }

    private func scheduleDismissal(after delay: TimeInterval) {
        dismissJob?.cancel()
        let job = DispatchWorkItem { [weak self] in
            guard let self, self.canPresent(), !self.overButton, !self.overContent, !self.staysOpen else { return }
            self.close()
        }
        dismissJob = job
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: job)
    }

    func close() {
        listRetry?.cancel()
        listRetry = nil
        hoverJob?.cancel()
        dismissJob?.cancel()
        if isShown { popover.close() }
        else { clearPlacement() }
    }

    private func clearPlacement() {
        currentPlacement = nil
        attachment.orderOut(nil)
    }

    func popoverDidClose(_ notification: Notification) {
        hoverJob?.cancel()
        dismissJob?.cancel()
        attentionID = nil
        clearPlacement()
        staysOpen = false
        overContent = false
        if returnFocusOnClose && NSApp.isActive { NSApp.deactivate() }
        returnFocusOnClose = false
        // Let AppKit finish closing the old popover before reusing it.
        scheduleNextAlert(after: 0.2)
    }
}
