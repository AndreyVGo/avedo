import AppKit
import AvedoCore
import SwiftUI

/// Общие цвета и небольшие элементы метаданных задач для «Задач», «Разобрать» и других разделов.
enum TaskStyle {
    static func columnColor(_ column: WorkColumn) -> Color {
        switch column {
        case .new: Color(nsColor: .secondaryLabelColor)
        case .back: Color(nsColor: .systemOrange)
        case .work: Color(nsColor: .systemGreen)
        case .wait: Color(nsColor: .systemBlue)
        case .done: Color(nsColor: .tertiaryLabelColor)
        }
    }

    static func quadrantColors(_ quadrant: Int) -> (foreground: Color, background: Color) {
        switch quadrant {
        case 1:
            (Color(nsColor: .systemOrange), Color(nsColor: .systemOrange).opacity(0.12))
        case 2:
            (Color(nsColor: .systemPurple), Color(nsColor: .systemPurple).opacity(0.12))
        case 3:
            (Color(nsColor: .systemTeal), Color(nsColor: .systemTeal).opacity(0.11))
        default:
            (Color(nsColor: .secondaryLabelColor), Color.primary.opacity(0.05))
        }
    }
}

struct TaskQuadrantBadge: View {
    var quadrant: Int

    var body: some View {
        let pair = TaskStyle.quadrantColors(quadrant)
        Text("Q\(quadrant)")
            .font(.system(size: 9.5, weight: .bold))
            .foregroundStyle(pair.foreground)
            .padding(.horizontal, 4)
            .frame(height: 17)
            .background(pair.background, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
    }
}

struct TaskMetaChip: View {
    var icon: String?
    var text: String

    var body: some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 10))
            }
            Text(verbatim: text)
                .lineLimit(1)
        }
        .font(.system(size: 10.5))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 6)
        .frame(height: 18)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
    }
}

struct TaskCountIcon: View {
    var symbol: String
    var count: Int

    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: symbol)
                .font(.system(size: 10))
            Text("\(count)")
                .font(.system(size: 10.5))
        }
        .foregroundStyle(.tertiary)
    }
}

struct TaskWhoBadge: View {
    var name: String

    var body: some View {
        Text(verbatim: initials)
            .font(.system(size: 9.5, weight: .bold))
            .foregroundStyle(Color.accentColor)
            .frame(width: 17, height: 17)
            .background(Color.accentColor.opacity(0.13), in: Circle())
            .help(name)
    }

    private var initials: String {
        let parts = name.split(whereSeparator: { $0 == " " || $0 == "." }).filter { !$0.isEmpty }
        let letters = parts.prefix(2).compactMap { $0.first }.map(String.init).joined().uppercased()
        return letters.isEmpty ? String(name.prefix(1)).uppercased() : letters
    }
}
