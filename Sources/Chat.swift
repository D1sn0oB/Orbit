import SwiftUI

struct Chat: View {
    let bot: Bot
    let isSelected: Bool
    let peers: [Bot]
    @Binding var panel: Panel?
    let openThread: (Bot) -> Void
    let goToBot: (Bot) -> Void
    let preview: (String) -> Void
    let stopMotion: () -> Void
    @State private var draft = ""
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
    func bubble(_ text: String, mine: Bool = false) -> some View {
        Text(text).textSelection(.enabled).lineSpacing(4).padding(.horizontal,16).padding(.vertical,12)
            .foregroundStyle(mine && bot.tint != 0 ? Color.white : Color.primary)
            .background(mine ? bot.themeColor.opacity(bot.tint == 0 ? 0.13 : 1) : Color(uiColor:.secondarySystemBackground),in:RoundedRectangle(cornerRadius:20,style:.continuous))
            .frame(maxWidth:760,alignment:mine ? .trailing : .leading)
            .frame(maxWidth:.infinity,alignment:mine ? .trailing : .leading)
    }
    func send(_ text:String) {
        guard !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { return }
        preview(text)
        withAnimation(.spring(response:0.38,dampingFraction:0.82)) { lines.append(text); draft = ""; choices = false }
    }
    var sample: Bool { bot.showsDemoConversation && !peers.isEmpty }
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
        return initial + lines
    }
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment:.leading,spacing:17) {
                    Text(bot.showsDemoConversation ? "界面样例 · 未连接 API" : "新会话 · 未连接 API").font(.caption).foregroundStyle(.tertiary).frame(maxWidth:.infinity)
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
                    } else if lines.isEmpty {
                        ContentUnavailableView {
                            Face(bot:bot,size:54)
                            Text("和 \(bot.name) 开始聊天")
                        } description: {
                            Text("仅本机预览，未接入模型。")
                        }.frame(maxWidth:.infinity,minHeight:300)
                    }
                    ForEach(lines.indices,id:\.self) { i in
                        bubble(lines[i],mine:true).transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    Color.clear.frame(height:1).id("end")
                }.padding(.horizontal,22).padding(.vertical,18)
            }.scrollDismissesKeyboard(.interactively)
            .onChange(of:lines.count) { _,_ in withAnimation(.spring(response:0.4,dampingFraction:0.85)) { proxy.scrollTo("end",anchor:.bottom) } }
        }
        .safeAreaInset(edge: .bottom) {
            if isSelected {
            VStack(alignment: .leading, spacing: 6) {
              if bot.animating {
                WorkLine(bot: bot, preview: !bot.isRunning, end: stopMotion)
                    .padding(.horizontal, 16)
                    .transition(.opacity)
              }
              HStack(spacing: 10) {
                TextField("向\(bot.name)提问", text: $draft, axis: .vertical)
                    .focused($typing)
                    .lineLimit(1...5)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 14)
                    .background(Color(uiColor: .systemBackground).opacity(0.92), in: RoundedRectangle(cornerRadius: 25, style: .continuous))
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 25, style: .continuous))
                Button { send(draft) } label: {
                    Image(systemName: "arrow.up")
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 42, height: 42)
                        .background(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? disabledControlColor : bot.themeColor, in: Circle())
                }
                .buttonStyle(SolidButtonStyle())
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel("发送")
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 10)
            }.animation(.easeInOut(duration: 0.22), value: bot.animating)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for:.init("ChatFind"))) { event in
            if event.object as? UUID == bot.id { typing = false; panel = nil; query = ""; searching = true }
        }
        .sheet(isPresented:$searching) {
            NavigationStack {
                List(searchableMessages.enumerated().filter { query.isEmpty || $0.element.localizedCaseInsensitiveContains(query) },id:\.offset) { item in Text(item.element) }
                    .searchable(text:$query,prompt:"搜索本会话").navigationTitle("聊天查找").toolbar { Button("完成") { searching = false } }
            }.presentationBackground(.regularMaterial)
        }
    }
}
