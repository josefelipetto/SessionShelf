import AppKit
import SwiftUI
import ShelfCore

@MainActor
struct MenuSessionsView: View {
    @ObservedObject var store: Store
    var attentionID: String? = nil
    let openSession: (Row) -> Void
    let showOptions: () -> Void
    let showAll: () -> Void
    var openLink: ((Row) -> Void)? = nil
    var sizeChanged: (NSSize) -> Void = { _ in }

    @State private var hoveredID: String?
    static let width: CGFloat = 340
    private static let headerHeight: CGFloat = 40
    private static let rowHeight: CGFloat = 48
    private static let listInset: CGFloat = 5
    private static let alertRowHeight: CGFloat = 84
    private static let allSessionsHeight: CGFloat = 32
    private static let feedbackHeight: CGFloat = 62

    static func size(for store: Store, attentionID: String?) -> NSSize {
        let contentHeight: CGFloat
        if let attentionID, store.menuRows.contains(where: { $0.id == attentionID }) {
            contentHeight = alertRowHeight + allSessionsHeight + 1
        } else {
            contentHeight = rowHeight * CGFloat(max(1, min(6, store.menuRows.count)))
        }
        let feedback = feedbackText(store) == nil ? 0 : feedbackHeight + 1
        return NSSize(width: width, height: headerHeight + 1 + 2 * listInset + contentHeight + feedback)
    }

    var body: some View {
        let attention = attentionID.flatMap { id in store.menuRows.first { $0.id == id } }
        let size = Self.size(for: store, attentionID: attentionID)
        VStack(spacing: 0) {
            HStack {
                Text(attention?.activity?.label ?? "SessionShelf")
                    .font(.headline)
                Spacer()
                Button(action: showOptions) {
                    Image(systemName: "gearshape").frame(width: 27, height: 27)
                }
                .help(L("Opções do SessionShelf"))
                .accessibilityLabel(L("Opções do SessionShelf"))
            }
            .padding(.leading, 15).padding(.trailing, 8)
            .frame(height: Self.headerHeight)
            Divider().frame(height: 1)

            if let attention {
                sessionRow(attention, preview: true).padding(.vertical, Self.listInset)
                Divider().frame(height: 1)
                Button(action: showAll) {
                    HStack {
                        Text(L("Ver todas as sessões"))
                        Spacer()
                        Image(systemName: "chevron.right")
                    }
                    .padding(.horizontal, 15)
                    .frame(height: Self.allSessionsHeight)
                    .contentShape(Rectangle())
                }
                .font(.callout)
            } else if store.menuRows.isEmpty {
                Text(store.loading ? L("Buscando sessões locais…") : L("Nenhuma sessão visível"))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: Self.rowHeight + 2 * Self.listInset)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(store.menuRows) { row in sessionRow(row, preview: false) }
                    }
                }
                .padding(.vertical, Self.listInset)
            }
            if let feedback = Self.feedbackText(store) {
                Divider().frame(height: 1)
                Text(feedback).font(.callout).lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 15).frame(height: Self.feedbackHeight)
                    .help(feedback)
            }
        }
        .frame(width: size.width, height: size.height)
        .buttonStyle(.plain)
        .environment(\.locale, Locale(identifier: store.localeID))
        .onChange(of: size) { _, size in sizeChanged(size) }
    }

    private static func feedbackText(_ store: Store) -> String? {
        if let notice = store.notice { return notice }
        if let warning = store.readWarning { return warning }
        return store.saveError ? L("Não foi possível ler as decisões locais.") : nil
    }

    private func sessionRow(_ row: Row, preview: Bool) -> some View {
        let session = row.session
        let title = store.privacy || session.title.isEmpty
            ? session.provider.name + " · " + String(session.externalID.suffix(4)) : session.title
        let folder = store.privacy ? "" : (session.directory as NSString).lastPathComponent
        let source = session.terminal == nil ? L("Aplicativo") : L("Terminal")
        let context = [row.activityLabel, session.provider.name, folder].filter { !$0.isEmpty }.joined(separator: " · ")
        let message = store.privacy ? L("Títulos e mensagens ocultos no modo privado.") : session.message
        let summary = [title, context, source, row.isFavorite ? L("Favorita") : "", preview ? message : ""]
            .filter { !$0.isEmpty }.joined(separator: ", ")

        return HStack(spacing: 0) {
            if row.activity == .unread {
                UnreadButton(title: title) { store.markRead(row) }
                    .padding(.leading, 8)
            }
            Button { openSession(row) } label: {
                HStack(spacing: 9) {
                    if row.activity != .unread {
                        SessionStateMark(stage: row.stage, activity: row.activity)
                            .frame(width: 26, height: 26)
                            .background(row.activity == nil ? Color(white: 0.16) : Color.primary.opacity(0.07),
                                        in: RoundedRectangle(cornerRadius: 7))
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 4) {
                            if row.isFavorite {
                                Image(systemName: "star.fill").font(.caption2).foregroundStyle(.secondary)
                            }
                            Text(title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                        }
                        HStack(spacing: 4) {
                            Image(systemName: session.terminal == nil ? "macwindow" : "terminal")
                            Text(context).lineLimit(1)
                        }
                        .font(.caption).foregroundStyle(.secondary)
                        if preview && !message.isEmpty {
                            Text(message).font(.callout).lineLimit(2)
                        }
                    }
                    Spacer(minLength: 2)
                    Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(.secondary)
                }
                .padding(.leading, row.activity == .unread ? 9 : 8)
                .padding(.trailing, 8)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(summary)
            .accessibilityHint(L("Abrir sessão"))
            .help(summary)
            if store.menuResumeID == row.id {
                Button { store.copy(row) } label: {
                    Image(systemName: "doc.on.doc").frame(width: 26, height: 28)
                }
                .accessibilityLabel(L("Copiar comando de retomada") + " · " + title)
                .help(L("Copiar comando de retomada"))
            }
        }
        .frame(height: preview ? Self.alertRowHeight : Self.rowHeight)
        .background(hoveredID == row.id ? Color.primary.opacity(0.08) : .clear,
                    in: RoundedRectangle(cornerRadius: 7))
        .contentShape(Rectangle())
        .contextMenu {
            MarkReadMenuItem(store: store, row: row)
            FavoriteMenuItem(store: store, row: row)
            if row.session.deepLink != nil, let openLink {
                Button(L("Abrir pelo link")) { openLink(row) }
            }
            if row.stage == .resolved {
                Button(L("Reabrir")) { store.apply(.reopen, to: row) }
            } else if row.activity == nil && row.session.hasAssistantMessage {
                Button(L("Fechar")) { store.apply(.resolve, to: row) }
            }
        }
        .onHover { hovering in
            if hovering { hoveredID = row.id }
            else if hoveredID == row.id { hoveredID = nil }
        }
        .padding(.horizontal, 6)
    }
}

private struct UnreadButton: View {
    let title: String
    let markRead: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: markRead) {
            SwiftUI.Group {
                if hovered {
                    Image(systemName: "envelope.open")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color(nsColor: ActivityKind.unread.tint))
                } else {
                    ActivityMark(kind: .unread)
                }
            }
            .frame(width: 26, height: 26)
            .background(Color.primary.opacity(hovered ? 0.14 : 0.07), in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .onHover { hovered = $0 }
        .help(L("Marcar como lida"))
        .accessibilityLabel(L("Marcar como lida") + " · " + title)
    }
}
