import SwiftUI

struct ModelSettings: View {
    let bot: Bot
    let save: (ModelConfiguration) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var config: ModelConfiguration
    @State private var key = ""
    @State private var hasKey = false
    @State private var savedHost = ""
    @State private var note = ""
    @State private var models: [String] = []
    @State private var task: Task<Void, Never>?
    init(bot: Bot, save: @escaping (ModelConfiguration) -> Void) {
        self.bot = bot; self.save = save
        _config = State(initialValue: bot.modelConfiguration ?? .init())
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("HTTPS API 地址（例如 https://api.openai.com/v1）", text: $config.baseURL)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField(hasKey ? "已保存 Key，留空表示不更换" : "API Key", text: $key)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("模型 ID", text: $config.model).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button(task == nil ? "测试连接并检测模型" : "取消检测") { test() }
                    if !models.isEmpty {
                        Menu("可用模型 · \(models.count)") {
                            ForEach(models.prefix(100), id: \.self) { model in Button(model) { if config.model != model { config.reasoningEffort = nil; config.reasoningTransport = nil }; config.model = model } }
                        }
                    }
                    if !note.isEmpty { Text(note).font(.footnote).foregroundStyle(.secondary) }
                } header: { Text("\(bot.name) · 独立 API") } footer: { Text("检测使用 /models，不发送聊天内容。若服务商不支持模型列表，可手填模型 ID。更换 API 地址需重新填写 Key。首次保存会发送一次模型请求生成开场，占用此 Bot 的本机请求次数，也可能由服务商计费。") }
                Section {
                    Toggle("当前模型支持读取图片", isOn: Binding(
                        get: { config.acceptsImages },
                        set: { config.visionModel = $0 ? config.model : nil }
                    )).disabled(config.model.isEmpty)
                    Toggle("允许模型调用 Bot 交流工具", isOn: Binding(
                        get: { config.disablesBotTools != true },
                        set: { config.disablesBotTools = !$0 }
                    ))
                    Text("同组 Bot 可使用。若接口不支持工具调用，可关闭这个选项，仍可手动转达。")
                        .font(.caption).foregroundStyle(.secondary)
                } footer: { Text("仅在服务商确认此模型支持视觉时开启；图片会发给该 API。TXT 和 PDF 仅发送提取出的文本。旧附件不会随每轮请求自动重发。") }
                Section {
                    Toggle("限制每日请求次数", isOn: Binding(
                        get: { config.disablesDailyLimit != true },
                        set: { config.disablesDailyLimit = !$0 }
                    ))
                    if config.disablesDailyLimit != true {
                        Stepper("每日最多 \(config.dailyCalls) 次请求", value: $config.dailyCalls, in: 1...500)
                    }
                    Toggle("限制单次输出", isOn: Binding(
                        get: { config.disablesOutputLimit != true },
                        set: { config.disablesOutputLimit = !$0 }
                    ))
                    if config.disablesOutputLimit != true {
                        Stepper("单次输出上限：\(config.maxOutput) Token", value: $config.maxOutput, in: 128...8192, step: 128)
                    }
                    let usage = bot.usage?.today ?? .init()
                    Text("今日已发起 \(usage.calls) 次，服务商已报告 \(usage.reportedTokens) Token")
                    if usage.unreported > 0 { Text("\(usage.unreported) 次未报告 Token").foregroundStyle(.secondary) }
                } header: { Text("本机用量和上限") } footer: { Text("仅统计 Orbit 在本机发起的请求，不代表供应商余额或账单；关闭开关只取消 Orbit 的本机限制，服务商默认上限、限流和计费仍然有效。") }
            }
            .navigationTitle("API 配置")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(bot.modelConfiguration == nil ? "保存并打招呼" : "保存", action: commit).disabled(task != nil) }
            }
        }.presentationSizing(.form)
        .onAppear {
            do { hasKey = try ModelKeychain.read(bot.id) != nil }
            catch { note = error.localizedDescription }
            savedHost = bot.modelConfiguration?.baseURL ?? ""
        }
        .onChange(of: config.baseURL) { _, _ in models = []; task?.cancel(); task = nil }
        .onDisappear { task?.cancel() }
    }

    private func cleaned() -> ModelConfiguration {
        var c = config
        c.baseURL = c.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        c.model = c.model.trimmingCharacters(in: .whitespacesAndNewlines)
        if c.model != bot.modelConfiguration?.model || c.baseURL != bot.modelConfiguration?.baseURL {
            c.reasoningEffort = nil; c.reasoningTransport = nil
        }
        return c
    }
    private func credential(_ c: ModelConfiguration) throws -> String {
        let candidate = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if !candidate.isEmpty { return candidate }
        if c.baseURL == savedHost, let existing = try ModelKeychain.read(bot.id) { return existing }
        throw SettingsError(message: "请输入此 API 地址对应的 Key。")
    }
    private func commit() {
        let c = cleaned()
        guard c.validURL, !c.model.isEmpty else { note = "请填写有效的 HTTPS 地址和模型 ID。"; return }
        do {
            let secret = try credential(c)
            if !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { try ModelKeychain.save(secret, id: bot.id) }
            save(c); dismiss()
        } catch { note = error.localizedDescription }
    }
    private func test() {
        if let task { task.cancel(); self.task = nil; note = "已取消检测。"; return }
        let c = cleaned()
        guard c.validURL else { note = "请填写有效的 HTTPS 地址。"; return }
        do {
            let secret = try credential(c)
            note = "正在检查模型列表…"; models = []
            task = Task { @MainActor in
                do {
                    let detected = try await ModelClient.models(config: c, key: secret)
                    guard !Task.isCancelled else { return }
                    models = detected
                    note = detected.isEmpty ? "连接成功，服务商没有返回模型。" : "连接成功，检测到 \(detected.count) 个模型。"
                } catch {
                    guard !Task.isCancelled else { return }
                    note = error.localizedDescription
                }
                task = nil
            }
        } catch { note = error.localizedDescription }
    }
    struct SettingsError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }
}
