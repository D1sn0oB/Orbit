import SwiftUI

private struct ThreadMessage: Identifiable {
    let id = UUID()
    let sender: Bot
    let text: String
}

struct ThreadReader: View {
    let owner: Bot
    let peer: Bot
    @Environment(\.dismiss) private var dismiss

    private var messages: [ThreadMessage] {
        [
            ThreadMessage(sender: owner, text: "我刚加入团队，想先了解你最近负责的工作，以及我们接下来如何配合。"),
            ThreadMessage(sender: peer, text: "欢迎加入！我目前主要负责自己的项目和日常任务，已经了解了团队的开发清单。"),
            ThreadMessage(sender: owner, text: "我会把这次沟通的重点带回原来的会话，也会继续同步相关进度。"),
            ThreadMessage(sender: peer, text: "好的，有新的进展或需要协作的地方，随时在这里联系我。")
        ]
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 42, height: 42)
                        .glassEffect(.regular.interactive(), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("返回会话")

                Spacer()
                HStack(spacing: -5) {
                    Face(bot: owner, size: 28)
                    Face(bot: peer, size: 28)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .glassEffect(.regular, in: Capsule())
                Spacer()
                Color.clear.frame(width: 42, height: 42)
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("只读交流记录 · 界面样例")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)

                    Text("今天")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity)

                    HStack(spacing: 7) {
                        Face(bot: owner, size: 17)
                        Text("\(messages.count) 条消息，与")
                            .foregroundStyle(.secondary)
                        Face(bot: peer, size: 17)
                        Text(peer.name).foregroundStyle(.secondary)
                    }
                    .font(.footnote)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)

                    ForEach(messages) { message in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 7) {
                                Face(bot: message.sender, size: 20)
                                Text(message.sender.name)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(message.sender.color)
                            }
                            Text(message.text)
                                .font(.body)
                                .lineSpacing(4)
                                .textSelection(.enabled)
                                .padding(.horizontal, 15)
                                .padding(.vertical, 12)
                                .frame(maxWidth: 760, alignment: .leading)
                                .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 19, style: .continuous))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 26)
            }
        }
        .background(Color(uiColor: .systemBackground))
        .toolbar(.hidden, for: .navigationBar)
    }
}
