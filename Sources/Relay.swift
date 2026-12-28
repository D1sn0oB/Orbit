import Foundation

struct RelayPreset: Equatable {
    let recipientID: UUID?
    let text: String
    let asksReply: Bool
}

enum RelayParser {
    /// Only a leading delegation request can open a draft; a mention in an
    /// ordinary message is not a command. An unresolved address stays unselected.
    static func parse(_ command: String, sender: Bot, recipients: [Bot]) -> RelayPreset? {
        var input = clean(command)
        let leadIns = ["你能不能", "你可不可以", "你能否", "你可以", "能不能", "可不可以", "能否", "可以", "麻烦你", "麻烦", "请你", "请"]
        if let leadIn = leadIns.first(where: { input.hasPrefix($0) }) {
            input = clean(input.dropFirst(leadIn.count))
        }
        let verbs: [(prefix: String, asksReply: Bool)] = [
            ("帮我问问", true), ("帮我问一下", true), ("帮我问", true),
            ("问问", true), ("问一下", true), ("问", true),
            ("帮我告诉", false), ("告诉", false), ("帮我通知", false), ("通知", false),
            ("帮我让", true), ("让", true)
        ]
        guard let verb = verbs.first(where: { input.hasPrefix($0.prefix) }) else { return nil }
        let tail = clean(input.dropFirst(verb.prefix.count))
        let candidates = eligible(sender: sender, recipients: recipients)
        let isAsk = verb.prefix.hasSuffix("问") || verb.prefix.hasSuffix("问一下")
        let allowsJoinedAction = verb.prefix.hasSuffix("让")

        func draft(addressIn tail: String) -> RelayPreset? {
            let explicit = isMention(tail.first)
            let address = explicit ? clean(tail.dropFirst()) : tail
            guard !address.isEmpty else { return nil }

            // Compare all whole address prefixes, then keep only the longest.
            // A word boundary prevents matching Code in Codename, for example.
            let matches: [(bot: Bot, end: String.Index)] = candidates.compactMap { bot in
                let name = clean(bot.name)
                guard !name.isEmpty,
                      let range = address.range(of: name, options: [.anchored, .caseInsensitive]) else { return nil }
                let suffix = address[range.upperBound...]
                if let next = suffix.first, !next.isWhitespace, !isSeparator(next),
                   !(allowsJoinedAction && ["看一下", "看一看", "看看", "检查一下", "分析一下", "帮我"].contains(where: { suffix.hasPrefix($0) })) {
                    return nil
                }
                return (bot, range.upperBound)
            }
            if let end = matches.map(\.end).max() {
                let longest = matches.filter { $0.end == end }
                let rest = clean(address[end...])
                // Retain the original colon form of bare 问, but do not
                // reinterpret ordinary questions such as “问 Code 是什么”.
                guard explicit || verb.prefix != "问" || isColon(rest.first) else { return nil }
                let separated = rest.first.map(isSeparator) ?? false
                let text = separated ? clean(rest.dropFirst()) : rest
                guard explicit || !text.isEmpty else { return nil }
                let recipientID = longest.count == 1 && (separated || !isMention(text.first))
                    ? longest.first?.bot.id : nil
                return RelayPreset(recipientID: recipientID, text: text, asksReply: verb.asksReply)
            }

            // Unknown bare words could belong to a normal chat question.
            // An explicit @, however, is enough to offer an editable draft.
            guard explicit else { return nil }
            let end = address.firstIndex { $0.isWhitespace || isSeparator($0) } ?? address.endIndex
            guard end != address.startIndex else { return nil }
            let rest = clean(address[end...])
            let text = rest.first.map(isSeparator) == true ? clean(rest.dropFirst()) : rest
            return RelayPreset(recipientID: nil, text: text, asksReply: verb.asksReply)
        }

        if let preset = draft(addressIn: tail) { return preset }
        // In “问问他 Code Professor …”, 他 is filler, not an address.
        if isAsk, let first = tail.first, "他她它".contains(first) {
            let suffix = tail.dropFirst()
            if suffix.first?.isWhitespace == true || isMention(suffix.first) {
                return draft(addressIn: clean(suffix))
            }
        }
        return nil
    }

    private static func isMention(_ character: Character?) -> Bool {
        character == "@" || character == "＠"
    }

    private static func isColon(_ character: Character?) -> Bool {
        character == ":" || character == "："
    }

    private static func isSeparator(_ character: Character) -> Bool {
        isColon(character) || character == "," || character == "，"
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
    private let send: (UUID, String, Bool, [ModelAttachment]) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var recipientID: UUID?
    @State private var text: String
    @State private var asksReply: Bool
    @State private var isSending = false
    @State private var errorMessage: String?
    @State private var files: [ModelAttachment]
    @State private var loadingFiles = false
    @State private var fileNotice: String?
    @State private var preview: ModelAttachment?
    let recentFiles: [ModelAttachment]

    init(sender: Bot, recipients: [Bot], preset: RelayPreset? = nil,
         initialFiles: [ModelAttachment] = [], recentFiles: [ModelAttachment] = [],
         send: @escaping (UUID, String, Bool, [ModelAttachment]) async throws -> Void) {
        self.sender = sender
        self.recipients = recipients
        self.preset = preset
        self.send = send
        self.recentFiles = recentFiles
        _files = State(initialValue: initialFiles)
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
                Section {
                    Picker("转达方式", selection: $asksReply) {
                        Text("仅通知").tag(false)
                        Text("询问并等待回复").tag(true)
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("转达方式")
                } footer: {
                    Text("仅通知只写入本机记录，不调用模型。询问并等待回复会调用双方的模型，分别计入各自的用量，并可能产生 API 费用。")
                }
                Section {
                    TextField("输入要转达的内容", text: $text, axis: .vertical)
                        .lineLimit(3...8)
                } header: {
                    Text("内容")
                } footer: {
                    Text("只会转达这里确认的内容，不会附带聊天记录。")
                }
                Section {
                    ChatAttachmentPicker(attachments: $files, loading: $loadingFiles, notice: $fileNotice, willPresent: {})
                    if !recentFiles.isEmpty {
                        Menu("从此聊天选择旧附件", systemImage: "clock") {
                            ForEach(Array(recentFiles.enumerated()), id: \.offset) { _, file in
                                Button(file.name) { if files.count < 4 && !files.contains(where: { $0.id == file.id }) { files.append(file) } }
                            }
                        }.disabled(files.count >= 4 || loadingFiles)
                    }
                    ForEach(files) { file in
                        ChatAttachmentTile(attachment: file, open: { preview = file }, remove: { files.removeAll { $0.id == file.id } })
                    }
                    if loadingFiles { ProgressView("正在导入附件…") }
                    if let fileNotice { Text(fileNotice).foregroundStyle(.secondary) }
                } header: { Text("授权共享的附件") }
                  footer: { Text("只共享这里列出的附件。询问时，选中的接收方 API 会收到可读的图片或提取文字；其它原件仅保存在本机，可从交流记录取用。") }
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
                            .disabled(selectedID == nil || cleanText.isEmpty || loadingFiles)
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
        .sheet(item: $preview) { ChatAttachmentPreview(attachment: $0) }
    }

    private func recipientLabel(_ bot: Bot) -> String {
        let sameName = candidates.filter {
            RelayParser.clean($0.name).caseInsensitiveCompare(RelayParser.clean(bot.name)) == .orderedSame
        }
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
                try await send(id, payload, expectsReply, files)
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
    @State private var preview: ModelAttachment?
    let open: (UUID) -> Void

    init(entries: [RelayEntry], bots: [Bot] = [], open: @escaping (UUID) -> Void = { _ in }) {
        self.entries = entries
        self.bots = bots
        self.open = open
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
                            Button("打开只读对话", systemImage: "bubble.left.and.bubble.right") { open(entry.id) }.buttonStyle(.borderless)
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        ForEach(entry.attachments ?? []) { file in
                            ChatAttachmentTile(attachment: file, open: { preview = file })
                        }
                        if let turns = entry.turns, !turns.isEmpty {
                            // Turns are stored in chronological order; there is no per-turn timestamp.
                            ForEach(turns, id: \.id) { turn in
                                Divider()
                                exchangeMessage(from: turn.senderID, text: turn.text)
                            }
                        } else {
                            exchangeMessage(from: entry.fromID, text: entry.text)
                            if let reply = entry.reply, !reply.isEmpty {
                                Divider()
                                exchangeMessage(from: entry.toID, text: reply)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .navigationTitle("转达记录")
        .sheet(item: $preview) { ChatAttachmentPreview(attachment: $0) }
    }

    private func exchangeMessage(from senderID: UUID, text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name(for: senderID)).font(.caption).foregroundStyle(.secondary)
            Text(text).textSelection(.enabled)
        }
    }

    private func name(for id: UUID) -> String {
        bots.first { $0.id == id }?.name ?? id.uuidString
    }
}
