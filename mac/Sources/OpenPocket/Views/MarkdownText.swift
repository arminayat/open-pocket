import SwiftUI

/// The Markdown AI summaries and notes are written in: headings, lists, checkboxes and paragraphs.
struct MarkdownText: View {
    enum Block: Equatable {
        case heading(Int, String)
        /// Its depth, and its number or bullet.
        case item(Int, String, String)
        case check(Bool, String)
        case paragraph(String)
        case rule
    }

    var text: String

    static func blocks(_ text: String) -> [Block] {
        var blocks: [Block] = [], continues = false
        for row in text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            let line = row.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continues = false; continue }
            let depth = min(3, row.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) } / 2)
            if let mark = match("^(#{1,6})\\s+(.+?)\\s*#*$", line) { blocks.append(.heading(mark[1].count, mark[2])); continues = false }
            else if match("^([-*_])\\1{2,}$", line.replacingOccurrences(of: " ", with: "")) != nil { blocks.append(.rule); continues = false }
            else if let mark = match("^[-*+•]\\s+\\[([ xX])\\]\\s+(.+)$", line) { blocks.append(.check(mark[1] != " ", mark[2])); continues = true }
            else if let mark = match("^([-*+•]|\\d{1,3}[.)])\\s+(.+)$", line) {
                blocks.append(.item(depth, mark[1].first!.isNumber ? mark[1] : "•", mark[2]))
                continues = true
            } else if continues, let last = blocks.popLast() {
                // The same paragraph or list item goes on in the next line.
                switch last {
                case .paragraph(let said): blocks.append(.paragraph("\(said)\n\(line)"))
                case .item(let depth, let mark, let said): blocks.append(.item(depth, mark, "\(said) \(line)"))
                case .check(let done, let said): blocks.append(.check(done, "\(said) \(line)"))
                default: blocks += [last, .paragraph(line)]
                }
            } else { blocks.append(.paragraph(line)); continues = true }
        }
        return blocks
    }

    private static func match(_ pattern: String, _ text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let found = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<found.numberOfRanges).map { Range(found.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
    }

    private static func inline(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(Self.blocks(text).enumerated()), id: \.offset) { index, block in
                switch block {
                case .heading(let level, let title):
                    Text(Self.inline(title)).font(.system(size: level <= 2 ? 16 : 14, weight: .semibold))
                        .padding(.top, index == 0 ? 0 : 8).accessibilityAddTraits(.isHeader)
                case .item(let depth, let mark, let said):
                    row(said) { Text(mark).foregroundStyle(Palette.muted).monospacedDigit().accessibilityHidden(mark == "•") }.padding(.leading, CGFloat(depth) * 18)
                case .check(let done, let said):
                    row(said) {
                        Image(systemName: done ? "checkmark.square" : "square").font(.system(size: 12)).foregroundStyle(Palette.muted)
                            .accessibilityLabel(done ? "Done" : "To do")
                    }
                case .paragraph(let said): Text(Self.inline(said)).fixedSize(horizontal: false, vertical: true)
                case .rule: Rectangle().fill(Palette.divider).frame(height: 1).padding(.vertical, 4)
                }
            }
        }
        .font(.system(size: 14)).foregroundStyle(Palette.ink).lineSpacing(4)
        .textSelection(.enabled)
    }

    private func row(_ said: String, @ViewBuilder mark: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            mark().frame(minWidth: 12, alignment: .leading)
            Text(Self.inline(said)).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
