import AppKit
import ApplicationServices
import OSLog
import ShelfCore

/// Claude may create a new window for a continuation URL even if the same
/// conversation is already visible. Only a stopped app should receive that URL.
enum DesktopFocus {
    // Keep titles, IDs, paths and message content out of the system log.
    private static let log = Logger(subsystem: "com.josefelipetto.SessionShelf", category: "DesktopFocus")
    enum Result: Equatable {
        case notRunning, focused, needsPermission, notFound, unconfirmed
    }

    static var hasAccess: Bool { AXIsProcessTrusted() }

    @MainActor static func requestAccess() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    @MainActor static func openLink(_ provider: Provider, _ url: URL, _ finish: @escaping (String?) -> Void) {
        // Recheck just before dispatch in case Claude started during the lookup.
        if provider == .claude, !runningApps(provider).isEmpty {
            finish(L("Não foi possível confirmar a conversa. Confira a barra lateral do Claude."))
            return
        }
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

    @MainActor private static func runningApps(_ provider: Provider) -> [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: provider.bundleID)
            .filter { !$0.isTerminated }
    }

    @MainActor static func focus(_ provider: Provider, _ locator: DesktopLocator) async -> Result {
        let apps = runningApps(provider)
        guard let app = apps.first else { return .notRunning }
        guard apps.count == 1 else { return .notFound }
        guard !Task.isCancelled else { return .unconfirmed }
        // Activation can bring the existing app forward even when macOS denies
        // access to its windows. Never infer a successful jump from that alone.
        activate(app)
        guard hasAccess else { return .needsPermission }

        let pid = app.processIdentifier
        let lookup = Task.detached(priority: .userInitiated) { () -> WindowTarget? in
            let deadline = ContinuousClock.now + .seconds(3)
            if let match = WindowTarget.find(pid: pid, locator: locator, deadline: deadline) { return match }
            // Electron can publish its sidebar asynchronously on the first AX request.
            guard !Task.isCancelled, .now + .milliseconds(120) < deadline else { return nil }
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return nil }
            return WindowTarget.find(pid: pid, locator: locator, deadline: deadline)
        }
        let target = await withTaskCancellationHandler {
            await lookup.value
        } onCancel: {
            lookup.cancel()
        }
        guard !Task.isCancelled, !app.isTerminated else { return .unconfirmed }
        guard let target else {
            log.info("No unique window or sidebar match")
            return .notFound
        }
        guard target.matches(locator) || target.link?.matches(locator) == true else {
            log.info("Selection changed before activation")
            return .notFound
        }
        activate(app)
        target.raise()
        var selected = false
        for _ in 0..<20 {
            guard !Task.isCancelled, !app.isTerminated else { return .unconfirmed }
            if app.isActive && target.isFocused {
                if target.matches(locator) {
                    log.info("Focus confirmed, used sidebar: \(selected)")
                    return .focused
                }
                if !selected, let link = target.link {
                    // Revalidate after activation: a row may have been recycled or renamed.
                    guard link.matches(locator) else { return .notFound }
                    let result = AXUIElementPerformAction(link.element, kAXPressAction as CFString)
                    log.info("Sidebar press: \(result.rawValue)")
                    switch result {
                    case .success: selected = true
                    case .actionUnsupported, .invalidUIElement: return .notFound
                    default: return .unconfirmed
                    }
                }
            }
            try? await Task.sleep(for: .milliseconds(65))
        }
        log.info("Focus timed out, active: \(app.isActive), selected: \(selected)")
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
        var link: SidebarLink?

        static func find(pid: pid_t, locator: DesktopLocator, deadline: ContinuousClock.Instant) -> Self? {
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 0.2)
            guard let windows = attribute(app, kAXWindowsAttribute) as? [AXUIElement] else { return nil }
            let targets = windows.map { WindowTarget(app: app, window: $0) }
            let metadata = targets.map { $0.metadata }
            switch locator.match(metadata) {
            case .window(let index):
                return targets[index]
            case .ambiguous:
                return nil
            case .missing:
                break
            }

            // Enabling Electron's accessibility tree can invalidate previously
            // acquired elements. Retry with fresh windows if that happens.
            if attribute(app, "AXManualAccessibility") as? Bool != true {
                AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
            }
            let current = attribute(app, kAXFocusedWindowAttribute)
            var ordered = targets
            if let current, let index = targets.firstIndex(where: { CFEqual($0.window, current) }) {
                ordered.insert(ordered.remove(at: index), at: 0)
            }
            for var target in ordered {
                guard !Task.isCancelled, .now < deadline else { return nil }
                if let link = SidebarLink.find(in: target.window, locator: locator, deadline: deadline) {
                    target.link = link
                    return target
                }
            }
            return nil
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
                  let values = result as? [Any], values.count == keys.count else {
                return .init(title: Self.attribute(window, kAXTitleAttribute) as? String ?? "")
            }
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

    /// Only Claude's own sidebar links are eligible for AXPress. Never follow links
    /// from the chat, artifacts, nested documents, search results or a menu.
    private struct SidebarLink {
        let element: AXUIElement
        let options: AXUIElement?

        private struct Node {
            let element: AXUIElement
            let role: String
            let label: String
            let url: String?
            let identifier: String?

            init?(_ element: AXUIElement, inSidebar: Bool = true) {
                AXUIElementSetMessagingTimeout(element, 0.12)
                let keys = [kAXRoleAttribute, kAXTitleAttribute, kAXDescriptionAttribute,
                            kAXURLAttribute, kAXIdentifierAttribute]
                var result: CFArray?
                guard AXUIElementCopyMultipleAttributeValues(element, keys as CFArray, [], &result) == .success,
                      let attrs = result as? [Any], attrs.count == keys.count,
                      let role = attrs[0] as? String else { return nil }
                self.element = element
                self.role = role
                let title = attrs[1] as? String ?? ""
                let name = title.isEmpty ? (attrs[2] as? String ?? "") : title
                if inSidebar, name.isEmpty, role == "AXLink" {
                    label = WindowTarget.attribute(element, kAXValueAttribute) as? String ?? ""
                } else {
                    label = name
                }
                url = (attrs[3] as? URL)?.absoluteString ?? attrs[3] as? String
                identifier = attrs[4] as? String
            }
        }

        func matches(_ locator: DesktopLocator) -> Bool {
            guard let node = Node(element), node.role == "AXLink" else { return false }
            return locator.sidebarItem(label: node.label, options: options.flatMap { Node($0)?.label },
                                       url: node.url, identifier: node.identifier) != nil
        }

        static func find(in window: AXUIElement, locator: DesktopLocator,
                         deadline: ContinuousClock.Instant) -> Self? {
            let containers = [kAXGroupRole, kAXScrollAreaRole, kAXSplitGroupRole, kAXListRole, kAXOutlineRole]
            var pending = [(window, 0, false)]
            var enteredDocument = false
            var visited = 0
            var foundSidebar = false, links = 0, urls = 0, missing = 0
            var matches: [(Self, DesktopLocator.Window)] = []
            defer {
                let expired = ContinuousClock.now >= deadline
                log.info("Document: \(enteredDocument), sidebar: \(foundSidebar), nodes: \(visited), skipped: \(missing), links: \(links), URLs: \(urls), matches: \(matches.count), expired: \(expired)")
            }
            while let (parent, depth, inSidebar) = pending.popLast() {
                guard !Task.isCancelled, .now < deadline, visited < 400 else { return nil }
                guard depth < 16,
                      let children = WindowTarget.attribute(parent, kAXChildrenAttribute) as? [AXUIElement],
                      children.count <= 400 else { continue }
                var nodes = [Node]()
                for child in children {
                    guard !Task.isCancelled, .now < deadline, visited < 400 else { return nil }
                    visited += 1
                    if let node = Node(child, inSidebar: inSidebar) { nodes.append(node) }
                    else { missing += 1 }
                }
                if inSidebar {
                    for (index, node) in nodes.enumerated() where node.role == "AXLink" {
                        links += 1
                        if node.url?.isEmpty == false { urls += 1 }
                        let sibling = nodes.dropFirst(index + 1).first
                        let options = sibling?.role == kAXPopUpButtonRole ? sibling : nil
                        if let row = locator.sidebarItem(label: node.label, options: options?.label,
                                                         url: node.url, identifier: node.identifier) {
                            matches.append((Self(element: node.element, options: options?.element), row))
                        }
                    }
                }
                if !inSidebar, let sidebar = nodes.first(where: {
                    containers.contains($0.role) && ["sidebar", "barra lateral"].contains(
                        $0.label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
                }) {
                    foundSidebar = true
                    pending = [(sidebar.element, depth + 1, true)]
                } else if !inSidebar && !enteredDocument, let root = nodes.first(where: { $0.role == "AXWebArea" }) {
                    enteredDocument = true
                    pending = [(root.element, depth + 1, false)]
                } else {
                    // Stay in the app shell until we find the sidebar. Skip named panes
                    // (including the chat and artifacts), nested documents and controls.
                    for node in nodes.reversed() where containers.contains(node.role) {
                        if inSidebar || node.label.isEmpty || (!enteredDocument && depth == 0) {
                            pending.append((node.element, depth + 1, inSidebar))
                        }
                    }
                }
            }
            guard case let .window(index) = locator.match(matches.map { $0.1 }) else { return nil }
            return matches[index].0
        }
    }
}
