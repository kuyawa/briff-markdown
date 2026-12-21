import Foundation

enum PreviewResourceError: LocalizedError {
    case resourceDirectoryMissing
    case missingResource(String)
    case unreadableResource(String)
    case noFontsInlined

    var errorDescription: String? {
        switch self {
        case .resourceDirectoryMissing:
            return "The Web preview resources aren’t in the app bundle."
        case .missingResource(let name):
            return "The preview resource “\(name)” is missing."
        case .unreadableResource(let name):
            return "The preview resource “\(name)” couldn’t be read."
        case .noFontsInlined:
            return "The KaTeX fonts couldn’t be inlined into the preview."
        }
    }
}

/// Assembles the one-page, fully offline preview document.
///
/// All scripts, the stylesheet and the KaTeX fonts are inlined so the page
/// works from a single `loadHTMLString` call with no file-origin exceptions.
/// The expensive assembly happens once per process.
@MainActor
enum PreviewResources {
    private static var cachedRuntimeHTML: String?

    static func runtimeHTML() throws -> String {
        if let cachedRuntimeHTML { return cachedRuntimeHTML }

        let base = try webDirectory()
        let template = try text(named: "template.html", relativeTo: base)
        let katex = try inlineKatex(base: base)
        let previewCSS = try text(named: "preview.css", relativeTo: base)
        let renderer = try script(named: "vendor/preview-renderer.js", relativeTo: base)
        let mermaid = try script(named: "vendor/mermaid.min.js", relativeTo: base)
        let previewJS = try script(named: "preview.js", relativeTo: base)

        var html = template
        html = html.replacingOccurrences(of: "%%KATEX_CSS%%", with: katex)
        html = html.replacingOccurrences(of: "%%PREVIEW_CSS%%", with: previewCSS)
        html = html.replacingOccurrences(of: "%%RENDERER_JS%%", with: renderer)
        html = html.replacingOccurrences(of: "%%MERMAID_JS%%", with: mermaid)
        html = html.replacingOccurrences(of: "%%PREVIEW_JS%%", with: previewJS)
        cachedRuntimeHTML = html
        return html
    }

    static func resetCacheForTesting() {
        cachedRuntimeHTML = nil
    }

    static func escapeHTML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }

    static func failureHTML(message: String) -> String {
        """
        <!doctype html>
        <html lang="en"><head><meta charset="utf-8"><title>Preview unavailable</title>
        <style>
        body{margin:0;background:#0b1119;color:#e3ecf8;font:15px/1.6 -apple-system,BlinkMacSystemFont,sans-serif;display:grid;min-height:100vh;place-items:center}
        main{max-width:480px;margin:24px;padding:26px 28px;border:1px solid #2d4058;border-radius:14px;background:#111a26}
        h1{font-size:18px;margin:0 0 8px} p{margin:0;color:#b8c8db}
        </style></head><body><main><h1>Preview unavailable</h1><p>\(escapeHTML(message))</p></main></body></html>
        """
    }

    // MARK: - Bundle and conversions

    private static func webDirectory() throws -> URL {
        let candidates: [URL] = [
            Bundle.main.resourceURL?.appendingPathComponent("Web", isDirectory: true),
            Bundle.main.url(forResource: "Web", withExtension: nil),
        ].compactMap { $0 }

        for candidate in candidates {
            let template = candidate.appendingPathComponent("template.html")
            if FileManager.default.fileExists(atPath: template.path) {
                return candidate
            }
        }
        throw PreviewResourceError.resourceDirectoryMissing
    }

    private static func text(named name: String, relativeTo base: URL) throws -> String {
        let url = base.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw PreviewResourceError.missingResource(name)
        }
        do {
            return try String(contentsOf: url, encoding: .utf8)
        } catch {
            throw PreviewResourceError.unreadableResource(name)
        }
    }

    /// A JavaScript file placed inside an inline `<script>` must not contain a
    /// literal closing tag, even in a string or regex.
    private static func script(named name: String, relativeTo base: URL) throws -> String {
        try text(named: name, relativeTo: base)
            .replacingOccurrences(of: "</script", with: "<\\/script", options: .caseInsensitive)
    }

    private static func inlineKatex(base: URL) throws -> String {
        var css = try text(named: "vendor/katex.min.css", relativeTo: base)
        let pattern = #"url\(fonts/([^)]+\.woff2)\)"#
        let regex = try NSRegularExpression(pattern: pattern)
        let source = css as NSString
        let matches = regex.matches(in: css, range: NSRange(location: 0, length: source.length))
        guard !matches.isEmpty else { throw PreviewResourceError.noFontsInlined }

        for match in matches.reversed() {
            let fileName = source.substring(with: match.range(at: 1))
            let fontURL = base
                .appendingPathComponent("vendor", isDirectory: true)
                .appendingPathComponent("katex-fonts", isDirectory: true)
                .appendingPathComponent(fileName)
            guard let data = try? Data(contentsOf: fontURL) else {
                throw PreviewResourceError.missingResource("vendor/katex-fonts/\(fileName)")
            }
            guard let range = Range(match.range, in: css) else { continue }
            let dataURL = "url(data:font/woff2;base64,\(data.base64EncodedString()))"
            css.replaceSubrange(range, with: dataURL)
        }
        return css
    }
}
