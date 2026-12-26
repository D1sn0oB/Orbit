import SwiftUI

@main struct OrbitApp: App {
    var body: some Scene { WindowGroup { Home() } }
}
let palette: [Color] = [.primary,.brown,.red,.orange,.yellow,.green,.mint,.blue,.purple,.pink,.gray]
let marks = ["circle.fill","cloud.fill","square.fill","sparkle","seal.fill","heart.fill","pawprint.fill","drop.fill","capsule.fill","triangle.fill","pentagon.fill","star.fill","hexagon.fill","snowflake"]
struct Bot: Identifiable {
    let id = UUID()
    var name: String
    var mark: Int
    var tint: Int
    var pinned = false
    var showsDemoConversation = true
    var color: Color { palette[tint] }
}
struct Face: View {
    let bot: Bot
    var size: CGFloat = 26
    var body: some View {
        ZStack {
            Image(systemName: marks[bot.mark]).resizable().scaledToFit().foregroundStyle(bot.color)
            if bot.mark != 13 {
                HStack(spacing: size * 0.08) {
                    ForEach(0..<2) { _ in Capsule().frame(width:size*0.085,height:size*0.2) }
                }.foregroundStyle(bot.tint == 0 ? Color(uiColor:.systemBackground) : Color.white)
            }
        }.frame(width:size,height:size).rotationEffect(.degrees(-21))
    }
}
enum Panel: String, Identifiable {
    case search, add, thread, info, find
    var id: String { rawValue }
}
struct Home: View {
    @State private var bots = [Bot(name:"云朵",mark:0,tint:0,pinned:true),Bot(name:"小禾",mark:2,tint:8),Bot(name:"小禾",mark:7,tint:0)]
    @State private var selected: UUID?
    @State private var panel: Panel?
    @State private var pinnedOnly = false
    @State private var rename = false
    @State private var newName = ""
    @State private var recent: [UUID] = []
    var current: Bot { bots.first { $0.id == selected } ?? bots[1] }
    var peers: [Bot] { bots.prefix(3).filter { $0.id != current.id } }
    func go(_ b: Bot) { selected = b.id; panel = nil }
    func row(_ b: Bot) -> some View {
        NavigationLink(value:b.id) {
            HStack(spacing:14) {
                Face(bot:b).overlay(alignment:.bottomTrailing) {
                    if b.pinned { Image(systemName:"star.fill").font(.caption).foregroundStyle(.orange).offset(x:3,y:3) }
                }
                Text(b.name)
            }.padding(.vertical,6)
        }.contextMenu {
            Button(b.pinned ? "取消置顶" : "置顶") { if let i = bots.firstIndex(where:{$0.id == b.id}) { bots[i].pinned.toggle() } }
        }
    }
    var body: some View {
        NavigationSplitView {
            List(selection:$selected) {
                Section("已置顶") { ForEach(bots.filter { $0.pinned }) { row($0) } }
                if !pinnedOnly { Section { ForEach(bots.filter { !$0.pinned }) { row($0) } } }
            }.navigationSplitViewColumnWidth(min:225,ideal:285,max:390)
            .toolbar {
                ToolbarItem(placement:.topBarLeading) { Button("搜索",systemImage:"magnifyingglass") { panel = .search } }
                ToolbarItemGroup(placement:.topBarTrailing) {
                    Button("筛选",systemImage:pinnedOnly ? "star.fill" : "line.3.horizontal.decrease") { pinnedOnly.toggle() }
                    Button("添加",systemImage:"plus") { panel = .add }
                }
            }.safeAreaInset(edge:.bottom) { Label("本地演示 · 0.1",systemImage:"person.crop.circle").foregroundStyle(.secondary).padding() }
        } detail: {
            ZStack {
                ForEach(bots) { b in
                    Chat(bot:b, peers:Array(bots.prefix(3).filter { $0.id != b.id }.prefix(2)), panel:$panel)
                        .opacity(b.id == current.id ? 1 : 0).allowsHitTesting(b.id == current.id).accessibilityHidden(b.id != current.id)
                }
            }.navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.principal) {
                    Button { panel = .info } label: {
                        HStack { Face(bot:current,size:21); Text(current.name).lineLimit(1) }.padding(.horizontal,12).padding(.vertical,8)
                            .glassEffect(.regular.interactive(), in: Capsule())
                    }.buttonStyle(.plain)
                }
                ToolbarItem(placement:.topBarTrailing) {
                    Menu("更多",systemImage:"ellipsis") {
                        Button("查看资料",systemImage:"person.crop.circle") { panel = .info }
                        Button("重命名",systemImage:"square.and.pencil") { newName = current.name; rename = true }
                        Button("在聊天中查找",systemImage:"magnifyingglass") { NotificationCenter.default.post(name:.init("ChatFind"),object:current.id) }
                    }
                }
            }
        }.onAppear { if selected == nil { selected = bots[1].id } }
        .onChange(of:selected) { _, id in if let id { recent.removeAll { $0 == id }; recent.insert(id,at:0) } }
        .alert("重命名",isPresented:$rename) {
            TextField("名称",text:$newName)
            Button("取消",role:.cancel) {}
            Button("保存") { if let i = bots.firstIndex(where:{$0.id == selected}), !newName.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty { bots[i].name = newName } }
        }.sheet(item:$panel) { p in
            PanelView(kind:p, bot:current, others:Array(peers.prefix(2)), bots:bots.sorted { (recent.firstIndex(of:$0.id) ?? 999) < (recent.firstIndex(of:$1.id) ?? 999) }, go:go, add:{ b in var fresh = b; fresh.showsDemoConversation = false; bots.append(fresh); go(fresh) })
        }
    }
}
