import SwiftUI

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
    var groupName: String? = nil
    var hidden = false
    var unread = false
    var color: Color { palette[min(max(tint, 0), palette.count - 1)] }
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
    var contour: AvatarVector
    var animatableData: AvatarVector {
        get { contour }
        set { contour = newValue }
    }
    init(mark: Int) {
        contour = AvatarVector(values: PortraitSamples.curves[mark])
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
        return path
    }
}


// One shared angled pose for the picker, animated hero and chats.
private struct FlakeMask: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        for gap in PortraitSamples.gaps[0] {
            for i in stride(from: 0, to: gap.count - 1, by: 2) {
                let v = CGPoint(x: rect.midX + CGFloat(gap[i]) * rect.width / 2,
                                y: rect.midY + CGFloat(gap[i+1]) * rect.height / 2)
                if i == 0 { p.move(to: v) } else { p.addLine(to: v) }
            }
            p.closeSubpath()
        }
        return p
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
    var smile: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    private var eyeData: [Double] { PortraitSamples.eyes[bot.mark] }
    private func eye(_ index: Int) -> some View {
        let e = eyeData
        let width = CGFloat(e[index+2]) * size / 2
        let height = CGFloat(e[index+3]) * size / 2
        return Eyelid(smile: smile)
            .stroke(Color.white, style: StrokeStyle(lineWidth: width, lineCap: .round))
            .frame(width: width, height: height)
            .rotationEffect(.degrees(e[index+4]))
            .offset(x: CGFloat(e[index]) * size / 2, y: CGFloat(e[index+1]) * size / 2)
    }
    var body: some View {
        ZStack {
            AvatarShape(mark: bot.mark)
                .fill(bot.color)
                .overlay {
                    if scheme == .dark && bot.tint == 0 {
                        AvatarShape(mark: bot.mark).stroke(.white.opacity(0.45),lineWidth: 1)
                    }
                }
            FlakeMask().fill(Color.black)
                .opacity(bot.mark == 13 ? 1 : 0).blendMode(.destinationOut)
            eye(0)
            eye(5)
        }
        .frame(width: size, height: size)
        .compositingGroup()
        .animation(reduceMotion ? nil : .spring(response: 0.31, dampingFraction: 0.86), value: bot.mark)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.21), value: bot.tint)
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
    var body: some View {
        Face(bot: bot, size: 78, smile: smile)
            .scaleEffect(x: 1 / stretch, y: stretch)
            .rotationEffect(.degrees(tilt)).offset(y: lift)
            .task(id: trigger) {
                guard !reduceMotion else { return }
                do {
                    pose(0, 0, 0, 1, duration: 0.18)
                    try await Task.sleep(for: .milliseconds(880))
                    pose(1, 0, 3, 0.92, duration: 0.18)
                    try await Task.sleep(for: .milliseconds(185))
                    pose(1, -10, -9, 1.045, duration: 0.24)
                    try await Task.sleep(for: .milliseconds(240))
                    pose(1, -9, 3, 0.955, duration: 0.19)
                    try await Task.sleep(for: .milliseconds(195))
                    pose(1, 9, -8, 1.035, duration: 0.23)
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
