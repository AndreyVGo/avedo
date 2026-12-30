import AvedoCore
import SwiftUI

/// Короткое знакомство при первом входе.
struct IntroView: View {
    @ObservedObject var model: AvedoModel
    @AppStorage("avedo.intro.seen") private var introSeen = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Avedo — универсальный личный стол")
                    .font(.title2.weight(.semibold))
                Text("Задачи, почта, календарь, заметки, файлы, проекты и контакты — в одном месте.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("Настроить разделы") {
                    introSeen = true
                    dismiss()
                    NotificationCenter.default.post(name: .avedoOpenSettingsSections, object: nil)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("intro-configure-sections")
                Spacer()
                Button("Начать") {
                    introSeen = true
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("intro-start")
            }
        }
        .padding(24)
        .frame(width: 460)
    }
}
