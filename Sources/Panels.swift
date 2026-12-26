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
            }.navigationTitle(kind == .add ? "创建新 Bot" : kind == .thread ? "讨论详情" : kind == .info ? "查看资料" : "搜索")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement:.cancellationAction) { Button("关闭",systemImage:"xmark") { dismiss() } } }
        }.presentationBackground(.regularMaterial).presentationCornerRadius(30).presentationDragIndicator(.hidden).presentationSizing(.form)
    }
    func jump(_ b: Bot) -> some View {
        Button { go(b) } label: { HStack(spacing:14) { Face(bot:b); Text(b.name); Spacer(); Image(systemName:"chevron.right").font(.caption).foregroundStyle(.secondary) }.contentShape(Rectangle()) }.buttonStyle(.plain)
    }
    var editor: some View {
        ScrollView {
            VStack(spacing:25) {
                Face(bot:draft,size:72)
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.bounce,value:draft.mark)
                    .rotationEffect(.degrees(Double((draft.mark % 5) - 2) * 2.2))
                    .scaleEffect(1.03)
                    .animation(.spring(response:0.48,dampingFraction:0.62),value:draft.mark)
                    .animation(.spring(response:0.48,dampingFraction:0.62),value:draft.tint)
                    .padding(.top,14)
                TextField("",text:$draft.name,prompt:Text("为 Bot 取个名字").foregroundStyle(.secondary))
                    .multilineTextAlignment(.center).font(.title3.weight(.semibold)).foregroundStyle(.primary)
                    .padding(.horizontal,18).padding(.vertical,17)
                    .glassEffect(.regular.tint(.white).interactive(),in:RoundedRectangle(cornerRadius:18,style:.continuous))
                    .overlay(RoundedRectangle(cornerRadius:18,style:.continuous).stroke(Color.primary.opacity(0.055),lineWidth:1))
                    .padding(.horizontal,2)
                LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:5),spacing:10) {
                    ForEach(marks.indices,id:\.self) { i in
                        Button {
                            withAnimation(.spring(response:0.48,dampingFraction:0.58)) { draft.mark = i }
                        } label: {
                            Face(bot:Bot(name:"",mark:i,tint:draft.tint),size:31)
                                .frame(width:48,height:48)
                                .background(draft.mark == i ? Color(uiColor:.secondarySystemFill) : .clear,in:RoundedRectangle(cornerRadius:15,style:.continuous))
                                .overlay(RoundedRectangle(cornerRadius:15,style:.continuous).stroke(Color.primary.opacity(draft.mark == i ? 0.20 : 0),lineWidth:1.5))
                                .scaleEffect(draft.mark == i ? 1.08 : 1)
                                .animation(.spring(response:0.38,dampingFraction:0.62),value:draft.mark)
                        }.buttonStyle(.plain).accessibilityLabel("头像样式 \(i+1)")
                    }
                }.frame(maxWidth:310).padding(.top,2)
                LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:6),spacing:4) {
                    ForEach(palette.indices,id:\.self) { i in
                        Button {
                            withAnimation(.spring(response:0.42,dampingFraction:0.68)) { draft.tint = i }
                        } label: {
                            Circle().fill(palette[i]).frame(width:23,height:23).padding(8)
                                .overlay(Circle().stroke(Color.primary.opacity(i == draft.tint ? 0.32 : 0),lineWidth:2).padding(3))
                                .scaleEffect(i == draft.tint ? 1.08 : 1)
                                .animation(.spring(response:0.38,dampingFraction:0.62),value:draft.tint)
                        }.buttonStyle(.plain).accessibilityLabel("颜色 \(i+1)")
                    }
                }.frame(maxWidth:410)
                Text("仅用于界面预览，退出应用后不保留。").font(.footnote).foregroundStyle(.secondary)
            }.padding()
        }.safeAreaInset(edge:.bottom) {
            Button { var b = draft; b.name = clean; add(b) } label: {
                Text("创建").font(.headline.weight(.semibold)).foregroundStyle(.white).frame(maxWidth:.infinity).padding(.vertical,15)
                    .background(clean.isEmpty ? Color(uiColor:.systemGray2) : Color.black,in:Capsule())
            }.buttonStyle(.plain).disabled(clean.isEmpty).padding(.horizontal,2).padding(.bottom,2)
        }
    }
}
