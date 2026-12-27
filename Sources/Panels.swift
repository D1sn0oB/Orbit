import SwiftUI

struct PanelView: View {
    let kind: Panel
    let bot: Bot
    let bots: [Bot]
    let go: (Bot)->Void
    let add: (Bot)->Void
    let changeModel: (ModelConfiguration) -> Void
    let configureModel: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var draft = Bot(name:"",mark:0,tint:0)
    @State private var motion = 0
    @State private var query = ""
    @State private var snowLayout = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    init(kind: Panel, bot: Bot, bots: [Bot], initialMark: Int, initialTint: Int, go: @escaping (Bot)->Void, add: @escaping (Bot)->Void, changeModel: @escaping (ModelConfiguration) -> Void, configureModel: @escaping () -> Void) {
        self.changeModel = changeModel; self.configureModel = configureModel
        self.kind = kind; self.bot = bot; self.bots = bots; self.go = go; self.add = add
        if ProcessInfo.processInfo.arguments.contains("--snapshot-snowflake") {
            _draft = State(initialValue: Bot(name: "", mark: 13, tint: 7))
            _snowLayout = State(initialValue: true)
        } else if kind == .add {
            _draft = State(initialValue: Bot(name: "", mark: initialMark, tint: initialTint))
        }
    }
    @FocusState private var focus: Bool
    var clean: String { draft.name.trimmingCharacters(in:.whitespacesAndNewlines) }
    var body: some View {
        Group {
          if kind == .add { editor } else {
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
                  ScrollView {
                    VStack(spacing: 20) {
                        ZStack(alignment: .bottomTrailing) {
                            ActivityPortrait(bot: bot, size: 96, active: bot.isRunning)
                            if bot.pinned { PinBadge(size: 24).offset(x: 2, y: 2) }
                        }.padding(.bottom, 4)
                        Text(bot.name).font(.title.bold())
                        BotModelControls(bot: bot, change: changeModel, configure: configureModel)
                        if bot.pinned {
                            Label("已置顶", systemImage: "pin.fill").font(.footnote.weight(.medium))
                                .foregroundStyle(Color(red: 0.88, green: 0.48, blue: 0.08))
                        }
                        Text("ID · \(bot.id.uuidString.prefix(8))").font(.caption.monospaced()).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity).padding(24)
                  }
                }
            }.navigationTitle(kind == .add ? "创建新 Bot" : kind == .info ? "查看资料" : "搜索")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement:.cancellationAction) { Button("关闭",systemImage:"xmark") { dismiss() } } }
           }
          }
        }.presentationBackground(Color(red: 247/255, green: 247/255, blue: 247/255)).presentationCornerRadius(30).presentationDragIndicator(.hidden).presentationSizing(.form)
    }
    func jump(_ b: Bot) -> some View {
        Button { go(b) } label: { HStack(spacing:14) { Face(bot:b); Text(b.name); Spacer(); Image(systemName:"chevron.right").font(.caption).foregroundStyle(.secondary) }.contentShape(Rectangle()) }.buttonStyle(.plain)
    }
    private func avatarRow(_ range: Range<Int>) -> some View {
        HStack(spacing: 8) {
            ForEach(range, id: \.self) { i in
                Button {
                    choose(i)
                } label: {
                    Face(bot: Bot(name: "", mark: i, tint: snowLayout ? 7 : draft.tint), size: 41)
                        .overlay {
                            if i == 13 {
                                SnowflakeSelection().fill(Color(red: 0.75, green: 0.75, blue: 0.755), style: FillStyle(eoFill: true))
                                    .opacity(draft.mark == i ? 1 : 0)
                            } else {
                                AvatarShape(mark: i).stroke(Color.secondary.opacity(draft.mark == i ? 0.48 : 0), lineWidth: 1.75)
                                    .scaleEffect(1.21)
                            }
                        }
                        .frame(width: 50, height: 50).contentShape(Rectangle())
                }.buttonStyle(AvatarPressStyle()).accessibilityLabel("头像样式 \(i+1)")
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
    private func choose(_ mark: Int) {
        let crossing = (draft.mark == 13) != (mark == 13)
        if crossing {
            var tx = Transaction(animation: nil); tx.disablesAnimations = true
            withTransaction(tx) {
                if draft.mark != 13 { lastOrdinary = draft.mark }
                draft.mark = mark
            }
            withAnimation(reduced ? nil : .spring(response: 0.35, dampingFraction: 0.88)) { snowLayout = mark == 13 }
        } else {
            draft.mark = mark
        }
        if mark != 13 { motion += 1 }
    }

    private var nameField: some View {
        TextField("", text: $draft.name, prompt: Text("为 Bot 取个名字").foregroundStyle(Color(red: 0.77, green: 0.77, blue: 0.78)))
            .font(.system(size: 22, weight: .semibold))
            .multilineTextAlignment(.center).foregroundStyle(.primary)
            .padding(.horizontal, 18).frame(height: 57)
            .background(.white, in: RoundedRectangle(cornerRadius: 19, style: .continuous))
            .glassEffect(.regular.tint(.white), in: RoundedRectangle(cornerRadius: 19, style: .continuous))
    }

    @State private var lastOrdinary = 0
    private var preview: some View {
        var ordinary = draft
        if draft.mark == 13 { ordinary.mark = lastOrdinary }
        return ZStack {
            PortraitPreview(bot: ordinary, trigger: motion)
                .opacity(draft.mark == 13 ? 0 : 1)
            Face(bot: Bot(name: "", mark: 13, tint: 7), size: 78, front: true)
                .opacity(draft.mark == 13 ? 1 : 0)
        }.frame(width: 92, height: 92).allowsHitTesting(false)
    }

    private func creatorCanvas(height: CGFloat) -> some View {
        // P2 canvas is 580 × 660 pt. Header and footer remain anchored.
        let k = height / 660
        let y: CGFloat = snowLayout ? 0 : -40 * k
        return ZStack(alignment: .top) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 21, weight: .regular))
                        .frame(width: 44, height: 44).glassEffect(.regular.interactive(), in: Circle())
                }.buttonStyle(.plain).accessibilityLabel("关闭")
                Spacer()
            }.padding(.horizontal, 10).offset(y: 10)
            Text("创建新 Bot").font(.system(size: 17, weight: .semibold)).offset(y: 23)
            preview.offset(y: 113 * k + y)
            nameField.padding(.horizontal, 18).offset(y: 258 * k + y)
            VStack(spacing: 8) {
                avatarRow(0..<5); avatarRow(5..<10); avatarRow(10..<14)
            }.offset(y: 347 * k + y)
            VStack(spacing: 1) { swatches(0..<6); swatches(6..<11) }
                    .padding(.horizontal, 25).offset(y: 503 * k - 34 * k)
                    .opacity(snowLayout ? 0 : 1)
                    .allowsHitTesting(!snowLayout)
                    .accessibilityHidden(snowLayout)
            Button { var b = draft; b.name = clean; add(b) } label: {
                Text("创建").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white.opacity(clean.isEmpty ? 0.75 : 1))
                    .frame(maxWidth: .infinity).frame(height: 48)
                    .background(clean.isEmpty ? disabledControlColor : .black, in: Capsule())
            }.buttonStyle(SolidButtonStyle()).disabled(clean.isEmpty)
             .padding(.horizontal, 18).offset(y: height - 66)
        }.frame(height: height, alignment: .top).frame(maxWidth: .infinity)
    }

    var editor: some View {
        GeometryReader { geometry in
            ScrollView {
                creatorCanvas(height: max(geometry.size.height, 620))
            }.scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize)
        }
        .background(Color(red: 247.0/255, green: 247.0/255, blue: 247.0/255))
    }
}

private struct AvatarPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduced
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.93 : 1)
            .animation(reduced ? nil : .spring(response: 0.25, dampingFraction: 0.72), value: configuration.isPressed)
    }
}
