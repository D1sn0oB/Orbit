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
    let preview: Bool
    let end: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var dim = false
    var body: some View {
        HStack(spacing: 9) {
            ActivityPortrait(bot:bot, size:27, active:true)
            Text(preview ? "运行动画预览" : bot.progressText)
                .font(.body).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(Color.primary.opacity(dim && !reduced ? 0.4 : 0.95))
                .animation(reduced ? nil : .easeInOut(duration: 1.15).repeatForever(autoreverses:true),value:dim)
                .onAppear { dim = true }
            Spacer(minLength: 0)
            if preview {
                Button(action: end) {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 16, weight: .regular))
                        .foregroundStyle(.secondary).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("结束动画预览")
                .contentShape(Rectangle()).zIndex(2)
            }
        }.padding(.leading,4).frame(maxWidth:.infinity,minHeight:44,alignment:.leading)
    }
}
