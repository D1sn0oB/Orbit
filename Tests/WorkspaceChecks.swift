import Foundation

@main struct WorkspaceChecks {
    static func main() throws {
        let group = OrbitGroup(name: "Alpha")
        let other = OrbitGroup(name: "Beta")
        let groups = [group, other]
        var bots = (0..<17).map { Bot(name: "同名", mark: 0, tint: 0, pinned: $0 == 1, hidden: $0 == 0) }
        precondition(OrbitGroupRules.move(Set(bots.prefix(15).map(\.id)), to: group.id, bots: &bots, groups: groups))
        let full = bots
        precondition(!OrbitGroupRules.move([bots[15].id], to: group.id, bots: &bots, groups: groups))
        precondition(!OrbitGroupRules.move([UUID()], to: group.id, bots: &bots, groups: groups))
        precondition(!OrbitGroupRules.move([bots[15].id], to: UUID(), bots: &bots, groups: groups))
        precondition(bots == full)
        precondition(OrbitGroupRules.move([bots[0].id], to: other.id, bots: &bots, groups: groups))
        precondition(OrbitGroupRules.move([bots[15].id], to: group.id, bots: &bots, groups: groups))
        var snapshot = OrbitSnapshot(bots: bots, groups: groups, messages: [bots[0].id: ["保留消息"]], selected: bots[0].id)
        snapshot.groups[1].name = "改名后的组"
        snapshot.groups[1].collapsed = true
        snapshot.groups.swapAt(0, 1)
        let scope: (Bot) -> Bool = { $0.groupID == group.id && !$0.hidden && !$0.pinned }
        let original = snapshot.bots
        let ordered = original.filter(scope).map(\.id)
        precondition(OrbitSidebarOrder.move(&snapshot.bots, source: ordered[0], target: ordered[2], after: true, inScope: scope))
        precondition(Array(snapshot.bots.filter(scope).prefix(3).map(\.id)) == [ordered[1], ordered[2], ordered[0]])
        for i in original.indices where !scope(original[i]) { precondition(snapshot.bots[i] == original[i]) }
        precondition(!OrbitSidebarOrder.move(&snapshot.bots, source: ordered[0], target: bots[0].id, after: false, inScope: scope))
        precondition(OrbitSidebarOrder.move(&snapshot.groups, source: other.id, target: group.id, after: true, inScope: { _ in true }))
        precondition(snapshot.groups.map(\.id) == [group.id, other.id])
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: url) }
        try OrbitDisk.save(snapshot, to: url)
        let restored = try OrbitDisk.load(from: url)
        precondition(restored == snapshot)
        let id = bots[0].id
        precondition(OrbitGroupRules.move([id], to: nil, bots: &snapshot.bots, groups: snapshot.groups))
        snapshot.groups.removeAll { $0.id == other.id }
        precondition(snapshot.messages[id] == ["保留消息"] && snapshot.bots.count == 17)
        print("orbit workspace: limits, atomic rejection, moves, ordering, persistence and history passed")
    }
}
