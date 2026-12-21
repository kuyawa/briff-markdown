import XCTest
@testable import BriffMarkdown

@MainActor
final class PreviewResourcesTests: XCTestCase {
    func testRuntimeDocumentInlinesScriptsStylesAndFonts() throws {
        PreviewResources.resetCacheForTesting()
        let html = try PreviewResources.runtimeHTML()

        XCTAssertGreaterThan(html.count, 1_000_000)
        XCTAssertTrue(html.contains("Content-Security-Policy"))
        XCTAssertTrue(html.contains("window.MDPreviewRenderer"))
        XCTAssertTrue(html.contains("window.MarkdownPreviewAPI"))
        XCTAssertTrue(html.contains("window.mermaid"))
        XCTAssertTrue(html.contains("data:font/woff2;base64,"))
        XCTAssertTrue(html.contains("markdown-alert-warning"))
        XCTAssertTrue(html.contains("inkfile://asset?path="))
        XCTAssertTrue(html.contains("THE_WEB_RENDERER_SHOULD_BE_SELF_CONTAINED") == false)
        XCTAssertFalse(html.contains("%%KATEX_CSS%%"))
        XCTAssertFalse(html.contains("%%PREVIEW_CSS%%"))
        XCTAssertFalse(html.contains("%%RENDERER_JS%%"))
        XCTAssertFalse(html.contains("%%MERMAID_JS%%"))
        XCTAssertFalse(html.contains("%%PREVIEW_JS%%"))
    }

    func testRuntimeDocumentIsCachedAndCanBeRebuilt() throws {
        PreviewResources.resetCacheForTesting()
        let first = try PreviewResources.runtimeHTML()
        let second = try PreviewResources.runtimeHTML()
        XCTAssertEqual(first, second)

        PreviewResources.resetCacheForTesting()
        let rebuilt = try PreviewResources.runtimeHTML()
        XCTAssertEqual(first, rebuilt)
    }

    func testFailurePageEscapesUntrustedText() {
        let html = PreviewResources.failureHTML(message: "<script>alert('x')</script> & more")
        XCTAssertFalse(html.contains("<script>alert"))
        XCTAssertTrue(html.contains("&lt;script&gt;alert(&#39;x&#39;)&lt;/script&gt; &amp; more"))
    }
}
