import AppKit
import ShelfCore

@MainActor
enum TagEditor {
    static func edit(_ tags: [String]) -> [String]? {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = L("Etiquetas da sessão")
        alert.informativeText = L("Separe as etiquetas por vírgulas. Deixe o campo vazio para remover todas.")
        let save = alert.addButton(withTitle: L("Salvar"))
        save.keyEquivalent = "\r"
        let cancel = alert.addButton(withTitle: L("Cancelar"))
        cancel.keyEquivalent = "\u{1b}"

        let field = TagField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        field.placeholderString = L("Revisão, API, próximos passos")
        field.setAccessibilityLabel(L("Etiquetas"))
        field.stringValue = tags.joined(separator: ", ")
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.lineBreakMode = .byClipping
        field.delegate = field
        field.save = save
        field.cancel = cancel
        alert.accessoryView = field

        // The shelf is a floating, nonactivating panel. The editor must own
        // keyboard focus even when the menu was opened over a full-screen app.
        let window = alert.window
        window.level = .modalPanel
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.initialFirstResponder = field
        NSApp.activate()
        alert.layout()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(field)
        field.selectText(nil)
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return (field.currentEditor()?.string ?? field.stringValue)
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    // An accessory application has no standard Edit menu to route shortcuts.
    private final class TagField: NSTextField, NSTextFieldDelegate {
        weak var save: NSButton?
        weak var cancel: NSButton?

        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
            guard modifiers == .command, let editor = currentEditor() else {
                return super.performKeyEquivalent(with: event)
            }
            switch event.charactersIgnoringModifiers {
            case "a": editor.selectAll(nil)
            case "c": editor.copy(nil)
            case "v": editor.paste(nil)
            case "x": editor.cut(nil)
            default: return super.performKeyEquivalent(with: event)
            }
            return true
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard !textView.hasMarkedText() else { return false }
            switch selector {
            case #selector(NSResponder.insertNewline(_:)): save?.performClick(nil)
            case #selector(NSResponder.cancelOperation(_:)): cancel?.performClick(nil)
            default: return false
            }
            return true
        }
    }
}
