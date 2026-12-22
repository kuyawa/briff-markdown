import Foundation

/// A quick, native summary of a Markdown file.
///
/// The sidebar needs to draw many of these without spinning up a web view for
/// every card. `DocumentOutline` is deliberately cheap: it pulls out the first
/// heading, four representative lines and a handful of feature tags. The real
/// preview still renders the prose, so this is an outline rather than a parser.
struct DocumentOutline: Hashable, Sendable {
    enum LineKind: String, Hashable, Sendable {
        case heading
        case paragraph
        case code
        case quote
        case list
        case table
        case math
        case diagram
    }

    struct Line: Hashable, Sendable {
        let kind: LineKind
        let text: String
    }

    let title: String
    let lines: [Line]
    let tags: [String]
    let wordCount: Int
    let characterCount: Int
    let readingMinutes: Int

    static let maxLines = 4
    static let maxLineLength = 150

    static func make(from source: String, fallbackTitle: String) -> DocumentOutline {
        let normalized = source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let rawLines = normalized.components(separatedBy: "\n")

        var title: String?
        var previewLines: [Line] = []
        var detectedTags = Set<String>()
        var index = 0

        func addTag(_ tag: String) {
            if tag == "Mermaid" {
                detectedTags.remove("Code")
            }
            detectedTags.insert(tag)
        }

        func addLine(_ kind: LineKind, _ text: String) {
            guard previewLines.count < maxLines else { return }
            let cleaned = shortened(cleanInline(text))
            guard !cleaned.isEmpty else { return }
            if previewLines.last?.text == cleaned { return }
            previewLines.append(Line(kind: kind, text: cleaned))
        }

        while index < rawLines.count {
            let raw = rawLines[index]
            let trimmed = raw.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                index += 1
                continue
            }

            if let fence = fenceOpening(trimmed) {
                let language = fence.language.lowercased()
                var body: [String] = []
                index += 1
                while index < rawLines.count {
                    let candidate = rawLines[index].trimmingCharacters(in: .whitespaces)
                    if candidate.hasPrefix(fence.marker) { break }
                    body.append(rawLines[index])
                    index += 1
                }
                if index < rawLines.count { index += 1 }

                let bodyText = body.joined(separator: " ")
                if language == "mermaid" {
                    addTag("Mermaid")
                    addLine(.diagram, bodyText)
                } else {
                    addTag("Code")
                    addLine(.code, bodyText)
                }
                continue
            }

            if let heading = atxHeading(trimmed) {
                let headingText = shortened(cleanInline(heading.text))
                if title == nil, !headingText.isEmpty {
                    title = headingText
                } else {
                    addLine(.heading, headingText)
                }
                index += 1
                continue
            }

            if isThematicBreak(trimmed) {
                index += 1
                continue
            }

            if trimmed.hasPrefix(">") {
                var quoted: [String] = []
                while index < rawLines.count {
                    let line = rawLines[index].trimmingCharacters(in: .whitespaces)
                    guard line.hasPrefix(">") else { break }
                    var inner = String(line.dropFirst())
                    if inner.hasPrefix(" ") { inner.removeFirst() }
                    quoted.append(inner)
                    index += 1
                }
                let first = quoted.first?.trimmingCharacters(in: .whitespaces) ?? ""
                if first.hasPrefix("[!") {
                    addTag("Alerts")
                    let withoutMarker = quoted.dropFirst().joined(separator: " ")
                    addLine(.quote, withoutMarker)
                } else {
                    addTag("Quote")
                    addLine(.quote, quoted.joined(separator: " "))
                }
                continue
            }

            if index + 1 < rawLines.count,
               trimmed.contains("|"),
               isTableSeparator(rawLines[index + 1]) {
                addTag("Table")
                let header = tableCells(trimmed).joined(separator: "  ·  ")
                addLine(.table, header)
                index += 2
                while index < rawLines.count {
                    let row = rawLines[index].trimmingCharacters(in: .whitespaces)
                    guard row.contains("|"), !row.isEmpty else { break }
                    index += 1
                }
                continue
            }

            if trimmed.hasPrefix("$$") {
                addTag("Math")
                var formula: [String] = []
                let remainder = String(trimmed.dropFirst(2))
                if let close = remainder.range(of: "$$") {
                    formula.append(String(remainder[..<close.lowerBound]))
                    index += 1
                } else {
                    if !remainder.isEmpty { formula.append(remainder) }
                    index += 1
                    while index < rawLines.count {
                        let line = rawLines[index].trimmingCharacters(in: .whitespaces)
                        if let close = line.range(of: "$$") {
                            formula.append(String(line[..<close.lowerBound]))
                            index += 1
                            break
                        }
                        formula.append(line)
                        index += 1
                    }
                }
                addLine(.math, formula.joined(separator: " "))
                continue
            }

            if let item = listItem(trimmed) {
                if item.isTask { addTag("Tasks") } else { addTag("List") }
                addLine(.list, item.text)
                index += 1
                continue
            }

            // A regular paragraph: join soft-wrapped lines until the next
            // blank line or block opener.
            var paragraph: [String] = []
            while index < rawLines.count {
                let line = rawLines[index]
                let lineTrimmed = line.trimmingCharacters(in: .whitespaces)
                if lineTrimmed.isEmpty || startsBlock(lineTrimmed) { break }
                paragraph.append(lineTrimmed)
                index += 1
            }
            if paragraph.isEmpty {
                index += 1
            } else {
                addLine(.paragraph, paragraph.joined(separator: " "))
            }
        }

        // Detect features that also occur inline. These checks are cheaper on
        // the whole text and don't affect the small preview.
        if normalized.range(of: #"\$[^$\n]+\$"#, options: .regularExpression) != nil {
            addTag("Math")
        }
        if normalized.range(of: #"!\[[^\]]*\]\([^)]+\)"#, options: .regularExpression) != nil {
            addTag("Images")
        }
        if normalized.range(of: #"\[\^[^\]]+\]:"#, options: .regularExpression) != nil {
            addTag("Footnotes")
        }
        if normalized.range(of: #"(?m)^\s*[-*+] \[[ xX]\]\s+"#, options: .regularExpression) != nil {
            addTag("Tasks")
        }
        if normalized.range(of: #"(?m)^\s*>\s*\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\]"#,
                             options: .regularExpression) != nil {
            addTag("Alerts")
        }

        let plain = plainText(from: normalized)
        let wordCount = plain.split(whereSeparator: \.isWhitespace).count
        let readingMinutes = wordCount == 0 ? 0 : max(1, Int(ceil(Double(wordCount) / 220.0)))

        let priority = ["Mermaid", "Math", "Code", "Table", "Tasks", "Footnotes",
                        "Alerts", "Quote", "List", "Images"]
        let tags = priority.filter { detectedTags.contains($0) }

        return DocumentOutline(
            title: title ?? fallbackTitle,
            lines: previewLines,
            tags: tags,
            wordCount: wordCount,
            characterCount: source.count,
            readingMinutes: readingMinutes
        )
    }

    /// A compact plain-text representation used for word counts.
    static func plainText(from markdown: String) -> String {
        var text = markdown
        let patterns: [(String, String)] = [
            (#"(?s)```.*?```"#, " "),
            (#"(?s)~~~.*?~~~"#, " "),
            (#"`([^`]*)`"#, "$1"),
            (#"!\[([^\]]*)\]\([^)]*\)"#, "$1"),
            (#"\[([^\]]+)\]\([^)]*\)"#, "$1"),
            (#"\[\^[^\]]+\]"#, ""),
            (#"(?m)^\s{0,3}(#{1,6}|>|[-*+]\s+|\d+[.)]\s+)\s*"#, ""),
            (#"<[^>]+>"#, " "),
            (#"[*_~`|]"#, ""),
            (#"\s+"#, " "),
        ]
        for (pattern, replacement) in patterns {
            text = text.replacingOccurrences(of: pattern, with: replacement,
                                             options: .regularExpression)
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Small line helpers

    private static func shortened(_ text: String) -> String {
        let collapsed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard collapsed.count > maxLineLength else { return collapsed }
        return String(collapsed.prefix(maxLineLength - 1)).trimmingCharacters(in: .whitespaces) + "…"
    }

    private static func cleanInline(_ text: String) -> String {
        var result = text
        result = result.replacingOccurrences(of: #"!\[([^\]]*)\]\([^)]*\)"#, with: "$1",
                                             options: .regularExpression)
        result = result.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]*\)"#, with: "$1",
                                             options: .regularExpression)
        result = result.replacingOccurrences(of: #"\[\^[^\]]+\]"#, with: "",
                                             options: .regularExpression)
        result = result.replacingOccurrences(of: #"</?[^>]+>"#, with: "",
                                             options: .regularExpression)
        result = result.replacingOccurrences(of: #"(\*\*|__|~~|\*|_|`)"#, with: "",
                                             options: .regularExpression)
        result = result.replacingOccurrences(of: #"\$([^$]+)\$"#, with: "$1",
                                             options: .regularExpression)
        result = result.replacingOccurrences(of: #"\s+"#, with: " ",
                                             options: .regularExpression)
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func fenceOpening(_ line: String) -> (marker: String, language: String)? {
        for marker in ["```", "~~~"] where line.hasPrefix(marker) {
            let language = line.dropFirst(marker.count)
                .trimmingCharacters(in: .whitespaces)
                .split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
            return (marker, language)
        }
        return nil
    }

    private static func atxHeading(_ line: String) -> (level: Int, text: String)? {
        let hashes = line.prefix { $0 == "#" }
        guard (1...6).contains(hashes.count) else { return nil }
        let remainder = line.dropFirst(hashes.count)
        guard remainder.first?.isWhitespace ?? false else { return nil }
        var text = remainder.trimmingCharacters(in: .whitespaces)
        if let trailing = text.range(of: #"\s+#+\s*$"#, options: .regularExpression) {
            text.removeSubrange(trailing)
        }
        return (hashes.count, text.trimmingCharacters(in: .whitespaces))
    }

    private static func isThematicBreak(_ line: String) -> Bool {
        let compact = line.filter { !$0.isWhitespace }
        guard compact.count >= 3 else { return false }
        return ["-", "*", "_"].contains { marker in
            compact.allSatisfy { String($0) == marker }
        }
    }

    private static func startsBlock(_ line: String) -> Bool {
        line.hasPrefix("```") || line.hasPrefix("~~~") || line.hasPrefix("#")
            || line.hasPrefix(">") || line.hasPrefix("$$") || line.hasPrefix("|")
            || listItem(line) != nil || isThematicBreak(line)
    }

    private static func listItem(_ line: String) -> (isTask: Bool, text: String)? {
        if let marker = line.first, ["-", "*", "+"].contains(marker) {
            let rest = line.dropFirst()
            guard rest.first == " " else { return nil }
            var body = rest.dropFirst().trimmingCharacters(in: .whitespaces)
            var isTask = false
            if body.hasPrefix("[ ]") || body.hasPrefix("[x]") || body.hasPrefix("[X]") {
                isTask = true
                body = String(body.dropFirst(3)).trimmingCharacters(in: .whitespaces)
            }
            return (isTask, body)
        }
        let digits = line.prefix { $0.isNumber }
        guard !digits.isEmpty, digits.count <= 9 else { return nil }
        let rest = line.dropFirst(digits.count)
        guard let delimiter = rest.first, delimiter == "." || delimiter == ")",
              rest.dropFirst().first == " " else { return nil }
        return (false, String(rest.dropFirst(2)).trimmingCharacters(in: .whitespaces))
    }

    private static func isTableSeparator(_ raw: String) -> Bool {
        let line = raw.trimmingCharacters(in: .whitespaces)
        guard line.contains("-"), line.contains("|") else { return false }
        return line.allSatisfy { $0 == "-" || $0 == "|" || $0 == ":" || $0 == " " }
    }

    private static func tableCells(_ line: String) -> [String] {
        var text = line.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("|") { text.removeFirst() }
        if text.hasSuffix("|") { text.removeLast() }
        return text.components(separatedBy: "|").map {
            cleanInline($0.trimmingCharacters(in: .whitespaces))
        }
    }
}

enum DocumentLoadState: Equatable, Sendable {
    /// The file is listed, but its content and outline are still being read.
    case placeholder
    case loaded
    case failed(String)

    var isLoading: Bool {
        if case .placeholder = self { return true }
        return false
    }

    var failureMessage: String? {
        if case .failed(let message) = self { return message }
        return nil
    }
}

/// One Markdown document in the workspace.
struct MarkdownDocument: Identifiable, Equatable, Sendable {
    let id: UUID
    let url: URL
    let relativePath: String
    var modifiedAt: Date
    var content: String
    var savedContent: String
    var outline: DocumentOutline
    var loadState: DocumentLoadState = .loaded

    var isDirty: Bool { content != savedContent }
    var fileName: String { url.lastPathComponent }
    var title: String { outline.title }
    var wordCount: Int { outline.wordCount }
    var isLoading: Bool { loadState.isLoading }
    var isLoaded: Bool { loadState == .loaded }

    init(
        id: UUID = UUID(),
        url: URL,
        relativePath: String,
        modifiedAt: Date,
        content: String,
        savedContent: String? = nil
    ) {
        self.id = id
        self.url = url
        self.relativePath = relativePath
        self.modifiedAt = modifiedAt
        self.content = content
        self.savedContent = savedContent ?? content
        self.outline = DocumentOutline.make(
            from: content,
            fallbackTitle: ReadableTitle.from(fileName: url.lastPathComponent)
        )
    }

    /// A lightweight card placeholder created by the shallow folder listing.
    /// No file content is read until the model asks for this document.
    init(placeholderAt url: URL, relativePath: String, modifiedAt: Date) {
        self.init(
            url: url,
            relativePath: relativePath,
            modifiedAt: modifiedAt,
            content: ""
        )
        self.loadState = .placeholder
    }

    mutating func applyLoaded(_ loaded: MarkdownDocument) {
        modifiedAt = loaded.modifiedAt
        content = loaded.content
        savedContent = loaded.savedContent
        outline = loaded.outline
        loadState = .loaded
    }

    mutating func markLoadFailed(_ message: String) {
        loadState = .failed(message)
    }

    mutating func replaceContent(with text: String) {
        guard text != content else { return }
        content = text
        outline = DocumentOutline.make(
            from: text,
            fallbackTitle: ReadableTitle.from(fileName: url.lastPathComponent)
        )
    }
}

enum ReadableTitle {
    static func from(fileName: String) -> String {
        let base = (fileName as NSString).deletingPathExtension
        let words = base
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "_", with: " ")
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
        guard !words.isEmpty else { return base.isEmpty ? "Untitled" : base }
        let joined = words.joined(separator: " ")
        guard let first = joined.first else { return joined }
        return String(first).uppercased() + String(joined.dropFirst())
    }
}
