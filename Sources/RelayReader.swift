import SwiftUI

struct RelayReader: View {
    let entry: RelayEntry
    let bots: [Bot]
    @Environment(\.dismiss) private var dismiss
    @State private var preview: ModelAttachment?

    private var turns: [RelayTurn] {
        if let turns = entry.turns, !turns.isEmpty { return turns }
        if entry.asksReply && entry.reply == nil && entry.status != "已回复" { return [] }
        let first = RelayTurn(senderID: entry.fromID, text: entry.text)
        return [first] + (entry.reply.map { [RelayTurn(senderID: entry.toID, text: $0)] } ?? [])
    }
    private func name(_ id: UUID) -> String { bots.first { $0.id == id }?.name ?? "已移除的 Bot" }
    @ViewBuilder private func avatar(_ id: UUID, size: CGFloat) -> some View {
        if let bot = bots.first(where: { $0.id == id }) { Face(bot: bot, size: size) }
        else { Image(systemName: "person.crop.circle").font(.system(size: size)).foregroundStyle(.secondary) }
    }
    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 14) {
                Text(ChatClock.label(entry.createdAt)).font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                ForEach(Array(turns.enumerated()), id: \.offset) { _, turn in
                    HStack(alignment: .bottom, spacing: 8) {
                        avatar(turn.senderID, size: 20).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(verbatim: name(turn.senderID)).font(.caption).foregroundStyle(.secondary).padding(.leading, 12)
                            OrbitMarkdown(text: turn.text).textSelection(.enabled)
                                .padding(.horizontal, 14).padding(.vertical, 10)
                                .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 18))
                        }
                    }.frame(maxWidth: 680, alignment: .leading)
                }
                ForEach(entry.attachments ?? []) { file in
                    ChatAttachmentTile(attachment: file, open: { preview = file }).padding(.leading, 28)
                }
                if entry.status != "已汇报" {
                    Text(verbatim: entry.status).font(.footnote).foregroundStyle(.secondary).padding(.leading, 28)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(18)
        }
        .defaultScrollAnchor(.bottomLeading, for: .initialOffset)
        .defaultScrollAnchor(.bottomLeading, for: .alignment)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("返回", systemImage: "chevron.left") { dismiss() }.labelStyle(.iconOnly)
            }
            ToolbarSpacer(.fixed, placement: .topBarLeading)
            ToolbarItem(placement: .topBarLeading) {
                HStack(spacing: -6) {
                    avatar(entry.fromID, size: 28)
                    avatar(entry.toID, size: 28)
                }.padding(.horizontal, 5).accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(name(entry.fromID)) 与 \(name(entry.toID))")
            }
        }
        .safeAreaInset(edge: .bottom) {
            Label("只读", systemImage: "lock").font(.footnote).foregroundStyle(.secondary)
                .padding(.horizontal, 14).padding(.vertical, 9)
                .glassEffect(.regular, in: Capsule()).padding(.vertical, 12)
        }
        .background(Color(uiColor: .systemBackground))
        .sheet(item: $preview) { ChatAttachmentPreview(attachment: $0) }
    }
}
