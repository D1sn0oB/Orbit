import SwiftUI

struct PanelView: View {
    let kind: Panel
    let bot: Bot
    let others: [Bot]
    let bots: [Bot]
    let go: (Bot)->Void
    let add: (Bot)->Void
    @Environment(\.dismiss) private var dismiss
    @State private var draft = Bot(name:"",mark:4,tint:9)
        @State private var query = ""
    @FocusState private var focus: Bool
    var clean: String { draft.name.trimmingCharacters(in:.whitespacesAndNewlines) }
    var body: some View {
        NavigationStack {
            Group {
                switch kind {
                case .add: editor
                case .search, .find:
                    VStack {
                        TextField("搜索智能体",text:$query).focused($focus).padding(13).glassEffect().padding(.horizontal)
                        List { Section(query.isEmpty ? "最近" : "搜索结果") {
                            ForEach(bots.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }) { b in jump(b) }
                        } }.listStyle(.plain)
                    }.onAppear { focus = true }
                case .info:
                    VStack(spacing:20) { Face(bot:bot,size:74); Text(bot.name).font(.title.bold()); Text("演示成员 · 本机临时会话").foregroundStyle(.secondary); Text("ID · \(bot.id.uuidString.prefix(8))").font(.caption.monospaced()) }
                case .thread:
                    List {
                        Section("参与成员 · 点击切换会话") { ForEach(others) { b in jump(b) } }
                        Section("模拟交流记录") {
                            ForEach(others.indices,id:\.self) { i in
                                let b = others[i]
                                Label { Text("\(bot.name) → \(b.name)：下一步你建议做什么？") } icon: { Face(bot:bot,size:20) }
                                Label { Text(i == 0 ? "我来整理需求和待确认的问题。" : "我来做原型，先验证消息往来。") } icon: { Face(bot:b,size:20) }
                            }
                        }
                    }
                }
            }.navigationTitle(kind == .add ? "创建新 Bot" : kind == .thread ? "讨论详情" : kind == .info ? "查看资料" : "搜索")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement:.cancellationAction) { Button("关闭",systemImage:"xmark") { dismiss() } } }
        }.presentationBackground(.regularMaterial).presentationCornerRadius(30).presentationDragIndicator(.hidden).presentationSizing(.form)
    }
    func jump(_ b: Bot) -> some View {
        Button { go(b) } label: { HStack(spacing:14) { Face(bot:b); Text(b.name); Spacer(); Image(systemName:"chevron.right").font(.caption).foregroundStyle(.secondary) }.contentShape(Rectangle()) }.buttonStyle(.plain)
    }
    var editor: some View {
        ScrollView {
            VStack(spacing: 18) {
                Face(bot: draft, size: 74)
                    .padding(.top, 6)
                TextField("", text: $draft.name, prompt: Text("为 Bot 取个名字")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Color(red: 0.72, green: 0.72, blue: 0.74)))
                    .multilineTextAlignment(.center)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 16)
                    .background(Color.white.opacity(0.96), in: RoundedRectangle(cornerRadius: 19, style: .continuous))
                    .glassEffect(.regular.tint(.white).interactive(), in: RoundedRectangle(cornerRadius: 19, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 19, style: .continuous).stroke(Color.black.opacity(0.035), lineWidth: 1))
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 9) {
                    ForEach(marks, id: \.self) { i in
                        Button {
                            withAnimation(.interactiveSpring(response: 0.52, dampingFraction: 0.82, blendDuration: 0.18)) { draft.mark = i }
                        } label: {
                            Face(bot: Bot(name: "", mark: i, tint: draft.tint), size: 32)
                                .frame(width: 50, height: 50)
                                .background(Color.clear, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(Color.black.opacity(draft.mark == i ? 0.22 : 0), lineWidth: 1.5))
                                .scaleEffect(draft.mark == i ? 1.04 : 1)
                                .animation(.interactiveSpring(response: 0.45, dampingFraction: 0.78), value: draft.mark)
                        }.buttonStyle(.plain).accessibilityLabel("头像样式 \(i + 1)")
                    }
                }.frame(maxWidth: 310)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 3) {
                    ForEach(palette.indices, id: \.self) { i in
                        Button {
                            withAnimation(.easeInOut(duration: 0.22)) { draft.tint = i }
                        } label: {
                            Circle().fill(palette[i]).frame(width: 23, height: 23).padding(8)
                                .overlay(Circle().stroke(Color.black.opacity(i == draft.tint ? 0.3 : 0), lineWidth: 2).padding(3))
                                .scaleEffect(i == draft.tint ? 1.06 : 1)
                                .animation(.easeInOut(duration: 0.2), value: draft.tint)
                        }.buttonStyle(.plain).accessibilityLabel("颜色 \(i + 1)")
                    }
                }.frame(maxWidth: 410)
                Text("仅用于界面预览，退出应用后不保留。")
                    .font(.footnote)
                    .foregroundStyle(Color(red: 0.63, green: 0.63, blue: 0.65))
                    .padding(.top, -2)
                Button { var b = draft; b.name = clean; add(b) } label: {
                    Text("创建")
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(.white.opacity(clean.isEmpty ? 0.72 : 1))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(clean.isEmpty ? disabledControlColor : .black, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(clean.isEmpty)
                .padding(.top, -1)
            }
            .padding(.horizontal, 27)
            .padding(.top, 5)
            .padding(.bottom, 18)
        }
        .scrollIndicators(.hidden)
    }

}
