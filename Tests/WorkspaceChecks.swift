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
        var header = OrbitReactionHeader()
        precondition(header.push("[[ORBIT_").isEmpty)
        precondition(header.push("REACT]] 👍\n正文") == "正文" && header.emoji == "👍")
        precondition(header.push("后续") == "后续")
        var plain = OrbitReactionHeader()
        precondition(plain.push("普通回复 👍") == "普通回复 👍" && plain.emoji == nil)
        var solo = OrbitReactionHeader()
        precondition(solo.push("[[ORBIT_REACT]] ❤️").isEmpty)
        precondition(solo.drain().isEmpty && solo.emoji == "❤️")
        var silent = OrbitReactionHeader(allowsSilence: true)
        precondition(silent.push("[[ORBIT_REACT]] NO").isEmpty)
        precondition(silent.push("NE\n意外正文").isEmpty && silent.silent && silent.emoji == nil)
        precondition(silent.push("后续片段").isEmpty && silent.drain().isEmpty)
        var quiet = OrbitReactionHeader(allowsSilence: true)
        precondition(quiet.push("[[ORBIT_REACT]] NONE").isEmpty)
        precondition(quiet.drain().isEmpty && quiet.silent)
        var normal = OrbitReactionHeader()
        precondition(normal.push("[[ORBIT_REACT]] NONE\n正常正文") == "正常正文" && !normal.silent)
        var invalid = OrbitReactionHeader()
        precondition(invalid.push("[[ORBIT_REACT]] invalid\n正文") == "正文" && invalid.emoji == nil)
        let legacy = try JSONDecoder().decode(ModelMessage.self, from: Data(#"{"role":"user","content":"旧消息"}"#.utf8))
        precondition(legacy.userReaction == nil && legacy.botReaction == nil)
        let tagged = ModelMessage(role: "assistant", content: "正文", userReaction: "👍", botReaction: "❤️")
        let roundTrip = try JSONDecoder().decode(ModelMessage.self, from: JSONEncoder().encode(tagged))
        precondition(roundTrip == tagged)
        var progress = OrbitPublicReply()
        precondition(progress.push("[[ORB").text.isEmpty)
        let first = progress.push("IT_STATUS]] 正在对照方案\n第一段\n[[ORBIT_STATUS]] 正在核对限制\n第二段")
        precondition(first.statuses == ["正在对照方案", "正在核对限制"] && first.text == "第一段\n第二段")
        let fenced = progress.push("\n```text\n[[ORBIT_STATUS]] 示例代码\n```\n")
        precondition(fenced.statuses.isEmpty && fenced.text.contains("示例代码"))
        let oldConfig = try JSONDecoder().decode(ModelConfiguration.self, from: Data(#"{"baseURL":"https://example.com","model":"test","maxOutput":1024,"dailyCalls":20}"#.utf8))
        precondition(oldConfig.outputLimit == 1024)
        precondition(!oldConfig.permitsCall(used: 20) && !oldConfig.permitsCall(used: 19, reserving: 1))
        var unlimited = oldConfig
        unlimited.disablesDailyLimit = true
        unlimited.disablesOutputLimit = true
        precondition(unlimited.permitsCall(used: 1000, reserving: 1) && unlimited.outputLimit == nil)
        let persisted = try JSONDecoder().decode(ModelConfiguration.self, from: JSONEncoder().encode(unlimited))
        precondition(persisted == unlimited)
        var filtered = OrbitPublicReply(acceptsReaction: true)
        precondition(filtered.push("[[ORBIT_STATUS]] 正在对照\n[[ORBIT_").statuses == ["正在对照"])
        precondition(filtered.push("REACT]] 🤔\n正文\n").text == "正文\n" && filtered.emoji == "🤔")
        precondition(filtered.push("```text\n[[ORBIT_REACT]] 示例\n```\n").text.contains("[[ORBIT_REACT]] 示例"))
        var endOnly = OrbitPublicReply(acceptsReaction: true, allowsSilence: true)
        precondition(endOnly.push("[[ORBIT_REACT]] NONE").text.isEmpty)
        precondition(endOnly.drain().isEmpty && endOnly.silent)
        precondition(OrbitPublicReply.cleanStoredAssistant("[[ORBIT_REACT]] 🤔\n正文") == "正文")

        let relayGroup = UUID()
        let source = Bot(name: "Orbiter", mark: 0, tint: 0, groupID: relayGroup)
        let target = Bot(name: "Code Professor", mark: 1, tint: 1, groupID: relayGroup)
        let command = "问问code professor下一步什么打算"
        let parsed = RelayParser.parse(command, sender: source, recipients: [target])
        precondition(parsed?.recipientID == target.id && parsed?.text == "下一步什么打算")
        precondition(RelayParser.parse("你能不能问问他code professor有什么办法", sender: source, recipients: [target])?.recipientID == target.id)
        var ungrouped = target
        ungrouped.groupID = nil
        let blocked = RelayParser.parse(command, sender: source, recipients: [ungrouped])
        precondition(blocked?.recipientID == nil && blocked?.unavailableName == "Code Professor")
        let duplicate = Bot(name: target.name, mark: 2, tint: 2, groupID: relayGroup)
        let ambiguous = RelayParser.parse(command, sender: source, recipients: [target, duplicate])
        precondition(ambiguous != nil && ambiguous?.recipientID == nil)
        precondition(RelayParser.parse("问问code professorX下一步什么打算", sender: source, recipients: [target]) == nil)
        precondition(RelayParser.parse("Code Professor 是什么？", sender: source, recipients: [target]) == nil)
        var noGroupSource = source
        noGroupSource.groupID = nil
        var hiddenPeer = ungrouped
        hiddenPeer.id = UUID()
        hiddenPeer.hidden = true
        precondition(RelayParser.eligible(sender: noGroupSource, recipients: [noGroupSource, target, ungrouped, hiddenPeer]).map(\.id) == [ungrouped.id])
        precondition(RelayParser.eligible(sender: ungrouped, recipients: [source]).isEmpty)
        let entry = RelayEntry(fromID: source.id, toID: target.id, text: "消息", asksReply: true, status: "已回信")
        precondition(entry.isBetween(source.id, target.id) && entry.isBetween(target.id, source.id))
        precondition(!entry.isBetween(source.id, UUID()))
        print("orbit workspace, progress, reactions, limits and relay routing passed")
    }
}
