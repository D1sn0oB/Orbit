import SwiftUI

struct GroupManager: View {
    @Binding var bots: [Bot]
    @Binding var groups: [OrbitGroup]

    @Environment(\.dismiss) private var dismiss
    @State private var path: [UUID] = []
    @State private var sortMode: EditMode = .inactive
    @State private var nameEdit: NameEdit?
    @State private var disbandTarget: OrbitGroup?
    @State private var confirmsDisband = false
    @State private var failure: String?

    private struct NameEdit: Identifiable {
        let id = UUID()
        var groupID: UUID? = nil
        var name = ""
        var title: String { groupID == nil ? "新建分组" : "重命名分组" }
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if groups.isEmpty {
                    ContentUnavailableView("暂无分组", systemImage: "folder", description: Text("轻点右上角的加号新建分组。"))
                }
                ForEach(groups) { group in
                    NavigationLink(value: group.id) {
                        Label {
                            HStack {
                                Text(group.name).lineLimit(1)
                                Spacer()
                                Text("\(memberCount(group.id))/\(OrbitGroupRules.limit)")
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "folder")
                        }
                    }
                    .contextMenu {
                        Button("重命名", systemImage: "pencil") { rename(group) }
                        Button("解散分组", systemImage: "folder.badge.minus", role: .destructive) { confirmDisband(group) }
                    }
                }
                .onMove { groups.move(fromOffsets: $0, toOffset: $1) }
            }
            .navigationTitle("分组管理")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭", systemImage: "xmark") { dismiss() }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    if groups.count >= 2 || sortMode.isEditing {
                        Button(sortMode.isEditing ? "完成排序" : "排序") {
                            sortMode = sortMode.isEditing ? .inactive : .active
                        }
                    }
                    Button("新建分组", systemImage: "plus") { nameEdit = NameEdit() }
                        .disabled(sortMode.isEditing)
                }
            }
            .environment(\.editMode, $sortMode)
            .navigationDestination(for: UUID.self) { id in
                GroupManagerMembers(
                    groupID: id, bots: $bots, groups: $groups,
                    rename: rename, confirmDisband: confirmDisband
                )
            }
        }
        .presentationSizing(.form)
        .sheet(item: $nameEdit) { edit in
            GroupManagerNameEditor(title: edit.title, initialName: edit.name) {
                saveName($0, groupID: edit.groupID)
            }
            .presentationSizing(.form)
        }
        .alert("解散分组？", isPresented: $confirmsDisband, presenting: disbandTarget) { group in
            Button("取消", role: .cancel) {}
            Button("解散", role: .destructive) { disband(group.id) }
        } message: { group in
            Text("「\(group.name)」内的成员将变为未分组。智能体和聊天记录不会删除。")
        }
        .alert("无法解散分组", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("好", role: .cancel) { failure = nil }
        } message: {
            Text(failure ?? "")
        }
    }

    private func rename(_ group: OrbitGroup) {
        nameEdit = NameEdit(groupID: group.id, name: group.name)
    }

    private func confirmDisband(_ group: OrbitGroup) {
        disbandTarget = group
        confirmsDisband = true
    }

    private func memberCount(_ id: UUID) -> Int {
        bots.filter { $0.groupID == id }.count
    }

    private func saveName(_ rawName: String, groupID: UUID?) -> String? {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return "请输入分组名称。" }
        guard !groups.contains(where: {
            $0.id != groupID && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame
        }) else { return "已有同名分组，请使用其他名称。" }
        if let groupID {
            guard let index = groups.firstIndex(where: { $0.id == groupID }) else { return "此分组已不存在。" }
            groups[index].name = name
        } else {
            groups.append(OrbitGroup(name: name))
        }
        return nil
    }

    private func disband(_ id: UUID) {
        guard groups.contains(where: { $0.id == id }) else { return }
        let members = Set(bots.filter { $0.groupID == id }.map(\.id))
        if !members.isEmpty {
            var updated = bots
            guard OrbitGroupRules.move(members, to: nil, bots: &updated, groups: groups) else {
                failure = "成员已变更，请重试。"
                return
            }
            bots = updated
        }
        path.removeAll { $0 == id }
        groups.removeAll { $0.id == id }
    }
}

private struct GroupManagerMembers: View {
    enum Mode { case browse, select, add }

    let groupID: UUID
    @Binding var bots: [Bot]
    @Binding var groups: [OrbitGroup]
    let rename: (OrbitGroup) -> Void
    let confirmDisband: (OrbitGroup) -> Void

    @State private var mode: Mode = .browse
    @State private var sortMode: EditMode = .inactive
    @State private var query = ""
    @State private var selected: Set<UUID> = []
    @State private var confirmsRemoval = false
    @State private var failure: String?

    private var group: OrbitGroup? { groups.first { $0.id == groupID } }
    private var members: [Bot] { bots.filter { $0.groupID == groupID } }
    private var candidates: [Bot] { mode == .add ? bots.filter { $0.groupID != groupID } : members }
    private var visible: [Bot] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? candidates : candidates.filter { $0.name.localizedStandardContains(text) }
    }
    private var canSort: Bool { mode == .browse && query.isEmpty && members.count > 1 }

    var body: some View {
        List {
            if let group {
                if mode != .browse { selectionActions }
                Section {
                    if visible.isEmpty {
                        Text(!query.isEmpty ? "没有匹配的成员" : mode == .add ? "没有可添加的成员" : "此分组暂无成员")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(visible) { bot in
                        if mode == .browse {
                            memberLabel(bot)
                        } else {
                            Button { toggle(bot.id) } label: {
                                HStack {
                                    memberLabel(bot)
                                    Spacer()
                                    Image(systemName: selected.contains(bot.id) ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(selected.contains(bot.id) ? Color.accentColor : Color.secondary)
                                        .accessibilityHidden(true)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selected.contains(bot.id) ? .isSelected : [])
                        }
                    }
                    .onMove(perform: canSort ? moveMembers : nil)
                } header: {
                    Text(mode == .add ? "可添加的智能体" : "成员 · \(members.count)/\(OrbitGroupRules.limit)")
                } footer: {
                    Text(mode == .add ? "其他分组的成员会移入此组。此组剩余 \(remainingSlots(in: group.id)) 个名额。" : "隐藏和置顶的智能体也计入分组人数。")
                }
            } else {
                ContentUnavailableView("分组已不存在", systemImage: "folder")
            }
        }
        .navigationTitle(mode == .add ? "添加成员" : group?.name ?? "分组成员")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "搜索成员")
        .onChange(of: query) { _, text in
            if !text.isEmpty { sortMode = .inactive }
        }
        .onChange(of: candidates.map(\.id)) { _, ids in
            selected.formIntersection(ids)
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if let group {
                    if mode != .browse {
                        Button("取消选择") { changeMode(.browse) }
                    } else {
                        if canSort || sortMode.isEditing {
                            Button(sortMode.isEditing ? "完成排序" : "排序") {
                                sortMode = sortMode.isEditing ? .inactive : .active
                            }
                        }
                        Menu("分组操作", systemImage: "ellipsis.circle") {
                            Button("添加成员", systemImage: "person.badge.plus") { changeMode(.add) }
                                .disabled(remainingSlots(in: group.id) == 0)
                            Button("选择成员", systemImage: "checkmark.circle") { changeMode(.select) }
                                .disabled(members.isEmpty)
                            Button("重命名", systemImage: "pencil") { rename(group) }
                            Button("解散分组", systemImage: "folder.badge.minus", role: .destructive) { confirmDisband(group) }
                        }
                        .disabled(sortMode.isEditing)
                    }
                }
            }
        }
        .environment(\.editMode, $sortMode)
        .confirmationDialog("移出所选成员？", isPresented: $confirmsRemoval, titleVisibility: .visible) {
            Button("移出分组", role: .destructive) { applySelection(to: nil) }
        } message: { Text("只解除分组，Bot 和聊天记录会保留。") }
        .alert("无法更改成员", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("好", role: .cancel) { failure = nil }
        } message: {
            Text(failure ?? "")
        }
    }

    private var selectionActions: some View {
        Section {
            if mode == .add {
                Button("添加所选成员") { applySelection(to: groupID) }
                    .disabled(selected.isEmpty || selected.count > remainingSlots(in: groupID))
            } else {
                Menu("移动所选成员到…", systemImage: "arrow.right") {
                    ForEach(groups.filter { $0.id != groupID }) { target in
                        Button("\(target.name)（剩余 \(remainingSlots(in: target.id)) 个）") {
                            applySelection(to: target.id)
                        }
                        .disabled(selected.count > remainingSlots(in: target.id))
                    }
                }
                .disabled(selected.isEmpty || !groups.contains { $0.id != groupID })
                Button("从本组移除所选成员", systemImage: "person.badge.minus", role: .destructive) {
                    confirmsRemoval = true
                }
                .disabled(selected.isEmpty)
            }
        } header: {
            Text("已选择 \(selected.count) 位成员")
        } footer: {
            if mode == .add && selected.count > remainingSlots(in: groupID) {
                Text("所选人数超出剩余名额。请减少选择。")
            } else if mode == .select {
                Text("移除只会解除分组，不会删除智能体或聊天记录。")
            }
        }
    }

    private func memberLabel(_ bot: Bot) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(bot.name)
            if mode == .add || bot.pinned || bot.hidden {
                Text(memberDetail(bot)).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func memberDetail(_ bot: Bot) -> String {
        var parts: [String] = []
        if mode == .add { parts.append(groups.first { $0.id == bot.groupID }?.name ?? "未分组") }
        if bot.pinned { parts.append("已置顶") }
        if bot.hidden { parts.append("已隐藏") }
        return parts.joined(separator: " · ")
    }

    private func remainingSlots(in id: UUID) -> Int {
        max(0, OrbitGroupRules.limit - bots.lazy.filter { $0.groupID == id }.count)
    }

    private func applySelection(to target: UUID?) {
        guard !selected.isEmpty else { return }
        guard group != nil, selected.isSubset(of: Set(candidates.map(\.id))) else {
            failure = "所选成员或分组已变更，请重新选择。"
            return
        }
        var updated = bots
        guard OrbitGroupRules.move(selected, to: target, bots: &updated, groups: groups) else {
            if let target, groups.contains(where: { $0.id == target }), selected.count > remainingSlots(in: target) {
                failure = "目标分组最多可容纳 \(OrbitGroupRules.limit) 位成员，剩余名额不足。"
            } else {
                failure = "所选成员或目标分组已变更，请重新选择。"
            }
            return
        }
        bots = updated
        changeMode(.browse)
    }

    private func moveMembers(from offsets: IndexSet, to destination: Int) {
        guard canSort else { return }
        let slots = bots.indices.filter { bots[$0].groupID == groupID }
        guard (0...slots.count).contains(destination), offsets.allSatisfy({ slots.indices.contains($0) }) else { return }
        var reordered = slots.map { bots[$0] }
        reordered.move(fromOffsets: offsets, toOffset: destination)
        // Keep nonmembers exactly where they are in the global array.
        var updated = bots
        for (index, bot) in zip(slots, reordered) { updated[index] = bot }
        bots = updated
    }

    private func toggle(_ id: UUID) {
        if selected.remove(id) == nil { selected.insert(id) }
    }

    private func changeMode(_ next: Mode) {
        selected.removeAll()
        query = ""
        sortMode = .inactive
        mode = next
    }
}

private struct GroupManagerNameEditor: View {
    let title: String
    @State var initialName: String
    let save: (String) -> String?

    @Environment(\.dismiss) private var dismiss
    @State private var failure: String?
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                TextField("分组名称", text: $initialName)
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit(commit)
                if let failure { Text(failure).foregroundStyle(.red).font(.footnote) }
            }
            .presentationDetents([.medium, .large])
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("保存", action: commit) }
            }
            .onAppear { focused = true }
            .onChange(of: initialName) { _, _ in failure = nil }
        }
    }

    private func commit() {
        if let message = save(initialName) { failure = message } else { dismiss() }
    }
}
