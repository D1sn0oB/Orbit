import SwiftUI

@main struct OrbitApp: App {
    var body: some Scene { WindowGroup { Home() } }
}

enum Panel: String, Identifiable {
    case search, add, info, find
    var id: String { rawValue }
}

private struct BotGroup: Identifiable {
    let name: String
    let bots: [Bot]
    var id: String { name }
}

struct Home: View {
    @State private var bots = [
        Bot(name: "云朵", mark: 0, tint: 0, pinned: true),
        Bot(name: "小禾", mark: 2, tint: 8),
        Bot(name: "小禾", mark: 7, tint: 0)
    ]
    @State private var selected: UUID?
    @State private var panel: Panel?
    @State private var pinnedOnly = false
    @State private var showsHidden = false
    @State private var rename = false
    @State private var renameTarget: UUID?
    @State private var newName = ""
    @State private var groupTarget: Bot?
    @State private var recent: [UUID] = []
    @State private var threadTarget: Bot?
    @State private var deleteTarget: UUID?
    @State private var confirmDelete = false

    private var visibleBots: [Bot] { bots.filter { showsHidden || !$0.hidden } }
    private var current: Bot { bots.first { $0.id == selected } ?? bots[0] }
    private var peers: [Bot] { bots.filter { $0.id != current.id && !$0.hidden } }
    private var regularBots: [Bot] { visibleBots.filter { !$0.pinned } }
    private var ungroupedBots: [Bot] { regularBots.filter { $0.groupName == nil } }
    private var groupedBotSections: [BotGroup] {
        let membersByName = Dictionary(grouping: regularBots.filter { $0.groupName != nil }) { bot in
            bot.groupName ?? ""
        }
        return membersByName.keys.sorted().compactMap { name in
            guard let members = membersByName[name] else { return nil }
            return BotGroup(name: name, bots: members)
        }
    }

    func go(_ bot: Bot) {
        selected = bot.id
        if let index = bots.firstIndex(where: { $0.id == bot.id }) { bots[index].unread = false }
        panel = nil
    }

    func openThread(with peer: Bot) {
        threadTarget = peer
    }

    func togglePinned(_ bot: Bot) {
        guard let index = bots.firstIndex(where: { $0.id == bot.id }) else { return }
        bots[index].pinned.toggle()
    }

    func setUnread(_ bot: Bot) {
        guard let index = bots.firstIndex(where: { $0.id == bot.id }) else { return }
        bots[index].unread.toggle()
    }

    func row(_ bot: Bot) -> some View {
        NavigationLink(value: bot.id) {
            HStack(spacing: 14) {
                Face(bot: bot)
                    .overlay(alignment: .bottomTrailing) {
                        if bot.pinned {
                            ZStack {
                                Circle().fill(Color(red: 1, green: 0.596, blue: 0)).frame(width: 15, height: 15)
                                Image(systemName: "star.fill").font(.system(size: 7, weight: .bold)).foregroundStyle(.white)
                            }.offset(x: 3, y: 3)
                        }
                    }
                Text(bot.name)
                Spacer(minLength: 0)
                if bot.unread {
                    Circle().fill(.blue).frame(width: 8, height: 8).accessibilityLabel("未读")
                }
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .contextMenu {
            Button(bot.unread ? "标为已读" : "标为未读", systemImage: "bubble.left") { setUnread(bot) }
            Button(bot.pinned ? "取消置顶" : "置顶", systemImage: bot.pinned ? "pin.slash" : "pin") { togglePinned(bot) }
            Button("新建分组", systemImage: "folder.badge.plus") { groupTarget = bot }
            ShareLink(item: "Orbit Bot 模板\n名称：\(bot.name)\n头像样式：\(bot.mark)\n主题色：\(bot.tint)") {
                Label("分享为模板…", systemImage: "square.and.arrow.up")
            }
            Button("重命名", systemImage: "square.and.pencil") {
                renameTarget = bot.id
                newName = bot.name
                rename = true
            }
            Button(bot.hidden ? "取消隐藏" : "隐藏", systemImage: bot.hidden ? "eye" : "eye.slash", role: bot.hidden ? nil : .destructive) {
                if let index = bots.firstIndex(where: { $0.id == bot.id }) { bots[index].hidden.toggle() }
            }
            Menu("更多", systemImage: "ellipsis") {
                Button("打开只读交流记录", systemImage: "bubble.left.and.bubble.right") { openThread(with: bot) }
                Button("查看资料", systemImage: "person.crop.circle") { go(bot); panel = .info }
                Button("删除 Bot", systemImage: "trash", role: .destructive) {
                    deleteTarget = bot.id
                    confirmDelete = true
                }
            }
        } preview: {
            BotContextPreview(bot: bot)
        }
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $selected) {
                Section("已置顶") {
                    ForEach(visibleBots.filter { $0.pinned }) { row($0) }
                }
                if !pinnedOnly {
                    if visibleBots.contains(where: { $0.pinned }) && !regularBots.isEmpty {
                        Rectangle()
                            .fill(Color.primary.opacity(0.14))
                            .frame(height: 0.5)
                            .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
                            .listRowBackground(Color.clear)
                            .allowsHitTesting(false)
                    }
                    Section {
                        ForEach(ungroupedBots) { bot in row(bot) }
                    }
                    ForEach(groupedBotSections) { group in
                        Section(group.name) {
                            ForEach(group.bots) { bot in row(bot) }
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 225, ideal: 285, max: 390)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("搜索", systemImage: "magnifyingglass") { panel = .search }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Menu {
                        Toggle("只看置顶", isOn: $pinnedOnly)
                        Toggle("显示已隐藏", isOn: $showsHidden)
                    } label: {
                        Label("筛选", systemImage: pinnedOnly ? "star.fill" : "line.3.horizontal.decrease")
                    }
                    Button("添加", systemImage: "plus") { panel = .add }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Label("本地演示 · 0.1", systemImage: "person.crop.circle")
                    .foregroundStyle(.secondary).padding()
            }
        } detail: {
            NavigationStack {
                ZStack {
                    ForEach(bots) { bot in
                        Chat(
                            bot: bot,
                            peers: Array(peers.filter { $0.id != bot.id }.prefix(4)),
                            panel: $panel,
                            openThread: { openThread(with: $0) },
                            goToBot: { go($0) }
                        )
                        .opacity(bot.id == current.id ? 1 : 0)
                        .allowsHitTesting(bot.id == current.id)
                        .accessibilityHidden(bot.id != current.id)
                    }
                }
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        Button { panel = .info } label: {
                            HStack { Face(bot: current, size: 21); Text(current.name).lineLimit(1) }
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .glassEffect(.regular.interactive(), in: Capsule())
                        }.buttonStyle(.plain)
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu("更多", systemImage: "ellipsis") {
                            Button("查看资料", systemImage: "person.crop.circle") { panel = .info }
                            Button("重命名", systemImage: "square.and.pencil") {
                                renameTarget = current.id
                                newName = current.name
                                rename = true
                            }
                            Button("在聊天中查找", systemImage: "magnifyingglass") {
                                NotificationCenter.default.post(name: .init("ChatFind"), object: current.id)
                            }
                        }
                    }
                }
                .navigationDestination(item: $threadTarget) { peer in
                    ThreadReader(owner: current, peer: peer)
                }
            }
        }
        .onAppear { if selected == nil { selected = bots[1].id } }
        .onChange(of: selected) { _, id in
            if let id {
                recent.removeAll { $0 == id }
                recent.insert(id, at: 0)
                if let index = bots.firstIndex(where: { $0.id == id }) { bots[index].unread = false }
            }
        }
        .alert("重命名", isPresented: $rename) {
            TextField("名称", text: $newName)
            Button("取消", role: .cancel) { renameTarget = nil }
            Button("保存") {
                if let id = renameTarget,
                   let index = bots.firstIndex(where: { $0.id == id }),
                   !newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    bots[index].name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                renameTarget = nil
            }
        }
        .alert("删除这个 Bot？", isPresented: $confirmDelete) {
            Button("取消", role: .cancel) { deleteTarget = nil }
            Button("删除", role: .destructive) {
                if let id = deleteTarget {
                    bots.removeAll { $0.id == id }
                    if selected == id { selected = bots.first?.id }
                }
                deleteTarget = nil
            }
        } message: { Text("此操作会移除本机演示成员。") }
        .sheet(item: $groupTarget) { bot in
            GroupNameSheet(botName: bot.name) { name in
                if let index = bots.firstIndex(where: { $0.id == bot.id }) { bots[index].groupName = name }
            }
            .presentationBackground(.regularMaterial)
            .presentationSizing(.form)
        }
        .sheet(item: $panel) { item in
            PanelView(
                kind: item,
                bot: current,
                others: Array(peers.prefix(4)),
                bots: bots.sorted { (recent.firstIndex(of: $0.id) ?? 999) < (recent.firstIndex(of: $1.id) ?? 999) },
                go: go,
                add: { bot in
                    var fresh = bot
                    fresh.showsDemoConversation = false
                    bots.append(fresh)
                    go(fresh)
                }
            )
        }
    }
}

private struct BotContextPreview: View {
    let bot: Bot
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 11) {
                Face(bot: bot, size: 38)
                Text(bot.name).font(.headline)
                Spacer(minLength: 0)
            }
            Divider()
            Text(bot.showsDemoConversation ? "最近会话消息预览" : "新会话，尚无消息")
                .font(.body)
                .lineLimit(4)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .padding(14)
        .frame(width: 250)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

private struct GroupNameSheet: View {
    let botName: String
    let save: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    var body: some View {
        NavigationStack {
            Form {
                Section("分组名称") { TextField("例如：开发团队", text: $name) }
                Section { Text("将 \(botName) 移入这个分组。") }
            }
            .navigationTitle("新建分组")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !clean.isEmpty { save(clean); dismiss() }
                    }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
