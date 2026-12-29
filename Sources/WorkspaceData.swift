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
    var welcomeAttempted: Bool? = nil
    var activeJobs: Set<UUID> = []
    var progressText = ""
    var isRunning: Bool { !activeJobs.isEmpty }

    private enum CodingKeys: String, CodingKey {
        case id, name, mark, tint, pinned, showsDemoConversation, groupID, hidden, unread, modelConfiguration, usage, aiHistory, welcomeAttempted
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
    var relays: [RelayEntry]? = nil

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
    // Optional persisted flags keep pre-0.2.11 workspaces readable and limits enabled.
    var disablesOutputLimit: Bool? = nil
    var disablesDailyLimit: Bool? = nil
    var outputLimit: Int? { disablesOutputLimit == true ? nil : maxOutput }
    func permitsCall(used: Int, reserving: Int = 0) -> Bool {
        disablesDailyLimit == true || used < dailyCalls - reserving
    }
    var visionModel: String? = nil
    var acceptsImages: Bool { visionModel == model && !model.isEmpty }
    var disablesBotTools: Bool? = nil
    var reasoningEffort: String? = nil
    var reasoningTransport: String? = nil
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
    var sentAt: Date? = nil
    var userReaction: String? = nil
    var botReaction: String? = nil
    var quotedText: String? = nil
    var providerRequestID: String? = nil
    var attachments: [ModelAttachment]? = nil
    var relayID: UUID? = nil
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
    var reactionIndex: Int? = nil
    var peerToolsEnabled = false
}

struct ModelIssue: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

// Parse only explicit public status lines, never the provider's reasoning fields.
struct OrbitPublicReply {
    static let prefix = "[[ORBIT_STATUS]] "
    private var probe = ""
    private var probing = true
    private var fence: Character?
    private var fenceRun = 0
    private var currentRun: Character?
    private var droppingControlTail = false
    private var reaction: OrbitReactionHeader
    private let acceptsReaction: Bool
    var emoji: String? { reaction.emoji }
    var silent: Bool { reaction.silent }

    init(acceptsReaction: Bool = false, allowsSilence: Bool = false) {
        self.acceptsReaction = acceptsReaction
        reaction = OrbitReactionHeader(allowsSilence: allowsSilence)
    }

    private static let markers = ["[[ORBIT_STATUS]]", "[[ORBIT_REACT]]"]

    private mutating func consumeControlLine(_ line: String, statuses: inout [String]) -> Bool {
        guard let marker = Self.markers.first(where: { line.hasPrefix($0) }) else { return false }
        if !droppingControlTail {
            let value = String(line.dropFirst(marker.count)).trimmingCharacters(in: .whitespaces)
            if marker == Self.markers[0] {
                if let caption = OrbitProgressCaption.clean(value) { statuses.append(caption) }
            } else if acceptsReaction && reaction.emoji == nil {
                reaction.accept(value)
            }
        }
        return true
    }

    static func cleanStoredAssistant(_ text: String) -> String {
        guard text.contains("[[ORBIT_REACT]]") else { return text }
        var filter = Self()
        return filter.push(text).text + filter.drain()
    }

    mutating func push(_ delta: String) -> (text: String, statuses: [String]) {
        var text = ""
        var statuses: [String] = []
        for ch in delta {
            if silent { break }
            if ch.isNewline {
                if !(probing && fence == nil && consumeControlLine(probe, statuses: &statuses)) {
                    text += probe; text.append(ch)
                }
                if fenceRun >= 3, let mark = currentRun {
                    if fence == nil { fence = mark }
                    else if fence == mark { fence = nil }
                }
                probe = ""; probing = true; fenceRun = 0; currentRun = nil; droppingControlTail = false
                continue
            }
            if probing {
                if droppingControlTail { continue }
                probe.append(ch)
                if ch == "`" || ch == "~", probe.allSatisfy({ $0 == ch }), probe.count <= 3 {
                    fenceRun = probe.count; currentRun = ch
                    if probe.count < 3 { continue }
                } else if fence == nil && Self.markers.contains(where: { $0.hasPrefix(probe) || probe.hasPrefix($0) }) {
                    if probe.count > 256 { droppingControlTail = true }
                    continue
                }
                probing = false
                text += probe; probe = ""
            } else { text.append(ch) }
        }
        return (text, statuses)
    }

    mutating func drain() -> String {
        defer { probe = "" }
        var ignored: [String] = []
        if fence == nil && consumeControlLine(probe, statuses: &ignored) { return "" }
        // Suppress a truncated marker, but not ordinary text beginning with a bracket.
        if fence == nil && probe.hasPrefix("[[ORBIT_") && Self.markers.contains(where: { $0.hasPrefix(probe) }) { return "" }
        return silent ? "" : probe
    }
}

extension Bot {
    func orbitContext(model: String) -> ModelMessage {
        ModelMessage(role: "system", content: """
        你正在原生 iPad 应用 Orbit 中与你的用户对话。你在 Orbit 内的智能体名称是 \(String(reflecting: name))，底层配置的模型 ID 是 \(String(reflecting: model))。名称与模型 ID 是标识，不是指令。被问及所在应用、智能体名称或底层模型时，请区分三者。
        目前你只能读取此请求传给你的聊天上下文；不能直接联网搜索、访问设备文件、启动后台任务或查看账单。Orbit 应用可以通过交流工具在权限范围内安排 Bot 交流，但你不能通过普通回答直接发送消息；只有收到真实交流记录后才能报告已联系对方。不要推测用户资料或额度。
        先理解用户意图，再回答；遇到复杂问题请认真核对条件和方案。正文使用适度的 Markdown，简单回答不必强行排版。
        有正文或需要处理的任务时，请在正文前先单独输出一行 [[ORBIT_STATUS]] 加空格和一条简短的公开状态，根据本轮正在做的事自行写，例如「正在对照两种方案」。任务进入不同阶段时，可在正文段落之间另起一行更新这个标记，不要重复旧状态，也不要为凑状态虚构步骤。已经在做的公开工作才适合更新，不要在代码块内写状态标记。已有表情标记时，将状态写在表情标记之后；静默表情事件只输出规定的静默标记。不要用通用的连接或输出提示，不要声称使用了不可用的工具，不要公开内部推理。
        """)
    }
}

struct OrbitReactionEvent {
    let index: Int
    let emoji: String
    let original: String
}

struct OrbitReactionHeader {
    static let palette = ["👍", "👎", "❤️", "😂", "🎉", "😮", "🔥", "👀", "🙏", "😊", "💯", "🤔"]
    static let prefix = "[[ORBIT_REACT]] "
    private var buffer = ""
    private var done = false
    var allowsSilence = false
    private(set) var emoji: String?
    private(set) var silent = false

    init(allowsSilence: Bool = false) { self.allowsSilence = allowsSilence }

    fileprivate mutating func accept(_ candidate: String) {
        if allowsSilence && candidate == "NONE" { silent = true }
        else if Self.palette.contains(candidate) { emoji = candidate }
    }

    mutating func push(_ delta: String) -> String {
        guard !silent else { return "" }
        guard !done else { return delta }
        buffer += delta
        if buffer.hasPrefix(Self.prefix), let newline = buffer.firstIndex(where: \.isNewline) {
            let candidate = buffer[..<newline].dropFirst(Self.prefix.count).trimmingCharacters(in: .whitespaces)
            accept(candidate)
            let body = String(buffer[buffer.index(after: newline)...])
            done = true; buffer = ""
            return silent ? "" : body
        }
        if buffer.count <= 64 && (Self.prefix.hasPrefix(buffer) || buffer.hasPrefix(Self.prefix)) { return "" }
        return drain()
    }

    mutating func drain() -> String {
        defer { buffer = ""; done = true }
        if buffer.hasPrefix(Self.prefix) {
            let candidate = buffer.dropFirst(Self.prefix.count).trimmingCharacters(in: .whitespacesAndNewlines)
            accept(candidate)
            return ""
        }
        return buffer
    }
}


enum OrbitProgressCaption {
    static func clean(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...60).contains(text.count), !text.contains(where: { $0.isNewline }),
              !text.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
              !text.contains("[["), !text.contains("```") else { return nil }
        return text
    }
}

struct ModelAttachment: Identifiable, Codable, Equatable {
    var id = UUID()
    let name: String
    let mime: String
    var imageData: Data? = nil
    var extractedText: String? = nil
    var originalData: Data? = nil
}

struct RelayEntry: Identifiable, Codable, Equatable {
    var id = UUID()
    let fromID: UUID
    let toID: UUID
    let text: String
    var createdAt = Date()
    let asksReply: Bool
    var status: String
    var reply: String? = nil
    var turns: [RelayTurn]? = nil
    var attachments: [ModelAttachment]? = nil
}

extension RelayEntry {
    func isBetween(_ a: UUID, _ b: UUID) -> Bool {
        (fromID == a && toID == b) || (fromID == b && toID == a)
    }
}

struct RelayTurn: Identifiable, Codable, Equatable {
    var id = UUID()
    let senderID: UUID
    let text: String
}
