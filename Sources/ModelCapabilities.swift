import Foundation

struct OrbitModelOption: Equatable, Sendable {
    let id: String
    let efforts: [String]
    let transport: String?
}

extension ModelClient {
    static func catalog(config: ModelConfiguration, key: String) async throws -> [OrbitModelOption] {
        let data = try await modelListData(config: config, key: key)
        try Task.checkCancellation()
        return try ModelCapabilities.catalog(data: data, baseURL: config.baseURL)
    }
}

enum ModelCapabilities {
    enum Transport: String {
        case topLevel = "reasoning_effort"
        case deepSeek = "deepseek_thinking"
        case openRouter = "openrouter_reasoning"
    }

    private enum Endpoint: Equatable {
        case openAI, deepSeek, openRouter, compatible

        init(_ baseURL: String) {
            guard let url = URLComponents(string: baseURL.trimmingCharacters(in: .whitespacesAndNewlines)),
                  url.scheme?.lowercased() == "https", url.port == nil || url.port == 443,
                  url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else {
                self = .compatible
                return
            }
            var path = url.percentEncodedPath
            while path.hasSuffix("/") { path.removeLast() }
            switch (url.host?.lowercased(), path) {
            case ("api.openai.com", "/v1"): self = .openAI
            case ("api.deepseek.com", ""), ("api.deepseek.com", "/v1"): self = .deepSeek
            case ("openrouter.ai", "/api/v1"): self = .openRouter
            default: self = .compatible
            }
        }

        var transport: Transport {
            switch self {
            case .openAI, .compatible: return .topLevel
            case .deepSeek: return .deepSeek
            case .openRouter: return .openRouter
            }
        }
    }

    private struct ModelList: Decodable {
        let data: [Entry]
    }

    private struct Entry: Decodable {
        struct DeepSeekEffort: Decodable { let supported_levels: [String] }
        struct RouterReasoning: Decodable {
            let efforts: [String]?
            let mandatory: Bool

            private enum CodingKeys: String, CodingKey { case supported_efforts, mandatory }

            init(from decoder: Decoder) throws {
                let fields = try decoder.container(keyedBy: CodingKeys.self)
                mandatory = (try? fields.decode(Bool.self, forKey: .mandatory)) ?? false
                if !fields.contains(.supported_efforts) {
                    efforts = nil
                } else if try fields.decodeNil(forKey: .supported_efforts) {
                    // OpenRouter explicitly uses null for all gateway levels; absence means no selector.
                    efforts = ["max", "xhigh", "high", "medium", "low", "minimal", "none"]
                } else {
                    efforts = try fields.decode([String].self, forKey: .supported_efforts)
                }
            }
        }
        struct Parameter: Decodable {
            let values: [String]
            private enum CodingKeys: String, CodingKey { case enumeration = "enum" }

            init(from decoder: Decoder) throws {
                if let array = try? decoder.singleValueContainer().decode([String].self) {
                    values = array
                } else {
                    values = try decoder.container(keyedBy: CodingKeys.self)
                        .decode([String].self, forKey: .enumeration)
                }
            }
        }
        struct Parameters: Decodable { let reasoning_effort: Parameter? }

        let id: String
        let deepSeek: DeepSeekEffort?
        let router: RouterReasoning?
        let explicit: [String]?

        private enum CodingKeys: String, CodingKey { case id, effort, reasoning, reasoning_effort, parameters, capabilities }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            id = try fields.decode(String.self, forKey: .id)
            deepSeek = try? fields.decode(DeepSeekEffort.self, forKey: .effort)
            router = try? fields.decode(RouterReasoning.self, forKey: .reasoning)
            explicit = (try? fields.decode(Parameter.self, forKey: .reasoning_effort))?.values
                ?? (try? fields.decode(Parameters.self, forKey: .parameters))?.reasoning_effort?.values
                ?? (try? fields.decode(Parameters.self, forKey: .capabilities))?.reasoning_effort?.values
        }
    }

    static func catalog(data: Data, baseURL: String) throws -> [OrbitModelOption] {
        guard let page = try? JSONDecoder().decode(ModelList.self, from: data) else {
            throw ModelClient.Failure.invalidResponse
        }
        let endpoint = Endpoint(baseURL)
        var ids = Set<String>()
        return page.data.compactMap { entry in
            guard !entry.id.isEmpty, ids.insert(entry.id).inserted else { return nil }
            let advertised: [String]
            switch endpoint {
            case .deepSeek:
                advertised = entry.deepSeek?.supported_levels ?? entry.explicit
                    ?? knownEfforts(endpoint: endpoint, id: entry.id)
            case .openRouter:
                // supported_parameters is only a name list, not an effort enum.
                advertised = (entry.router?.efforts ?? []).filter { $0 != "none" || entry.router?.mandatory != true }
            case .openAI, .compatible:
                advertised = entry.explicit ?? knownEfforts(endpoint: endpoint, id: entry.id)
            }
            var seen = Set<String>()
            let efforts = advertised.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && seen.insert($0).inserted }
            return OrbitModelOption(id: entry.id, efforts: efforts,
                                    transport: efforts.isEmpty ? nil : endpoint.transport.rawValue)
        }
    }

    private static func knownEfforts(endpoint: Endpoint, id: String) -> [String] {
        switch endpoint {
        case .deepSeek:
            // https://api-docs.deepseek.com/guides/thinking_mode and /api/list-models
            switch id {
            case "deepseek-flash", "deepseek-v4-flash", "deepseek-v4-flash-vision-exp", "deepseek-v4-pro":
                return ["low", "high", "max"]
            default: return []
            }
        case .openAI:
            // Exact Chat Completions models/snapshots; the Responses effort matrix is not interchangeable.
            // https://developers.openai.com/api/docs/models and /api/docs/guides/reasoning#reasoning-effort
            switch id {
            case "gpt-5.4", "gpt-5.4-2026-03-05", "gpt-5.4-mini", "gpt-5.4-mini-2026-03-17",
                 "gpt-5.4-nano", "gpt-5.4-nano-2026-03-17", "gpt-5.2", "gpt-5.2-2025-12-11":
                return ["none", "low", "medium", "high", "xhigh"]
            case "gpt-5.1", "gpt-5.1-2025-11-13":
                return ["none", "low", "medium", "high"]
            case "gpt-5", "gpt-5-2025-08-07":
                return ["minimal", "low", "medium", "high"]
            default: return []
            }
        case .openRouter, .compatible:
            return []
        }
    }

    static func progressConfiguration(for config: ModelConfiguration) -> ModelConfiguration? {
        let endpoint = Endpoint(config.baseURL)
        let known = knownEfforts(endpoint: endpoint, id: config.model)
        let active = selection(baseURL: config.baseURL, model: config.model,
                               effort: config.reasoningEffort, transport: config.reasoningTransport)
        if active?.effort == "none" { return nil }
        guard active != nil || !known.isEmpty || config.reasoningTransport == endpoint.transport.rawValue else { return nil }
        var quick = config
        quick.maxOutput = config.outputLimit.map { min($0, 256) } ?? 256
        quick.disablesOutputLimit = false
        quick.reasoningTransport = endpoint.transport.rawValue
        switch endpoint {
        case .deepSeek, .openRouter: quick.reasoningEffort = "none"
        case .openAI: quick.reasoningEffort = ["none", "minimal", "low"].first(where: known.contains) ?? active?.effort
        case .compatible: quick.reasoningEffort = nil
        }
        return quick
    }

    struct Selection {
        let effort: String
        let transport: Transport
        let usesCompletionTokenLimit: Bool
    }

    static func selection(baseURL: String, model: String, effort: String?, transport: String?) -> Selection? {
        guard let effort, !effort.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let endpoint = Endpoint(baseURL)
        if let transport {
            // Refuse stale adapters that no longer match the configured endpoint.
            guard transport == endpoint.transport.rawValue else { return nil }
        } else {
            guard knownEfforts(endpoint: endpoint, id: model).contains(effort) else { return nil }
        }
        return Selection(effort: effort, transport: endpoint.transport, usesCompletionTokenLimit: endpoint == .openAI)
    }
}
