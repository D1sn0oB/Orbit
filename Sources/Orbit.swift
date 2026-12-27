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
    @State private var creatorMark = 0
    @State private var creatorTint = 0
    @State private var pinnedOnly = false
    @State private var showsHidden = false
    @State private var rename = false
    @State private var renameTarget: UUID?
    @State private var newName = ""
    @State private var groupTarget: Bot?
    @State private var recent: [UUID] = []
    @State private var threadTarget: UUID?
    @State private var excerpts: [UUID: String] = [:]
    private let emptyBot = Bot(name: "", mark: 0, tint: 0, showsDemoConversation: false)
    @State private var deleteTarget: UUID?
    @State private var confirmDelete = false

    private var visibleBots: [Bot] { bots.filter { showsHidden || !$0.hidden } }
    private var current: Bot { visibleBots.first { $0.id == selected } ?? visibleBots.first ?? emptyBot }
    private func partners(_ member: Bot) -> [Bot] {
        guard member.showsDemoConversation else { return [] }
        return bots.filter { $0.id != member.id && $0.showsDemoConversation && !$0.hidden }
    }
    private var peers: [Bot] { partners(current) }
    private var searchBots: [Bot] {
        visibleBots.sorted { (recent.firstIndex(of: $0.id) ?? 999) < (recent.firstIndex(of: $1.id) ?? 999) }
    }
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
        threadTarget = nil
        selected = bot.id
        if let index = bots.firstIndex(where: { $0.id == bot.id }) { bots[index].unread = false }
        panel = nil
    }

    func openThread(with peer: Bot) {
        guard peers.contains(where: { $0.id == peer.id }) else { return }
        threadTarget = peer.id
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
                ActivityPortrait(bot: bot, size: 32, active: bot.animating)
                    .overlay(alignment: .bottomTrailing) {
                        if bot.pinned {
                            PinBadge(size: 15).offset(x: 3, y: 3).zIndex(2)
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
        .buttonStyle(SidebarPressStyle())
        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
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
                if let i = bots.firstIndex(where: { $0.id == bot.id }) {
                    bots[i].hidden.toggle()
                    threadTarget = nil
                    if bots[i].hidden && current.id == bot.id { selected = bots.first(where: { !$0.hidden })?.id }
                }
            }
            Menu("更多", systemImage: "ellipsis") {
                if peers.contains(where: { $0.id == bot.id }) {
                    Button("打开只读交流记录", systemImage: "bubble.left.and.bubble.right") { openThread(with: bot) }
                } else if current.id == bot.id && !peers.isEmpty {
                    Menu("打开只读交流记录", systemImage: "bubble.left.and.bubble.right") {
                        ForEach(peers) { other in Button(other.displayName(in: peers)) { openThread(with: other) } }
                    }
                }
                Button("查看资料", systemImage: "person.crop.circle") { go(bot); panel = .info }
                Button("删除 Bot", systemImage: "trash", role: .destructive) {
                    deleteTarget = bot.id
                    confirmDelete = true
                }
            }
        } preview: {
            BotContextPreview(bot: bot, excerpt: excerpts[bot.id])
        }
    }

    private var sidebar: some View {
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
            .environment(\.defaultMinListRowHeight, 1)
            .listSectionSpacing(6)
            .navigationSplitViewColumnWidth(min: 225, ideal: 320, max: 390)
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
                    Button("添加", systemImage: "plus") {
                        let previousMark = creatorMark
                        let previousTint = creatorTint
                        creatorMark = (0..<13).filter { $0 != previousMark }.randomElement() ?? 0
                        creatorTint = palette.indices.filter { $0 != previousTint }.randomElement() ?? 0
                        panel = .add
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Label("本地演示 · 0.1.5", systemImage: "person.crop.circle")
                    .foregroundStyle(.secondary).padding()
            }
    }

    private func stopMotion(_ id: UUID) {
        guard let i = bots.firstIndex(where: { $0.id == id }) else { return }
        bots[i].previewMotion = false
    }
    private func toggleMotion(_ id: UUID) {
        guard let i = bots.firstIndex(where: { $0.id == id }) else { return }
        bots[i].previewMotion.toggle()
    }
    private func conversation(_ bot: Bot) -> some View {
        Chat(bot: bot, isSelected: bot.id == current.id, peers: partners(bot), panel: $panel,
             openThread: { openThread(with: $0) }, goToBot: go,
             preview: { excerpts[bot.id] = $0 }, stopMotion: { stopMotion(bot.id) })
            .opacity(bot.id == current.id ? 1 : 0)
            .allowsHitTesting(bot.id == current.id)
            .accessibilityHidden(bot.id != current.id)
    }

    private var detail: some View {
            NavigationStack {
                ZStack {
                    ForEach(bots) { bot in conversation(bot) }
                    if visibleBots.isEmpty {
                        ContentUnavailableView("没有可见的 Bot", systemImage: "bubble.left.and.bubble.right", description: Text("点击＋创建，或从筛选中选择显示已隐藏。"))
                    }
                }
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                  if !visibleBots.isEmpty {
                    ToolbarItem(placement: .principal) {
                        Button { panel = .info } label: {
                            HStack { Face(bot: current, size: 28); Text(current.name).lineLimit(1) }
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .glassEffect(.regular.interactive(), in: Capsule())
                        }.buttonStyle(.plain)
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu("更多", systemImage: "ellipsis") {
                            Button("查看资料", systemImage: "person.crop.circle") { panel = .info }
                            if !current.isRunning {
                                Button(current.previewMotion ? "结束动画预览" : "预览运行动画", systemImage: current.previewMotion ? "stop.circle" : "play.circle") {
                                    toggleMotion(current.id)
                                }
                            }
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
                }
                .navigationDestination(item: $threadTarget) { id in
                    if let peer = peers.first(where: { $0.id == id }) {
                        ThreadReader(owner: current, peer: peer)
                    }
                }
            }
    }

    var body: some View {
        NavigationSplitView { sidebar } detail: { detail }
        .onAppear {
            if selected == nil { selected = bots.dropFirst().first?.id ?? bots.first?.id }
            if ProcessInfo.processInfo.arguments.contains("--snapshot-snowflake") {
                let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
                scene?.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight))
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { panel = .add }
            }
        }
        .onChange(of: selected) { _, id in
            threadTarget = nil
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
                    threadTarget = nil
                    excerpts[id] = nil
                    bots.removeAll { $0.id == id }
                    if selected == id { selected = visibleBots.first?.id }
                }
                deleteTarget = nil
            }
        } message: { Text("此操作会移除本机演示成员。") }
        .sheet(item: $groupTarget) { bot in
            GroupNameSheet(botName: bot.name, members: bots.filter { $0.id != bot.id }) { name in
                if let index = bots.firstIndex(where: { $0.id == bot.id }) { bots[index].groupName = name }
            }
            .presentationBackground(.regularMaterial)
            .presentationSizing(.form)
        }
        .sheet(item: $panel) { item in
            PanelView(
                kind: item,
                bot: current,
                bots: searchBots,
                initialMark: creatorMark,
                initialTint: creatorTint,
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
    let excerpt: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 11) {
                ZStack(alignment: .bottomTrailing) {
                    Face(bot: bot, size: 58)
                    if bot.pinned { PinBadge(size: 18).offset(x: 2, y: 2).zIndex(2) }
                }
                Text(bot.name).font(.headline)
                Spacer(minLength: 0)
            }
            Divider()
            Text(excerpt ?? (bot.showsDemoConversation ? "你更想让我先研究哪个方向？" : "新会话，尚无消息"))
                .font(.body)
                .lineLimit(4)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .padding(14)
        .frame(width: 310)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

private struct GroupNameSheet: View {
    let botName: String
    let members: [Bot]
    let save: (String) -> Void
    var full: Bool { members.filter { $0.groupName == name.trimmingCharacters(in: .whitespacesAndNewlines) }.count >= 15 }
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    var body: some View {
        NavigationStack {
            Form {
                Section("分组名称") { TextField("例如：开发团队", text: $name) }
                Section { Text(full ? "该组已有 15 个 Bot" : "将 \(botName) 移入这个分组。") }
            }
            .navigationTitle("新建分组")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !clean.isEmpty { save(clean); dismiss() }
                    }.disabled(full || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

struct PinBadge: View {
    var size: CGFloat = 19
    var body: some View {
        Image(systemName: "star.fill")
            .font(.system(size: size * 0.53, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Color(red: 1, green: 0.596, blue: 0), in: Circle())
            .accessibilityLabel("已置顶")
    }
}

private struct SidebarPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduced
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.975 : 1)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(reduced ? nil : .spring(response: 0.25, dampingFraction: 0.78), value: configuration.isPressed)
    }
}
