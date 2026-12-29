import SwiftUI

struct Chat: View {
    let bot: Bot
    let isSelected: Bool
    let columnWidth: CGFloat
    let peers: [Bot]
    let relayEvents: [RelayEntry]
    let relayBots: [Bot]
    @Binding var panel: Panel?
    let openThread: (Bot) -> Void
    let goToBot: (Bot) -> Void
    let progress: (UUID, String) -> Void
    let charge: (UUID, Int) throws -> Bool
    let recordProgressUsage: (UUID, Int?) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let configure: () -> Void
    let offerPeerTool: (OrbitModelToolCall, [ModelAttachment]) -> Bool
    let openRelayRecord: (UUID) -> Void
    let cancelPeerRun: () -> Void
    let peerNotice: String?
    let shouldWelcome: Bool
    let consumeWelcome: () -> Void
    let begin: (String?, OrbitReactionEvent?, String?, [ModelAttachment]) throws -> ModelRun
    let finish: (UUID, String, Int?, Int?, String?, String?) -> Void
    let react: (Int, String?) -> Void
    @State private var request: Task<Void, Never>?
    @State private var incoming = ""
    @State private var scrollPosition = ScrollPosition()
    @State private var feedback = ""
    @State private var draft = ""
    @State private var draftAttachments: [ModelAttachment] = []
    @State private var importingAttachments = false
    @State private var attachmentNotice: String?
    @State private var attachmentPreview: ModelAttachment?
    @State private var quote: String?
    @Binding var lines: [String]
    @State private var choices = true
    @State private var query = ""
    @FocusState private var typing: Bool
    @State private var searching = false
    let options = [
        "技术拆解与开发（例如 iPad 助理原型）",
        "每日资讯速览与提醒",
        "深度调研与方案对比",
        "日程与任务规划"
    ]
    func bubble(_ text: String, mine: Bool = false, selectable: Bool = true) -> some View {
        let content = Group {
            if mine { Text(verbatim: text) }
            else if selectable { OrbitMarkdown(text: OrbitPublicReply.cleanStoredAssistant(text)).textSelection(.enabled) }
            else { OrbitMarkdown(text: OrbitPublicReply.cleanStoredAssistant(text)) }
        }.lineSpacing(4).padding(.horizontal,16).padding(.vertical,12)
            .foregroundStyle(mine ? Color.white : Color.primary)
            .background(mine ? bot.themeColor : Color(uiColor:.secondarySystemBackground),in:RoundedRectangle(cornerRadius:20,style:.continuous))
            .frame(maxWidth:760,alignment:mine ? .trailing : .leading)
        return content.frame(maxWidth: selectable ? .infinity : nil, alignment: mine ? .trailing : .leading)
    }
    func send(_ text: String) {
        send(text, attachments: [])
    }
    private func send(_ text: String, attachments: [ModelAttachment]) {
        guard request == nil, !bot.isRunning, !importingAttachments else { return }
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !attachments.isEmpty else { return }
        guard bot.modelConfiguration != nil else { configure(); return }
        start(text, attachments: attachments)
    }
    private func start(_ text: String?, reaction: OrbitReactionEvent? = nil, attachments: [ModelAttachment] = []) {
        do {
            let run = try begin(text, reaction, text != nil ? quote : nil, attachments)
            if text != nil {
                draft = ""; quote = nil
                if !attachments.isEmpty { draftAttachments = []; attachmentNotice = nil }
            }
            choices = false; incoming = ""; feedback = ""
            request = Task { @MainActor in
                var usage: Int? = nil
                var requestID: String?
                var reply = OrbitPublicReply(acceptsReaction: run.reactionIndex != nil, allowsSilence: reaction != nil)
                var completed = false
                var finishReason: String?
                var peerCall: OrbitModelToolCall?
                do {
                    try Task.checkCancellation()
                    // The optional progress request never receives this turn's attachment data.
                    if attachments.isEmpty, let quick = ModelCapabilities.progressConfiguration(for: run.config),
                       (try? charge(run.job, 1)) == true {
                        let task = reaction.map { "理解表情 \($0.emoji) 对这条消息的意思：\($0.original)" }
                            ?? text.map { $0 + (run.messages.last?.quotedText.map { "\n引用：" + $0 } ?? "") }
                            ?? "了解初始工作区并主动向用户打招呼"
                        if let (caption, tokens) = try? await ModelClient.publicProgress(config: quick, key: run.key, task: task) {
                            recordProgressUsage(run.job, tokens)
                            try Task.checkCancellation()
                            if let caption { progress(run.job, caption) }
                        }
                    }
                    try Task.checkCancellation()
                    guard try charge(run.job, 0) else { throw ModelIssue("此 Bot 已达到本机每日请求上限。") }
                    usage = try await ModelClient.stream(config: run.config, key: run.key, messages: run.messages, includeUsage: false,
                        tools: run.peerToolsEnabled ? [.contactPeer] : [], onRequestID: { requestID = $0 },
                        onFinishReason: { finishReason = $0 }, onToolCall: { peerCall = $0 }) { delta in
                        let part = reply.push(delta)
                        if let status = part.statuses.last { progress(run.job, status) }
                        if !part.text.isEmpty {
                            incoming += part.text
                        }
                    }
                    if Task.isCancelled { feedback = "已停止生成。" }
                    else { completed = true }
                } catch {
                    feedback = Task.isCancelled ? "已停止生成。" : error.localizedDescription
                    if run.peerToolsEnabled, (error as? ModelClient.Failure) == .rejected {
                        feedback += " 若此接口不支持工具调用，可在 API 配置关闭 Bot 交流工具。"
                    }
                }
                incoming += reply.drain()
                let emoji = completed ? reply.emoji : nil
                if completed && reaction == nil && peerCall == nil {
                    if finishReason == "length" {
                        feedback = run.config.outputLimit == nil
                            ? "本次达到服务商的输出上限。可降低思考深度或换模型后再试。"
                            : "本次达到模型的输出上限。可调整 API 配置里的单次输出限制，或降低思考深度后再试。"
                    } else if finishReason == "content_filter" {
                        feedback = "服务商的内容过滤中止了这次回复。"
                    } else if finishReason == "tool_calls" {
                        feedback = "模型没有返回有效的交流请求，未发给任何 Bot。"
                    } else if incoming.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && emoji == nil {
                        feedback = "这次没有收到可显示的回复。可以重发消息，或换一个模型试试。"
                    }
                }
                finish(run.job, incoming, usage, run.reactionIndex, emoji, requestID)
                incoming = ""; request = nil
                if completed, let peerCall {
                    typing = false
                    if !offerPeerTool(peerCall, attachments) {
                        feedback = "Bot 提出的交流请求缺少有效对象或消息，未发给任何 Bot。"
                    }
                }
            }
        } catch { feedback = error.localizedDescription }
    }
    var sample: Bool { bot.modelConfiguration == nil && bot.showsDemoConversation && !peers.isEmpty }
    private struct TimelineRow: Identifiable {
        enum ID: Hashable { case message(Int), relay(UUID) }
        enum Content { case message(index: Int), relay(RelayEntry) }

        let content: Content
        let date: Date?
        let sortDate: Date
        var separator: Date? = nil
        var id: ID {
            switch content {
            case .message(let index): return .message(index)
            case .relay(let entry): return .relay(entry.id)
            }
        }
    }

    private var chatRelayEvents: [RelayEntry] {
        relayEvents.filter { $0.fromID == bot.id || $0.toID == bot.id }
    }

    private func timeline(events: [RelayEntry]) -> [TimelineRow] {
        var rows = events.map { TimelineRow(content: .relay($0), date: $0.createdAt, sortDate: $0.createdAt) }
        var previousMessageDate = Date.distantPast
        for (index, message) in bot.modelHistory.enumerated() {
            // Legacy messages without a stamp keep their order relative to the last dated message.
            if let sentAt = message.sentAt { previousMessageDate = sentAt }
            rows.append(TimelineRow(content: .message(index: index), date: message.sentAt, sortDate: previousMessageDate))
        }
        // Stable sort keeps message order on ties and puts the activity before a same-time report.
        rows.sort { $0.sortDate < $1.sortDate }
        var previous: Date?
        for index in rows.indices {
            guard let date = rows[index].date else { continue }
            if ChatClock.needsSeparator(date, after: previous) { rows[index].separator = date }
            previous = date
        }
        return rows
    }

    @ViewBuilder private var liveMessages: some View {
        let events = chatRelayEvents
        let eventIDs = Set(events.map(\.id))
        ForEach(timeline(events: events)) { row in
            if let date = row.separator {
                Text(ChatClock.label(date))
                    .font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .accessibilityAddTraits(.isHeader)
            }
            switch row.content {
            case .message(let index):
                let message = bot.modelHistory[index]
                messageRow(message, at: index)
                // Keep older linked reports reachable if their activity isn't in this timeline.
                if let id = message.relayID, !eventIDs.contains(id) {
                    Button("查看 Bot 交流记录", systemImage: "bubble.left.and.bubble.right") { showRelayRecord(id) }
                        .buttonStyle(.glass)
                }
            case .relay(let entry):
                relayActivity(entry)
            }
        }
        if !incoming.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            bubble(incoming)
        }
        if !feedback.isEmpty { Text(feedback).font(.footnote).foregroundStyle(.secondary) }
        if let peerNotice { Text(peerNotice).font(.footnote).foregroundStyle(.secondary) }
    }

    private func messageRow(_ message: ModelMessage, at index: Int) -> some View {
        MessageReactionRow(message: message, botName: bot.name, reply: {
            quote = message.content.isEmpty && !(message.attachments ?? []).isEmpty
                ? "附件" : String(message.content.prefix(1800))
            typing = true
        }) { emoji in
            let next = message.userReaction == emoji ? nil : emoji
            react(index, next)
            if let next, message.role == "assistant", bot.modelConfiguration != nil {
                if request == nil && !bot.isRunning {
                    start(nil, reaction: OrbitReactionEvent(index: index, emoji: next, original: String(message.content.prefix(1800))))
                } else { feedback = "表情已贴上；Bot 正忙，本次不另发请求。" }
            }
        } label: {
            VStack(alignment: message.role == "user" ? .trailing : .leading, spacing: 4) {
                if let quoted = message.quotedText {
                    Label(quoted, systemImage: "arrowshape.turn.up.left")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                if let attachments = message.attachments {
                    ForEach(attachments) { attachment in
                        ChatAttachmentTile(attachment: attachment, open: { showAttachment(attachment) })
                    }
                }
                if !message.content.isEmpty || (message.attachments ?? []).isEmpty {
                    bubble(message.content, mine: message.role == "user", selectable: false)
                }
            }
        }.frame(maxWidth: .infinity, alignment: message.role == "user" ? .trailing : .leading)
    }

    private func showRelayRecord(_ id: UUID) {
        typing = false
        openRelayRecord(id)
    }

    private func relayActivity(_ entry: RelayEntry) -> some View {
        let outbound = entry.fromID == bot.id
        let peerID = outbound ? entry.toID : entry.fromID
        let peer = relayBots.first { $0.id == peerID }
        let peerName = peer?.name ?? "已移除的 Bot"
        let direction = outbound ? "发消息给" : "收到来自"
        return Button { showRelayRecord(entry.id) } label: {
            HStack(spacing: 6) {
                Text(verbatim: direction)
                Group {
                    if let peer { Face(bot: peer, size: 19) }
                    else { Image(systemName: "person.crop.circle").font(.system(size: 19)) }
                }.accessibilityHidden(true)
                Text(verbatim: peerName).fontWeight(.semibold)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .font(.footnote).foregroundStyle(.secondary)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Color.primary.opacity(0.045), in: Capsule())
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(direction) \(peerName)")
        .accessibilityHint("打开双方的只读交流记录")
        .frame(maxWidth: .infinity)
    }
    var participantNames: String {
        var seen = Set<String>()
        var labels: [String] = []
        for peer in peers where seen.insert(peer.name).inserted {
            let count = peers.filter { $0.name == peer.name }.count
            if count == 1 { labels.append(peer.name) }
            else {
                let numerals = ["", "", "两个", "三个", "四个", "五个", "六个", "七个", "八个", "九个", "十个"]
                let quantity = count < numerals.count ? numerals[count] : "\(count)个"
                labels.append("\(quantity)\(peer.name)")
            }
        }
        return labels.joined(separator: "、")
    }
    var summary: String { "我和\(participantNames)聊过了。我们建议先定下方向，再决定如何分工。" }
    var searchableMessages: [String] {
        let initial = sample ? options + ["你们几个一起讨论一下，下一步做什么？", summary] : []
        return initial + lines + bot.modelHistory.map(\.content)
    }
    private var canSendDraft: Bool {
        request == nil && !importingAttachments &&
            (!draftAttachments.isEmpty || !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    private func showAttachment(_ attachment: ModelAttachment) {
        typing = false
        attachmentPreview = attachment
    }

    @ViewBuilder private var attachmentDraft: some View {
        if !draftAttachments.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(draftAttachments) { attachment in
                        ChatAttachmentTile(attachment: attachment, open: { showAttachment(attachment) }, remove: {
                            draftAttachments.removeAll { $0.id == attachment.id }
                        })
                    }
                }
                .padding(.horizontal, 18)
            }
            .scrollIndicators(.hidden)
            Text("仅向模型发送支持的图片和提取的文字；Bot 可随本轮交流转交这些附件。原件保存在本机，历史附件不会自动共享。")
                .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 22)
        }
        if importingAttachments {
            ProgressView("正在导入附件…").font(.footnote).padding(.horizontal, 22)
        }
        if let attachmentNotice {
            HStack(spacing: 8) {
                Text(verbatim: attachmentNotice).font(.footnote).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Button("关闭附件提示", systemImage: "xmark") { self.attachmentNotice = nil }
                    .labelStyle(.iconOnly)
            }
            .padding(.horizontal, 22)
        }
    }

    var body: some View {
        ScrollView(.vertical) {
                VStack(alignment:.leading,spacing:17) {
                    Text(bot.modelConfiguration?.model ?? (bot.showsDemoConversation ? "界面样例 · 未连接 API" : "未配置 API")).font(.caption).foregroundStyle(.tertiary).frame(maxWidth:.infinity)
                    if sample {
                        bubble("你们几个一起讨论一下，下一步做什么？",mine:true)
                        bubble("好的，我现在就去问问 \(participantNames)，看看他们的建议。")
                        HStack(spacing:10) {
                            Rectangle().fill(.blue.opacity(0.4)).frame(height:1)
                            Text("新消息").font(.caption.weight(.semibold)).foregroundStyle(.blue)
                            Rectangle().fill(.blue.opacity(0.4)).frame(height:1)
                        }
                        DiscussionLink(peers: peers, open: { peer in
                            typing = false
                            openThread(peer)
                        }, go: goToBot)
                        bubble(summary)
                        if choices && lines.isEmpty {
                            VStack(alignment:.leading,spacing:11) {
                                HStack(alignment:.firstTextBaseline) {
                                    Text("你更想让我先研究哪个方向？").font(.headline)
                                    Spacer(minLength:8)
                                    Button { withAnimation(.spring(response:0.35,dampingFraction:0.8)) { choices = false } } label: { Image(systemName:"xmark").font(.caption.weight(.semibold)).foregroundStyle(.tertiary).padding(7).contentShape(Circle()) }.buttonStyle(.plain).accessibilityLabel("关闭建议")
                                }
                                ForEach(options.indices,id:\.self) { i in
                                    Button { send(options[i]) } label: {
                                        HStack(alignment:.top,spacing:13) {
                                            Text(String(UnicodeScalar(65+i)!)).font(.caption.weight(.semibold)).foregroundStyle(.white)
                                                .frame(width:27,height:27).background(bot.themeColor,in:RoundedRectangle(cornerRadius:8,style:.continuous))
                                            Text(options[i]).font(.body).foregroundStyle(.primary).multilineTextAlignment(.leading)
                                            Spacer(minLength:0)
                                            Image(systemName:"arrow.up.right").font(.caption2.weight(.semibold)).foregroundStyle(.tertiary).padding(.top,5)
                                        }.padding(.vertical,8).padding(.horizontal,4).contentShape(Rectangle())
                                    }.buttonStyle(.plain)
                                    if i < options.count-1 { Divider().padding(.leading,43) }
                                }
                            }
                            .padding(.horizontal,20).padding(.top,16).padding(.bottom,12).frame(maxWidth:760,alignment:.leading)
                            .background(Color(uiColor:.systemBackground),in:RoundedRectangle(cornerRadius:26,style:.continuous))
                            .overlay(RoundedRectangle(cornerRadius:26,style:.continuous).stroke(Color.primary.opacity(0.07),lineWidth:1))
                            .shadow(color:.black.opacity(0.055),radius:18,x:0,y:7)
                            .transition(.asymmetric(insertion:.scale(scale:0.97,anchor:.top).combined(with:.opacity),removal:.scale(scale:0.98,anchor:.top).combined(with:.opacity)))
                        }
                    } else if lines.isEmpty && bot.modelHistory.isEmpty && chatRelayEvents.isEmpty {
                        ContentUnavailableView {
                            Face(bot:bot,size:54)
                            Text("和 \(bot.name) 开始聊天")
                        } description: {
                            Text(bot.modelConfiguration == nil ? "配置自己的 OpenAI 兼容 API 后即可对话。" : "发送一条消息开始对话。")
                        } actions: {
                            if bot.modelConfiguration == nil { Button("配置 API", action: configure).buttonStyle(.glass) }
                        }.frame(maxWidth:.infinity,minHeight:300)
                    }
                    ForEach(lines.indices,id:\.self) { i in
                        bubble(lines[i],mine:true).transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    liveMessages
                    Color.clear.frame(height: 1).accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 22).padding(.vertical, 18)
                .frame(width: columnWidth, alignment: .leading)
            }
            .scrollPosition($scrollPosition)
            .defaultScrollAnchor(.bottomLeading, for: .initialOffset)
            .clipped()
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: bot.modelHistory.count) { _, _ in if isSelected { scrollPosition.scrollTo(edge: .bottom) } }
            .onChange(of: chatRelayEvents.count) { old, count in
                if isSelected && count > old { scrollPosition.scrollTo(edge: .bottom) }
            }
            .onChange(of: bot.isRunning) { _, running in
                if isSelected && running { scrollPosition.scrollTo(edge: .bottom) }
            }
            .onChange(of: incoming.isEmpty) { _, empty in if isSelected && !empty { scrollPosition.scrollTo(edge: .bottom) } }
            .onChange(of:lines.count) { _,_ in withAnimation(.spring(response:0.4,dampingFraction:0.85)) { scrollPosition.scrollTo(edge: .bottom) } }
        .safeAreaInset(edge: .bottom) {
            if isSelected {
            VStack(alignment: .leading, spacing: 6) {
              if bot.isRunning {
                WorkLine(bot: bot)
                    .padding(.horizontal, 18)
                    .transition(.opacity)
              }
              if let quote {
                HStack {
                    Label(quote, systemImage: "arrowshape.turn.up.left").lineLimit(2)
                    Spacer(minLength: 8)
                    Button("取消引用", systemImage: "xmark") { self.quote = nil }.labelStyle(.iconOnly)
                }.font(.footnote).padding(.horizontal, 22)
              }
              attachmentDraft
              HStack(spacing: 10) {
                ChatAttachmentPicker(attachments: $draftAttachments, loading: $importingAttachments,
                                     notice: $attachmentNotice, willPresent: { typing = false })
                TextField("向\(bot.name)提问", text: $draft, axis: .vertical)
                    .focused($typing)
                    .lineLimit(1...5)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 14)
                    .background(Color(uiColor: .systemBackground).opacity(0.92), in: RoundedRectangle(cornerRadius: 25, style: .continuous))
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 25, style: .continuous))
                Button {
                    if bot.isRunning {
                        if let request { request.cancel() }
                        else { cancelPeerRun() }
                    } else { send(draft, attachments: draftAttachments) }
                } label: {
                    Image(systemName: bot.isRunning ? "stop.fill" : "arrow.up")
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 42, height: 42)
                        .background(!bot.isRunning && !canSendDraft ? disabledControlColor : bot.themeColor, in: Circle())
                }
                .buttonStyle(SolidButtonStyle())
                .disabled(!bot.isRunning && !canSendDraft)
                .accessibilityLabel(bot.isRunning ? "停止生成" : "发送")
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 10)
            }.background(Color(uiColor: .systemBackground))
             .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: bot.isRunning)
            }
        }
        .onChange(of: shouldWelcome, initial: true) { _, requested in
            if requested { consumeWelcome(); start(nil) }
        }
        .onDisappear { request?.cancel() }
        .onReceive(NotificationCenter.default.publisher(for:.init("ChatFind"))) { event in
            if event.object as? UUID == bot.id { typing = false; panel = nil; query = ""; searching = true }
        }
        .sheet(item: $attachmentPreview) { attachment in
            ChatAttachmentPreview(attachment: attachment)
        }
        .sheet(isPresented:$searching) {
            NavigationStack {
                List(searchableMessages.enumerated().filter { query.isEmpty || $0.element.localizedCaseInsensitiveContains(query) },id:\.offset) { item in Text(item.element) }
                    .searchable(text:$query,prompt:"搜索本会话").navigationTitle("聊天查找").toolbar { Button("完成") { searching = false } }
            }.presentationBackground(.regularMaterial)
        }
    }
}
