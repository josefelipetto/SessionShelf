import AppKit
import ShelfCore
import SwiftUI

extension NSScreen {
    var shelfID: UInt32 {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}

final class ShelfPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    private let defaults: UserDefaults
    private var position: ShelfPosition?
    private var grabOffset: NSPoint?
    private var moved = false
    var isDragging: Bool { grabOffset != nil }
    var dragChanged: () -> Void = {}

    var screenID: UInt32 {
        get { UInt32(clamping: defaults.integer(forKey: "screen")) }
        set { defaults.set(Int(newValue), forKey: "screen") }
    }
    var placementScreen: NSScreen? {
        let screens = NSScreen.screens
        return screens.first(where: { $0.shelfID == screenID }) ?? screens.first
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: "shelfPosition") {
            position = try? JSONDecoder().decode(ShelfPosition.self, from: data)
        }
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        // Only the grip and header gaps start a drag. AppKit must leave the
        // buttons alone and let us select the destination display on release.
        isMovable = false
        isReleasedWhenClosed = false
        acceptsMouseMovedEvents = true
    }

    func resetPosition() {
        defaults.removeObject(forKey: "shelfPosition")
        position = nil
    }

    func place(size: NSSize) {
        guard !isDragging, let target = placementScreen else { return }
        let bounds = target.visibleFrame
        let size = NSSize(width: min(size.width, bounds.width), height: min(size.height, bounds.height))
        let initial = NSRect(x: round(bounds.midX - size.width / 2), y: max(bounds.minY, bounds.maxY - size.height - 4),
                             width: size.width, height: size.height)
        setFrame(position?.frame(size: size, in: bounds) ?? initial, display: true, animate: false)
    }

    func isDragHandle(at pointInWindow: NSPoint) -> Bool {
        guard let root = contentView else { return false }
        if root.hitTest(pointInWindow) is ShelfDragRegion.Region { return true }
        // Some SwiftUI hosts report themselves as the hit on a represented
        // NSView. Only fall back to the visible geometry of actual drag grips.
        func containsGrip(_ view: NSView) -> Bool {
            guard !view.isHidden && view.alphaValue > 0 else { return false }
            if view is ShelfDragRegion.Region {
                return view.bounds.intersection(view.visibleRect).contains(view.convert(pointInWindow, from: nil))
            }
            return view.subviews.contains(where: containsGrip)
        }
        return containsGrip(root)
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, isDragHandle(at: event.locationInWindow) {
            grabOffset = event.locationInWindow
            moved = false
            dragChanged()
            return
        }
        guard let grabOffset, event.type == .leftMouseDragged || event.type == .leftMouseUp else {
            super.sendEvent(event)
            return
        }
        let pointer = convertPoint(toScreen: event.locationInWindow)
        let origin = NSPoint(x: (pointer.x - grabOffset.x).rounded(), y: (pointer.y - grabOffset.y).rounded())
        if !moved && event.type == .leftMouseDragged {
            moved = hypot(origin.x - frame.minX, origin.y - frame.minY) >= 2
        }
        if moved { setFrameOrigin(origin) }
        guard event.type == .leftMouseUp else { return }
        self.grabOffset = nil
        if moved, let target = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? screen {
            let dropped = ShelfPosition(frame: frame, in: target.visibleFrame)
            screenID = target.shelfID
            position = dropped
            defaults.set(try? JSONEncoder().encode(dropped), forKey: "shelfPosition")
        }
        place(size: frame.size)
        dragChanged()
    }
}

/// Uses the first click even when another app is active. Once the drag starts,
/// the panel keeps tracking it independently of SwiftUI's view updates.
struct ShelfDragRegion: NSViewRepresentable {
    final class Region: NSView {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    }

    func makeNSView(context: Context) -> Region { Region() }
    func updateNSView(_ view: Region, context: Context) {}
}
