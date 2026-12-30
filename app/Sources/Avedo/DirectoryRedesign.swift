import AvedoCore
import SwiftUI

/// Общее поле поиска разделов-справочников: «Проекты», «Компании», «Контакты».
struct DirectorySearchField: View {
    @Binding var text: String
    let prompt: String
    let identifier: String
    let accessibilityLabel: String
    @FocusState private var focused: Bool

    var body: some View {
        TextField("", text: $text, prompt: Text(LocalizedStringKey(prompt)))
            .textFieldStyle(.roundedBorder)
            .frame(minWidth: 160, idealWidth: 240, maxWidth: 280)
            .focused($focused)
            .accessibilityLabel(Text(LocalizedStringKey(accessibilityLabel)))
            .accessibilityIdentifier(identifier)
            .onExitCommand {
                text = ""
                focused = false
            }
    }
}

/// Небольшой системный ярлык типа компании или контакта.
struct DirectoryTag: View {
    let title: String

    var body: some View {
        Text(verbatim: title)
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(.quaternary, in: Capsule())
    }
}

/// Счётчик колонки справочника: ноль приглушён, у задач вместо нуля — «—».
struct DirectoryCountText: View {
    let count: Int
    var symbol: String? = nil
    var dashWhenZero = false

    var body: some View {
        Group {
            if dashWhenZero && count == 0 {
                Text(verbatim: "—")
                    .foregroundStyle(Color(nsColor: .tertiaryLabelColor))
            } else {
                HStack(spacing: 4) {
                    if let symbol {
                        Image(systemName: symbol)
                            .font(.system(size: 11))
                            .foregroundStyle(Color(nsColor: .tertiaryLabelColor))
                    }
                    Text(verbatim: "\(count)")
                        .monospacedDigit()
                        .foregroundStyle(count == 0
                            ? Color(nsColor: .tertiaryLabelColor)
                            : Color(nsColor: .labelColor))
                }
            }
        }
    }
}

/// Редактируемое название в шапке карточки-страницы с автосохранением.
struct DirectoryTitleField: View {
    @Binding var text: String
    let placeholder: String
    let identifier: String

    var body: some View {
        TextField("", text: $text, prompt: Text(LocalizedStringKey(placeholder)))
            .textFieldStyle(.plain)
            .font(.title2.bold())
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel(Text(LocalizedStringKey(placeholder)))
            .accessibilityIdentifier(identifier)
    }
}
