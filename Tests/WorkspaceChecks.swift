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
        snapshot.bots.swapAt(0, 1)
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
