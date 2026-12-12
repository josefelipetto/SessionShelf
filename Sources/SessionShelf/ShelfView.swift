import SwiftUI
import ShelfCore

extension Stage {
    var color: Color {
        switch self {
        case .waiting: return Color(red: 0.40, green: 0.72, blue: 1.0)
        case .failed: return Color(red: 1, green: 0.46, blue: 0.49)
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
        case .review: return "text.badge.checkmark"
        case .running: return "arrow.triangle.2.circlepath"
        case .idle: return "pause.circle"
        case .resolved: return "checkmark.circle.fill"
        }
    }
}

struct ShelfView: View {
    @ObservedObject var store: Store
    var compactGripHover: (Bool) -> Void = { _ in }
    @GestureState private var cardDrag: CardDrag?
    private let cardGap: CGFloat = 8
    private struct CardDrag: Equatable {
        var target: String?
        var after = false
    }
    static let small = NSSize(width: 446, height: 36)
    static let large = NSSize(width: 748, height: 278)
    let cellRadius: CGFloat = 12
    private let panel = Color(red: 0.086, green: 0.094, blue: 0.128)
    private let quiet = Color.white.opacity(0.67)

    var body: some View {
        let size = store.expanded ? store.expandedSize : Self.small
        VStack(spacing: 0) {
            if store.expanded {
                header.frame(height: 42)
                if store.cards.isEmpty { empty }
                else {
                    cards.frame(height: 123)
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
        .environment(\.locale, Locale(identifier: store.localeID))
        .id(store.localeID)
    }

    @ViewBuilder private func activityControls(compact: Bool) -> some View {
        let badge = store.shelfBadge
        let area = compact ? store.area : nil
        if store.processingOnly && !compact {
            Button { store.toggleProcessing() } label: {
                Label(L("Voltar"), systemImage: "chevron.left").fontWeight(.medium).fixedSize()
            }
        }
        if case .running = badge {
            processingButton(badge, area: area, primary: true)
        } else {
            if compact {
                Button { store.setExpanded(true) } label: {
                    badgeLabel(badge, area: area, primary: true)
                }
                .help(L("Mostrar fila"))
            } else {
                badgeLabel(badge, area: nil, primary: true)
            }
            if store.processingCount > 0 {
                processingButton(.running(store.processingCount), area: nil, primary: false)
            }
        }
    }

    private func badgeLabel(_ badge: ActivityBadge, area: Area?, primary: Bool) -> some View {
        let label = store.loading ? L("Lendo…") : badge.accessibilityLabel
        let text: String
        if let area, case .attention(let count) = badge {
            text = "\(area.label) · \(count)"
        } else {
            text = [area?.label, label].compactMap { $0 }.joined(separator: " · ")
        }
        let issue = primary ? readIssue : nil
        return HStack(spacing: 5) {
            Image(systemName: badge.symbol)
            Text(text).monospacedDigit()
            if issue != nil { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
        }
        .font(.system(size: primary ? 12 : 11, weight: .semibold))
        .foregroundStyle(Color(nsColor: badge.tint))
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([area?.label, label, issue]
            .compactMap { $0 }.joined(separator: " · "))
    }

    private var readIssue: String? {
        if !store.errors.isEmpty { return warning }
        return store.saveError ? L("Erro ao ler decisões") : nil
    }

    private func processingButton(_ badge: ActivityBadge, area: Area?, primary: Bool) -> some View {
        Button { store.toggleProcessing(); store.setExpanded(true) } label: {
            badgeLabel(badge, area: area, primary: primary)
                .padding(.horizontal, 7).frame(height: 22)
                .background(Color(nsColor: badge.tint).opacity(store.processingOnly ? 0.21 : 0.095),
                            in: RoundedRectangle(cornerRadius: 7))
        }
        .help(store.processingOnly ? L("Voltar à fila completa") : L("Mostrar apenas sessões processando"))
    }

    private var compactLimit: Int { store.processingCount == 0 ? 7 : 4 }

    private func summary(_ row: Row) -> String {
        let tags = store.privacy ? [] : row.tags
        let priority = row.priority == .normal ? [] : [row.priority.label]
        let favorite = row.isFavorite ? [L("Favorita")] : []
        return ([displayTitle(row), row.stage.label, row.session.provider.name, age(row.session.updatedAt, now: .now)] + favorite + priority + tags)
            .joined(separator: " · ")
    }

    private var grip: some View {
        HStack(spacing: 3) {
            ForEach(0..<2, id: \.self) { _ in
                VStack(spacing: 3) {
                    ForEach(0..<3, id: \.self) { _ in
                        Circle().frame(width: 2.5, height: 2.5)
                    }
                }
            }
        }
        .foregroundStyle(.white.opacity(0.53))
        .frame(width: 20, height: 30)
        .overlay { ShelfDragRegion() }
        .help(L("Arraste para mover a faixa"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("Arraste para mover a faixa"))
    }

    private var dragSpace: some View {
        Spacer(minLength: 0).frame(height: 30).overlay { ShelfDragRegion() }.layoutPriority(-1)
    }

    private var compact: some View {
        HStack(spacing: 6) {
            grip.onHover(perform: compactGripHover)
            activityControls(compact: true)
            Rectangle().fill(.white.opacity(0.16)).frame(width: 1, height: 14)
            if store.rows.isEmpty {
                Text(store.loading ? L("Buscando sessões locais") : L("Nenhuma sessão visível"))
                    .font(.system(size: 11)).foregroundStyle(quiet)
            }
            ForEach(store.rows.prefix(compactLimit)) { row in
                Button { store.open(row) } label: {
                    SessionStateMark(stage: row.stage)
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 20, height: 20)
                        .background(row.stage.color.opacity(0.14), in: RoundedRectangle(cornerRadius: 6))
                        .overlay(alignment: .topTrailing) {
                            if row.priority != .normal {
                                Circle().fill(row.priority.tint).frame(width: 6, height: 6)
                                    .overlay(Circle().stroke(panel, lineWidth: 1)).offset(x: 1, y: -1)
                            }
                        }
                }
                .contextMenu { context(row) }
                .help(summary(row))
                .accessibilityLabel(summary(row))
            }
            if store.rows.count > compactLimit {
                Text("+\(store.rows.count - compactLimit)").font(.system(size: 11)).foregroundStyle(quiet).fixedSize()
            }
            dragSpace
            icon("chevron.down", L("Expandir e fixar")) { store.togglePin() }
        }.frame(height: Self.small.height)
    }

    private var header: some View {
        HStack(spacing: 7) {
            grip
            activityControls(compact: false)
            dragSpace
            HStack(spacing: 2) {
                filter(L("Todas"), nil)
                filter(L("Trabalho"), .work)
                filter(L("Pessoal"), .personal)
                if store.hasOther || store.area == .other { filter(L("Outras"), .other) }
            }.padding(2).background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))
            dragSpace
            Menu {
                Section(L("Ordenar por")) {
                    ForEach(ShelfSort.allCases, id: \.self) { order in
                        Button { store.setSort(order) } label: {
                            if order == store.sort { Label(order.label, systemImage: "checkmark") }
                            else { Text(order.label) }
                        }
                    }
                }
            } label: {
                Image(systemName: "arrow.up.arrow.down").frame(width: 18, height: 24)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .help(L("Ordenar por") + " · " + store.sort.label).accessibilityLabel(L("Ordenação") + " · " + store.sort.label)
            if store.pages > 1 {
                icon("chevron.left", L("Página anterior")) { store.changePage(-1) }.disabled(store.page == 0)
                Text("\(store.page + 1)/\(store.pages)").monospacedDigit().font(.system(size: 11)).foregroundStyle(quiet).fixedSize()
                icon("chevron.right", L("Próxima página")) { store.changePage(1) }.disabled(store.page == store.pages - 1)
            }
            icon(store.privacy ? "eye.slash.fill" : "eye", L("Ocultar ou mostrar títulos e mensagens")) { store.privacy.toggle() }
            icon(store.pinned ? "pin.fill" : "pin", store.pinned ? L("Desafixar") : L("Manter aberto")) { store.togglePin() }
            icon("ellipsis.circle", L("Opções do SessionShelf")) { store.menu() }
            icon("chevron.up", L("Recolher")) { store.pinned = false; store.setExpanded(false) }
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
        GeometryReader { space in
            let slots = max(1, min(store.pageSize, store.rows.count))
            let width = max(108, floor((space.size.width - CGFloat(slots - 1) * cardGap) / CGFloat(slots)))
            ScrollViewReader { scroll in
                ScrollView(.horizontal) {
                    HStack(spacing: cardGap) {
                        ForEach(store.cards) { row in
                            Group {
                                if store.sort == .manual {
                                    GeometryReader { cell in
                                        card(row, dense: width < 150)
                                            .overlay(alignment: .trailing) {
                                                reorderHandle(row, cell: cell, viewport: space)
                                                    .padding(.trailing, width < 150 ? 6 : 8)
                                            }
                                            .overlay(alignment: cardDrag?.after == true ? .trailing : .leading) {
                                                if cardDrag?.target == row.id {
                                                    Capsule().fill(.white).frame(width: 3).padding(.vertical, 5)
                                                        .allowsHitTesting(false).accessibilityHidden(true)
                                                }
                                            }
                                    }
                                } else {
                                    card(row, dense: width < 150)
                                }
                            }
                            .frame(width: width, height: space.size.height)
                            .id(row.id)
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                .onChange(of: store.cards.map(\.id)) {
                    if store.sort == .manual, let selected = store.selection { scroll.scrollTo(selected.id) }
                }
                .onChange(of: store.page) {
                    if store.sort != .manual, let first = store.cards.first { scroll.scrollTo(first.id, anchor: .leading) }
                }
            }
        }
    }

    private func reorderHandle(_ row: Row, cell: GeometryProxy, viewport: GeometryProxy) -> some View {
        // The gesture stays inside the shelf. A session's ID never enters the drag pasteboard.
        func destination(at point: CGPoint) -> CardDrag {
            var drag = CardDrag()
            let page = store.cards
            guard viewport.frame(in: .global).contains(point),
                  let sourceIndex = page.firstIndex(where: { $0.id == row.id }) else { return drag }
            let frame = cell.frame(in: .global)
            let stride = frame.width + cardGap
            let x = point.x - frame.minX + CGFloat(sourceIndex) * stride
            guard x >= 0, x < CGFloat(page.count) * stride - cardGap else { return drag }
            let index = Int((x + cardGap / 2) / stride)
            let target = page[index]
            guard store.canMoveSession(row.id, relativeTo: target.id) else { return drag }
            drag.target = target.id
            drag.after = x - CGFloat(index) * stride >= frame.width / 2
            return drag
        }
        let drag = DragGesture(minimumDistance: 4, coordinateSpace: .global)
            .updating($cardDrag) { value, state, _ in state = destination(at: value.location) }
            .onEnded { value in
                let result = destination(at: value.location)
                if let target = result.target { _ = store.moveSession(row.id, relativeTo: target, after: result.after) }
            }
        return Image(systemName: "line.3.horizontal")
            .font(.system(size: 12, weight: .semibold)).foregroundStyle(quiet)
            .frame(width: 22, height: 24).contentShape(Rectangle()).gesture(drag)
            .help(L("Arraste para reordenar a sessão"))
            .accessibilityLabel(L("Reordenar") + " · " + displayTitle(row))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .decrement: _ = store.move(row, offset: -1)
                case .increment: _ = store.move(row, offset: 1)
                @unknown default: break
                }
            }
    }

    private func card(_ row: Row, dense: Bool) -> some View {
        let active = store.selection?.id == row.id
        let color = row.stage.color
        let padding: CGFloat = dense ? 8 : 10
        let favoriteAction = row.isFavorite ? L("Remover dos favoritos") : L("Adicionar aos favoritos")
        return ZStack {
            Button { store.open(row) } label: {
                VStack(alignment: .leading, spacing: 5) {
                    if !dense { cardStatus(row).padding(.trailing, 22) }
                    Text(displayTitle(row)).font(.system(size: 13, weight: .semibold))
                        .lineLimit(dense ? 3 : 2).truncationMode(.tail).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.trailing, dense || store.sort == .manual ? 20 : 0)
                    Spacer(minLength: 0)
                    if dense { cardStatus(row) }
                    HStack(spacing: 4) {
                        if !dense { Image(systemName: row.session.terminal == nil ? "macwindow" : "terminal") }
                        Text(row.session.provider.name).lineLimit(1)
                        if !dense { Spacer(minLength: 2); timestamp(row) }
                    }.font(.system(size: 11)).foregroundStyle(quiet)
                        .frame(maxWidth: .infinity, minHeight: 18, alignment: .leading)
                        .padding(.trailing, 19)
                }
                .padding(padding).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(summary(row))
            .help(summary(row))
        }
        .overlay(alignment: .topTrailing) {
            Button { store.apply(.setFavorite(!row.isFavorite), to: row) } label: {
                Image(systemName: row.isFavorite ? "star.fill" : "star")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(row.isFavorite ? Color.yellow : quiet)
                    .frame(width: 22, height: 22).contentShape(Rectangle())
            }
            .help(favoriteAction).accessibilityLabel(favoriteAction + " · " + displayTitle(row))
            .padding(.trailing, padding - 2).padding(.top, padding - 1)
        }
        .overlay(alignment: .bottomTrailing) {
            Menu { context(row) } label: {
                Image(systemName: "ellipsis").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(quiet).frame(width: 21, height: 20)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .help(L("Opções da sessão")).accessibilityLabel(L("Opções da sessão") + " · " + displayTitle(row))
                .padding(.trailing, padding - 2).padding(.bottom, padding - 1)
        }
        .background(color.opacity(active ? 0.15 : 0.065), in: RoundedRectangle(cornerRadius: cellRadius))
        .overlay(RoundedRectangle(cornerRadius: cellRadius)
            .strokeBorder(active ? color.opacity(0.85) : .white.opacity(0.07), lineWidth: 1)
            .allowsHitTesting(false))
        .onHover { inside in if inside && cardDrag == nil { store.select(row) } }
        .contextMenu { context(row) }
    }

    private func cardStatus(_ row: Row) -> some View {
        HStack(spacing: 5) {
            SessionStateMark(stage: row.stage)
            Text(row.stage.label).lineLimit(1)
        }
        .font(.system(size: 11, weight: .semibold)).foregroundStyle(row.stage.color)
        .frame(maxWidth: .infinity, minHeight: 20, alignment: .leading)
    }

    private func timestamp(_ row: Row) -> some View {
        TimelineView(.periodic(from: .now, by: 60)) { clock in
            Text(age(row.session.updatedAt, now: clock.date)).font(.system(size: 10))
                .monospacedDigit().foregroundStyle(quiet).lineLimit(1)
        }
    }

    private func age(_ when: Date, now: Date) -> String {
        let minutes = Int(max(0, now.timeIntervalSince(when)) / 60)
        if minutes < 1 { return L("agora") }
        if minutes < 60 { return L("%d min", minutes) }
        if minutes < 1440 { return L("%d h", minutes / 60) }
        return L("%d d", minutes / 1440)
    }

    private func detail(_ row: Row) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                HStack(spacing: 5) {
                    SessionStateMark(stage: row.stage)
                    Text(row.stage.label)
                }.foregroundStyle(row.stage.color)
                Text("·")
                Text(row.group.label)
                if !store.privacy && !row.session.directory.isEmpty {
                    Text("·")
                    Text((row.session.directory as NSString).lastPathComponent).lineLimit(1).truncationMode(.middle)
                }
                Text("·")
                Text(row.session.terminal == nil ? L("Aplicativo") : L("Terminal"))
                if row.priority != .normal {
                    Text("·")
                    Label(row.priority.label, systemImage: row.priority.symbol).foregroundStyle(row.priority.tint)
                }
                if !store.privacy && !row.tags.isEmpty {
                    Text("·")
                    Text(row.tags.joined(separator: " · ")).lineLimit(1)
                        .help(row.tags.joined(separator: ", "))
                }
                Spacer(minLength: 4)
                if store.saveError { Text(L("Erro ao ler decisões")).foregroundStyle(.orange) }
                else if !store.errors.isEmpty { Text(warning).foregroundStyle(.orange) }
                else if store.showResolved { Text(L("Incluindo fechadas")) }
            }.font(.system(size: 11, weight: .medium)).foregroundStyle(quiet).padding(.horizontal, 2)
            Text(store.notice ?? preview(row)).lineLimit(2).multilineTextAlignment(.leading)
                .font(.system(size: 13)).lineSpacing(1)
                .frame(maxWidth: .infinity, minHeight: 34, alignment: .topLeading)
                .padding(.horizontal, 2)
            HStack(spacing: 7) {
                action(L("Abrir"), "arrow.up.right", prominent: true) { store.open(row) }
                if row.session.resumeCommand != nil {
                    action(L("Copiar retomada"), "doc.on.doc", prominent: store.showResume) { store.copy(row) }
                }
                Spacer(minLength: 2)
                if row.stage == .resolved {
                    action(L("Reabrir"), "arrow.uturn.backward") { store.apply(.reopen, to: row) }
                } else {
                    action(L("Fechar"), "xmark") { store.apply(.resolve, to: row) }
                        .help(L("Tirar esta sessão da fila. Uma nova atividade a traz de volta."))
                }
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
        Button(L("Abrir sessão")) { store.open(row) }
        if row.session.resumeCommand != nil { Button(L("Copiar comando de retomada")) { store.copy(row) } }
        Button { store.apply(.setFavorite(!row.isFavorite), to: row) } label: {
            Label(row.isFavorite ? L("Remover dos favoritos") : L("Adicionar aos favoritos"),
                  systemImage: row.isFavorite ? "star.slash" : "star")
        }
        Divider()
        if store.sort == .manual {
            Button(L("Mover para a esquerda")) { _ = store.move(row, offset: -1) }
                .disabled(!store.canMove(row, offset: -1))
            Button(L("Mover para a direita")) { _ = store.move(row, offset: 1) }
                .disabled(!store.canMove(row, offset: 1))
            Divider()
        }
        Menu(L("Prioridade")) { PriorityChoices(store: store, row: row) }
        if !store.privacy {
            Button(L("Editar etiquetas…")) { store.editTags(row) }
        }
        Menu(L("Grupo")) {
            ForEach(Area.allCases, id: \.self) { area in
                Button { store.apply(.assign(area), to: row) } label: {
                    if row.hasManualGroup && area == row.group { Label(area.label, systemImage: "checkmark") }
                    else { Text(area.label) }
                }
            }
            Button { store.apply(.assign(nil), to: row) } label: {
                if row.hasManualGroup { Text(L("Usar pasta para definir grupo")) }
                else { Label(L("Usar pasta para definir grupo") + " · " + row.group.label, systemImage: "checkmark") }
            }
        }
        Divider()
        if row.stage == .resolved {
            Button(L("Reabrir")) { store.apply(.reopen, to: row) }
        } else {
            Button(L("Fechar")) { store.apply(.resolve, to: row) }
        }
    }

    private func preview(_ row: Row) -> String {
        if store.privacy { return L("Títulos e mensagens ocultos no modo privado.") }
        if !row.session.message.isEmpty { return row.session.message }
        switch row.stage {
        case .waiting: return L("A sessão precisa da sua resposta.")
        case .running: return L("Processando… Aguardando a próxima atualização do agente.")
        case .failed: return L("O agente encontrou um erro. Abra a sessão para conferir.")
        default: return L("Sem mensagem disponível para prévia.")
        }
    }

    private var warning: String { L("Falha na leitura de %@", store.errors.map(\.name).joined(separator: L(" e "))) }
    private var empty: some View {
        VStack(spacing: 10) {
            Image(systemName: store.loading ? "hourglass" : "checkmark.circle")
                .font(.system(size: 26)).foregroundStyle(quiet)
            Text(store.loading ? L("Buscando sessões locais…") : L("Nenhuma sessão nesta seleção."))
                .font(.system(size: 14, weight: .medium))
            if !store.errors.isEmpty { Text(warning).foregroundStyle(.orange) }
            else if store.saveError { Text(L("Não foi possível ler as decisões locais.")).foregroundStyle(.orange) }
            else { Text(L("Período de %d horas · Claude Code e Codex", store.hours)).foregroundStyle(quiet) }
            if !store.loading {
                action(L("Todas, incluindo fechadas"), "rectangle.stack") { store.area = nil; store.showResolved = true }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
