import SwiftUI

@main struct OrbitApp: App {
    var body: some Scene { WindowGroup { Home() } }
}

// Explicit RGB values keep the disabled button and Bot themes stable across appearances.
let palette: [Color] = [
    Color(red: 0.000, green: 0.000, blue: 0.000),
    Color(red: 0.576, green: 0.392, blue: 0.224),
    Color(red: 1.000, green: 0.149, blue: 0.235),
    Color(red: 1.000, green: 0.404, blue: 0.000),
    Color(red: 1.000, green: 0.596, blue: 0.000),
    Color(red: 0.000, green: 0.788, blue: 0.447),
    Color(red: 0.000, green: 0.737, blue: 0.651),
    Color(red: 0.063, green: 0.518, blue: 0.996),
    Color(red: 0.569, green: 0.349, blue: 0.996),
    Color(red: 1.000, green: 0.188, blue: 0.608),
    Color(red: 0.467, green: 0.467, blue: 0.467)
]
let disabledControlColor = Color(red: 0.467, green: 0.467, blue: 0.467)
let marks = Array(0..<14)

struct Bot: Identifiable {
    let id = UUID()
    var name: String
    var mark: Int
    var tint: Int
    var pinned = false
    var showsDemoConversation = true
    var color: Color { palette[min(max(tint, 0), palette.count - 1)] }
}

private let avatarSampleCount = 64

private func radialAvatar(_ style: Int, rotation: CGFloat = 0) -> [CGPoint] {
    (0..<avatarSampleCount).map { index in
        let angle = CGFloat(index) / CGFloat(avatarSampleCount) * .pi * 2 + rotation
        let c = cos(angle)
        let s = sin(angle)
        let radius: CGFloat
        switch style {
        case 0:
            radius = 1.0
        case 1:
            radius = 0.94 + 0.08 * sin(angle * 3.0 + 0.3) + 0.035 * sin(angle * 6.0)
        case 2:
            let power: CGFloat = 4.2
            radius = 1.0 / pow(pow(abs(c), power) + pow(abs(s), power), 1.0 / power)
        case 3:
            radius = 0.86 + 0.17 * abs(sin(angle * 2.0))
        case 4:
            radius = 0.91 + 0.13 * sin(angle * 5.0)
        case 5:
            radius = 0.95 + 0.10 * sin(angle * 2.0 + 0.4)
        case 6:
            radius = 0.91 + 0.13 * sin(angle * 8.0)
        case 7:
            let taper = 0.12 * (-s)
            radius = 0.91 + taper + 0.07 * cos(angle)
        case 8:
            radius = 0.82 + 0.08 * cos(angle * 2.0)
        case 9:
            radius = polygonRadius(sides: 3, angle: angle, rotation: -.pi / 2)
        case 10:
            radius = polygonRadius(sides: 5, angle: angle, rotation: -.pi / 2)
        case 11:
            radius = 0.72 + 0.32 * (0.5 + 0.5 * cos(angle * 5.0))
        case 12:
            radius = polygonRadius(sides: 6, angle: angle, rotation: 0)
        default:
            let arm = abs(cos(angle * 6.0))
            radius = 0.76 + 0.28 * pow(arm, 7)
        }
        return CGPoint(x: radius * c, y: radius * s)
    }
}

private func polygonRadius(sides: Int, angle: CGFloat, rotation: CGFloat) -> CGFloat {
    let step = (.pi * 2) / CGFloat(sides)
    let local = (angle - rotation).truncatingRemainder(dividingBy: step)
    let centered = local - step / 2
    return cos(step / 2) / max(cos(centered), 0.001)
}

private func heartAvatar() -> [CGPoint] {
    (0..<avatarSampleCount).map { index in
        let t = CGFloat(index) / CGFloat(avatarSampleCount) * .pi * 2
        let x = 16 * pow(sin(t), 3)
        let y = -(13 * cos(t) - 5 * cos(2 * t) - 2 * cos(3 * t) - cos(4 * t))
        return CGPoint(x: x / 17.5, y: y / 17.5)
    }
}

private func avatarPoints(style: Double) -> [CGPoint] {
    let clamped = min(max(style, 0), 13)
    let low = Int(floor(clamped))
    let high = min(low + 1, 13)
    let fraction = CGFloat(clamped - Double(low))
    let lowPoints = low == 5 ? heartAvatar() : radialAvatar(low, rotation: low == 2 ? .pi / 4 : 0)
    let highPoints = high == 5 ? heartAvatar() : radialAvatar(high, rotation: high == 2 ? .pi / 4 : 0)
    return zip(lowPoints, highPoints).map { a, b in
        CGPoint(x: a.x + (b.x - a.x) * fraction, y: a.y + (b.y - a.y) * fraction)
    }
}

struct AvatarShape: Shape {
    var style: Double
    var animatableData: Double {
        get { style }
        set { style = newValue }
    }
    func path(in rect: CGRect) -> Path {
        let points = avatarPoints(style: style)
        let minX = points.map(\.x).min() ?? -1
        let maxX = points.map(\.x).max() ?? 1
        let minY = points.map(\.y).min() ?? -1
        let maxY = points.map(\.y).max() ?? 1
        let scale = min(rect.width / max(maxX - minX, 0.01), rect.height / max(maxY - minY, 0.01)) * 0.88
        let center = CGPoint(x: rect.midX, y: rect.midY)
        func point(_ p: CGPoint) -> CGPoint {
            CGPoint(x: center.x + p.x * scale, y: center.y + p.y * scale)
        }
        var path = Path()
        if let first = points.first { path.move(to: point(first)) }
        for p in points.dropFirst() { path.addLine(to: point(p)) }
        path.closeSubpath()
        return path
    }
}

struct Face: View {
    let bot: Bot
    var size: CGFloat = 26
    var body: some View {
        ZStack {
            AvatarShape(style: Double(bot.mark)).fill(bot.color)
            if bot.mark != 13 {
                HStack(spacing: size * 0.08) {
                    Capsule().frame(width: size * 0.085, height: size * 0.22)
                    Capsule().frame(width: size * 0.085, height: size * 0.22)
                }
                .foregroundStyle(.white)
                .rotationEffect(.degrees(-18))
            }
        }
        .frame(width: size, height: size)
        .animation(.spring(response: 0.44, dampingFraction: 0.76), value: bot.mark)
        .animation(.easeInOut(duration: 0.22), value: bot.tint)
    }
}

enum Panel: String, Identifiable {
    case search, add, thread, info, find
    var id: String { rawValue }
}

struct Home: View {
    @State private var bots = [Bot(name: "云朵", mark: 0, tint: 0, pinned: true), Bot(name: "小禾", mark: 2, tint: 8), Bot(name: "小禾", mark: 7, tint: 0)]
    @State private var selected: UUID?
    @State private var panel: Panel?
    @State private var pinnedOnly = false
    @State private var rename = false
    @State private var newName = ""
    @State private var recent: [UUID] = []
    var current: Bot { bots.first { $0.id == selected } ?? bots[1] }
    var peers: [Bot] { bots.prefix(3).filter { $0.id != current.id } }
    func go(_ b: Bot) { selected = b.id; panel = nil }
    func row(_ b: Bot) -> some View {
        NavigationLink(value: b.id) {
                HStack(spacing: 14) {
                Face(bot: b).overlay(alignment: .bottomTrailing) {
                    if b.pinned {
                        ZStack {
                            Circle().fill(Color(red: 1, green: 0.596, blue: 0)).frame(width: 15, height: 15)
                            Image(systemName: "star.fill").font(.system(size: 7, weight: .bold)).foregroundStyle(.white)
                        }
                        .offset(x: 3, y: 3)
                    }
                }
                Text(b.name)
            }.padding(.vertical, 6)
        }.contextMenu {
            Button(b.pinned ? "取消置顶" : "置顶") { if let i = bots.firstIndex(where: { $0.id == b.id }) { bots[i].pinned.toggle() } }
        }
    }
    var body: some View {
        NavigationSplitView {
            List(selection: $selected) {
                Section("已置顶") { ForEach(bots.filter { $0.pinned }) { row($0) } }
                if !pinnedOnly {
                    if bots.contains(where: { $0.pinned }) && bots.contains(where: { !$0.pinned }) {
                        Rectangle()
                            .fill(Color.primary.opacity(0.14))
                            .frame(height: 0.5)
                            .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
                            .listRowBackground(Color.clear)
                            .allowsHitTesting(false)
                    }
                    Section { ForEach(bots.filter { !$0.pinned }) { row($0) } }
                }
            }.navigationSplitViewColumnWidth(min: 225, ideal: 285, max: 390)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("搜索", systemImage: "magnifyingglass") { panel = .search } }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("筛选", systemImage: pinnedOnly ? "star.fill" : "line.3.horizontal.decrease") { pinnedOnly.toggle() }
                    Button("添加", systemImage: "plus") { panel = .add }
                }
            }.safeAreaInset(edge: .bottom) { Label("本地演示 · 0.1", systemImage: "person.crop.circle").foregroundStyle(.secondary).padding() }
        } detail: {
            ZStack {
                ForEach(bots) { b in
                    Chat(bot: b, peers: Array(bots.prefix(3).filter { $0.id != b.id }.prefix(2)), panel: $panel)
                        .opacity(b.id == current.id ? 1 : 0).allowsHitTesting(b.id == current.id).accessibilityHidden(b.id != current.id)
                }
            }.navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Button { panel = .info } label: {
                        HStack { Face(bot: current, size: 21); Text(current.name).lineLimit(1) }.padding(.horizontal, 12).padding(.vertical, 8)
                            .glassEffect(.regular.interactive(), in: Capsule())
                    }.buttonStyle(.plain)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("更多", systemImage: "ellipsis") {
                        Button("查看资料", systemImage: "person.crop.circle") { panel = .info }
                        Button("重命名", systemImage: "square.and.pencil") { newName = current.name; rename = true }
                        Button("在聊天中查找", systemImage: "magnifyingglass") { NotificationCenter.default.post(name: .init("ChatFind"), object: current.id) }
                    }
                }
            }
        }.onAppear { if selected == nil { selected = bots[1].id } }
        .onChange(of: selected) { _, id in if let id { recent.removeAll { $0 == id }; recent.insert(id, at: 0) } }
        .alert("重命名", isPresented: $rename) {
            TextField("名称", text: $newName)
            Button("取消", role: .cancel) {}
            Button("保存") { if let i = bots.firstIndex(where: { $0.id == selected }), !newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { bots[i].name = newName } }
        }.sheet(item: $panel) { p in
            PanelView(kind: p, bot: current, others: Array(peers.prefix(2)), bots: bots.sorted { (recent.firstIndex(of: $0.id) ?? 999) < (recent.firstIndex(of: $1.id) ?? 999) }, go: go, add: { b in var fresh = b; fresh.showsDemoConversation = false; bots.append(fresh); go(fresh) })
        }
    }
}
