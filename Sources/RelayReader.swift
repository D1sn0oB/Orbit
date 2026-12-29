import SwiftUI

struct RelayReader: View {
    let entries: [RelayEntry]
    let bots: [Bot]
    let initialEntryID: UUID?
    @Environment(\.dismiss) private var dismiss
    @State private var preview: ModelAttachment?

    init(entries: [RelayEntry], bots: [Bot], initialEntryID: UUID? = nil) {
        self.entries = entries
        self.bots = bots
        self.initialEntryID = initialEntryID
    }

    private var orderedEntries: [RelayEntry] { entries.sorted { $0.createdAt < $1.createdAt } }
    private func bot(_ id: UUID) -> Bot? { bots.first { $0.id == id } }
    private func name(_ id: UUID) -> String { bot(id)?.name ?? "已移除的 Bot" }

    @ViewBuilder private func avatar(_ id: UUID, size: CGFloat) -> some View {
        if let bot = bot(id) { Face(bot: bot, size: size) }
        else { Image(systemName: "person.crop.circle").font(.system(size: size)).foregroundStyle(.secondary) }
    }

    private func request(_ entry: RelayEntry) -> some View {
        let files = entry.attachments ?? []
        let turns = entry.turns ?? []
        let legacyReply = entry.reply.flatMap { $0.isEmpty ? nil : $0 }
        return VStack(alignment: .leading, spacing: 14) {
            VStack(spacing: 4) {
                Text(entry.createdAt, format: .dateTime.year().month(.twoDigits).day(.twoDigits).hour().minute().second())
                Text(entry.asksReply ? "询问" : "仅通知")
            }
            .font(.footnote).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            if turns.isEmpty {
                // Older records may have only the original request and an optional reply.
                // If there is no sent turn or reply, don't describe the draft as delivered.
                turnBubble(from: entry.fromID, text: entry.text, attachments: files,
                           note: entry.asksReply && legacyReply == nil ? "原始请求 · 无发送明细" : nil)
            } else {
                ForEach(turns) { turn in
                    turnBubble(from: turn.senderID, text: turn.text,
                               attachments: turn.id == turns.first?.id ? files : [])
                }
            }
            if let legacyReply, !turns.contains(where: { $0.senderID == entry.toID && $0.text == legacyReply }) {
                turnBubble(from: entry.toID, text: legacyReply)
            }
            if !entry.status.isEmpty {
                Text(verbatim: entry.status)
                    .font(.footnote).foregroundStyle(.secondary).padding(.leading, 28)
            }
        }
    }

    private func turnBubble(from senderID: UUID, text: String, attachments: [ModelAttachment] = [], note: String? = nil) -> some View {
        HStack(alignment: .bottom, spacing: 8) {
            avatar(senderID, size: 20).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: name(senderID)).font(.caption).foregroundStyle(.secondary).padding(.leading, 12)
                VStack(alignment: .leading, spacing: 8) {
                    if let note { Text(verbatim: note).font(.caption).foregroundStyle(.secondary) }
                    if !text.isEmpty { OrbitMarkdown(text: text).textSelection(.enabled) }
                    ForEach(attachments) { file in
                        ChatAttachmentTile(attachment: file, open: { preview = file })
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 18))
            }
        }.frame(maxWidth: 680, alignment: .leading)
    }

    var body: some View {
        let history = orderedEntries
        let anchor = history.first { $0.id == initialEntryID }
        let participants = anchor ?? history.first
        return Group {
            if history.isEmpty {
                ContentUnavailableView("暂无交流记录", systemImage: "bubble.left.and.bubble.right")
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.vertical) {
                        LazyVStack(alignment: .leading, spacing: 24) {
                            ForEach(history) { entry in request(entry).id(entry.id) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(18)
                    }
                    .defaultScrollAnchor(anchor == nil ? .bottomLeading : .topLeading, for: .initialOffset)
                    .defaultScrollAnchor(.bottomLeading, for: .alignment)
                    // Respond to the requested anchor, not to live status/turn updates.
                    .task(id: anchor?.id) {
                        guard let id = anchor?.id else { return }
                        await Task.yield()
                        guard !Task.isCancelled else { return }
                        proxy.scrollTo(id, anchor: .top)
                    }
                }
            }
        }
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("返回", systemImage: "chevron.left") { dismiss() }.labelStyle(.iconOnly)
            }
            if let participants {
                ToolbarSpacer(.fixed, placement: .topBarLeading)
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: -6) {
                        avatar(participants.fromID, size: 28)
                        avatar(participants.toID, size: 28)
                    }.padding(.horizontal, 5).accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(name(participants.fromID)) 与 \(name(participants.toID))")
                }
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
