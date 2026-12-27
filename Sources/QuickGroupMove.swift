import SwiftUI

struct QuickGroupMove: View {
    let bot: Bot
    @Binding var bots: [Bot]
    @Binding var groups: [OrbitGroup]
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var problem = false
    @State private var remove = false
    var body: some View {
        NavigationStack {
            Form {
                Section("选择 \(bot.name) 的分组") {
                    ForEach(groups) { group in
                        let count = bots.filter { $0.groupID == group.id }.count
                        Button {
                            apply(group.id)
                        } label: {
                            HStack {
                                Text(group.name)
                                Spacer()
                                Text("\(count)/15").foregroundStyle(.secondary).monospacedDigit()
                                if bot.groupID == group.id { Image(systemName: "checkmark") }
                            }
                        }.disabled(count >= OrbitGroupRules.limit && bot.groupID != group.id)
                    }
                    if bot.groupID != nil {
                        Button("移出当前分组", role: .destructive) { remove = true }
                    }
                }
                Section("新建分组") {
                    TextField("分组名称", text: $name)
                    Button("创建并加入") { create() }.disabled(clean.isEmpty)
                }
            }
            .navigationTitle("移动到分组")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
            .alert("无法保存分组", isPresented: $problem) {
                Button("好", role: .cancel) {}
            } message: { Text("名称已存在，或者目标分组已满或不存在。") }
            .confirmationDialog("移出分组？", isPresented: $remove) {
                Button("移出分组", role: .destructive) { apply(nil) }
            } message: { Text("Bot 和聊天记录会保留。") }
        }
    }
    private var clean: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private func apply(_ id: UUID?) {
        var next = bots
        guard OrbitGroupRules.move([bot.id], to: id, bots: &next, groups: groups) else { problem = true; return }
        bots = next
        dismiss()
    }
    private func create() {
        guard !clean.isEmpty, !groups.contains(where: { $0.name.localizedCaseInsensitiveCompare(clean) == .orderedSame }) else { problem = true; return }
        let group = OrbitGroup(name: clean)
        var next = bots
        let nextGroups = groups + [group]
        guard OrbitGroupRules.move([bot.id], to: group.id, bots: &next, groups: nextGroups) else { problem = true; return }
        groups = nextGroups
        bots = next
        dismiss()
    }
}
