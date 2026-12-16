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
        /// Kopfzeile, Ausrichtung je Spalte, Zeilen.
        case table([String], [HorizontalAlignment], [[String]])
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
        case .table(let header, let align, let rows):
            TableBlockView(header: header, align: align, rows: rows)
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

            // Tabelle: Kopfzeile mit | und darunter eine Trennzeile wie |---|:--:|
            if line.contains("|"), i + 1 < lines.count, let align = Self.separatorAlignment(lines[i + 1]) {
                let header = Self.cells(line)
                if header.count == align.count || header.count > 1 {
                    flush()
                    var rows: [[String]] = []
                    i += 2
                    while i < lines.count {
                        let l = lines[i].trimmingCharacters(in: .whitespaces)
                        guard l.contains("|"), !l.isEmpty else { break }
                        var cells = Self.cells(l)
                        if cells.count < header.count { cells += Array(repeating: "", count: header.count - cells.count) }
                        rows.append(Array(cells.prefix(header.count)))
                        i += 1
                    }
                    let a = (0..<header.count).map { $0 < align.count ? align[$0] : .leading }
                    blocks.append(.table(header, a, rows))
                    continue
                }
            }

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

    /// Zellen einer Tabellenzeile (äußere | optional, \| bleibt als Zeichen erhalten).
    static func cells(_ line: String) -> [String] {
        var l = line.trimmingCharacters(in: .whitespaces)
        if l.hasPrefix("|") { l.removeFirst() }
        if l.hasSuffix("|") && !l.hasSuffix("\\|") { l.removeLast() }
        let placeholder = "\u{1}"
        return l.replacingOccurrences(of: "\\|", with: placeholder)
            .split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.replacingOccurrences(of: placeholder, with: "|").trimmingCharacters(in: .whitespaces) }
    }

    /// Ausrichtung aus einer Trennzeile wie `|:---|:--:|--:|`, sonst nil.
    static func separatorAlignment(_ line: String) -> [HorizontalAlignment]? {
        let parts = cells(line)
        guard !parts.isEmpty, line.contains("-") else { return nil }
        var result: [HorizontalAlignment] = []
        for p in parts {
            guard p.range(of: #"^:?-{1,}:?$"#, options: .regularExpression) != nil else { return nil }
            result.append(p.hasPrefix(":") && p.hasSuffix(":") ? .center : p.hasSuffix(":") ? .trailing : .leading)
        }
        return result
    }
}

/// Einfarbige Tabelle; breite Tabellen scrollen seitlich.
struct TableBlockView: View {
    let header: [String]
    let align: [HorizontalAlignment]
    let rows: [[String]]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                GridRow {
                    ForEach(header.indices, id: \.self) { c in
                        MarkdownView.inline(header[c]).bold()
                            .gridColumnAlignment(align[c])
                    }
                }
                Divider().gridCellUnsizedAxes(.horizontal)
                ForEach(rows.indices, id: \.self) { r in
                    GridRow {
                        ForEach(rows[r].indices, id: \.self) { c in
                            MarkdownView.inline(rows[r][c])
                                .frame(maxWidth: 260, alignment: Alignment(horizontal: align[c], vertical: .top))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if r < rows.count - 1 {
                        Divider().opacity(0.5).gridCellUnsizedAxes(.horizontal)
                    }
                }
            }
            .padding(10)
        }
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.04)))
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
                IconButton(symbol: copied ? "checkmark" : "doc.on.doc", size: 11, help: tr("Kopieren", "Copy")) {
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
