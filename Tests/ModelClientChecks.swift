import Foundation

// From the project root:
// swiftc -swift-version 5 -D MODEL_CLIENT_STANDALONE Sources/ModelClient.swift Tests/ModelClientChecks.swift -o /tmp/orbit-model-checks
// /tmp/orbit-model-checks
#if MODEL_CLIENT_STANDALONE
struct ModelConfiguration {
    let baseURL: String
    let model: String
    let maxOutput: Int
    let dailyCalls: Int
}

struct ModelMessage: Codable {
    let role: String
    let content: String
}
#endif

@main struct ModelClientChecks {
    @MainActor static func main() async throws {
        var text: [String] = []
        let stream = "\u{FEFF}: keepalive\r\n\r\n"
            + "id: 4\rdata: {\"choices\": [\r"
            + "data: {\"index\":1,\"delta\":{\"content\":\"ignore\"}},{\"index\":0,\"delta\":{\"content\":\"你好🌍\"}}]}\r\r"
            + "data: {\"choices\":[{\"delta\":{\"role\":\"assistant\",\"content\":null}}],\"usage\":null}\n\n"
            + "data: {\"choices\":[{\"delta\":{\"content\":\"!\"}}]}\n\n"
            + "data: {\"choices\":[],\"usage\":{\"total_tokens\":7}}\r\n\r\n"
            + "data: [DONE]\r\n\r\ndata: not JSON\n\n"
        let total = try await ModelClient.consumeSSE(bytes(stream)) { text.append($0) }
        precondition(text == ["你好🌍", "!"] && total == 7)

        let missing = try await ModelClient.consumeSSE(bytes("data:[DONE]\n\n")) { _ in preconditionFailure() }
        precondition(missing == nil)
        let zero = try await ModelClient.consumeSSE(bytes("data: {\"usage\":{\"total_tokens\":0}}\n\ndata:[DONE]\n\n")) { _ in preconditionFailure() }
        precondition(zero == 0)

        await expect(.providerError, from: "data: {\"error\":{\"message\":\"provider-private\"}}\n\n")
        await expect(.providerError, from: "event: error\ndata: provider-private\n\n")
        await expect(.invalidStream, from: "data: provider-private\n\n")
        await expect(.interruptedStream, from: "data: {\"choices\":[{\"finish_reason\":\"stop\",\"delta\":{}}]}\n\n")
        await expect(.interruptedStream, from: "data: [DONE]\n")
        await expect(.invalidStream, from: String(repeating: ":", count: 1_048_577))

        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await ModelClient.consumeSSE(bytes("data:[DONE]\n\n")) { _ in preconditionFailure() }
        }
        do {
            _ = try await cancelled.value
            preconditionFailure("Expected cancellation")
        } catch is CancellationError {}

        for url in ["http://example.invalid/v1", "https://user:secret@example.invalid/v1",
                    "https://example.invalid/v1?key=secret", "https://example.invalid/v1#secret"] {
            let config = ModelConfiguration(baseURL: url, model: "test", maxOutput: 8, dailyCalls: 1)
            do {
                _ = try await ModelClient.models(config: config, key: "test-key")
                preconditionFailure("Expected HTTPS base URL validation")
            } catch let error as ModelClient.Failure {
                precondition(error == .invalidBaseURL && !error.localizedDescription.contains("secret"))
            }
        }
        print("model client: SSE framing, text, usage, completion, safe errors, cancellation, and HTTPS checks passed")
    }

    private static func bytes(_ text: String) -> AsyncStream<UInt8> {
        AsyncStream { continuation in
            for byte in text.utf8 { continuation.yield(byte) }
            continuation.finish()
        }
    }

    private static func expect(_ expected: ModelClient.Failure, from input: String) async {
        do {
            _ = try await ModelClient.consumeSSE(bytes(input)) { _ in preconditionFailure() }
            preconditionFailure("Expected a stream failure")
        } catch let failure as ModelClient.Failure {
            precondition(failure == expected && !failure.localizedDescription.contains("provider-private"))
        } catch {
            preconditionFailure("Unexpected error type")
        }
    }
}
