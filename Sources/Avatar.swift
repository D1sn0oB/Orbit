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

private let avatarSampleCount = 96
private let avatarTau = CGFloat.pi * 2

struct AvatarVector: VectorArithmetic {
    var values: [Double]
    static var zero = AvatarVector(values: Array(repeating: 0, count: avatarSampleCount))
    var magnitudeSquared: Double { values.reduce(0) { $0 + $1 * $1 } }
    mutating func scale(by rhs: Double) { values = values.map { $0 * rhs } }
    static func + (lhs: AvatarVector, rhs: AvatarVector) -> AvatarVector {
        AvatarVector(values: zip(lhs.values, rhs.values).map { $0.0 + $0.1 })
    }
    static func - (lhs: AvatarVector, rhs: AvatarVector) -> AvatarVector {
        AvatarVector(values: zip(lhs.values, rhs.values).map { $0.0 - $0.1 })
    }
}

private func smoothRadial(_ angle: CGFloat, base: CGFloat, amplitude: CGFloat, lobes: CGFloat, phase: CGFloat = 0) -> CGFloat {
    base + amplitude * cos(lobes * angle + phase)
}

private func polygonRadius(sides: Int, angle: CGFloat, rotation: CGFloat = 0, cornerSoftness: CGFloat = 0) -> CGFloat {
    let step = avatarTau / CGFloat(sides)
    var local = (angle - rotation).truncatingRemainder(dividingBy: step)
    if local < 0 { local += step }
    let centered = local - step / 2
    let sharp = cos(step / 2) / max(cos(centered), 0.001)
    return 1 + (sharp - 1) * (1 - cornerSoftness)
}

private func heartRadius(_ angle: CGFloat) -> CGFloat {
    let upperIndent = pow(max(0, -sin(angle)), 7)
    let lobes = pow(abs(cos(angle)), 0.72)
    return 0.78 + 0.14 * sin(angle) + 0.22 * lobes - 0.22 * upperIndent
}

private func avatarRadius(style: Int, angle: CGFloat) -> CGFloat {
    switch style {
    case 0: return 0.99 + 0.012 * cos(3 * angle + 0.2)
    case 1: return 0.83 + 0.12 * cos(3 * angle + .pi / 2) + 0.035 * cos(5 * angle)
    case 2: return polygonRadius(sides: 4, angle: angle, rotation: .pi / 4, cornerSoftness: 0.32)
    case 3: return smoothRadial(angle, base: 0.84, amplitude: 0.14, lobes: 4, phase: .pi / 2)
    case 4: return 0.88 + 0.10 * cos(5 * angle + 0.18) + 0.025 * cos(3 * angle)
    case 5: return heartRadius(angle)
    case 6: return 0.84 + 0.14 * cos(8 * angle + .pi / 2)
    case 7: return 0.84 + 0.18 * (0.5 - 0.5 * sin(angle))
    case 8:
        let c = cos(angle), s = sin(angle)
        return 1 / sqrt((c * c) / (1.14 * 1.14) + (s * s) / (0.72 * 0.72))
    case 9: return polygonRadius(sides: 3, angle: angle, rotation: -.pi / 2, cornerSoftness: 0.14)
    case 10: return polygonRadius(sides: 5, angle: angle, rotation: -.pi / 2, cornerSoftness: 0.12)
    case 11: return 0.79 + 0.19 * (0.5 + 0.5 * cos(10 * angle))
    case 12: return polygonRadius(sides: 6, angle: angle, rotation: 0, cornerSoftness: 0.15)
    default: return 0.67 + 0.30 * pow(abs(cos(3 * angle)), 8)
    }
}

private func avatarContour(mark: Int) -> AvatarVector {
    let index = min(max(mark, 0), 13)
    let values = (0..<avatarSampleCount).map { sample -> Double in
        let angle = CGFloat(sample) / CGFloat(avatarSampleCount) * avatarTau - .pi / 2
        return Double(avatarRadius(style: index, angle: angle))
    }
    return AvatarVector(values: values)
}

struct AvatarShape: Shape {
    var contour: AvatarVector
    var animatableData: AvatarVector {
        get { contour }
        set { contour = newValue }
    }
    init(mark: Int) { contour = avatarContour(mark: mark) }
    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) * 0.425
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

private struct SnowflakeLines: View {
    var size: CGFloat
    var body: some View {
        Canvas { context, canvasSize in
            let center = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
            let reach = size * 0.24
            var path = Path()
            for arm in 0..<3 {
                let angle = CGFloat(arm) * .pi / 3
                let dx = cos(angle) * reach
                let dy = sin(angle) * reach
                path.move(to: CGPoint(x: center.x - dx, y: center.y - dy))
                path.addLine(to: CGPoint(x: center.x + dx, y: center.y + dy))
                for direction in [-1.0, 1.0] {
                    let end = CGPoint(x: center.x + CGFloat(direction) * dx * 0.72, y: center.y + CGFloat(direction) * dy * 0.72)
                    for side in [-1.0, 1.0] {
                        let branchAngle = angle + CGFloat(direction * side) * .pi / 3
                        path.move(to: end)
                        path.addLine(to: CGPoint(x: end.x - cos(branchAngle) * size * 0.11, y: end.y - sin(branchAngle) * size * 0.11))
                    }
                }
            }
            context.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: max(0.8, size * 0.045), lineCap: .round, lineJoin: .round))
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
    }
}

struct Face: View {
    let bot: Bot
    var size: CGFloat = 26
    var body: some View {
        ZStack {
            AvatarShape(mark: bot.mark)
                .fill(bot.color)
                .animation(.interactiveSpring(response: 0.52, dampingFraction: 0.86, blendDuration: 0.14), value: bot.mark)
                .animation(.easeInOut(duration: 0.22), value: bot.tint)
            SnowflakeLines(size: size)
                .opacity(bot.mark == 13 ? 1 : 0)
                .animation(.easeInOut(duration: 0.28), value: bot.mark)
            HStack(spacing: size * 0.08) {
                Capsule().frame(width: size * 0.085, height: size * 0.22)
                Capsule().frame(width: size * 0.085, height: size * 0.22)
            }
            .foregroundStyle(.white)
            .rotationEffect(.degrees(-18))
            .opacity(bot.mark == 13 ? 0 : 1)
            .animation(.easeInOut(duration: 0.28), value: bot.mark)
            .allowsHitTesting(false)
        }
        .frame(width: size, height: size)
        .clipped()
    }
}
