import SwiftUI

struct PanelView: View {
    let kind: Panel
    let bot: Bot
    let bots: [Bot]
    let go: (Bot)->Void
    let add: (Bot)->Void
    @Environment(\.dismiss) private var dismiss
    @State private var draft = Bot(name:"",mark:0,tint:0)
    @State private var showMotion = false
    @State private var motion = 0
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
                    VStack(spacing: 20) {
                        ZStack(alignment: .bottomTrailing) {
                            ActivityPortrait(bot: bot, size: 96, active: showMotion)
                            if bot.pinned { PinBadge(size: 27).offset(x: 3, y: 3) }
                        }.padding(.bottom, 4)
                        Text(bot.name).font(.title.bold())
                        Text("演示成员 · 本机临时会话").foregroundStyle(.secondary)
                        Button(showMotion ? "停止预览" : "预览运行动画") { showMotion.toggle() }
                            .buttonStyle(.glass)
                        if bot.pinned {
                            Label("已置顶", systemImage: "pin.fill").font(.footnote.weight(.medium))
                                .foregroundStyle(Color(red: 0.88, green: 0.48, blue: 0.08))
                        }
                        Text("仅预览头像动作，不调用模型。").font(.caption).foregroundStyle(.secondary)
                        Text("ID · \(bot.id.uuidString.prefix(8))").font(.caption.monospaced())
                    }
                }
            }.navigationTitle(kind == .add ? "创建新 Bot" : kind == .info ? "查看资料" : "搜索")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement:.cancellationAction) { Button("关闭",systemImage:"xmark") { dismiss() } } }
        }.presentationBackground(Color(uiColor: .systemGroupedBackground)).presentationCornerRadius(30).presentationDragIndicator(.hidden).presentationSizing(.form)
    }
    func jump(_ b: Bot) -> some View {
        Button { go(b) } label: { HStack(spacing:14) { Face(bot:b); Text(b.name); Spacer(); Image(systemName:"chevron.right").font(.caption).foregroundStyle(.secondary) }.contentShape(Rectangle()) }.buttonStyle(.plain)
    }
    private func avatarRow(_ range: Range<Int>) -> some View {
        HStack(spacing: 8) {
            ForEach(range, id: \.self) { i in
                Button {
                    let crossingSnowflake = (draft.mark == 13) != (i == 13)
                    if crossingSnowflake {
                        var transaction = Transaction(animation: nil)
                        transaction.disablesAnimations = true
                        withTransaction(transaction) { draft.mark = i }
                    } else {
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) { draft.mark = i }
                    }
                    if !crossingSnowflake { motion += 1 }
                } label: {
                    Face(bot: Bot(name: "", mark: i, tint: draft.tint), size: 41)
                        .overlay {
                            AvatarShape(mark: i).stroke(Color.secondary.opacity(draft.mark == i ? 0.48 : 0), lineWidth: 1.75)
                                .scaleEffect(1.21)
                        }
                        .frame(width: 50, height: 50).contentShape(Rectangle())
                }.buttonStyle(SolidButtonStyle()).accessibilityLabel("头像样式 \(i+1)")
                    .accessibilityAddTraits(i == draft.mark ? .isSelected : [])
            }
        }
    }
    private func swatches(_ range: Range<Int>) -> some View {
        HStack(spacing: 0) {
            ForEach(range, id: \.self) { i in
                Button {
                    draft.tint = i
                    motion += 1
                } label: {
                    Circle().fill(palette[i]).frame(width: 26, height: 26)
                        .overlay(Circle().stroke(Color.secondary.opacity(i == draft.tint ? 0.48 : 0), lineWidth: 2).padding(-4))
                        .frame(minWidth: 44, maxWidth: 85, minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(SolidButtonStyle()).accessibilityLabel("颜色 \(i+1)")
                    .accessibilityAddTraits(i == draft.tint ? .isSelected : [])
            }
        }.frame(maxWidth: range.count == 5 ? 425 : 510)
    }
    var editor: some View {
        ScrollView {
            VStack(spacing: 18) {
                PortraitPreview(bot: draft, trigger: motion)
                    .padding(.top, 6)
                if draft.mark == 13 { Color.clear.frame(height: 48).accessibilityHidden(true) }
                TextField("", text: $draft.name, prompt: Text("为 Bot 取个名字")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Color(red: 0.76, green: 0.76, blue: 0.77)))
                    .multilineTextAlignment(.center)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 16)
                    .background(Color.white.opacity(0.96), in: RoundedRectangle(cornerRadius: 19, style: .continuous))
                    .glassEffect(.regular.tint(.white).interactive(), in: RoundedRectangle(cornerRadius: 19, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 19, style: .continuous).stroke(Color.black.opacity(0.035), lineWidth: 1))
                VStack(spacing: 8) {
                    avatarRow(0..<5)
                    avatarRow(5..<10)
                    avatarRow(10..<14)
                }.padding(.vertical, 7)
                if draft.mark != 13 {
                    VStack(spacing: 1) {
                        swatches(0..<6)
                        swatches(6..<11)
                    }.padding(.bottom, 13)
                } else {
                    AvatarShape(mark: 13).fill(draft.color, style: FillStyle(eoFill: true))
                        .frame(width: 42, height: 42).frame(height: 58).padding(.bottom, 13).accessibilityLabel("雪花图案")
                }
                Button { var b = draft; b.name = clean; add(b) } label: {
                    Text("创建")
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(.white.opacity(clean.isEmpty ? 0.72 : 1))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(clean.isEmpty ? disabledControlColor : .black, in: Capsule())
                }
                .buttonStyle(SolidButtonStyle())
                .disabled(clean.isEmpty)
                .padding(.top, -1)
            }
            .padding(.horizontal, 18)
            .padding(.top, 5)
            .padding(.bottom, 18)
        }
        .scrollIndicators(.hidden)
    }

}
