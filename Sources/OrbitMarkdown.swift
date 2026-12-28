import Foundation
import SwiftUI

struct OrbitMarkdown: View {
    let text: String

    var body: some View {
        OrbitMarkdownBlocks(blocks: OrbitMarkdownBlock.parse(
            text.replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
                .components(separatedBy: "\n")
        ))
        .environment(\.openURL, OpenURLAction { url in
            orbitMarkdownAllows(url) ? .systemAction : .discarded
        })
    }
}

private func orbitMarkdownAllows(_ url: URL) -> Bool {
    guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
          let host = url.host, !host.isEmpty else { return false }
    return true
}

private struct OrbitMarkdownBlocks: View {
    let blocks: [OrbitMarkdownBlock]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(blocks.indices, id: \.self) { index in
                render(blocks[index])
            }
        }
    }

    private func inline(_ source: String) -> Text {
        guard var value = try? AttributedString(markdown: source, options: .init(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )) else { return Text(verbatim: source) }
        let blocked = value.runs.compactMap { run -> Range<AttributedString.Index>? in
            guard let url = run.link, !orbitMarkdownAllows(url) else { return nil }
            return run.range
        }
        for range in blocked.reversed() { value[range].link = nil }
        return Text(value)
    }

    @ViewBuilder private func render(_ block: OrbitMarkdownBlock) -> some View {
        switch block {
        case .paragraph(let source):
            inline(source).lineSpacing(4)
        case .heading(let level, let source):
            inline(source)
                .font(level == 1 ? .title2 : level == 2 ? .title3 : .headline)
                .fontWeight(.semibold)
                .accessibilityAddTraits(.isHeader)
        case .code(let source):
            ScrollView(.horizontal) {
                Text(verbatim: source)
                    .font(.callout.monospaced())
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(10)
            }
            .background(.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
        case .quote(let children):
            HStack(alignment: .top, spacing: 8) {
                OrbitMarkdownBlocks(blocks: children)
            }
            .padding(.leading, 10)
            .overlay(alignment: .leading) {
                Capsule().fill(.secondary.opacity(0.4)).frame(width: 3)
            }
        case .list(let items):
            VStack(alignment: .leading, spacing: 5) {
                ForEach(items.indices, id: \.self) { index in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(verbatim: items[index].label).monospacedDigit()
                        OrbitMarkdownBlocks(blocks: items[index].blocks)
                    }
                }
            }
        case .table(let rows):
            ScrollView(.horizontal) {
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                    ForEach(rows.indices, id: \.self) { row in
                        GridRow {
                            ForEach(rows[row].indices, id: \.self) { column in
                                inline(rows[row][column])
                                    .fontWeight(row == 0 ? .semibold : .regular)
                                    .fixedSize()
                            }
                        }
                        if row == 0 { Divider().gridCellUnsizedAxes(.horizontal) }
                    }
                }
                .padding(8)
            }
            .background(.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        }
    }
}

private enum OrbitMarkdownBlock {
    case paragraph(String)
    case heading(Int, String)
    case code(String)
    case quote([Self])
    case list([Item])
    case table([[String]])

    struct Item {
        let label: String
        let blocks: [OrbitMarkdownBlock]
    }

    private struct Marker {
        let label: String
        let ordered: Bool
        let indent: Int
        let width: Int
        let text: String
    }

    // Parse only the supported block syntax. Unrecognized or partial syntax stays visible.
    static func parse(_ lines: [String], depth: Int = 0) -> [Self] {
        guard depth < 16 else { return [.paragraph(lines.joined(separator: "\n"))] }
        var blocks: [Self] = []
        var paragraph: [String] = []
        func flush() {
            guard !paragraph.isEmpty else { return }
            blocks.append(.paragraph(paragraph.joined(separator: "\n")))
            paragraph.removeAll(keepingCapacity: true)
        }

        var i = 0
        while i < lines.count {
            let line = lines[i]
            if trim(line).isEmpty {
                flush()
                i += 1
            } else if let opener = fence(line) {
                flush()
                i += 1
                var code: [String] = []
                while i < lines.count {
                    if let closer = fence(lines[i]), closer.mark == opener.mark,
                       closer.count >= opener.count, closer.rest.allSatisfy({ $0.isWhitespace }) {
                        i += 1
                        break
                    }
                    let current = lines[i]
                    let indent = min(opener.indent, current.prefix(while: { $0 == " " }).count)
                    code.append(String(current.dropFirst(indent)))
                    i += 1
                }
                // An unfinished fence still displays all code received so far.
                blocks.append(.code(code.joined(separator: "\n")))
            } else if let (level, title) = heading(line) {
                flush()
                blocks.append(.heading(level, title))
                i += 1
            } else if quoted(line) != nil {
                flush()
                var quote: [String] = []
                while i < lines.count, let line = quoted(lines[i]) {
                    quote.append(line)
                    i += 1
                }
                blocks.append(.quote(parse(quote, depth: depth + 1)))
            } else if let first = marker(line) {
                flush()
                var items: [Item] = []
                while i < lines.count, let item = marker(lines[i]),
                      item.ordered == first.ordered, item.indent == first.indent {
                    var content = [item.text]
                    i += 1
                    while i < lines.count {
                        let next = lines[i]
                        if trim(next).isEmpty {
                            content.append("")
                        } else if next.prefix(while: { $0 == " " }).count >= item.width {
                            content.append(String(next.dropFirst(item.width)))
                        } else {
                            break
                        }
                        i += 1
                    }
                    items.append(Item(label: item.label, blocks: parse(content, depth: depth + 1)))
                }
                blocks.append(.list(items))
            } else if !paragraph.isEmpty, let level = setext(line) {
                blocks.append(.heading(level, paragraph.joined(separator: "\n")))
                paragraph.removeAll(keepingCapacity: true)
                i += 1
            } else if paragraph.isEmpty, i + 1 < lines.count,
                      let header = cells(line), let rule = cells(lines[i + 1]),
                      header.count == rule.count, rule.allSatisfy(isTableRule) {
                var rows = [header]
                i += 2
                while i < lines.count, let row = cells(lines[i]), row.count == header.count {
                    rows.append(row)
                    i += 1
                }
                blocks.append(.table(rows))
            } else {
                paragraph.append(line)
                i += 1
            }
        }
        flush()
        return blocks
    }

    private static func trim(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespaces)
    }

    private static func margin(_ line: String) -> Int {
        line.prefix(while: { $0 == " " }).count
    }

    private static func fence(_ line: String) -> (mark: Character, count: Int, rest: Substring, indent: Int)? {
        let indent = margin(line)
        let body = line.dropFirst(indent)
        guard indent <= 3, let mark = body.first, mark == "`" || mark == "~" else { return nil }
        let count = body.prefix(while: { $0 == mark }).count
        let rest = body.dropFirst(count)
        guard count >= 3, mark != "`" || !rest.contains("`") else { return nil }
        return (mark, count, rest, indent)
    }

    private static func heading(_ line: String) -> (Int, String)? {
        let indent = margin(line)
        guard indent <= 3 else { return nil }
        let body = line.dropFirst(indent)
        let level = body.prefix(while: { $0 == "#" }).count
        let rest = body.dropFirst(level)
        guard (1...6).contains(level), rest.first?.isWhitespace == true else { return nil }
        let title = trim(String(rest))
        guard !title.isEmpty else { return nil }
        let suffix = title.reversed().prefix(while: { $0 == "#" }).count
        let prefix = title.dropLast(suffix)
        if suffix > 0, prefix.last?.isWhitespace == true { return (level, trim(String(prefix))) }
        return (level, title)
    }

    private static func setext(_ line: String) -> Int? {
        guard margin(line) <= 3 else { return nil }
        let rule = trim(line)
        guard let mark = rule.first, mark == "=" || mark == "-",
              rule.allSatisfy({ $0 == mark }) else { return nil }
        return mark == "=" ? 1 : 2
    }

    private static func quoted(_ line: String) -> String? {
        let indent = margin(line)
        guard indent <= 3, line.dropFirst(indent).first == ">" else { return nil }
        let rest = line.dropFirst(indent + 1)
        return String(rest.first == " " || rest.first == "\t" ? rest.dropFirst() : rest)
    }

    private static func marker(_ line: String) -> Marker? {
        let indent = margin(line)
        let body = line.dropFirst(indent)
        guard indent <= 3, let first = body.first else { return nil }
        let ordered = first != "-" && first != "+" && first != "*"
        let length: Int
        if ordered {
            let digits = body.prefix(while: { ("0"..."9").contains($0) }).count
            guard (1...9).contains(digits), let end = body.dropFirst(digits).first,
                  end == "." || end == ")" else { return nil }
            length = digits + 1
        } else {
            length = 1
        }
        let rest = body.dropFirst(length)
        let spaces = rest.prefix(while: { $0 == " " || $0 == "\t" }).count
        guard spaces > 0 else { return nil }
        let padding = spaces <= 4 ? spaces : 1
        return Marker(label: ordered ? String(body.prefix(length)) : "•", ordered: ordered,
                      indent: indent, width: indent + length + padding,
                      text: String(rest.dropFirst(padding)))
    }

    private static func cells(_ line: String) -> [String]? {
        guard margin(line) <= 3 else { return nil }
        let body = trim(line)
        var cells = [String]()
        var cell = ""
        var escaped = false
        for character in body {
            if character == "|", !escaped {
                cells.append(trim(cell))
                cell = ""
            } else {
                cell.append(character)
            }
            escaped = character == "\\" && !escaped
        }
        guard !cells.isEmpty else { return nil }
        if body.first == "|" { cells.removeFirst() }
        if body.last != "|" || !cell.isEmpty { cells.append(trim(cell)) }
        return cells.isEmpty ? nil : cells
    }

    private static func isTableRule(_ cell: String) -> Bool {
        var rule = cell[...]
        if rule.first == ":" { rule = rule.dropFirst() }
        if rule.last == ":" { rule = rule.dropLast() }
        return !rule.isEmpty && rule.allSatisfy { $0 == "-" }
    }
}
