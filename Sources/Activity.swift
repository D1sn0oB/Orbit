import SwiftUI

// Idle and working poses have different geometry. Never animate the mark index.
struct ActivityPortrait: View {
    let bot: Bot
    let size: CGFloat
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        Group {
            if active && !reduced {
                TimelineView(.animation(minimumInterval: 1.0/60.0)) { frame in
                    let phase = frame.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 9.6)
                    WorkingPose(bot: bot, size: size, t: phase)
                }
            } else {
                Face(bot: bot, size: size, front: active)
            }
        }.frame(width: size, height: size)
    }
}

private struct WorkingPose: View {
    let bot: Bot
    let size: CGFloat
    let t: Double
    private func blend(_ a: Double, _ b: Double) -> Double {
        let x = max(0.0, min(1.0, (t-a)/(b-a)))
        return x*x*(3-2*x)
    }
    private var looking: Double { blend(0,0.42)-blend(2.7,3.04)+blend(6.18,6.5)-blend(7.1,7.5) }
    private var angle: Double {
        let roll = (blend(2.6,3.12)-blend(5.1,5.9))*32
        let sway = sin(t*4.2) * (7 + 12*looking)
        return sway + roll * sin((t-2.5)*5.2) - 24*(blend(7.3,7.9)-blend(8.55,9.27))
    }
    var body: some View {
        let breath = CGFloat(sin(t * .pi * 2.5))
        let squash = 1 + 0.037 * breath
        Face(bot:bot, size:size * 1.13, front:true, eyeOpenness:1-0.94*CGFloat(looking))
            .scaleEffect(x: 1/squash, y: squash)
            .rotationEffect(.degrees(angle))
            .offset(y: size * 0.058 * breath)
            .frame(width:size,height:size)
    }
}

struct WorkLine: View {
    let bot: Bot
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var started = Date()
    var body: some View {
        HStack(spacing: 9) {
            ActivityPortrait(bot:bot, size:27, active:true)
            let caption = bot.progressText.isEmpty ? "正在处理" : bot.progressText
            Text(caption)
                .font(.body).lineLimit(1)
                .foregroundStyle(.primary.opacity(0.88))
                .overlay {
                    if !reduced {
                        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                            let phase = max(0, context.date.timeIntervalSince(started)).truncatingRemainder(dividingBy: 2.8) / 2.8
                            let breath = (1 - cos(phase * 2 * .pi)) * 0.5
                            let x = -0.38 + phase * 1.76
                            ZStack {
                                Color(uiColor: .systemBackground).opacity(0.17 * breath)
                                LinearGradient(colors: [.clear, Color(uiColor: .systemBackground).opacity(0.24), .clear],
                                               startPoint: UnitPoint(x: CGFloat(x - 0.25), y: 0.5),
                                               endPoint: UnitPoint(x: CGFloat(x + 0.25), y: 0.5))
                            }
                        }
                        .mask { Text(caption).font(.body).lineLimit(1) }
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                }
                .contentTransition(.opacity)
                .animation(reduced ? nil : .easeInOut(duration: 0.22), value: caption)
            Spacer(minLength: 0)
        }.padding(.leading,4).frame(maxWidth:.infinity,minHeight:44,alignment:.leading)
    }
}
