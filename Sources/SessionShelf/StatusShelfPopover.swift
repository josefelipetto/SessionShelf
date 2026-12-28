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
    private weak var currentAnchor: NSView?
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

    @objc func mouseEntered(with event: NSEvent) { buttonHover(true) }
    @objc func mouseExited(with event: NSEvent) { buttonHover(false) }

    func buttonHover(_ entered: Bool) {
        overButton = entered
        hoverJob?.cancel()
        guard store.presentationMode == .menuBarOnly, canPresent() else { return }
        if entered {
            dismissJob?.cancel()
            guard !isShown || attentionID != nil else { return }
            let job = DispatchWorkItem { [weak self] in
                guard let self, self.overButton else { return }
                self.show(attentionID: nil, staysOpen: false)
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

    func toggle() {
        if isShown && staysOpen { close() }
        else { showList() }
    }

    func showList() { showList(retries: 4) }

    private func showList(retries: Int) {
        listRetry?.cancel()
        listRetry = nil
        guard store.presentationMode == .menuBarOnly, canPresent() else { return }
        guard show(attentionID: nil, staysOpen: true) else {
            // An explicit reopen can precede the first menu bar layout on wake.
            guard retries > 0 else { return }
            let job = DispatchWorkItem { [weak self] in self?.showList(retries: retries - 1) }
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

    // One status item, with a separate window for each display. Use the same
    // selection for an alert, hover, click, app reopen and the options menu.
    var visibleAnchor: NSView? {
        guard let anchor, !anchor.isHiddenOrHasHiddenAncestor, let primary = anchor.window else { return nil }
        let copies = NSApp.windows.filter {
            $0 !== primary && $0.level == .statusBar && abs($0.frame.width - primary.frame.width) <= 1
        }
        let views = ([anchor as NSView] + copies.compactMap(\.contentView)).filter { view in
            guard let window = view.window, window.isVisible, let screen = window.screen,
                  !view.isHiddenOrHasHiddenAncestor, !view.bounds.isEmpty else { return false }
            return MenuBarPlacement.isVisible(icon: window.frame, on: screen.frame)
        }
        let pointer = NSEvent.mouseLocation
        return views.first { $0.window?.screen?.frame.contains(pointer) == true } ?? views.first
    }

    @objc private func layoutChanged(_ notification: Notification) {
        guard isShown else { return }
        if let window = notification.object as? NSWindow, window.level != .statusBar { return }
        // AppKit moves the status item and the popover in separate steps.
        DispatchQueue.main.async { [weak self] in self?.checkPosition() }
    }

    private func checkPosition() {
        guard isShown, canPresent() else { return }
        if anchor?.isHiddenOrHasHiddenAncestor == false, let currentAnchor, let icon = currentAnchor.window, icon.isVisible,
           !currentAnchor.isHiddenOrHasHiddenAncestor, let screen = icon.screen,
           let frame = popover.contentViewController?.view.window?.frame,
           MenuBarPlacement.fits(frame, below: icon.frame, on: screen.frame) { return }
        if let anchor = visibleAnchor, position(on: anchor) { return }
        // No usable icon during a display transition. Keep an outstanding
        // alert queued until the menu bar returns.
        if let id = attentionID, !pendingAlerts.contains(id) { pendingAlerts.insert(id, at: 0) }
        close()
    }

    private func position(on anchor: NSView) -> Bool {
        guard let icon = anchor.window, let screen = icon.screen else { return false }
        currentAnchor = anchor
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
        guard isShown, let frame = popover.contentViewController?.view.window?.frame else { return false }
        return MenuBarPlacement.fits(frame, below: icon.frame, on: screen.frame)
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
        guard show(attentionID: id, staysOpen: false) else {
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
    private func show(attentionID: String?, staysOpen: Bool) -> Bool {
        guard store.presentationMode == .menuBarOnly, canPresent(),
              let anchor = visibleAnchor else { return false }
        hoverJob?.cancel()
        dismissJob?.cancel()
        self.staysOpen = staysOpen
        if !isShown || self.attentionID != attentionID {
            self.attentionID = attentionID
            let view = MenuSessionsView(store: store, attentionID: attentionID,
                                        openSession: { [weak self] row in self?.open(row) },
                                        showOptions: { [weak self] in self?.showOptions() },
                                        showAll: { [weak self] in self?.showList() },
                                        openLink: { [weak self] row in self?.open(row, usingLink: true) },
                                        sizeChanged: { [weak self] size in self?.resize(size) })
                .onHover { [weak self] entered in self?.contentHover(entered) }
                .onExitCommand { [weak self] in self?.close() }
            let host = NSHostingController(rootView: view)
            host.sizingOptions = []
            popover.contentViewController = host
        }
        popover.contentSize = MenuSessionsView.size(for: store, attentionID: attentionID)
        guard position(on: anchor) else {
            close()
            return false
        }
        return true
    }

    private func open(_ row: Row, usingLink: Bool = false) {
        // Keep the copy/resume fallback reachable after a failed jump.
        staysOpen = true
        dismissJob?.cancel()
        store.open(row, usingLink: usingLink) { [weak self] opened in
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
    }

    func popoverDidClose(_ notification: Notification) {
        hoverJob?.cancel()
        dismissJob?.cancel()
        attentionID = nil
        currentAnchor = nil
        staysOpen = false
        overContent = false
        if returnFocusOnClose && NSApp.isActive { NSApp.deactivate() }
        returnFocusOnClose = false
        // Let AppKit finish closing the old popover before reusing it.
        scheduleNextAlert(after: 0.2)
    }
}
