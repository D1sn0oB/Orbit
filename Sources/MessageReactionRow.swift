import SwiftUI
import UIKit

struct MessageReactionRow<Bubble: View>: View {
    let message: ModelMessage
    let botName: String
    let apply: (String) -> Void
    @ViewBuilder let label: () -> Bubble
    @State private var showing = false

    var body: some View {
        let mine = message.role == "user"
        VStack(alignment: mine ? .trailing : .leading, spacing: 3) {
            label()
                .onLongPressGesture { showing = true }
                .accessibilityAction(named: Text("添加表情")) { showing = true }
            if message.userReaction != nil || message.botReaction != nil {
                HStack(spacing: 4) {
                    ForEach(badges, id: \.emoji) { badge in
                        Button { showing = true } label: {
                            HStack(spacing: 4) {
                                Text(badge.emoji)
                                if badge.count > 1 { Text(badge.count.formatted()).font(.caption2) }
                            }
                            .font(.subheadline)
                            .padding(.horizontal, 9).padding(.vertical, 3)
                            .background(badge.mine ? Color.accentColor.opacity(0.14) : Color.secondary.opacity(0.12), in: Capsule())
                        }.buttonStyle(.plain)
                         .accessibilityLabel("\(badge.emoji)，\(badge.mine ? "你" : "")\(badge.mine && badge.bot ? "和" : "")\(badge.bot ? botName : "")的表情")
                    }
                }.padding(mine ? .trailing : .leading, 8)
            }
        }
        .popover(isPresented: $showing, attachmentAnchor: .rect(.bounds), arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(43), spacing: 3), count: 6), spacing: 3) {
                    ForEach(OrbitReactionHeader.palette, id: \.self) { emoji in
                        Button {
                            showing = false
                            apply(emoji)
                        } label: {
                            Text(emoji).font(.title2).frame(width: 43, height: 43)
                                .background(message.userReaction == emoji ? Color.accentColor.opacity(0.16) : Color.clear, in: RoundedRectangle(cornerRadius: 12))
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        .accessibilityAddTraits(message.userReaction == emoji ? .isSelected : [])
                    }
                }
                Divider()
                Button("复制消息", systemImage: "doc.on.doc") {
                    UIPasteboard.general.string = message.content
                    showing = false
                }.buttonStyle(.plain).padding(.vertical, 7)
                if let emoji = message.userReaction {
                    Button("移除我的表情", systemImage: "minus.circle") { showing = false; apply(emoji) }
                        .buttonStyle(.plain).padding(.bottom, 6)
                }
            }.padding(12).frame(width: 300)
             .presentationCompactAdaptation(.popover)
        }
    }

    private struct Badge {
        let emoji: String
        let mine: Bool
        let bot: Bool
        var count: Int { (mine ? 1 : 0) + (bot ? 1 : 0) }
    }
    private var badges: [Badge] {
        var result: [Badge] = []
        if let mine = message.userReaction { result.append(Badge(emoji: mine, mine: true, bot: mine == message.botReaction)) }
        if let bot = message.botReaction, bot != message.userReaction { result.append(Badge(emoji: bot, mine: false, bot: true)) }
        return result
    }
}
