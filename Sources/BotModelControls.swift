import SwiftUI

struct BotModelControls: View {
    let bot: Bot
    let change: (ModelConfiguration) -> Void
    let configure: () -> Void
    @State private var options: [OrbitModelOption] = []
    @State private var loading = false
    @State private var failure: String?
    @State private var showModels = false
    @State private var query = ""
    @State private var refresh = 0

    private var option: OrbitModelOption? { options.first { $0.id == bot.modelConfiguration?.model } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let config = bot.modelConfiguration {
                LabeledContent("当前模型") { Text(config.model).lineLimit(2).multilineTextAlignment(.trailing) }
                Button { query = ""; showModels = true; if options.isEmpty && !loading { refresh += 1 } } label: {
                    Label("更换模型", systemImage: "arrow.trianglehead.swap")
                }.disabled(bot.isRunning)
                if let option, !option.efforts.isEmpty, option.transport != nil {
                    Menu {
                        Button("服务商默认") { chooseEffort(nil, in: option, config: config) }
                        ForEach(option.efforts, id: \.self) { effort in
                            Button(title(effort)) { chooseEffort(effort, in: option, config: config) }
                        }
                    } label: {
                        Label("思考深度：\(config.reasoningEffort.map(title) ?? "服务商默认")", systemImage: "brain")
                    }.disabled(bot.isRunning)
                } else {
                    Text(loading ? "正在检测思考深度…" : "未检测到可选思考深度，使用服务商默认设置")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if let failure { Text(failure).font(.footnote).foregroundStyle(.secondary) }
            } else {
                Button("配置 API", systemImage: "key", action: configure)
            }
        }.padding(16).frame(maxWidth: 440).background(.background, in: RoundedRectangle(cornerRadius: 18))
        .task(id: refresh) { await load() }
        .sheet(isPresented: $showModels) {
            NavigationStack {
                List {
                    if loading { ProgressView("正在读取模型列表…") }
                    if let failure { Text(failure) }
                    ForEach(options.filter { query.isEmpty || $0.id.localizedCaseInsensitiveContains(query) }, id: \.id) { candidate in
                        Button(candidate.id) {
                            guard var c = bot.modelConfiguration, !bot.isRunning else { return }
                            if c.model != candidate.id { c.reasoningEffort = nil; c.reasoningTransport = nil }
                            c.model = candidate.id
                            change(c)
                            showModels = false
                        }
                    }
                }
                .searchable(text: $query, prompt: "搜索模型 ID")
                .navigationTitle("更换模型")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("关闭") { showModels = false } }
                    ToolbarItem(placement: .primaryAction) { Button("刷新", systemImage: "arrow.clockwise") { refresh += 1 } }
                }
            }
        }
    }

    private func title(_ effort: String) -> String {
        switch effort {
        case "none", "off", "disabled": return "关闭"
        case "minimal": return "极低"
        case "low": return "低"
        case "medium": return "中"
        case "high": return "高"
        case "xhigh", "max": return "最高"
        default: return effort
        }
    }
    private func chooseEffort(_ effort: String?, in option: OrbitModelOption, config: ModelConfiguration) {
        var next = config
        next.reasoningEffort = effort
        next.reasoningTransport = effort == nil ? nil : option.transport
        change(next)
    }
    @MainActor private func load() async {
        guard let config = bot.modelConfiguration else { return }
        loading = true; failure = nil
        do {
            guard let key = try ModelKeychain.read(bot.id) else { throw ModelIssue("钥匙串里没有此 Bot 的 Key。") }
            let catalog = try await ModelClient.catalog(config: config, key: key)
            try Task.checkCancellation()
            options = catalog
            if catalog.isEmpty { failure = "服务商未返回模型，可在 API 配置中手填。" }
        } catch {
            if Task.isCancelled { return }
            failure = error.localizedDescription
        }
        loading = false
    }
}
