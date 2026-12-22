import XCTest
@testable import BriffMarkdown

final class DocumentOutlineTests: XCTestCase {
    private let richSample = """
        # The sample title

        First paragraph with **bold text** and a [link](https://example.com).

        > [!WARNING]
        > Read this before continuing.

        | Name | Value |
        | :--- | ---: |
        | One | 1 |

        - [x] Finished task
        - [ ] Open task

        ```swift
        let answer = 42
        ```

        Inline math $x^2$ and a footnote.[^1]

        ```mermaid
        flowchart LR
          A --> B
        ```

        [^1]: The footnote text.
        """

    func testOutlineExtractsTitleFirstLinesAndFeatureTags() {
        let outline = DocumentOutline.make(from: richSample, fallbackTitle: "Fallback")

        XCTAssertEqual(outline.title, "The sample title")
        XCTAssertEqual(outline.lines.first?.kind, .paragraph)
        XCTAssertEqual(outline.lines.first?.text,
                       "First paragraph with bold text and a link.")
        XCTAssertEqual(outline.lines.count, DocumentOutline.maxLines)
        XCTAssertTrue(outline.tags.contains("Mermaid"))
        XCTAssertTrue(outline.tags.contains("Math"))
        XCTAssertTrue(outline.tags.contains("Table"))
        XCTAssertTrue(outline.tags.contains("Tasks"))
        XCTAssertTrue(outline.tags.contains("Footnotes"))
        XCTAssertTrue(outline.tags.contains("Alerts"))
        XCTAssertGreaterThan(outline.wordCount, 10)
        XCTAssertEqual(outline.characterCount, richSample.count)
        XCTAssertGreaterThanOrEqual(outline.readingMinutes, 1)
    }

    func testCodeWithoutMermaidIsTaggedCodeAndMermaidReplacesCode() {
        let code = DocumentOutline.make(from: "```swift\nlet x = 1\n```", fallbackTitle: "Code")
        XCTAssertTrue(code.tags.contains("Code"))
        XCTAssertFalse(code.tags.contains("Mermaid"))

        let mermaid = DocumentOutline.make(
            from: "# Chart\n\n```mermaid\nflowchart LR\nA --> B\n```",
            fallbackTitle: "Chart"
        )
        XCTAssertTrue(mermaid.tags.contains("Mermaid"))
        XCTAssertFalse(mermaid.tags.contains("Code"))
        XCTAssertEqual(mermaid.lines.first?.kind, .diagram)
    }

    func testHeadingsAndParagraphsInsideFencesAreNotTreatedAsProse() {
        let outline = DocumentOutline.make(
            from: "```markdown\n# Not the document title\n\nSome text.\n```\n\n# Real title",
            fallbackTitle: "Fallback"
        )
        XCTAssertEqual(outline.title, "Real title")
        XCTAssertEqual(outline.lines.first?.kind, .code)
        XCTAssertTrue(outline.lines.first?.text.contains("Not the document title") == true)
    }

    func testEmptyAndPlainDocuments() {
        let empty = DocumentOutline.make(from: "   \n\n", fallbackTitle: "Empty note")
        XCTAssertEqual(empty.title, "Empty note")
        XCTAssertTrue(empty.lines.isEmpty)
        XCTAssertEqual(empty.wordCount, 0)
        XCTAssertEqual(empty.readingMinutes, 0)

        let plain = DocumentOutline.make(from: "Just a plain sentence.", fallbackTitle: "Plain")
        XCTAssertEqual(plain.title, "Plain")
        XCTAssertEqual(plain.lines.first?.text, "Just a plain sentence.")
        XCTAssertEqual(plain.wordCount, 4)
    }

    func testVeryLongPreviewLinesAreShortened() {
        let source = "# Title\n\n" + String(repeating: "word ", count: 100)
        let outline = DocumentOutline.make(from: source, fallbackTitle: "Long")
        XCTAssertLessThanOrEqual(outline.lines.first?.text.count ?? 0,
                                 DocumentOutline.maxLineLength)
        XCTAssertTrue(outline.lines.first?.text.hasSuffix("…") == true)
    }

    func testReadableTitleFromFileName() {
        XCTAssertEqual(ReadableTitle.from(fileName: "my-first_note.md"), "My first note")
        XCTAssertEqual(ReadableTitle.from(fileName: "README.md"), "README")
        XCTAssertEqual(ReadableTitle.from(fileName: "a.md"), "A")
    }

    func testBundledSamplesAreAllMarkdownAndWelcomeIsFirst() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("BriffMarkdown/Resources/Samples", isDirectory: true)
        let result = try DocumentStore.scanFolder(at: root)

        XCTAssertEqual(result.documents.count, 7)
        XCTAssertEqual(result.documents.first?.relativePath, "01-welcome.md")
        XCTAssertTrue(result.documents.contains { $0.relativePath == "keyboard-shortcuts.md" })
        XCTAssertTrue(result.documents.contains { $0.relativePath == "03-math-and-diagrams.md" })
        XCTAssertTrue(result.documents.allSatisfy { !$0.relativePath.contains("/") })
        XCTAssertTrue(result.documents.allSatisfy(\.isLoading))
        XCTAssertTrue(result.failures.isEmpty)

        let loaded = try result.documents.map {
            try DocumentStore.loadDocument(at: $0.url, relativeTo: root)
        }
        XCTAssertTrue(loaded.first?.outline.tags.contains("Mermaid") == true)
        XCTAssertTrue(loaded.allSatisfy { $0.outline.wordCount > 0 })
    }
}
