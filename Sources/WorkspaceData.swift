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
    var modelConfiguration: ModelConfiguration? = nil
    var usage: ModelUsage? = nil
    var aiHistory: [ModelMessage]? = nil
    var activeJobs: Set<UUID> = []
    var progressText = ""
    var previewMotion = false
    var animating: Bool { isRunning || previewMotion }
    var isRunning: Bool { !activeJobs.isEmpty }

    private enum CodingKeys: String, CodingKey {
        case id, name, mark, tint, pinned, showsDemoConversation, groupID, hidden, unread, modelConfiguration, usage, aiHistory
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
        let orbiter = Bot(name: "Orbiter", mark: 0, tint: 0, pinned: true, showsDemoConversation: false)
        return Self(bots: [orbiter], selected: orbiter.id)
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

struct ModelConfiguration: Codable, Equatable {
    var baseURL = "https://api.openai.com/v1"
    var model = ""
    var maxOutput = 1024
    var dailyCalls = 20
    var validURL: Bool {
        guard let u = URLComponents(string: baseURL), u.scheme?.lowercased() == "https",
              let host = u.host, !host.isEmpty, u.user == nil, u.password == nil,
              u.query == nil, u.fragment == nil else { return false }
        return true
    }
}

struct ModelMessage: Codable, Equatable {
    let role: String
    let content: String
}

struct ModelUsage: Codable, Equatable {
    var day = Calendar.current.startOfDay(for: Date())
    var calls = 0
    var reportedTokens = 0
    var unreported = 0
    var today: Self { Calendar.current.isDateInToday(day) ? self : Self() }
}

extension Bot {
    var modelHistory: [ModelMessage] { aiHistory ?? [] }
}

struct ModelRun {
    let config: ModelConfiguration
    let key: String
    let messages: [ModelMessage]
    let job: UUID
}

struct ModelIssue: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
