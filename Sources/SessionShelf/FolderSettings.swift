import AppKit
import SwiftUI
import ShelfCore

@MainActor
final class FolderSettingsPanel: NSPanel, NSWindowDelegate {
    private var result: FolderRules?

    init(rules: FolderRules, privacy: Bool) {
        super.init(contentRect: NSRect(origin: .zero, size: FolderSettingsView.size),
                   styleMask: [.titled, .closable], backing: .buffered, defer: false)
        title = "SessionShelf"
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        level = .modalPanel
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        delegate = self
        let editor = FolderSettingsView(draft: rules, privacy: privacy,
            selectFolders: { [weak self] group, accept in self?.choose(group, accept: accept) },
            finish: { [weak self] rules in self?.finish(rules) })
        contentView = NSHostingView(rootView: editor)
    }

    func edit() -> FolderRules? {
        center()
        NSApp.activate()
        NSApp.runModal(for: self)
        orderOut(nil)
        return result
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        finish(nil)
        return false
    }

    private func finish(_ rules: FolderRules?) {
        result = rules
        if NSApp.modalWindow === self { NSApp.stopModal() }
    }

    private func choose(_ group: Area, accept: @escaping ([URL]) -> Void) {
        let picker = NSOpenPanel()
        picker.title = group.label
        picker.prompt = L("Adicionar")
        picker.canChooseFiles = false
        picker.canChooseDirectories = true
        picker.canCreateDirectories = false
        picker.allowsMultipleSelection = true
        picker.beginSheetModal(for: self) { response in
            if response == .OK { accept(picker.urls) }
        }
    }
}

struct FolderSettingsView: View {
    static let size = NSSize(width: 540, height: 482)
    @State var draft: FolderRules
    let privacy: Bool
    let selectFolders: (Area, @escaping ([URL]) -> Void) -> Void
    let finish: (FolderRules?) -> Void
    @State private var showPaths = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "folder.badge.gearshape")
                    .font(.system(size: 30)).foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 3) {
                    Text(L("Grupos por pasta")).font(.title2.bold())
                    Text(L("Cada regra inclui as subpastas. A pasta mais específica tem prioridade."))
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            VStack(spacing: 0) {
                if draft.entries.isEmpty {
                    VStack(spacing: 7) {
                        Image(systemName: "folder.badge.plus").font(.system(size: 26)).foregroundStyle(.secondary)
                        Text(L("Nenhuma pasta configurada")).font(.headline)
                        Text(L("Adicione pastas de trabalho ou pessoais para organizar suas sessões."))
                            .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 22)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(spacing: 0) {
                                ForEach(Array(draft.entries.enumerated()), id: \.element.id) { index, rule in
                                    if index != 0 { Divider().padding(.leading, 45) }
                                    folderRow(rule, index: index).id(rule.id)
                                }
                            }
                        }
                        .onChange(of: draft.entries.count) { old, new in
                            if new > old, let last = draft.entries.last {
                                proxy.scrollTo(last.id, anchor: .bottom)
                            }
                        }
                    }
                }
                Divider()
                HStack(spacing: 12) {
                    addButton(.work)
                    addButton(.personal)
                    Spacer()
                    if privacy {
                        Toggle(L("Mostrar caminhos"), isOn: $showPaths).controlSize(.small)
                    }
                }
                .padding(10)
                .background(.quaternary.opacity(0.35))
            }
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary))
            VStack(alignment: .leading, spacing: 4) {
                Toggle(L("Classificar automaticamente as pastas sem regra"), isOn: $draft.inferUnmatched)
                Text(L("Desmarque para deixar essas sessões sem grupo."))
                    .font(.callout).foregroundStyle(.secondary).padding(.leading, 20)
            }
            Divider()
            HStack(spacing: 10) {
                Text(L("A escolha manual de uma sessão tem prioridade sobre as regras."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                Button(L("Cancelar")) { finish(nil) }.keyboardShortcut(.cancelAction)
                Button(L("Salvar")) { finish(draft) }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func addButton(_ group: Area) -> some View {
        Button {
            selectFolders(group) { urls in
                for url in urls { draft.assign(url.path, to: group) }
            }
        } label: {
            Label(L(group == .work ? "Pasta de trabalho…" : "Pasta pessoal…"), systemImage: "plus")
        }
    }

    private func folderRow(_ rule: FolderRules.Rule, index: Int) -> some View {
        let hidden = privacy && !showPaths
        let path = hidden ? L("Pasta %d", index + 1) : (rule.path as NSString).abbreviatingWithTildeInPath
        let title = hidden ? path : (path as NSString).lastPathComponent
        return HStack(spacing: 10) {
            Image(systemName: rule.group == .work ? "briefcase.fill" : "house.fill")
                .font(.system(size: 15)).foregroundStyle(rule.group == .work ? Color.blue : Color.teal)
                .frame(width: 23)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.medium)
                if !hidden { Text(path).font(.caption).foregroundStyle(.secondary) }
            }
            .lineLimit(1).truncationMode(.middle)
            .frame(maxWidth: .infinity, alignment: .leading)
            .help(path)
            Picker(L("Grupo da pasta"), selection: Binding(
                get: { rule.group }, set: { draft.assign(rule.path, to: $0) }
            )) {
                Text(Area.work.label).tag(Area.work)
                Text(Area.personal.label).tag(Area.personal)
            }.labelsHidden().frame(width: 118)
            Button { draft.remove(rule.path) } label: {
                Image(systemName: "minus.circle").font(.system(size: 15))
                    .frame(width: 22, height: 24).contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(.secondary)
            .help(L("Remover regra")).accessibilityLabel(L("Remover regra") + " · " + path)
        }
        .padding(.horizontal, 12).frame(height: 49)
    }
}
