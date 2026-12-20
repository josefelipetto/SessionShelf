import AppKit
import SwiftUI
import ShelfCore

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

    func showList() {
        show(attentionID: nil, staysOpen: true)
        guard isShown else { return }
        // Only an explicit open takes keyboard focus. Hover and alerts leave
        // typing in the foreground app, even while the popover is visible.
        if !NSApp.isActive {
            returnFocusOnClose = true
            NSApp.activate()
        }
        popover.contentViewController?.view.window?.makeKey()
    }

    func showAttention(_ row: Row) {
        guard store.menuBarAlertsEnabled, !isShown, !overButton, row.stage == .waiting,
              let anchor, let window = anchor.window, window.isVisible, let screen = window.screen else { return }
        // An auto-hidden menu bar parks the status item offscreen. AppKit would
        // place an unanchored alert at the edge of the desktop in that case.
        let frame = window.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        guard screen.frame.contains(NSPoint(x: frame.midX, y: frame.midY)) else { return }
        show(attentionID: row.id, staysOpen: false)
        if isShown { scheduleDismissal(after: 5) }
    }

    private func show(attentionID: String?, staysOpen: Bool) {
        guard store.presentationMode == .menuBarOnly, canPresent(), let anchor, anchor.window != nil else { return }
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
        if !isShown {
            popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
        }
    }

    private func open(_ row: Row) {
        // Keep the copy/resume fallback reachable after a failed jump.
        staysOpen = true
        dismissJob?.cancel()
        store.open(row) { [weak self] opened in
            if opened { self?.close() }
            else { self?.update() }
        }
    }

    func update() {
        guard isShown else { return }
        if let attentionID, !store.menuRows.contains(where: { $0.id == attentionID && $0.stage == .waiting }) {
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
        scheduleDismissal(after: 0.45)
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
        hoverJob?.cancel()
        dismissJob?.cancel()
        if isShown { popover.close() }
    }

    func popoverDidClose(_ notification: Notification) {
        hoverJob?.cancel()
        dismissJob?.cancel()
        attentionID = nil
        staysOpen = false
        overContent = false
        if returnFocusOnClose && NSApp.isActive { NSApp.deactivate() }
        returnFocusOnClose = false
    }
}
