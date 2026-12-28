import AppKit
import ApplicationServices
import ShelfCore

/// A running application must never be sent a continuation URL as a side
/// effect of an unsuccessful window lookup. Only an explicit command may do so.
enum DesktopFocus {
    enum Result: Equatable {
        case notRunning, focused, needsPermission, unconfirmed
    }

    static var hasAccess: Bool { AXIsProcessTrusted() }

    @MainActor static func requestAccess() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    @MainActor static func openLink(_ provider: Provider, _ url: URL, _ finish: @escaping (String?) -> Void) {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: provider.bundleID) else {
            finish(L("O aplicativo ou o link desta conversa não está disponível."))
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = false
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: configuration) { _, error in
            DispatchQueue.main.async {
                finish(error == nil ? nil : L("Não foi possível abrir a conversa."))
            }
        }
    }

    @MainActor static func focus(_ provider: Provider, _ locator: DesktopLocator) async -> Result {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: provider.bundleID)
            .filter { !$0.isTerminated }
        guard let app = apps.first else { return .notRunning }
        guard apps.count == 1 else { return .unconfirmed }
        guard hasAccess else { return .needsPermission }

        let pid = app.processIdentifier
        let target = await Task.detached(priority: .userInitiated) {
            WindowTarget.find(pid: pid, locator: locator)
        }.value
        // Keep the popover and its recovery actions visible on a failed lookup.
        guard !Task.isCancelled, !app.isTerminated, let target else { return .unconfirmed }
        activate(app)
        // Check again after activating. A chat can change during the lookup.
        guard target.matches(locator) else { return .unconfirmed }
        target.raise()
        for _ in 0..<8 {
            if Task.isCancelled || app.isTerminated { return .unconfirmed }
            if app.isActive && target.isFocused && target.matches(locator) { return .focused }
            try? await Task.sleep(for: .milliseconds(55))
        }
        return .unconfirmed
    }

    @MainActor private static func activate(_ app: NSRunningApplication) {
        if app.isHidden { _ = app.unhide() }
        if !app.isActive {
            if NSApp.isActive { NSApp.yieldActivation(to: app) }
            _ = app.activate(options: [])
        }
    }

    // AX references are immutable handles. Discovery runs off the main thread,
    // then the main actor uses the selected pair for a single user-initiated jump.
    private struct WindowTarget: @unchecked Sendable {
        let app: AXUIElement
        let window: AXUIElement

        static func find(pid: pid_t, locator: DesktopLocator) -> Self? {
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 0.2)
            guard let windows = attribute(app, kAXWindowsAttribute) as? [AXUIElement] else { return nil }
            let targets = windows.map { WindowTarget(app: app, window: $0) }
            let metadata = targets.map { $0.metadata }
            guard case let .window(index) = locator.match(metadata) else { return nil }
            return targets[index]
        }

        static func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
            return value
        }

        var metadata: DesktopLocator.Window {
            AXUIElementSetMessagingTimeout(window, 0.12)
            let keys = [kAXTitleAttribute, kAXDocumentAttribute, kAXURLAttribute, kAXIdentifierAttribute]
            var result: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(window, keys as CFArray, [], &result) == .success,
                  let values = result as? [Any], values.count == keys.count else { return .init(title: "") }
            func string(_ index: Int) -> String? {
                (values[index] as? URL)?.absoluteString ?? values[index] as? String
            }
            return .init(title: string(0) ?? "", document: string(1), url: string(2), identifier: string(3))
        }

        func matches(_ locator: DesktopLocator) -> Bool { locator.match([metadata]) == .window(0) }

        func raise() {
            if Self.attribute(window, kAXMinimizedAttribute) as? Bool == true {
                AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            }
            AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
            AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        }

        var isFocused: Bool {
            guard let focused = Self.attribute(app, kAXFocusedWindowAttribute) else { return false }
            return CFEqual(focused, window) && Self.attribute(window, kAXMinimizedAttribute) as? Bool != true
        }
    }
}
