import Foundation

struct RelayPreset: Equatable {
    let recipientID: UUID?
    let text: String
    let asksReply: Bool
    var unavailableName: String? = nil
}

enum RelayParser {
    /// Only a leading delegation request can open a draft; a mention in an
    /// ordinary message is not a command. An unresolved address stays unselected.
    static func parse(_ command: String, sender: Bot, recipients: [Bot]) -> RelayPreset? {
        var input = clean(command)
        let leadIns = ["你能不能", "你可不可以", "你能否", "你可以", "能不能", "可不可以", "能否", "可以", "麻烦你", "麻烦", "请你", "请"]
        if let leadIn = leadIns.first(where: { input.hasPrefix($0) }) {
            input = clean(input.dropFirst(leadIn.count))
        }
        let verbs: [(prefix: String, asksReply: Bool)] = [
            ("帮我问问", true), ("帮我问一下", true), ("帮我问", true),
            ("问问", true), ("问一下", true), ("问", true),
            ("帮我告诉", false), ("告诉", false), ("帮我通知", false), ("通知", false),
            ("帮我让", true), ("让", true)
        ]
        guard let verb = verbs.first(where: { input.hasPrefix($0.prefix) }) else { return nil }
        let tail = clean(input.dropFirst(verb.prefix.count))
        let candidates = eligible(sender: sender, recipients: recipients)
        let isAsk = verb.asksReply && !verb.prefix.hasSuffix("让")
        let allowsJoinedAction = verb.prefix.hasSuffix("让")

        let directory = recipients.filter { $0.id != sender.id && !$0.hidden }
        let eligibleIDs = Set(candidates.map(\.id))
        let joined = ["下一步", "接下来", "有什么", "有没有", "怎么看", "怎么做", "怎么办", "如何", "能不能", "能否", "在做什么", "做得怎么样", "看一下", "看一看", "看看", "检查一下", "分析一下", "帮我"]
        func draft(addressIn tail: String) -> RelayPreset? {
            let explicit = isMention(tail.first)
            let address = explicit ? clean(tail.dropFirst()) : tail
            guard !address.isEmpty else { return nil }

            // Compare all whole address prefixes, then keep only the longest.
            // A word boundary prevents matching Code in Codename, for example.
            let matches: [(bot: Bot, end: String.Index)] = directory.compactMap { bot in
                let name = clean(bot.name)
                guard !name.isEmpty,
                      let range = address.range(of: name, options: [.anchored, .caseInsensitive]) else { return nil }
                let suffix = address[range.upperBound...]
                let changesScript = name.last?.isASCII == true && suffix.first.map { isHan($0) } == true
                let joinedRequest = (isAsk || allowsJoinedAction) && (changesScript || joined.contains(where: { suffix.hasPrefix($0) }))
                if let next = suffix.first, !next.isWhitespace, !isSeparator(next), !joinedRequest {
                    return nil
                }
                return (bot, range.upperBound)
            }
            if let end = matches.map(\.end).max() {
                let longest = matches.filter { $0.end == end }
                let rest = clean(address[end...])
                // Retain the original colon form of bare 问, but do not
                // reinterpret ordinary questions such as “问 Code 是什么”.
                guard explicit || verb.prefix != "问" || isColon(rest.first) else { return nil }
                let separated = rest.first.map(isSeparator) ?? false
                let text = separated ? clean(rest.dropFirst()) : rest
                guard explicit || !text.isEmpty else { return nil }
                let allowed = longest.filter { eligibleIDs.contains($0.bot.id) }
                let recipientID = allowed.count == 1 && (separated || !isMention(text.first)) ? allowed.first?.bot.id : nil
                return RelayPreset(recipientID: recipientID, text: text, asksReply: verb.asksReply,
                                   unavailableName: allowed.isEmpty ? longest.first?.bot.name : nil)
            }

            // Unknown bare words could belong to a normal chat question.
            // An explicit @, however, is enough to offer an editable draft.
            guard explicit else { return nil }
            let end = address.firstIndex { $0.isWhitespace || isSeparator($0) } ?? address.endIndex
            guard end != address.startIndex else { return nil }
            let rest = clean(address[end...])
            let text = rest.first.map(isSeparator) == true ? clean(rest.dropFirst()) : rest
            return RelayPreset(recipientID: nil, text: text, asksReply: verb.asksReply)
        }

        if let preset = draft(addressIn: tail) { return preset }
        // In “问问他 Code Professor …”, 他 is filler, not an address.
        if isAsk, let first = tail.first, "他她它".contains(first) {
            return draft(addressIn: clean(tail.dropFirst()))
        }
        return nil
    }

    private static func isHan(_ character: Character) -> Bool {
        character.unicodeScalars.first.map { (0x3400...0x9FFF).contains($0.value) } ?? false
    }

    private static func isMention(_ character: Character?) -> Bool {
        character == "@" || character == "＠"
    }

    private static func isColon(_ character: Character?) -> Bool {
        character == ":" || character == "："
    }

    private static func isSeparator(_ character: Character) -> Bool {
        isColon(character) || character == "," || character == "，"
    }

    // `nil` is the workspace's ungrouped state, not a shared group.
    static func eligible(sender: Bot, recipients: [Bot]) -> [Bot] {
        guard let groupID = sender.groupID else { return [] }
        return recipients.filter { $0.id != sender.id && !$0.hidden && $0.groupID == groupID }
    }

    static func clean(_ text: some StringProtocol) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

