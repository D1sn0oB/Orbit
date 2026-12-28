import SwiftUI
import UIKit
import AVFoundation
import NaturalLanguage

struct MessageReactionRow<Bubble: View>: View {
    let message: ModelMessage
    let botName: String
    let reply: () -> Void
    let apply: (String) -> Void
    @ViewBuilder let label: () -> Bubble
    @State private var showing = false
    @State private var edge: Edge = .bottom
    @State private var showingText = false
    @State private var showingReport = false
    @State private var topSpace: CGFloat = 0
    @State private var bottomSpace: CGFloat = 0
    @State private var menuHeight: CGFloat = 260

    private func showMenu() {
        // Use the message's visible edges; the system clamps horizontal placement to its window.
        let preferred: CGFloat = message.role == "user" ? 256 : 380
        let needed = preferred + (message.userReaction == nil ? 0 : 44)
        let below = bottomSpace >= needed || bottomSpace >= topSpace
        edge = below ? .top : .bottom
        menuHeight = min(needed, max(136, (below ? bottomSpace : topSpace) - 24))
        showing = true
    }

    private var report: String {
        "Orbit 消息反馈\nBot：\(botName)\n请求 ID：\(message.providerRequestID ?? "未提供")\n\n\(message.content)"
    }

    private func openAfterMenu(_ action: @escaping @MainActor () -> Void) {
        showing = false
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(320))
            action()
        }
    }

    var body: some View {
        let mine = message.role == "user"
        VStack(alignment: mine ? .trailing : .leading, spacing: 3) {
            label()
                .onLongPressGesture { showMenu() }
                .accessibilityAction(named: Text("添加表情")) { showMenu() }
            if message.userReaction != nil || message.botReaction != nil {
                HStack(spacing: 4) {
                    ForEach(badges, id: \.emoji) { badge in
                        Button { showMenu() } label: {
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
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
            let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                .first(where: { $0.activationState == .foregroundActive })?.keyWindow
            let height = window?.bounds.height ?? 768
            topSpace = max(0, frame.minY - (window?.safeAreaInsets.top ?? 0))
            bottomSpace = max(0, height - frame.maxY - (window?.safeAreaInsets.bottom ?? 0))
        }
        .popover(isPresented: $showing, attachmentAnchor: .rect(.bounds), arrowEdge: edge) {
            ScrollView {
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
                VStack(alignment: .leading, spacing: 0) {
                        operation("回复", icon: "arrowshape.turn.up.left") { openAfterMenu(reply) }
                        operation("复制", icon: "doc.on.doc") { UIPasteboard.general.string = message.content; showing = false }
                        operation("选择文本", icon: "text.cursor") { openAfterMenu { showingText = true } }
                        if !mine {
                            operation("朗读", icon: "speaker.wave.2") {
                                MessageSpeech.shared.toggle(message.content)
                                showing = false
                            }
                            operation("复制请求 ID", icon: "number") {
                                if let id = message.providerRequestID { UIPasteboard.general.string = id }
                                showing = false
                            }.disabled(message.providerRequestID == nil)
                            operation("举报", icon: "flag") { openAfterMenu { copiedReport = false; showingReport = true } }
                        }
                        if let emoji = message.userReaction {
                            operation("移除我的表情", icon: "minus.circle") { showing = false; apply(emoji) }
                        }
                }
              }.padding(12)
            }
            .frame(width: 300, height: menuHeight)
            .presentationCompactAdaptation(.popover)
        }
        .sheet(isPresented: $showingText) {
            NavigationStack {
                SelectableOrbitText(text: message.content).padding(12)
                    .navigationTitle("选择文本").navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("完成") { showingText = false } }
            }
        }
        .sheet(isPresented: $showingReport) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text("Orbit 没有举报服务器。此处仅准备一份包含所选消息的报告，不会自动发送；请自行选择分享对象。")
                        Text(message.content).textSelection(.enabled).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(22)
                }
                .safeAreaInset(edge: .bottom) {
                    ViewThatFits(in: .horizontal) {
                        HStack { copyReportButton; shareReportButton }
                        VStack { copyReportButton; shareReportButton }
                    }
                    .buttonStyle(.glass)
                    .padding(.horizontal, 22).padding(.vertical, 12)
                    .frame(maxWidth: .infinity)
                    .background(.regularMaterial)
                }
                .navigationTitle("举报").navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("完成") { showingReport = false } }
            }
        }
    }

    @State private var copiedReport = false
    private var copyReportButton: some View {
        Button(copiedReport ? "已复制报告" : "复制报告", systemImage: copiedReport ? "checkmark" : "doc.on.doc") {
            UIPasteboard.general.string = report
            copiedReport = true
        }
    }

    private var shareReportButton: some View {
        ShareLink(item: report) { Label("分享举报报告", systemImage: "square.and.arrow.up") }
    }

    private func operation(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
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

private struct SelectableOrbitText: UIViewRepresentable {
    let text: String
    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.isSelectable = true
        view.font = .preferredFont(forTextStyle: .body)
        view.backgroundColor = .clear
        return view
    }
    func updateUIView(_ view: UITextView, context: Context) {
        if view.text != text { view.text = text }
    }
}

@MainActor private final class MessageSpeech {
    static let shared = MessageSpeech()
    private let synthesizer = AVSpeechSynthesizer()
    private var lastText = ""

    func toggle(_ text: String) {
        let wasSame = synthesizer.isSpeaking && lastText == text
        synthesizer.stopSpeaking(at: .immediate)
        guard !wasSame else { return }
        lastText = text
        let utterance = AVSpeechUtterance(string: text)
        if let lang = NLLanguageRecognizer.dominantLanguage(for: text) {
            utterance.voice = AVSpeechSynthesisVoice(language: lang.rawValue)
        }
        synthesizer.speak(utterance)
    }
}
