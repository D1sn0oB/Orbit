import SwiftUI

struct SidebarSorter: View {
    @Binding var workspace: OrbitSnapshot
    let showsHidden: Bool
    let pinnedOnly: Bool
    @State private var sessionID = UUID()

    private var visible: [Bot] { workspace.bots.filter { showsHidden || !$0.hidden } }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
                Text("按住右侧把手上下拖动").font(.footnote).foregroundStyle(.secondary)
                    .padding(.bottom, 4)
                botSection("已置顶", bots: visible.filter(\.pinned))
                if !pinnedOnly {
                    botSection("未分组", bots: visible.filter { !$0.pinned && $0.groupID == nil })
                    ForEach(workspace.groups) { group in
                        groupRow(group)
                        if !group.collapsed {
                            ForEach(visible.filter { $0.groupID == group.id }) { member in
                                botRow(member, group: group.id).padding(.leading, 14)
                            }
                        }
                    }
                }
            }.padding(.horizontal, 14).padding(.vertical, 8)
        }
    }

    @ViewBuilder private func botSection(_ title: String, bots: [Bot]) -> some View {
        if !bots.isEmpty {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 7)
            ForEach(bots) { bot in botRow(bot) }
        }
    }

    private func botRow(_ bot: Bot, group: UUID? = nil) -> some View {
        let scope: (Bot) -> Bool = {
            (showsHidden || !$0.hidden) && (group != nil ? $0.groupID == group : ($0.pinned == bot.pinned && (bot.pinned || $0.groupID == nil)))
        }
        return sortable(group == nil ? .bot : .groupMember, id: bot.id, name: bot.name, siblings: visible.filter(scope).map(\.id)) { source, after in
            OrbitSidebarOrder.move(&workspace.bots, source: source, target: bot.id, after: after, inScope: scope)
        } label: {
            HStack(spacing: 11) {
                Face(bot: bot, size: 31)
                Text(bot.name).lineLimit(1)
                if bot.hidden { Image(systemName: "eye.slash").font(.caption).foregroundStyle(.secondary) }
            }
        }
    }

    private func groupRow(_ group: OrbitGroup) -> some View {
        sortable(.group, id: group.id, name: group.name, siblings: workspace.groups.map(\.id)) { source, after in
            OrbitSidebarOrder.move(&workspace.groups, source: source, target: group.id, after: after, inScope: { _ in true })
        } label: {
            Button {
                if let index = workspace.groups.firstIndex(where: { $0.id == group.id }) {
                    workspace.groups[index].collapsed.toggle()
                }
            } label: {
                Label(group.name, systemImage: group.collapsed ? "chevron.right" : "chevron.down")
                    .font(.subheadline.weight(.semibold)).lineLimit(1)
            }.buttonStyle(.plain)
                .accessibilityValue(group.collapsed ? "已折叠" : "已展开")
        }
    }

    private enum Kind: String { case bot, group, groupMember }

    private func sortable<LabelView: View>(_ kind: Kind, id: UUID, name: String, siblings: [UUID],
                                            move: @escaping (UUID, Bool) -> Bool,
                                            @ViewBuilder label: @escaping () -> LabelView) -> some View {
        let prefix = "\(sessionID.uuidString):\(kind.rawValue):"
        let index = siblings.firstIndex(of: id) ?? 0
        return SortDropRow(payload: prefix + id.uuidString, enabled: siblings.count > 1, name: name) { payload, after in
            guard payload.hasPrefix(prefix), let source = UUID(uuidString: String(payload.dropFirst(prefix.count))) else { return false }
            return withAnimation(.easeInOut(duration: 0.2)) { move(source, after) }
        } label: { label() }
            .accessibilityActions {
                if index > 0 {
                    Button("上移") { move(siblings[index - 1], true) }
                }
                if index + 1 < siblings.count {
                    Button("下移") { move(siblings[index + 1], false) }
                }
            }
    }
}

private struct SortDropRow<LabelView: View>: View {
    let payload: String
    let enabled: Bool
    let name: String
    let drop: (String, Bool) -> Bool
    @ViewBuilder let label: () -> LabelView
    @State private var targeted = false

    var body: some View {
        HStack(spacing: 8) {
            label()
            Spacer(minLength: 4)
            let grip = Image(systemName: "line.3.horizontal").font(.body.weight(.medium))
                .foregroundStyle(.secondary).frame(width: 44, height: 48).contentShape(Rectangle())
            if enabled {
                grip.draggable(payload).accessibilityLabel("拖动排序：\(name)")
            } else {
                grip.opacity(0.25).accessibilityHidden(true)
            }
        }
        .padding(.leading, 10).frame(height: 48)
        .background(targeted && enabled ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
        .contentShape(Rectangle())
        .dropDestination(for: String.self) { values, point in
            guard enabled, values.count == 1, let payload = values.first else { return false }
            return drop(payload, point.y >= 24)
        } isTargeted: { targeted = $0 }
    }
}
