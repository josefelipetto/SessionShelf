import SwiftUI
import ShelfCore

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

struct SessionStateMark: View {
    let stage: Stage

    var body: some View {
        SwiftUI.Group {
            switch stage {
            case .waiting:
                Circle().fill(stage.color.opacity(0.24))
                    .frame(width: 13, height: 13)
                    .overlay(Circle().fill(stage.color).frame(width: 7, height: 7))
            case .running:
                ProcessingMark()
            default:
                Image(systemName: stage.symbol)
            }
        }
        .foregroundStyle(stage.color)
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
