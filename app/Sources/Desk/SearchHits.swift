import DeskCore
import SwiftUI

struct SearchHits: View {
    @ObservedObject var model: DeskModel

    var body: some View {
        let notes = querying ? model.memoryHits : []
        let mail = querying ? model.channelHits.filter { $0.kind == .mail } : []
        let chats = querying ? model.channelHits.filter { $0.kind == .teams } : []
        let semantic = querying ? model.semanticHits : []
        if notes.isEmpty, mail.isEmpty, chats.isEmpty, semantic.isEmpty {
            EmptyView()
        } else {
            VStack(alignment: .leading, spacing: 8) {
                if let notice = model.semanticNotice, querying, !notice.isEmpty {
                    Text(notice)
                        .font(.caption)
                        .foregroundStyle(Color(nsColor: .systemRed))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("semantic-notice")
                }
                HStack(alignment: .top, spacing: 12) {
                if !notes.isEmpty {
                    hitColumn("Заметки", count: notes.count) {
                        ForEach(Array(notes.enumerated()), id: \.element.id) { index, hit in
                            Button {
                                model.openMemory(hit.id)
                            } label: {
                                hitLabel(title: hit.title, kicker: "Заметка", excerpt: hit.excerpt)
                            }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier(index == 0 ? "memory-hit" : "memory-hit-\(hit.id)")
                        }
                    }
                }
                if !mail.isEmpty {
                    hitColumn("Письма", count: mail.count) {
                        ForEach(Array(mail.enumerated()), id: \.element.id) { index, hit in
                            mailHit(hit, identifier: index == 0 ? "channel-hit" : "channel-hit-\(hit.id)")
                        }
                    }
                }
                if !chats.isEmpty {
                    hitColumn("Чаты", count: chats.count) {
                        ForEach(Array(chats.enumerated()), id: \.element.id) { index, hit in
                            channelButton(
                                hit,
                                identifier: (mail.isEmpty && index == 0) ? "channel-hit" : "channel-hit-\(hit.id)"
                            )
                        }
                    }
                }
                if !semantic.isEmpty {
                    hitColumn("Смысловой поиск", count: semantic.count) {
                        ForEach(Array(semantic.prefix(6).enumerated()), id: \.element.id) { index, hit in
                            Button {
                                model.openSemanticHit(hit)
                            } label: {
                                hitLabel(title: hit.title, kicker: semanticKicker(hit.kind), excerpt: hit.excerpt)
                            }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier(index == 0 ? "semantic-hit" : "semantic-hit-\(hit.id)")
                        }
                    }
                }
                }
            }
        }
    }

    private func semanticKicker(_ kind: VectorSourceKind) -> String {
        switch kind {
        case .note: return deskLocalized("Заметка")
        case .mail: return deskLocalized("Письмо")
        case .task: return deskLocalized("Задача")
        }
    }

    private var querying: Bool {
        !model.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func channelButton(_ hit: ChannelHit, identifier: String) -> some View {
        Button {
            model.openChannel(hit.id)
        } label: {
            hitLabel(title: hit.title, kicker: hit.kind.title, excerpt: hit.excerpt)
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier(identifier)
    }

    private func mailHit(_ hit: ChannelHit, identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            channelButton(hit, identifier: identifier)
            MailHitActions(model: model, hit: hit)
        }
    }

    private func hitLabel(title: String, kicker: String, excerpt: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "circle")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .multilineTextAlignment(.leading)
                Text(kicker)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if !excerpt.isEmpty {
                    Text(excerpt)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func hitColumn<Content: View>(_ title: String, count: Int, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.headline)
                Text("\(count)")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}
