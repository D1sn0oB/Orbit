import Foundation

// From the project root (compile separately from ModelClientChecks.swift):
// swiftc -swift-version 5 -D MODEL_CLIENT_STANDALONE Sources/ModelClient.swift Sources/OrbitModelTools.swift Tests/OrbitModelToolChecks.swift -o /tmp/orbit-tool-checks
// /tmp/orbit-tool-checks
#if MODEL_CLIENT_STANDALONE
struct ModelConfiguration { let baseURL: String; let model: String; let maxOutput: Int }
struct ModelMessage { let role: String; let content: String }

@main struct OrbitModelToolChecks {
    @MainActor static func main() async throws {
        let advertised: [OrbitModelTool] = [.contactPeer, .replyToPeer]
        let config = ModelConfiguration(baseURL: "https://example.invalid/v1", model: "test", maxOutput: 8)
        func request(tools: [OrbitModelTool] = []) throws -> [String: Any] {
            let body = ModelClient.chatRequest(config: config, messages: [], includeUsage: false, tools: tools)
            return try JSONSerialization.jsonObject(with: JSONEncoder().encode(body)) as! [String: Any]
        }
        let defaultRequest = try request()
        precondition(defaultRequest["tools"] == nil)
        let definitions = try request(tools: advertised)["tools"] as! [[String: Any]]
        precondition(definitions.count == 2)
        for (definition, expected) in zip(definitions, ["contact_bot", "reply_to_bot"]) {
            let function = definition["function"] as! [String: Any]
            let schema = function["parameters"] as! [String: Any]
            let properties = schema["properties"] as! [String: [String: String]]
            precondition(definition["type"] as? String == "function" && function["name"] as? String == expected)
            precondition(schema["type"] as? String == "object" && schema["additionalProperties"] as? Bool == false)
            precondition(Set(schema["required"] as! [String]) == Set(properties.keys))
            precondition(properties["message"] == ["type": "string"])
            if expected == "contact_bot" {
                precondition(properties.count == 3 && properties["recipient_id"] == ["type": "string", "format": "uuid"])
                precondition(properties["expects_reply"] == ["type": "boolean"])
            } else { precondition(properties.count == 1) }
        }

        let done = "data: [DONE]\r\n\r\n"
        let finish = "data: {\"choices\":[{\"finish_reason\":\"tool_calls\",\"delta\":{}}]}\n\n"
        let usage = "data: {\"choices\":[],\"usage\":{\"total_tokens\":17}}\n\n"
        let first = event([[
            "index": 1, "delta": ["tool_calls": [delta(0, name: "reply_to_bot", arguments: #"{"message":"ignored choice"}"#)]]
        ], [
            "index": 0, "delta": ["content": "checking", "tool_calls": [
                delta(1, name: "reply_to_bot", arguments: #"{"message":"ignored later tool"}"#),
                delta(0, name: "contact_", arguments: #"{"recipient_id":"00000000-0000-0000-0000-000000000001","message":"你好"#)
            ]]
        ]])
        let last = toolEvent([delta(0, name: "bot", arguments: #"🌍","expects_reply":true}"#)])
        var callbacks: [String] = []
        var calls: [OrbitModelToolCall] = []
        let total = try await ModelClient.consumeSSE(bytes(first + last + finish + usage + done),
            tools: advertised, onFinishReason: { callbacks.append($0) }, onToolCall: {
                calls.append($0); callbacks.append("tool")
            }) { callbacks.append($0) }
        precondition(total == 17 && callbacks == ["checking", "tool_calls", "tool"])
        precondition(calls == [.init(name: "contact_bot", arguments: #"{"recipient_id":"00000000-0000-0000-0000-000000000001","message":"你好🌍","expects_reply":true}"#)])

        let reply = toolEvent([delta(0, name: "reply_to_bot", arguments: #"{"message":"a reply"}"#)])
        var replyCalls: [OrbitModelToolCall] = []
        _ = try await ModelClient.consumeSSE(bytes(reply + done), tools: [.replyToPeer], onToolCall: { replyCalls.append($0) }) { _ in
            preconditionFailure("Tools must not appear in onText")
        }
        precondition(replyCalls == [.init(name: "reply_to_bot", arguments: #"{"message":"a reply"}"#)])
        _ = try await ModelClient.consumeSSE(bytes(reply + done), onToolCall: { _ in preconditionFailure("Tools default off") }) { _ in preconditionFailure() }
        _ = try await ModelClient.consumeSSE(bytes(reply + done), tools: [.contactPeer], onToolCall: { _ in preconditionFailure("Unadvertised tool") }) { _ in preconditionFailure() }

        for input in [
            toolEvent([delta(0, name: "reply_to_bot", arguments: #"{"message":"unfinished"#)]),
            toolEvent([delta(0, name: "contact_bot", arguments: #"{"recipient_id":"bad","message":"ok","expects_reply":true}"#)]),
            toolEvent([delta(0, name: "contact_bot", arguments: #"{"recipient_id":"00000000-0000-0000-0000-000000000001","message":"ok","expects_reply":"true"}"#)]),
            toolEvent([delta(0, name: "reply_to_bot", arguments: #"{"message":"ok","extra":true}"#)]),
            toolEvent([delta(0, name: "reply_to_bot", arguments: "{\"message\":\"" + String(repeating: "a", count: 65_536) + "\"}")]),
            reply + finish.replacingOccurrences(of: "tool_calls", with: "length")
        ] {
            _ = try await ModelClient.consumeSSE(bytes(input + done), tools: advertised,
                onToolCall: { _ in preconditionFailure("Incomplete or invalid tool") }) { _ in preconditionFailure() }
        }
        do {
            _ = try await ModelClient.consumeSSE(bytes(reply + finish), tools: advertised,
                onToolCall: { _ in preconditionFailure("Interrupted stream must not deliver a tool") }) { _ in preconditionFailure() }
            preconditionFailure("Missing DONE")
        } catch ModelClient.Failure.interruptedStream {}
        print("Orbit model tools: schemas, fragmented Unicode arguments, completion, bounds, and rejection checks passed")
    }

    private static func delta(_ index: Int, name: String, arguments: String) -> [String: Any] {
        ["index": index, "type": "function", "function": ["name": name, "arguments": arguments]]
    }

    private static func toolEvent(_ deltas: [[String: Any]]) -> String {
        event([["index": 0, "delta": ["tool_calls": deltas]]])
    }

    private static func event(_ choices: [[String: Any]]) -> String {
        "data: " + String(decoding: try! JSONSerialization.data(withJSONObject: ["choices": choices]), as: UTF8.self) + "\n\n"
    }

    private static func bytes(_ text: String) -> AsyncStream<UInt8> {
        AsyncStream { continuation in
            for byte in text.utf8 { continuation.yield(byte) }
            continuation.finish()
        }
    }
}
#endif
