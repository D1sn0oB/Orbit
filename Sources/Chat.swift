import SwiftUI

struct Chat: View {
    let bot: Bot
    let peers: [Bot]
    @Binding var panel: Panel?
    @State private var draft = ""
    @State private var lines: [String] = []
    @State private var choices = true
    @State private var query = ""
    @FocusState private var typing: Bool
    @State private var searching = false
    @State private var welcome: String?
    @State private var isThinking = false
    let options = [
        "技术拆解与开发（例如 iPad 助理原型）",
        "每日资讯速览与提醒",
        "深度调研与方案对比",
        "日程与任务规划"
    ]
    func bubble(_ text: String, mine: Bool = false) -> some View {
        Text(text).textSelection(.enabled).lineSpacing(4).padding(.horizontal,16).padding(.vertical,12)
            .foregroundStyle(mine && bot.tint != 0 ? Color.white : Color.primary)
            .background(mine ? bot.color.opacity(bot.tint == 0 ? 0.13 : 1) : Color(uiColor:.secondarySystemBackground),in:RoundedRectangle(cornerRadius:20,style:.continuous))
            .frame(maxWidth:760,alignment:mine ? .trailing : .leading)
            .frame(maxWidth:.infinity,alignment:mine ? .trailing : .leading)
    }
    func send(_ text:String) {
        guard !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { return }
        withAnimation(.spring(response:0.38,dampingFraction:0.82)) { lines.append(text); draft = ""; choices = false }
    }
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment:.leading,spacing:17) {
                    Text("本地模拟 · 未连接 API").font(.caption).foregroundStyle(.tertiary).frame(maxWidth:.infinity)
                    if bot.showsDemoConversation {
                        bubble("你们几个一起讨论一下，下一步做什么？",mine:true)
                        bubble("好的，我现在就去问问 \(peers[0].name) 和 \(peers[1].name)，看看他们的建议。")
                        HStack(spacing:10) {
                            Rectangle().fill(.blue.opacity(0.4)).frame(height:1)
                            Text("新消息").font(.caption.weight(.semibold)).foregroundStyle(.blue)
                            Rectangle().fill(.blue.opacity(0.4)).frame(height:1)
                        }
                        Button { panel = .thread } label: {
                            HStack(spacing:7) {
                                Text("2 条消息，与")
                                HStack(spacing:-2) { ForEach(peers) { Face(bot:$0,size:19) } }
                                Text("\(peers.count) 个 Bot")
                                Image(systemName:"chevron.right").font(.caption2.weight(.bold))
                            }.font(.subheadline).foregroundStyle(.secondary).padding(.vertical,5).contentShape(Rectangle())
                        }.buttonStyle(.plain).frame(maxWidth:.infinity)
                        bubble("刚才我和 \(peers[0].name) 聊过了。我们觉得先明确你希望我优先帮忙的方向会更有效。")
                        if choices {
                            VStack(alignment:.leading,spacing:11) {
                                HStack(alignment:.firstTextBaseline) {
                                    Text("你更想让我先研究哪个方向？").font(.headline)
                                    Spacer(minLength:8)
                                    Button { withAnimation(.spring(response:0.35,dampingFraction:0.8)) { choices = false } } label: { Image(systemName:"xmark").font(.caption.weight(.semibold)).foregroundStyle(.tertiary).padding(7).contentShape(Circle()) }.buttonStyle(.plain).accessibilityLabel("关闭建议")
                                }
                                ForEach(options.indices,id:\.self) { i in
                                    Button { send(options[i]) } label: {
                                        HStack(alignment:.top,spacing:13) {
                                            Text(String(UnicodeScalar(65+i)!)).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                                .frame(width:27,height:27).background(Color(uiColor:.tertiarySystemFill),in:RoundedRectangle(cornerRadius:8,style:.continuous))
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
                        ForEach(lines.indices,id:\.self) { i in
                            bubble(lines[i],mine:true)
                            bubble("已在本会话记录。演示模式不会发起模型请求。")
                        }
                    } else {
                        if isThinking {
                            HStack(spacing:11) {
                                Face(bot:bot,size:24).symbolEffect(.pulse,options:.repeating)
                                Text("正在仔细思考").font(.subheadline).foregroundStyle(.secondary)
                                ProgressView().controlSize(.small)
                            }.padding(.top,24).transition(.opacity.combined(with:.scale(scale:0.96,anchor:.leading)))
                        }
                        if let welcome {
                            bubble(welcome).transition(.move(edge:.bottom).combined(with:.opacity))
                        }
                        ForEach(lines.indices,id:\.self) { i in
                            bubble(lines[i],mine:true)
                            bubble("这是本地演示版本，尚未连接 AI API。")
                        }
                        if welcome == nil && !isThinking {
                            ContentUnavailableView {
                                Face(bot:bot,size:54).padding(.bottom,6)
                                Text("和 \(bot.name) 开始聊天")
                            } description: {
                                Text("这是一个全新的会话。")
                            }.frame(maxWidth:.infinity,minHeight:260)
                        }
                    }
                    Color.clear.frame(height:1).id("end")
                }.padding(.horizontal,22).padding(.vertical,18)
            }.scrollDismissesKeyboard(.interactively)
            .onChange(of:lines.count) { _,_ in withAnimation(.spring(response:0.4,dampingFraction:0.85)) { proxy.scrollTo("end",anchor:.bottom) } }
        }
        .onAppear {
            guard !bot.showsDemoConversation, welcome == nil, !isThinking else { return }
            isThinking = true
            DispatchQueue.main.asyncAfter(deadline:.now() + 1.15) {
                guard !bot.showsDemoConversation else { return }
                withAnimation(.spring(response:0.48,dampingFraction:0.82)) {
                    isThinking = false
                    welcome = "你好！我是 \(bot.name)。我先检查了当前可用信息：这是本地演示版，尚未连接 AI API，所以无法读取模型账户额度；任务中心也还没有接入。告诉我你现在最希望我负责什么？"
                }
            }
        }
        .safeAreaInset(edge:.bottom) {
            GlassEffectContainer(spacing:10) {
                HStack(spacing:10) {
                    TextField("向\(bot.name)提问",text:$draft,axis:.vertical).focused($typing).lineLimit(1...5).padding(.horizontal,18).padding(.vertical,14).glassEffect(.regular,in:RoundedRectangle(cornerRadius:25,style:.continuous))
                    Button { send(draft) } label: { Image(systemName:"arrow.up").font(.headline).frame(width:32,height:36) }.buttonStyle(.glassProminent).tint(bot.color).disabled(draft.isEmpty).accessibilityLabel("发送")
                }
            }.padding(.horizontal,18).padding(.bottom,10)
        }
        .onReceive(NotificationCenter.default.publisher(for:.init("ChatFind"))) { event in
            if event.object as? UUID == bot.id { typing = false; panel = nil; query = ""; searching = true }
        }
        .sheet(isPresented:$searching) {
            NavigationStack {
                List((options + ["你们几个一起讨论一下，下一步做什么？", "刚才我和 \(peers[0].name) 聊过了。"] + lines).enumerated().filter { query.isEmpty || $0.element.localizedCaseInsensitiveContains(query) },id:\.offset) { item in Text(item.element) }
                    .searchable(text:$query,prompt:"搜索本会话").navigationTitle("聊天查找").toolbar { Button("完成") { searching = false } }
            }.presentationBackground(.regularMaterial)
        }
    }
}
