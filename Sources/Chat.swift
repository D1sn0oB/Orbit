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
    let options = ["先整理一份功能清单", "先做一个可以点按的原型", "交换分工，再讨论一次"]
    func bubble(_ text: String, mine: Bool = false) -> some View {
        Text(text).textSelection(.enabled).lineSpacing(4).padding(13)
            .foregroundStyle(mine && bot.tint != 0 ? Color.white : Color.primary)
            .background(mine ? bot.color.opacity(bot.tint == 0 ? 0.13 : 1) : Color(uiColor:.secondarySystemBackground),in:RoundedRectangle(cornerRadius:19))
            .frame(maxWidth:660,alignment:mine ? .trailing : .leading)
            .frame(maxWidth:.infinity,alignment:mine ? .trailing : .leading)
    }
    func send(_ text:String) {
        guard !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { return }
        lines.append(text); draft = ""; choices = false
    }
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment:.leading,spacing:14) {
                    Text("本地模拟 · 未连接 API").font(.caption).foregroundStyle(.secondary).frame(maxWidth:.infinity)
                    bubble("你们几个一起讨论一下，下一步做什么？",mine:true)
                    bubble("我把进展发给了\(peers[0].name)和\(peers[1].name)，等他们回复后，我来整理下一步方案。")
                    HStack { Rectangle().frame(height:0.5); Text("新消息").font(.caption.bold()).fixedSize(); Rectangle().frame(height:0.5) }.foregroundStyle(.blue)
                    Button { panel = .thread } label: {
                        HStack(spacing:5) {
                            Text("2 条消息，与")
                            HStack(spacing:-1) { ForEach(peers) { Face(bot:$0,size:16) } }
                            Text("2 个智能体"); Image(systemName:"chevron.right").font(.caption2)
                        }.font(.footnote).foregroundStyle(.secondary).padding(6)
                    }.frame(maxWidth:.infinity)
                    bubble("我们三个刚讨论完，建议先跑通一次完整的协作。\n\n•  \(peers[0].name)：整理需求，列出需要确认的问题。\n\n•  \(peers[1].name)：搭建原型，验证成员之间的消息往来。\n\n•  我：汇总反馈，帮你决定下一步。")
                    if choices {
                        VStack(spacing:8) {
                            HStack { Text("接下来想先做哪一步？").bold(); Spacer(); Button("关闭",systemImage:"xmark") { choices = false }.labelStyle(.iconOnly).foregroundStyle(.secondary) }
                            ForEach(options.indices,id:\.self) { i in
                                Button { send(options[i]) } label: {
                                    HStack(spacing:10) { Text(["A","B","C"][i]).font(.caption).foregroundStyle(.secondary).padding(6).background(.quaternary,in:RoundedRectangle(cornerRadius:7)); Text(options[i]); Spacer() }.frame(minHeight:40).contentShape(Rectangle())
                                }.buttonStyle(.plain)
                            }
                        }.padding().frame(maxWidth:660).background(Color(uiColor:.systemBackground),in:RoundedRectangle(cornerRadius:22)).overlay(RoundedRectangle(cornerRadius:22).stroke(.quaternary)).shadow(color:.black.opacity(0.04),radius:10)
                    }
                    ForEach(lines.indices,id:\.self) { i in bubble(lines[i],mine:true); bubble("已在本会话记录。演示模式不会发起模型请求。") }
                    Color.clear.frame(height:1).id("end")
                }.padding()
            }.scrollDismissesKeyboard(.interactively)
            .onChange(of:lines.count) { _,_ in withAnimation { proxy.scrollTo("end",anchor:.bottom) } }
        }.safeAreaInset(edge:.bottom) {
            GlassEffectContainer(spacing:10) {
                HStack(spacing:10) {
                    TextField("向\(bot.name)提问",text:$draft,axis:.vertical).focused($typing).lineLimit(1...5).padding(.horizontal,17).padding(.vertical,13).glassEffect(.regular,in:RoundedRectangle(cornerRadius:24))
                    Button { send(draft) } label: { Image(systemName:"arrow.up").font(.headline).frame(width:29,height:35) }.buttonStyle(.glassProminent).tint(bot.color).disabled(draft.isEmpty).accessibilityLabel("发送")
                }
            }.padding(.horizontal,15).padding(.bottom,8)
        }.onReceive(NotificationCenter.default.publisher(for:.init("ChatFind"))) { event in
            if event.object as? UUID == bot.id { typing = false; panel = nil; query = ""; searching = true }
        }.sheet(isPresented:$searching) {
            NavigationStack {
                List((["你们几个一起讨论一下，下一步做什么？", "我把进展发给了\(peers[0].name)和\(peers[1].name)，等他们回复后，我来整理下一步方案。", "我们三个刚讨论完，建议先跑通一次完整的协作。"] + lines).enumerated().filter { query.isEmpty || $0.element.localizedCaseInsensitiveContains(query) },id:\.offset) { item in Text(item.element) }.searchable(text:$query,prompt:"搜索本会话").navigationTitle("聊天查找").toolbar { Button("完成") { searching = false } }
            }
        }
    }
    @State private var searching = false
}
