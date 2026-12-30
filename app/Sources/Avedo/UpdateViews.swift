import AvedoCore
import SwiftUI

/// Кнопка «Обновить» в шапке окна.
///
/// Появляется только в ручном режиме и только когда есть доступное
/// обновление или идёт его загрузка; во время проверки, загрузки и
/// подготовки показывает прогресс и отмену. В автообновлении шапка молчит:
/// готовая версия ставится при выходе.
struct UpdateHeaderControl: View {
    @ObservedObject var updates: AvedoUpdater

    var body: some View {
        if updates.showsHeaderControl {
            HStack(spacing: 6) {
                if let progress = updates.phase.downloadProgress {
                    ProgressView(value: progress)
                        .progressViewStyle(.linear)
                        .frame(width: 56)
                } else if updates.phase.isBusy {
                    ProgressView()
                        .controlSize(.small)
                }
                Button(actionTitle) {
                    updates.performPrimaryAction()
                }
                .buttonStyle(.bordered)
                .disabled(!updates.phase.isUpdateAvailable || updates.phase.isBusy)
                .accessibilityIdentifier("update-header-button")
                if updates.phase.canCancel {
                    Button {
                        updates.cancel()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .help("Отменить обновление")
                    .accessibilityLabel("Отменить обновление")
                    .accessibilityIdentifier("update-header-cancel")
                }
            }
        }
    }

    private var actionTitle: String {
        switch updates.phase {
        case .available:
            deskLocalized("Обновить приложение")
        case .ready:
            deskLocalized("Обновить и перезапустить")
        case .checking:
            deskLocalized("Проверяю…")
        case .downloading:
            deskLocalized("Загрузка…")
        case .preparing:
            deskLocalized("Готовлю…")
        case .installing:
            deskLocalized("Установка…")
        case .idle, .installOnQuit, .upToDate, .failed:
            deskLocalized("Обновить приложение")
        }
    }
}

/// Окно «Что изменилось» после запуска новой версии.
///
/// Текст берётся из сохранённого appcast item до установки; раздел выбирается
/// по языку интерфейса.
struct UpdateReleaseNotesView: View {
    let notes: UpdateReleaseNotes
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Что изменилось")
                .font(.title2.weight(.semibold))
            Text(String(format: deskLocalized("Версия %@"), notes.version))
                .foregroundStyle(.secondary)
            ScrollView {
                Text(notes.body(languageCode: AppLanguage.current.rawValue))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Spacer()
                Button("Закрыть") { close() }
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("update-notes-close")
            }
        }
        .padding(24)
        .frame(width: 520, height: 440)
        .accessibilityIdentifier("update-notes-window")
    }
}
