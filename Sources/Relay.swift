import Foundation

struct RelayPreset: Equatable {
    let recipientID: UUID
    let text: String
    let asksReply: Bool
}

enum RelayParser {
    /// Recognizes a leading ask/notify verb followed by `[ @ ]名字：内容`
    /// or `@名字 内容`. Returns nil rather than choosing between matches.
    static func parse(_ command: String, sender: Bot, recipients: [Bot]) -> RelayPreset? {
        let input = clean(command)
        let verbs: [(prefix: String, asksReply: Bool)] = [
            ("帮我问问", true), ("帮我问", true), ("问问", true), ("问", true),
            ("帮我告诉", false), ("告诉", false), ("帮我通知", false), ("通知", false)
        ]
        guard let verb = verbs.first(where: { input.hasPrefix($0.prefix) }) else { return nil }
        let tail = clean(input.dropFirst(verb.prefix.count))
        let hasMention = isMention(tail.first)
        let address = hasMention ? tail.dropFirst() : tail[...]
        let isColon: (Character) -> Bool = { $0 == ":" || $0 == "：" }

        // A bare name requires a colon and may contain spaces. An @-name
        // is a single token, so colons in the message don't affect lookup.
        guard let end = address.firstIndex(where: { isColon($0) || (hasMention && $0.isWhitespace) }) else { return nil }
        let name = clean(address[..<end])
        guard !name.isEmpty else { return nil }
        let remainder = clean(address[end...])
        let explicitSeparator = remainder.first.map(isColon) ?? false
        let text = explicitSeparator ? clean(remainder.dropFirst()) : remainder
        // A second mention directly after a space is an ambiguous address.
        guard !text.isEmpty, explicitSeparator || !isMention(text.first) else { return nil }
        let matches = eligible(sender: sender, recipients: recipients).filter { $0.name == name }
        guard matches.count == 1, let recipient = matches.first else { return nil }
        return RelayPreset(recipientID: recipient.id, text: text, asksReply: verb.asksReply)
    }

    private static func isMention(_ character: Character?) -> Bool {
        character == "@" || character == "＠"
    }

    // `nil` is the workspace's ungrouped state, not a shared group.
    fileprivate static func eligible(sender: Bot, recipients: [Bot]) -> [Bot] {
        guard let groupID = sender.groupID else { return [] }
        return recipients.filter { $0.id != sender.id && !$0.hidden && $0.groupID == groupID }
    }

    fileprivate static func clean(_ text: some StringProtocol) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

import SwiftUI

struct RelaySheet: View {
    let sender: Bot
    let recipients: [Bot]
    let preset: RelayPreset?
    private let send: (UUID, String, Bool) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var recipientID: UUID?
    @State private var text: String
    @State private var asksReply: Bool
    @State private var isSending = false
    @State private var errorMessage: String?

    init(sender: Bot, recipients: [Bot], preset: RelayPreset? = nil,
         send: @escaping (UUID, String, Bool) async throws -> Void) {
        self.sender = sender
        self.recipients = recipients
        self.preset = preset
        self.send = send
        let id = RelayParser.eligible(sender: sender, recipients: recipients)
            .first { $0.id == preset?.recipientID }?.id
        _recipientID = State(initialValue: id)
        _text = State(initialValue: preset?.text ?? "")
        _asksReply = State(initialValue: preset?.asksReply ?? false)
    }

    private var candidates: [Bot] { RelayParser.eligible(sender: sender, recipients: recipients) }
    private var selectedID: UUID? { candidates.first { $0.id == recipientID }?.id }
    private var cleanText: String { RelayParser.clean(text) }

    var body: some View {
        NavigationStack {
            Form {
                Section("转达对象") {
                    LabeledContent("发送者", value: sender.name)
                    if candidates.isEmpty {
                        Text("当前没有可转达的同组 Bot。").foregroundStyle(.secondary)
                    } else {
                        Picker("接收者", selection: $recipientID) {
                            Text("请选择").tag(nil as UUID?)
                            ForEach(candidates) { bot in
                                Text(recipientLabel(bot)).tag(Optional(bot.id))
                            }
                        }
                    }
                }
                Section("转达方式") {
                    Picker("转达方式", selection: $asksReply) {
                        Text("仅通知").tag(false)
                        Text("询问并等待回复").tag(true)
                    }
                    .pickerStyle(.segmented)
                }
                Section {
                    TextField("输入要转达的内容", text: $text, axis: .vertical)
                        .lineLimit(3...8)
                } header: {
                    Text("内容")
                } footer: {
                    Text("只会转达这里确认的内容，不会附带聊天记录。")
                }
            }
            .disabled(isSending)
            .navigationTitle("转达给同组 Bot")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", role: .cancel) { dismiss() }.disabled(isSending)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSending {
                        ProgressView().accessibilityLabel("正在转达")
                    } else {
                        Button("发送", action: submit)
                            .disabled(selectedID == nil || cleanText.isEmpty)
                    }
                }
            }
            .onChange(of: candidates.map(\.id)) { _, ids in
                if let recipientID, !ids.contains(recipientID) { self.recipientID = nil }
            }
            .alert("转达未完成", isPresented: Binding(
                get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
            )) {
                Button("好", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .interactiveDismissDisabled(isSending)
    }

    private func recipientLabel(_ bot: Bot) -> String {
        let sameName = candidates.filter { $0.name == bot.name }
        guard sameName.count > 1, let index = sameName.firstIndex(where: { $0.id == bot.id }) else { return bot.name }
        return "\(bot.name)（\(index + 1)）"
    }

    @MainActor private func submit() {
        let payload = cleanText
        guard !isSending, let id = selectedID, !payload.isEmpty else { return }
        let expectsReply = asksReply
        isSending = true
        Task { @MainActor in
            defer { isSending = false }
            do {
                try await send(id, payload, expectsReply)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

struct RelayLog: View {
    let entries: [RelayEntry]
    let bots: [Bot]

    init(entries: [RelayEntry], bots: [Bot] = []) {
        self.entries = entries
        self.bots = bots
    }

    var body: some View {
        Group {
            if entries.isEmpty {
                ContentUnavailableView("暂无转达记录", systemImage: "paperplane")
            } else {
                List(entries.sorted { $0.createdAt > $1.createdAt }, id: \.id) { entry in
                    VStack(alignment: .leading, spacing: 8) {
                        Text("\(name(for: entry.fromID)) → \(name(for: entry.toID))")
                            .font(.headline)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(entry.createdAt, format: .dateTime.year().month().day().hour().minute())
                            Text(entry.asksReply ? "询问" : "仅通知")
                            Text("状态：\(entry.status)")
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        Text(entry.text).textSelection(.enabled)
                        if let reply = entry.reply, !reply.isEmpty {
                            Divider()
                            Text("回复").font(.caption).foregroundStyle(.secondary)
                            Text(reply).textSelection(.enabled)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .navigationTitle("转达记录")
    }

    private func name(for id: UUID) -> String {
        bots.first { $0.id == id }?.name ?? id.uuidString
    }
}
