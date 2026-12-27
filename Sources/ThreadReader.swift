import SwiftUI

extension Bot {
    func displayName(in bots: [Bot]) -> String {
        let matching = bots.filter { $0.name == name }
        if matching.count > 1, let i = matching.firstIndex(where: { $0.id == id }) {
            return "\(name) · \(i + 1)"
        }
        return name
    }
}

struct DiscussionLink: View {
    let peers: [Bot]
    let open: (Bot) -> Void
    let go: (Bot) -> Void
    private var summary: some View {
        HStack(spacing: 6) {
            Text("\(peers.count * 2) 条消息，与")
            HStack(spacing: -4) {
                ForEach(peers) { bot in Face(bot: bot, size: 18) }
            }
            Text(peers.count == 1 ? peers.first?.name ?? "" : "\(peers.count) 个 Bot")
        }
        .font(.footnote).foregroundStyle(.secondary).frame(minHeight: 36).contentShape(Rectangle())
    }
    var body: some View {
        Group {
            if peers.count == 1, let peer = peers.first {
                Button { open(peer) } label: { summary }
                    .buttonStyle(.plain)
                    .contextMenu { Button("前往 \(peer.name)", systemImage: "arrow.up.forward.square") { go(peer) } }
            } else if !peers.isEmpty {
                Menu {
                    Section("打开交流记录") {
                        ForEach(peers) { peer in
                            Button(peer.displayName(in: peers)) { open(peer) }
                        }
                    }
                    Section {
                        ForEach(peers) { peer in
                            Button("前往 \(peer.displayName(in: peers))", systemImage: "arrow.up.forward.square") { go(peer) }
                        }
                    }
                } label: { summary }
                .menuIndicator(.hidden)
            }
        }.frame(maxWidth: .infinity)
    }
}

struct ThreadReader: View {
    let owner: Bot
    let peer: Bot
    @Environment(\.dismiss) private var dismiss

    private var sample: (String,String) {
        switch peer.mark {
        case 0: return ("如果先做一个能试用的版本，你建议从哪里开始？", "我会从一次完整的讨论开始。\n\n先让用户挑选话题，再让每位成员分别给出建议。汇总时保留不同意见，用户也能点开原话查看。")
        case 2: return ("你能先从界面角度看看，下一步最值得改善的是什么吗？", "我建议把『查看交流』和『前往会话』分开。\n\n查看交流时不需要输入框，头像放在气泡左下方。返回后，原来正在写的内容和阅读位置都应该保留。")
        default: return ("新成员加入时，你觉得应该先向用户确认什么？", "先问这次想解决哪个问题：做一个小原型、查资料，还是整理日程。\n\n确认方向后再分工，不必让所有成员都回复同一个问题。")
        }
    }
    private func message(_ sender: Bot, text: String) -> some View {
        HStack(alignment: .bottom, spacing: 8) {
            Face(bot: sender, size: 19)
            VStack(alignment: .leading, spacing: 4) {
                Text(sender.displayName(in: [owner,peer])).font(.caption).foregroundStyle(.secondary).padding(.leading, 12)
                Text(text).lineSpacing(4).textSelection(.enabled)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 19, style: .continuous))
            }
        }.frame(maxWidth: 640, alignment: .leading)
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("界面样例 · 2 条消息").font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                message(owner, text: sample.0)
                message(peer, text: sample.1)
            }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("返回会话", systemImage: "chevron.left") { dismiss() }.labelStyle(.iconOnly)
            }
            ToolbarSpacer(.fixed, placement: .topBarLeading)
            ToolbarItem(placement: .topBarLeading) {
                HStack(spacing: -6) {
                    Face(bot: owner,size: 27)
                    Face(bot: peer,size: 27).background(.background, in: Circle())
                }.padding(.horizontal, 6).accessibilityElement(children: .ignore).accessibilityLabel("\(owner.name) 与 \(peer.name)")
            }
        }
        .safeAreaInset(edge: .bottom) {
            Label("只读", systemImage: "lock").font(.footnote).foregroundStyle(.secondary)
                .padding(.horizontal,12).padding(.vertical,8).glassEffect(.regular, in: Capsule()).padding(.vertical,10)
        }
    }
}
