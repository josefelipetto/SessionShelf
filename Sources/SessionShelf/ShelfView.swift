import SwiftUI
import ShelfCore

extension Stage {
    var color: Color {
        switch self {
        case .waiting: return Color(red: 1, green: 0.71, blue: 0.32)
        case .failed: return Color(red: 1, green: 0.46, blue: 0.49)
        case .mine: return Color(red: 0.88, green: 0.66, blue: 1)
        case .review: return Color(red: 0.68, green: 0.73, blue: 1)
        case .running: return Color(red: 0.37, green: 0.86, blue: 0.82)
        case .idle: return .white.opacity(0.65)
        case .resolved: return Color(red: 0.54, green: 0.83, blue: 0.53)
        }
    }
    var symbol: String {
        switch self {
        case .waiting: return "questionmark.bubble.fill"
        case .failed: return "exclamationmark.triangle.fill"
        case .mine: return "bookmark.fill"
        case .review: return "text.badge.checkmark"
        case .running: return "arrow.triangle.2.circlepath"
        case .idle: return "pause.circle"
        case .resolved: return "checkmark.circle.fill"
        }
    }
}

struct ShelfView: View {
    @ObservedObject var store: Store
    static let small = NSSize(width: 402, height: 36)
    static let large = NSSize(width: 688, height: 254)
    let cellRadius: CGFloat = 12
    private let panel = Color(red: 0.086, green: 0.094, blue: 0.128)
    private let quiet = Color.white.opacity(0.67)

    var body: some View {
        let size = store.expanded ? Self.large : Self.small
        VStack(spacing: 0) {
            if store.expanded {
                header.frame(height: 42)
                if store.cards.isEmpty { empty }
                else {
                    cards.frame(height: 99)
                    if let focused = store.selection {
                        detail(focused).padding(.top, 9)
                    }
                }
            } else {
                compact
            }
        }
        .padding(.horizontal, store.expanded ? 12 : 10)
        .frame(width: size.width, height: size.height, alignment: .top)
        .background(panel)
        .clipShape(RoundedRectangle(cornerRadius: store.expanded ? 19 : 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: store.expanded ? 19 : 16, style: .continuous)
            .strokeBorder(.white.opacity(0.15), lineWidth: 1))
        .foregroundStyle(.white)
        .font(.system(size: 12))
        .buttonStyle(.plain)
        .environment(\.colorScheme, .dark)
    }

    private var count: some View {
        HStack(spacing: 6) {
            Image(systemName: store.errors.isEmpty && !store.saveError ? "rectangle.stack.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(store.errors.isEmpty && !store.saveError ? (store.rows.first?.stage.color ?? quiet) : .orange)
            Text(store.loading ? "Lendo…" : store.pending == 0 ? "Em dia" : "\(store.pending) pendente\(store.pending == 1 ? "" : "s")")
                .font(.system(size: 12, weight: .semibold)).monospacedDigit()
        }.fixedSize()
    }

    private var compact: some View {
        HStack(spacing: 7) {
            Button { store.setExpanded(true) } label: {
                if let area = store.area {
                    Label("\(area.rawValue) · \(store.pending)", systemImage: "line.3.horizontal.decrease.circle")
                        .font(.system(size: 12, weight: .semibold)).fixedSize()
                } else { count }
            }.help("Mostrar fila")
            Rectangle().fill(.white.opacity(0.16)).frame(width: 1, height: 14)
            if store.rows.isEmpty {
                Text(store.loading ? "Buscando sessões locais" : "Nenhuma sessão visível")
                    .font(.system(size: 11)).foregroundStyle(quiet)
            }
            ForEach(store.rows.prefix(7)) { row in
                Button { store.open(row) } label: {
                    Image(systemName: row.stage.symbol)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(row.stage.color)
                        .frame(width: 20, height: 20)
                        .background(row.stage.color.opacity(0.14), in: RoundedRectangle(cornerRadius: 6))
                }
                .help(displayTitle(row) + " · " + row.stage.label)
                .accessibilityLabel(displayTitle(row) + ", " + row.stage.label)
            }
            if store.rows.count > 7 { Text("+\(store.rows.count - 7)").font(.system(size: 11)).foregroundStyle(quiet) }
            Spacer(minLength: 0)
            icon("chevron.down", "Expandir e fixar") { store.togglePin() }
        }.frame(height: Self.small.height)
    }

    private var header: some View {
        HStack(spacing: 8) {
            count
            Spacer(minLength: 0)
            HStack(spacing: 2) {
                filter("Todas", nil)
                filter("Trabalho", .work)
                filter("Pessoal", .personal)
                if store.hasOther || store.area == .other { filter("Outras", .other) }
            }.padding(2).background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))
            Spacer(minLength: 0)
            if store.pages > 1 {
                icon("chevron.left", "Página anterior") { store.changePage(-1) }.disabled(store.page == 0)
                Text("\(store.page + 1)/\(store.pages)").monospacedDigit().font(.system(size: 11)).foregroundStyle(quiet)
                icon("chevron.right", "Próxima página") { store.changePage(1) }.disabled(store.page == store.pages - 1)
            }
            icon(store.privacy ? "eye.slash.fill" : "eye", "Ocultar ou mostrar títulos e mensagens") { store.privacy.toggle() }
            icon(store.pinned ? "pin.fill" : "pin", store.pinned ? "Desafixar" : "Manter aberto") { store.togglePin() }
            icon("ellipsis.circle", "Opções do SessionShelf") { store.menu() }
            icon("chevron.up", "Recolher") { store.pinned = false; store.setExpanded(false) }
        }
    }

    private func filter(_ title: String, _ area: Area?) -> some View {
        Button { store.area = area } label: {
            Text(title).font(.system(size: 11, weight: .medium)).fixedSize()
                .padding(.horizontal, 9).padding(.vertical, 4)
                .foregroundStyle(store.area == area ? .white : quiet)
                .background(store.area == area ? Color.white.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 6))
        }
    }

    private func icon(_ name: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.system(size: 12, weight: .medium))
                .frame(width: 18, height: 24).contentShape(Rectangle())
        }.help(label).accessibilityLabel(label)
    }

    private func displayTitle(_ row: Row) -> String {
        if store.privacy || row.session.title.isEmpty {
            return row.session.provider.name + " · " + String(row.session.externalID.suffix(4))
        }
        return row.session.title
    }

    private var cards: some View {
        HStack(spacing: 8) {
            ForEach(store.cards) { row in
                let active = store.selection?.id == row.id
                let color = row.stage.color
                Button { store.open(row) } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 5) {
                            Image(systemName: row.stage.symbol)
                            Text(row.stage.label).fontWeight(.semibold)
                            Spacer(minLength: 2)
                            if row.mine && row.stage != .mine { Image(systemName: "bookmark.fill") }
                            TimelineView(.periodic(from: .now, by: 60)) { clock in
                                Text(age(row.session.updatedAt, now: clock.date)).font(.system(size: 10))
                                    .monospacedDigit().foregroundStyle(quiet)
                            }
                        }.foregroundStyle(color).font(.system(size: 11))
                        Text(displayTitle(row)).font(.system(size: 13, weight: .semibold))
                            .lineLimit(2).truncationMode(.tail).multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Spacer(minLength: 0)
                        HStack(spacing: 5) {
                            Image(systemName: row.session.terminal == nil ? "macwindow" : "terminal")
                            Text(row.session.provider.name)
                            Spacer(minLength: 1)
                            Image(systemName: "arrow.up.right")
                        }.font(.system(size: 11)).foregroundStyle(quiet)
                    }.padding(10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .background(color.opacity(active ? 0.15 : 0.065), in: RoundedRectangle(cornerRadius: cellRadius))
                        .overlay(RoundedRectangle(cornerRadius: cellRadius)
                            .strokeBorder(active ? color.opacity(0.85) : .white.opacity(0.07), lineWidth: 1))
                        .contentShape(Rectangle())
                }
                .onHover { inside in if inside { store.select(row) } }
                .contextMenu { context(row) }
                .accessibilityLabel(displayTitle(row) + ", " + row.stage.label + ", " + row.session.provider.name)
            }
        }
    }

    private func age(_ when: Date, now: Date) -> String {
        let minutes = Int(max(0, now.timeIntervalSince(when)) / 60)
        if minutes < 1 { return "agora" }
        if minutes < 60 { return "\(minutes) min" }
        if minutes < 1440 { return "\(minutes / 60) h" }
        return "\(minutes / 1440) d"
    }

    private func detail(_ row: Row) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Text(row.group.rawValue)
                if !store.privacy && !row.session.directory.isEmpty {
                    Text("·")
                    Text((row.session.directory as NSString).lastPathComponent).lineLimit(1).truncationMode(.middle)
                }
                Text("·")
                Text(row.session.terminal == nil ? "Aplicativo" : "Terminal")
                Spacer(minLength: 4)
                if store.saveError { Text("Erro ao ler decisões").foregroundStyle(.orange) }
                else if !store.errors.isEmpty { Text(warning).foregroundStyle(.orange) }
                else if store.showResolved { Text("Incluindo resolvidas") }
            }.font(.system(size: 11, weight: .medium)).foregroundStyle(quiet).padding(.horizontal, 2)
            Text(store.notice ?? preview(row)).lineLimit(2).multilineTextAlignment(.leading)
                .font(.system(size: 13)).lineSpacing(1)
                .frame(maxWidth: .infinity, minHeight: 34, alignment: .topLeading)
                .padding(.horizontal, 2)
            HStack(spacing: 7) {
                action("Abrir", "arrow.up.right", prominent: true) { store.open(row) }
                if row.session.resumeCommand != nil {
                    action("Copiar retomada", "doc.on.doc", prominent: store.showResume) { store.copy(row) }
                }
                Spacer(minLength: 2)
                if row.stage == .resolved {
                    action("Reabrir", "arrow.uturn.backward") { store.apply(.reopen, to: row) }
                } else {
                    action(row.mine ? "Tirar de Comigo" : "Comigo", row.mine ? "bookmark.fill" : "bookmark") {
                        store.apply(row.mine ? .release : .take, to: row)
                    }.help("Manter esta sessão na fila mesmo após o período selecionado")
                    if row.stage != .running {
                        action("Resolver", "checkmark") { store.apply(.resolve, to: row) }
                            .help("Marcar apenas nesta fila. Uma resposta nova volta a aparecer.")
                    }
                }
                Menu { context(row) } label: { Image(systemName: "ellipsis") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().frame(width: 25)
                    .help("Grupo e opções da sessão").accessibilityLabel("Opções da sessão")
            }
        }.padding(.horizontal, 2)
    }

    private func action(_ name: String, _ symbol: String, prominent: Bool = false, _ work: @escaping () -> Void) -> some View {
        Button(action: work) {
            Label(name, systemImage: symbol).font(.system(size: 11.5, weight: .medium)).fixedSize()
                .foregroundStyle(prominent ? panel : Color.white)
                .padding(.horizontal, 10).frame(height: 27)
                .background(prominent ? Color.white.opacity(0.94) : .white.opacity(0.095), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    @ViewBuilder private func context(_ row: Row) -> some View {
        Button("Abrir sessão") { store.open(row) }
        if row.session.resumeCommand != nil { Button("Copiar comando de retomada") { store.copy(row) } }
        Divider()
        ForEach(Area.allCases, id: \.self) { area in
            Button { store.apply(.assign(area), to: row) } label: {
                if area == row.group { Label(area.rawValue, systemImage: "checkmark") }
                else { Text(area.rawValue) }
            }
        }
        Button("Usar pasta para definir grupo") { store.apply(.assign(nil), to: row) }
    }

    private func preview(_ row: Row) -> String {
        if store.privacy { return "Títulos e mensagens ocultos no modo privado." }
        if !row.session.message.isEmpty { return row.session.message }
        switch row.stage {
        case .waiting: return "A sessão precisa da sua resposta."
        case .running: return "O agente está trabalhando."
        case .failed: return "O agente encontrou um erro. Abra a sessão para conferir."
        default: return "Sem mensagem disponível para prévia."
        }
    }

    private var warning: String { "Falha na leitura de " + store.errors.map(\.name).joined(separator: " e ") }
    private var empty: some View {
        VStack(spacing: 10) {
            Image(systemName: store.loading ? "hourglass" : "checkmark.circle")
                .font(.system(size: 26)).foregroundStyle(quiet)
            Text(store.loading ? "Buscando sessões locais…" : "Nenhuma sessão nesta seleção.")
                .font(.system(size: 14, weight: .medium))
            if !store.errors.isEmpty { Text(warning).foregroundStyle(.orange) }
            else if store.saveError { Text("Não foi possível ler as decisões locais.").foregroundStyle(.orange) }
            else { Text("Período de \(store.hours) horas · Claude Code e Codex").foregroundStyle(quiet) }
            if !store.loading {
                action("Todas, incluindo resolvidas", "rectangle.stack") { store.area = nil; store.showResolved = true }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
