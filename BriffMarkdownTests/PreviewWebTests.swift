import AppKit
import WebKit
import XCTest
@testable import BriffMarkdown

@MainActor
final class PreviewWebTests: XCTestCase {
    private let richSource = """
        # Web preview check

        A paragraph with **bold**, `inline code`, and a [link](https://example.com/path).

        > [!WARNING]
        > Watch **this** carefully.

        | Column | Value |
        | :--- | ---: |
        | One | 1 |
        | Two | 2 |

        - [x] Done
        - [ ] Open

        ```swift
        let answer = 42
        ```

        Inline $x^2$ and a footnote.[^1]

        $$
        \\int_0^1 x\\,dx = \\frac{1}{2}
        $$

        ```mermaid
        flowchart LR
          A[Start] --> B[Finish]
        ```

        ![Tiny test image](pixel.svg)

        [^1]: The footnote text.
        """

    private func makeDirectory() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("MarkdownPreviewWebTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let svg = """
            <svg xmlns="http://www.w3.org/2000/svg" width="40" height="20" viewBox="0 0 40 20">
              <rect width="40" height="20" fill="#ee3348"/>
            </svg>
            """
        try svg.write(to: root.appendingPathComponent("pixel.svg"),
                      atomically: true, encoding: .utf8)
        return root
    }

    @discardableResult
    private func waitForTruth(
        _ expression: String,
        in webView: WKWebView,
        timeout: TimeInterval = 15,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if let value = try? await webView.evaluateJavaScript("Boolean(\(expression))") {
                if let number = value as? NSNumber, number.boolValue {
                    return true
                }
            }
            try? await Task.sleep(for: .milliseconds(100))
        } while Date() < deadline

        let diagnostics = (try? await webView.evaluateJavaScript("""
            JSON.stringify({
              root: document.getElementById('markdown-root')?.innerText?.slice(0, 300),
              status: window.MarkdownPreviewAPI?.getStatus?.(),
              errors: [...document.querySelectorAll('.mermaid-error')].map(e => e.innerText),
              codes: [...document.querySelectorAll('.code-frame')].map(e => e.innerText),
              images: [...document.querySelectorAll('img')].map(i => ({src: i.src, w: i.naturalWidth, h: i.naturalHeight}))
            })
            """)) ?? "no diagnostics"
        XCTFail("Timed out waiting for \(expression). \(diagnostics)", file: file, line: line)
        return false
    }

    func testPreviewRendersEveryFeatureFromTheAgentRoute() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let document = MarkdownDocument(
            url: directory.appendingPathComponent("web-test.md"),
            relativePath: "web-test.md",
            modifiedAt: Date(),
            content: richSource
        )
        let coordinator = MarkdownPreviewView.Coordinator()
        let webView = coordinator.makeWebView()
        webView.frame = NSRect(x: 0, y: 0, width: 1000, height: 900)
        defer {
            webView.configuration.userContentController.removeScriptMessageHandler(forName: "preview")
            webView.stopLoading()
            coordinator.tearDown()
        }
        coordinator.update(
            document: document,
            isDark: false,
            fontSize: 16,
            scrollRequest: nil,
            isVisible: true
        )

        let headingShown = await waitForTruth(
            "document.querySelector('.markdown-body h1')?.textContent === 'Web preview check'",
            in: webView
        )
        guard headingShown else { return }

        await waitForTruth("document.querySelectorAll('blockquote.markdown-alert-warning').length === 1", in: webView)
        await waitForTruth("document.querySelector('.markdown-alert-warning .markdown-alert-title')?.textContent === 'Warning'", in: webView)
        await waitForTruth("document.querySelectorAll('.katex').length >= 2", in: webView)
        await waitForTruth("document.querySelectorAll('.katex-display').length === 1", in: webView)
        await waitForTruth("document.querySelectorAll('.table-wrap table').length === 1", in: webView)
        await waitForTruth("document.querySelectorAll('.table-wrap th').length === 2", in: webView)
        await waitForTruth("document.querySelectorAll('.code-frame').length === 1", in: webView)
        await waitForTruth("document.querySelectorAll('.code-frame .hljs-keyword').length >= 1", in: webView)
        await waitForTruth("document.querySelectorAll('li.task-list-item input[type=checkbox]').length === 2", in: webView)
        await waitForTruth("document.querySelector('li.task-list-item input[type=checkbox]')?.checked === true", in: webView)
        await waitForTruth("document.querySelector('.footnotes') !== null", in: webView)
        await waitForTruth("document.querySelector('sup a[href^=\"#fn-\"]')?.textContent === '1'", in: webView)
        await waitForTruth("document.querySelectorAll('figure.md-figure figcaption').length === 1", in: webView)
        await waitForTruth("document.querySelector('img')?.naturalWidth === 40", in: webView)
        await waitForTruth("document.querySelectorAll('pre.mermaid svg').length === 1", in: webView, timeout: 20)
        await waitForTruth("document.querySelectorAll('pre.mermaid.mermaid-error').length === 0", in: webView)

        // Source order and content survive the port.
        await waitForTruth("document.body.innerText.includes('The footnote text.')", in: webView)
        await waitForTruth("document.body.innerText.includes('let answer = 42')", in: webView)
    }

    func testThemeLinkAndFontUpdatesReachThePage() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let document = MarkdownDocument(
            url: directory.appendingPathComponent("links.md"),
            relativePath: "links.md",
            modifiedAt: Date(),
            content: "# Theme check\n\nA [link](https://example.com/path) and some text.\n"
        )
        let coordinator = MarkdownPreviewView.Coordinator()
        let webView = coordinator.makeWebView()
        webView.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
        defer {
            webView.configuration.userContentController.removeScriptMessageHandler(forName: "preview")
            webView.stopLoading()
            coordinator.tearDown()
        }
        coordinator.update(
            document: document,
            isDark: false,
            fontSize: 16,
            scrollRequest: nil,
            isVisible: true
        )
        guard await waitForTruth(
            "document.querySelector('.markdown-body h1')?.textContent === 'Theme check'",
            in: webView
        ) else { return }

        coordinator.update(
            document: document,
            isDark: true,
            fontSize: 20,
            scrollRequest: nil,
            isVisible: true
        )
        await waitForTruth("document.documentElement.dataset.theme === 'dark'", in: webView)
        await waitForTruth(
            "getComputedStyle(document.documentElement).getPropertyValue('--content-size').trim() === '20px'",
            in: webView
        )

        coordinator.update(
            document: document,
            isDark: true,
            fontSize: 23,
            scrollRequest: nil,
            isVisible: true
        )
        await waitForTruth(
            "getComputedStyle(document.documentElement).getPropertyValue('--content-size').trim() === '23px'",
            in: webView
        )

        let linkExpectation = expectation(description: "A rendered link is sent back to Swift")
        coordinator.onOpenLink = { href in
            XCTAssertEqual(href, "https://example.com/path")
            linkExpectation.fulfill()
        }
        _ = try await webView.evaluateJavaScript("document.querySelector('.markdown-body a').click()")
        await fulfillment(of: [linkExpectation], timeout: 4)
    }

    func testEmptyPreviewShowsTheEmptyState() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let document = MarkdownDocument(
            url: directory.appendingPathComponent("empty.md"),
            relativePath: "empty.md",
            modifiedAt: Date(),
            content: "   \n"
        )
        let coordinator = MarkdownPreviewView.Coordinator()
        let webView = coordinator.makeWebView()
        defer {
            webView.configuration.userContentController.removeScriptMessageHandler(forName: "preview")
            webView.stopLoading()
            coordinator.tearDown()
        }
        coordinator.update(
            document: document,
            isDark: false,
            fontSize: 16,
            scrollRequest: nil,
            isVisible: true
        )
        await waitForTruth("document.getElementById('empty-state')?.hidden === false", in: webView)
        await waitForTruth("document.getElementById('markdown-root')?.hidden === true", in: webView)
    }
}
