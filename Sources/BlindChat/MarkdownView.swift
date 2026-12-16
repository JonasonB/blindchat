import SwiftUI
import AppKit

/// Schlanker Markdown-Renderer: Überschriften, Listen, Zitate, Codeblöcke, Trennlinien
/// und Absätze. Inline-Formatierung (fett, kursiv, Code, Links) übernimmt AttributedString.
struct MarkdownView: View {
    let text: String

    enum Block {
        case heading(Int, String)
        case paragraph(String)
        case bullet([String])
        case numbered([String], start: Int)
        case quote(String)
        case code(String, lang: String)
        case rule
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(Self.parse(text).enumerated()), id: \.offset) { _, block in
                view(for: block)
            }
        }
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func view(for block: Block) -> some View {
        switch block {
        case .heading(let level, let s):
            Self.inline(s)
                .font(level == 1 ? .title2.bold() : level == 2 ? .title3.bold() : .headline)
                .padding(.top, 2)
        case .paragraph(let s):
            Self.inline(s).fixedSize(horizontal: false, vertical: true)
        case .bullet(let items):
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("•").foregroundStyle(.secondary)
                        Self.inline(item).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        case .numbered(let items, let start):
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(start + i).").monospacedDigit().foregroundStyle(.secondary)
                        Self.inline(item).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        case .quote(let s):
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 1).fill(.secondary.opacity(0.5)).frame(width: 3)
                Self.inline(s).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        case .code(let code, let lang):
            CodeBlockView(code: code, lang: lang)
        case .rule:
            Divider()
        }
    }

    static func inline(_ s: String) -> Text {
        let opts = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace,
                                                           failurePolicy: .returnPartiallyParsedIfPossible)
        if var a = try? AttributedString(markdown: s, options: opts) {
            // Links einfarbig, aber unterstrichen, damit man sie als klickbar erkennt.
            for run in a.runs where run.link != nil {
                a[run.range].underlineStyle = .single
            }
            return Text(a)
        }
        return Text(s)
    }

    // MARK: - Parser

    static func parse(_ text: String) -> [Block] {
        var blocks: [Block] = []
        var para: [String] = []
        var bullets: [String] = []
        var numbers: [String] = []
        var numberStart = 1
        var quote: [String] = []

        func flush() {
            if !para.isEmpty { blocks.append(.paragraph(para.joined(separator: "\n"))); para = [] }
            if !bullets.isEmpty { blocks.append(.bullet(bullets)); bullets = [] }
            if !numbers.isEmpty { blocks.append(.numbered(numbers, start: numberStart)); numbers = [] }
            if !quote.isEmpty { blocks.append(.quote(quote.joined(separator: "\n"))); quote = [] }
        }

        let lines = text.components(separatedBy: "\n")
        var i = 0
        while i < lines.count {
            let raw = lines[i]
            let line = raw.trimmingCharacters(in: .whitespaces)

            // Codeblock (auch unvollständig während des Streamens)
            if line.hasPrefix("```") {
                flush()
                let lang = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var code: [String] = []
                i += 1
                while i < lines.count, !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    code.append(lines[i]); i += 1
                }
                blocks.append(.code(code.joined(separator: "\n"), lang: lang))
                i += 1
                continue
            }
            if line.isEmpty { flush(); i += 1; continue }

            if let m = line.firstMatch(of: /^(#{1,6})\s+(.*)$/) {
                flush(); blocks.append(.heading(m.1.count, String(m.2)))
            } else if line == "---" || line == "***" || line == "___" {
                flush(); blocks.append(.rule)
            } else if let m = line.firstMatch(of: /^[-*+]\s+(.*)$/) {
                if !para.isEmpty || !numbers.isEmpty || !quote.isEmpty { flush() }
                bullets.append(String(m.1))
            } else if let m = line.firstMatch(of: /^(\d+)[.)]\s+(.*)$/) {
                if !bullets.isEmpty || !para.isEmpty || !quote.isEmpty { flush() }
                if numbers.isEmpty { numberStart = Int(m.1) ?? 1 }
                numbers.append(String(m.2))
            } else if line.hasPrefix(">") {
                if !bullets.isEmpty || !numbers.isEmpty || !para.isEmpty { flush() }
                quote.append(String(line.dropFirst()).trimmingCharacters(in: .whitespaces))
            } else if raw.hasPrefix("  ") || raw.hasPrefix("\t"), !bullets.isEmpty {
                bullets[bullets.count - 1] += " " + line   // Fortsetzungszeile eines Listenpunkts
            } else if raw.hasPrefix("  ") || raw.hasPrefix("\t"), !numbers.isEmpty {
                numbers[numbers.count - 1] += " " + line
            } else {
                if !bullets.isEmpty || !numbers.isEmpty || !quote.isEmpty { flush() }
                para.append(line)
            }
            i += 1
        }
        flush()
        return blocks
    }
}

struct CodeBlockView: View {
    let code: String
    let lang: String
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(lang).font(.caption).foregroundStyle(.tertiary)
                Spacer()
                IconButton(symbol: copied ? "checkmark" : "doc.on.doc", size: 11, help: "Kopieren") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copied = false }
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 5)
            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(.system(.callout, design: .monospaced))
                    .padding(.horizontal, 10).padding(.bottom, 8)
                    .fixedSize(horizontal: true, vertical: true)
            }
        }
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.05)))
    }
}
