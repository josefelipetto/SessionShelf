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

struct ProcessingMark: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spinning = false

    var body: some View {
        ZStack {
            Circle().stroke(Stage.running.color.opacity(0.25), lineWidth: 1.8)
            Circle().trim(from: 0, to: 0.68)
                .stroke(Stage.running.color, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
                .rotationEffect(.degrees(spinning && !reduceMotion ? 360 : 0))
                .animation(reduceMotion ? nil : .linear(duration: 1.15).repeatForever(autoreverses: false),
                           value: spinning)
        }
        .frame(width: 10, height: 10)
        .accessibilityHidden(true)
        .onAppear { spinning = true }
    }
}

struct PriorityChoices: View {
    @ObservedObject var store: Store
    let row: Row

    var body: some View {
        Section(L("Prioridade")) {
            ForEach(Priority.allCases, id: \.self) { priority in
                Button { store.apply(.priority(priority), to: row) } label: {
                    Label(priority.label, systemImage: priority == row.priority ? "checkmark" : priority.symbol)
                }
            }
        }
    }
}

struct SessionBadges: View {
    let row: Row
    let privacy: Bool

    var body: some View {
        HStack(spacing: 4) {
            if row.priority != .normal {
                HStack(spacing: 3) {
                    Image(systemName: row.priority.symbol).font(.system(size: 8, weight: .bold))
                    Text(row.priority.label)
                }
                .padding(.horizontal, 6).frame(height: 17)
                .background(row.priority.tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 5))
                .foregroundStyle(row.priority.tint)
                .fixedSize()
            }
            if !privacy, let first = row.tags.first {
                Text(first).lineLimit(1)
                    .padding(.horizontal, 6).frame(height: 17)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
                    .foregroundStyle(.white.opacity(0.85))
                if row.tags.count > 1 {
                    Text("+\(row.tags.count - 1)").monospacedDigit().fixedSize()
                        .foregroundStyle(.white.opacity(0.72))
                }
            }
        }
        .font(.system(size: 10, weight: .medium))
    }
}
