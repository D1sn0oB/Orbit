import SwiftUI

let palette: [Color] = [
    Color(red: 0.000, green: 0.000, blue: 0.000),
    Color(red: 0.576, green: 0.392, blue: 0.224),
    Color(red: 194.0/255.0, green: 29.0/255.0, blue: 46.0/255.0),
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
    var groupName: String? = nil
    var hidden = false
    var unread = false
    var activeJobs: Set<UUID> = []
    var progressText = ""
    var previewMotion = false
    var animating: Bool { isRunning || previewMotion }
    var isRunning: Bool { !activeJobs.isEmpty }
    var color: Color {
        mark == 13 ? Color(red: 143.0/255.0, green: 168.0/255.0, blue: 200.0/255.0) : palette[min(max(tint, 0), palette.count - 1)]
    }
}

private let avatarSampleCount = PortraitSamples.count
private let avatarTau = CGFloat.pi * 2

struct AvatarVector: VectorArithmetic {
    var values: [Double]
    static let zero = AvatarVector(values: Array(repeating: 0, count: avatarSampleCount))
    var magnitudeSquared: Double { values.reduce(0) { $0 + $1 * $1 } }
    mutating func scale(by rhs: Double) { values = values.map { $0 * rhs } }
    static func + (lhs: AvatarVector, rhs: AvatarVector) -> AvatarVector {
        AvatarVector(values: zip(lhs.values, rhs.values).map { $0.0 + $0.1 })
    }
    static func - (lhs: AvatarVector, rhs: AvatarVector) -> AvatarVector {
        AvatarVector(values: zip(lhs.values, rhs.values).map { $0.0 - $0.1 })
    }
}

struct AvatarShape: Shape {
    var mark: Int
    var front: Bool
    var contour: AvatarVector
    var animatableData: AvatarVector {
        get { contour }
        set { contour = newValue }
    }
    init(mark: Int, front: Bool = false) {
        self.mark = mark
        self.front = front
        contour = AvatarVector(values: mark == 13
            ? (front ? SnowflakeData.frontContour : PortraitSamples.curves[mark])
            : (front ? PortraitSamples.fronts[mark] : PortraitSamples.curves[mark]))
    }
    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) * 0.5
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let points = contour.values.enumerated().map { index, value -> CGPoint in
            let angle = CGFloat(index) / CGFloat(avatarSampleCount) * avatarTau - .pi / 2
            let radius = CGFloat(value) * scale
            return CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
        }
        func midpoint(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
            CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
        }
        guard let first = points.first, let last = points.last else { return Path() }
        var path = Path()
        path.move(to: midpoint(last, first))
        for index in points.indices {
            let current = points[index]
            let next = points[(index + 1) % points.count]
            path.addQuadCurve(to: midpoint(current, next), control: current)
        }
        path.closeSubpath()
        if mark == 13 {
            let loops = front ? SnowflakeData.front : PortraitSamples.gaps[0].map { raw in
                stride(from: 0, to: raw.count, by: 2).map { i in
                    [Double(raw[i]) / 10000.0, Double(raw[i + 1]) / 10000.0]
                }
            }
            let cutouts = front ? Array(loops.dropFirst()) : loops
            for loop in cutouts {
                guard let first = loop.first else { continue }
                path.move(to: CGPoint(x: center.x + CGFloat(first[0]) * min(rect.width, rect.height),
                                      y: center.y + CGFloat(first[1]) * min(rect.width, rect.height)))
                for point in loop.dropFirst() {
                    path.addLine(to: CGPoint(x: center.x + CGFloat(point[0]) * min(rect.width, rect.height),
                                             y: center.y + CGFloat(point[1]) * min(rect.width, rect.height)))
                }
                path.closeSubpath()
            }
        }
        return path
    }
}


private struct Eyelid: Shape {
    var smile: CGFloat
    var animatableData: CGFloat {
        get { smile }
        set { smile = newValue }
    }
    func path(in rect: CGRect) -> Path {
        let s = smile
        let x = rect.midX, y = rect.midY
        let w = rect.width * 0.59 * s
        let h = max(0, (rect.height - rect.width) / 2)
        var path = Path()
        path.move(to: CGPoint(x: x - w, y: y + h - s * h * 0.45))
        path.addCurve(to: CGPoint(x: x + w, y: y - h + 1.55 * h * s),
                      control1: CGPoint(x: x - w, y: y - h * s),
                      control2: CGPoint(x: x + w, y: y - h * (0.5 + 0.5 * s)))
        return path
    }
}

struct Face: View {
    let bot: Bot
    var size: CGFloat = 29
    var front = false
    var smile: CGFloat = 0
    var eyeOpenness: CGFloat = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    private var eyeData: [Double] { front ? PortraitSamples.frontEyes[bot.mark] : PortraitSamples.eyes[bot.mark] }
    private func eye(_ index: Int) -> some View {
        let e = eyeData
        let width = CGFloat(e[index+2]) * size / 2
        let height = width + (CGFloat(e[index+3]) * size / 2 - width) * eyeOpenness
        return Eyelid(smile: smile)
            .stroke(Color.white, style: StrokeStyle(lineWidth: width, lineCap: .round))
            .frame(width: width, height: height)
            .rotationEffect(.degrees(e[index+4]))
            .offset(x: CGFloat(e[index]) * size / 2, y: CGFloat(e[index+1]) * size / 2)
    }
    var body: some View {
        ZStack {
            AvatarShape(mark: bot.mark, front: front)
                .fill(bot.color, style: FillStyle(eoFill: bot.mark == 13))
                .overlay {
                    if scheme == .dark && bot.tint == 0 && bot.mark != 13 {
                        AvatarShape(mark: bot.mark, front: front).stroke(.white.opacity(0.45),lineWidth: 1)
                    }
                }
            if bot.mark != 13 {
                eye(0)
                eye(5)
            }
        }
        .frame(width: size, height: size)
        .compositingGroup()
        .animation(reduceMotion ? nil : .spring(response: 0.31, dampingFraction: 0.86), value: bot.mark)
        .animation(reduceMotion || bot.mark == 13 ? nil : .easeInOut(duration: 0.21), value: bot.tint)
        .accessibilityHidden(true)
    }
}

// A new tap cancels the previous expression, not the silhouette interpolation.
struct PortraitPreview: View {
    let bot: Bot
    let trigger: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var smile: CGFloat = 0
    @State private var tilt: Double = 0
    @State private var lift: CGFloat = 0
    @State private var stretch: CGFloat = 1
    private func pose(_ s: CGFloat, _ angle: Double, _ y: CGFloat, _ k: CGFloat, duration: Double) {
        withAnimation(.easeInOut(duration: duration)) {
            smile = s; tilt = angle; lift = y; stretch = k
        }
    }
    @State private var spread: CGFloat = 1
    @State private var reveal: CGFloat = 0
    @State private var entered = false
    private func bead(_ diameter: CGFloat, _ x: CGFloat, _ y: CGFloat) -> some View {
        Circle().fill(bot.color).frame(width: diameter, height: diameter)
            .offset(x: x * spread, y: y * spread)
    }
    var body: some View {
        ZStack {
            if !reduceMotion && !entered {
                ZStack {
                    bead(31, 0, 4)
                    bead(9, -34, 12)
                    bead(7, 30, -22)
                    bead(5, 39, 10)
                    bead(4, -14, -26)
                }.scaleEffect(0.32 + spread * 0.68).opacity(1 - Double(reveal))
            }
            Face(bot: bot, size: 92, front: true, smile: smile)
                .scaleEffect(x: 1 / stretch, y: stretch)
                .rotationEffect(.degrees(tilt)).offset(y: lift)
                .scaleEffect(reduceMotion ? 1 : 0.14 + 0.86 * reveal)
                .opacity(reduceMotion ? 1 : min(1, Double(reveal) * 3))
        }
        .frame(width: 78, height: 78)
            .task(id: trigger) {
                guard !reduceMotion else { return }
                do {
                    if trigger == 0 && !entered {
                        smile = 1
                        try await Task.sleep(for: .milliseconds(70))
                        withAnimation(.easeInOut(duration: 0.32)) { spread = 0 }
                        try await Task.sleep(for: .milliseconds(305))
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.70)) { reveal = 1 }
                        try await Task.sleep(for: .milliseconds(350))
                        entered = true
                    } else {
                        if !entered {
                            entered = true
                            withAnimation(.easeOut(duration: 0.16)) { reveal = 1 }
                        }
                        pose(0, 0, 0, 1, duration: 0.18)
                        try await Task.sleep(for: .milliseconds(660))
                    }
                    pose(1, 0, 3, 0.92, duration: 0.18)
                    try await Task.sleep(for: .milliseconds(185))
                    pose(1, -14, -9, 1.045, duration: 0.24)
                    try await Task.sleep(for: .milliseconds(240))
                    pose(1, -9, 3, 0.955, duration: 0.19)
                    try await Task.sleep(for: .milliseconds(195))
                    pose(1, 17, -8, 1.035, duration: 0.23)
                    try await Task.sleep(for: .milliseconds(235))
                    pose(0, 5, 1, 0.98, duration: 0.16)
                    try await Task.sleep(for: .milliseconds(165))
                    pose(0, 0, 0, 1, duration: 0.26)
                } catch { return }
            }
    }
}

struct SolidButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}
