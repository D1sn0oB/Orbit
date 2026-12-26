import SwiftUI

struct PanelView: View {
    let kind: Panel
    let bot: Bot
    let others: [Bot]
    let bots: [Bot]
    let go: (Bot)->Void
    let add: (Bot)->Void
    @Environment(\.dismiss) private var dismiss
    @State private var draft = Bot(name:"",mark:4,tint:9)
    @State private var query = ""
    @FocusState private var focus: Bool
    var clean: String { draft.name.trimmingCharacters(in:.whitespacesAndNewlines) }
    var body: some View {
        NavigationStack {
            Group {
                switch kind {
                case .add: editor
                case .search, .find:
                    VStack {
                        TextField("搜索智能体",text:$query).focused($focus).padding(13).glassEffect().padding(.horizontal)
                        List { Section(query.isEmpty ? "最近" : "搜索结果") {
                            ForEach(bots.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }) { b in jump(b) }
                        } }.listStyle(.plain)
                    }.onAppear { focus = true }
                case .info:
                    VStack(spacing:20) { Face(bot:bot,size:74); Text(bot.name).font(.title.bold()); Text("演示成员 · 本机临时会话").foregroundStyle(.secondary); Text("ID · \(bot.id.uuidString.prefix(8))").font(.caption.monospaced()) }
                case .thread:
                    List {
                        Section("参与成员 · 点击切换会话") { ForEach(others) { b in jump(b) } }
                        Section("模拟交流记录") {
                            ForEach(others.indices,id:\.self) { i in
                                let b = others[i]
                                Label { Text("\(bot.name) → \(b.name)：下一步你建议做什么？") } icon: { Face(bot:bot,size:20) }
                                Label { Text(i == 0 ? "我来整理需求和待确认的问题。" : "我来做原型，先验证消息往来。") } icon: { Face(bot:b,size:20) }
                            }
                        }
                    }
                }
            }.navigationTitle(kind == .add ? "创建演示智能体" : kind == .thread ? "讨论详情" : kind == .info ? "查看资料" : "搜索")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button("关闭",systemImage:"xmark") { dismiss() } } }
        }.presentationSizing(.form)
    }
    func jump(_ b: Bot) -> some View {
        Button { go(b) } label: { HStack(spacing:14) { Face(bot:b); Text(b.name); Spacer(); Image(systemName:"chevron.right").font(.caption).foregroundStyle(.secondary) }.contentShape(Rectangle()) }.buttonStyle(.plain)
    }
    var editor: some View {
        ScrollView {
            VStack(spacing:25) {
                Face(bot:draft,size:68).padding(.top,14)
                TextField("为智能体取个名字",text:$draft.name).multilineTextAlignment(.center).font(.title3.bold()).padding().background(Color(uiColor:.secondarySystemBackground),in:RoundedRectangle(cornerRadius:16))
                LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:5),spacing:10) {
                    ForEach(marks.indices,id:\.self) { i in
                        Button { draft.mark = i } label: {
                            Face(bot:Bot(name:"",mark:i,tint:draft.tint),size:32).frame(width:46,height:46).overlay(Circle().stroke(Color.secondary.opacity(i == draft.mark ? 0.45 : 0),lineWidth:2))
                        }.buttonStyle(.plain).accessibilityLabel("样式 \(i+1)")
                    }
                }.frame(maxWidth:310)
                LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:6)) {
                    ForEach(palette.indices,id:\.self) { i in
                        Button { draft.tint = i } label: { Circle().fill(palette[i]).frame(width:25,height:25).padding(8).overlay(Circle().stroke(Color.secondary.opacity(i == draft.tint ? 0.5 : 0),lineWidth:2)) }.buttonStyle(.plain).accessibilityLabel("颜色 \(i+1)")
                    }
                }.frame(maxWidth:420)
                Text("仅用于界面预览，退出应用后不保留。").font(.footnote).foregroundStyle(.secondary)
            }.padding()
        }.safeAreaInset(edge:.bottom) {
            Button { var b = draft; b.name = clean; add(b) } label: { Text("创建").bold().frame(maxWidth:.infinity).padding(.vertical,7) }.buttonStyle(.glassProminent).tint(draft.color).disabled(clean.isEmpty).padding()
        }
    }
}
