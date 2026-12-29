import Foundation

/// An OpenAI Chat Completions function tool. Orbit only advertises these definitions
/// when its caller explicitly enables bot collaboration.
struct OrbitModelTool: Encodable, Sendable {
    struct Function: Encodable, Sendable {
        struct Parameters: Encodable, Sendable {
            enum Property: Encodable, Sendable {
                case text, uuid, boolean

                private enum CodingKeys: String, CodingKey { case type, format }

                func encode(to encoder: Encoder) throws {
                    var fields = encoder.container(keyedBy: CodingKeys.self)
                    try fields.encode(self == .boolean ? "boolean" : "string", forKey: .type)
                    if self == .uuid { try fields.encode("uuid", forKey: .format) }
                }
            }

            let type = "object"
            let properties: [String: Property]
            let required: [String]
            let additionalProperties = false

            init(properties: [String: Property]) {
                self.properties = properties
                required = properties.keys.sorted()
            }
        }

        let name: String
        let description: String
        let parameters: Parameters
    }

    let type = "function"
    let function: Function
    var name: String { function.name }

    static let contactPeer = OrbitModelTool(function: .init(
        name: "contact_bot",
        description: "Send a message to another Orbit bot identified by a supplied recipient UUID. Set expects_reply to true only if you want a reply.",
        parameters: .init(properties: ["recipient_id": .uuid, "message": .text, "expects_reply": .boolean])
    ))

    static let replyToPeer = OrbitModelTool(function: .init(
        name: "reply_to_bot",
        description: "Reply to the current incoming bot message. To skip replying, do not call this function.",
        parameters: .init(properties: ["message": .text])
    ))

    private enum Argument: Decodable {
        case text(String), boolean

        init(from decoder: Decoder) throws {
            let value = try decoder.singleValueContainer()
            if let text = try? value.decode(String.self) { self = .text(text) }
            else { _ = try value.decode(Bool.self); self = .boolean }
        }
    }

    fileprivate func accepts(_ rawArguments: String) -> Bool {
        guard let values = try? JSONDecoder().decode([String: Argument].self, from: Data(rawArguments.utf8)),
              values.count == function.parameters.properties.count else { return false }
        return function.parameters.properties.allSatisfy { key, property in
            switch (property, values[key]) {
            case (.text, .some(.text)), (.boolean, .some(.boolean)): return true
            case (.uuid, .some(.text(let value))): return UUID(uuidString: value) != nil
            default: return false
            }
        }
    }
}

struct OrbitModelToolCall: Equatable, Sendable {
    let name: String
    let arguments: String
}

/// Only tool index zero is tracked. No fallback to a later index or automatic execution.
struct OrbitModelToolAccumulator {
    struct Delta: Decodable {
        struct Function: Decodable {
            let name: String?
            let arguments: String?
        }
        let index: Int
        let type: String?
        let function: Function?
    }

    private static let maxNameBytes = 64
    private static let maxArgumentBytes = 65_536
    private var name = ""
    private var arguments = ""
    private var invalid = false
    private var finishReason: String?

    mutating func append(_ deltas: [Delta]) {
        guard !invalid, finishReason == nil else { return }
        for delta in deltas where delta.index == 0 {
            let namePart = delta.function?.name ?? ""
            let argumentsPart = delta.function?.arguments ?? ""
            guard delta.type == nil || delta.type == "function",
                  namePart.utf8.count <= Self.maxNameBytes - name.utf8.count,
                  argumentsPart.utf8.count <= Self.maxArgumentBytes - arguments.utf8.count else {
                invalid = true
                name = ""
                arguments = ""
                return
            }
            name += namePart
            arguments += argumentsPart
        }
    }

    mutating func finish(_ reason: String) {
        if finishReason == nil { finishReason = reason }
    }

    func completedCall(allowing tools: [OrbitModelTool]) -> OrbitModelToolCall? {
        // Some compatible providers mark valid tool responses as "stop". Do not
        // deliver a tool from a response the provider marked truncated or filtered.
        guard !invalid, finishReason == nil || finishReason == "tool_calls" || finishReason == "stop",
              let tool = tools.first(where: { $0.name == name }),
              tool.accepts(arguments) else { return nil }
        return OrbitModelToolCall(name: name, arguments: arguments)
    }
}
