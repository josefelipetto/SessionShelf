import SwiftUI
import ShelfCore

enum SessionShelfSymbol {
    static let stack = "rectangle.on.rectangle"
}

extension ActivityKind {
    var symbol: String {
        switch self {
        case .reply: return "questionmark.bubble"
        case .unread: return "circle.fill"
        case .running: return "circle.dashed"
        }
    }

    var label: String {
        switch self {
        case .reply: return L("Aguardando sua resposta")
        case .unread: return L("Mensagem não lida")
        case .running: return L("Processando")
        }
    }

    func countLabel(_ count: Int) -> String {
        switch self {
        case .reply: return L(count == 1 ? "%d sessão aguarda sua resposta" : "%d sessões aguardam sua resposta", count)
        case .unread: return L(count == 1 ? "%d sessão com mensagem não lida" : "%d sessões com mensagem não lida", count)
        case .running: return L(count == 1 ? "%d sessão em execução" : "%d sessões em execução", count)
        }
    }

    var tint: NSColor {
        switch self {
        case .reply: return Self.amber
        case .unread: return Self.blue
        case .running: return Self.teal
        }
    }

    private static let amber = NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
            return NSColor(srgbRed: 1, green: 0.75, blue: 0.35, alpha: 1)
        }
        return NSColor(srgbRed: 0.52, green: 0.28, blue: 0, alpha: 1)
    }

    private static let blue = NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
            return NSColor(srgbRed: 0.55, green: 0.73, blue: 1, alpha: 1)
        }
        return NSColor(srgbRed: 0.07, green: 0.32, blue: 0.68, alpha: 1)
    }

    private static let teal = NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
            return NSColor(srgbRed: 0.37, green: 0.86, blue: 0.82, alpha: 1)
        }
        return NSColor(srgbRed: 0, green: 0.39, blue: 0.37, alpha: 1)
    }
}

extension Row {
    var activityLabel: String {
        if stage == .failed, activity == .unread { return stage.label + " · " + ActivityKind.unread.label }
        if let activity { return activity.label }
        if stage == .review && session.hasAssistantMessage { return L("Mensagem lida") }
        return stage.label
    }
}

struct FavoriteMenuItem: View {
    let store: Store
    let row: Row

    var body: some View {
        Button { store.apply(.setFavorite(!row.isFavorite), to: row) } label: {
            Label(row.isFavorite ? L("Remover dos favoritos") : L("Adicionar aos favoritos"),
                  systemImage: row.isFavorite ? "star.slash" : "star")
        }
    }
}

struct MarkReadMenuItem: View {
    let store: Store
    let row: Row

    var body: some View {
        if row.activity == .unread {
            Button { store.markRead(row) } label: {
                Label(L("Marcar como lida"), systemImage: "envelope.open")
            }
        }
    }
}

extension Priority {
    var tint: Color {
        switch self {
        case .urgent: return Color(red: 1, green: 0.51, blue: 0.51)
        case .high: return Color(red: 1, green: 0.76, blue: 0.41)
        case .normal: return Color.white.opacity(0.69)
        case .low: return Color(red: 0.57, green: 0.79, blue: 1)
        }
    }

    var symbol: String {
        switch self {
        case .urgent: return "flag.fill"
        case .high: return "chevron.up"
        case .normal: return "minus"
        case .low: return "chevron.down"
        }
    }
}

/// The aggregate uses static marks so the menu bar and shelf read alike at a glance.
struct ActivityMark: View {
    let kind: ActivityKind

    var body: some View {
        SwiftUI.Group {
            switch kind {
            case .reply: Image(systemName: kind.symbol).font(.system(size: 13, weight: .semibold))
            case .unread: Circle().frame(width: 8, height: 8)
            case .running:
                Circle().trim(from: 0.09, to: 0.91)
                    .stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .frame(width: 12, height: 12)
            }
        }
        .frame(width: 15, height: 15)
        .foregroundStyle(Color(nsColor: kind.tint))
        .accessibilityHidden(true)
    }
}

struct SessionStateMark: View {
    let stage: Stage
    var activity: ActivityKind? = nil

    var body: some View {
        SwiftUI.Group {
            if activity == .running {
                ProcessingMark()
            } else if let activity {
                ActivityMark(kind: activity)
            } else {
                Image(systemName: stage.symbol).foregroundStyle(stage.color)
            }
        }
        .fixedSize()
        .accessibilityHidden(true)
    }
}

struct ProcessingMark: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { tick in
            let period = 1.15
            let phase = tick.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / period
            ZStack {
                Circle().stroke(Stage.running.color.opacity(0.25), lineWidth: 1.8)
                Circle().trim(from: 0, to: 0.68)
                    .stroke(Stage.running.color, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
                    .rotationEffect(.degrees(reduceMotion ? -90 : 360 * phase))
            }
        }
        .frame(width: 10, height: 10)
        .accessibilityHidden(true)
    }
}

struct PriorityChoices: View {
    @ObservedObject var store: Store
    let row: Row

    var body: some View {
        ForEach(Priority.allCases, id: \.self) { priority in
            Button { store.apply(.priority(priority), to: row) } label: {
                Label(priority.label, systemImage: priority == row.priority ? "checkmark" : priority.symbol)
            }
        }
    }
}
