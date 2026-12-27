import Foundation

struct Bot: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var mark: Int
    var tint: Int
    var pinned = false
    var showsDemoConversation = true
    var groupID: UUID? = nil
    var hidden = false
    var unread = false
    var activeJobs: Set<UUID> = []
    var progressText = ""
    var previewMotion = false
    var animating: Bool { isRunning || previewMotion }
    var isRunning: Bool { !activeJobs.isEmpty }

    private enum CodingKeys: String, CodingKey {
        case id, name, mark, tint, pinned, showsDemoConversation, groupID, hidden, unread
    }
}

struct OrbitGroup: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var collapsed = false
}

enum OrbitGroupRules {
    static let limit = 15
    static func move(_ ids: Set<UUID>, to target: UUID?, bots: inout [Bot], groups: [OrbitGroup]) -> Bool {
        guard ids.isSubset(of: Set(bots.map(\.id))) else { return false }
        if let target {
            guard groups.contains(where: { $0.id == target }) else { return false }
            let occupancy = bots.filter { $0.groupID == target || ids.contains($0.id) }.count
            guard occupancy <= limit else { return false }
        }
        for index in bots.indices where ids.contains(bots[index].id) { bots[index].groupID = target }
        return true
    }
}

struct OrbitSnapshot: Codable, Equatable {
    var bots: [Bot]
    var groups: [OrbitGroup] = []
    var messages: [UUID: [String]] = [:]
    var selected: UUID? = nil

    static func starter() -> Self {
        let bots = [Bot(name: "云朵", mark: 0, tint: 0, pinned: true),
                    Bot(name: "小禾", mark: 2, tint: 8), Bot(name: "小禾", mark: 7, tint: 0)]
        return Self(bots: bots, selected: bots[1].id)
    }
}

enum OrbitDisk {
    static func url() throws -> URL {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                    appropriateFor: nil, create: true).appendingPathComponent("OrbitWorkspace.json")
    }
    static func load(from url: URL) throws -> OrbitSnapshot? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(OrbitSnapshot.self, from: Data(contentsOf: url))
    }
    static func save(_ snapshot: OrbitSnapshot, to url: URL) throws {
        try JSONEncoder().encode(snapshot).write(to: url, options: .atomic)
    }
}

// A sidebar reorder changes only the visible slots of its own section.
enum OrbitSidebarOrder {
    static func move<Item: Identifiable>(_ items: inout [Item], source: UUID, target: UUID,
                                        after: Bool, inScope: (Item) -> Bool) -> Bool where Item.ID == UUID {
        guard source != target else { return false }
        let slots = items.indices.filter { inScope(items[$0]) }
        var ordered = slots.map { items[$0] }
        guard let start = ordered.firstIndex(where: { $0.id == source }),
              let end = ordered.firstIndex(where: { $0.id == target }) else { return false }
        let insertion = end + (after ? 1 : 0) - (start < end ? 1 : 0)
        guard insertion != start else { return false }
        let picked = ordered.remove(at: start)
        ordered.insert(picked, at: insertion)
        for (index, item) in zip(slots, ordered) { items[index] = item }
        return true
    }
}
