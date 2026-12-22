import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// Wraps the offline rendered preview for SwiftUI.
///
/// The heavy lifting is done by the site's marked/KaTeX/highlight.js/Mermaid
/// renderer, bundled inside the app. Swift owns the document window, the
/// editing surface, theme and font decisions, link routing and local-image
/// access. The page itself never gets to navigate: links come back to Swift
/// over a message handler and open in the browser, Finder or another note.
struct MarkdownPreviewView: NSViewRepresentable {
    let document: MarkdownDocument
    let isDark: Bool
    let fontSize: Int
    let scrollRequest: ScrollRequest?
    let isVisible: Bool
    let onOpenLink: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> WKWebView {
        context.coordinator.makeWebView()
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.onOpenLink = onOpenLink
        context.coordinator.update(
            document: document,
            isDark: isDark,
            fontSize: fontSize,
            scrollRequest: scrollRequest,
            isVisible: isVisible
        )
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "preview")
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        coordinator.tearDown()
    }

    @MainActor
    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate, WKURLSchemeHandler {
        private struct State: Equatable {
            var documentID: UUID?
            var source = ""
            var baseURL = ""
            var theme = ""
            var fontSize = 0
            var scrollRequest: ScrollRequest?
        }

        private weak var webView: WKWebView?
        private static weak var active: Coordinator?
        private var desired = State()
        private var applied = State()
        private var pageReady = false
        private var applyInFlight = false
        private var isTornDown = false
        private var didAllowInitialNavigation = false
        private var isVisible = false
        private var allowedRoot: URL?
        private var lastHandledScrollRequestID: UUID?
        private var lastRenderError: String?
        private var printOperation: NSPrintOperation?

        var onOpenLink: ((String) -> Void)?

        // MARK: - WKWebView lifecycle

        func makeWebView() -> WKWebView {
            let configuration = WKWebViewConfiguration()
            configuration.websiteDataStore = .nonPersistent()
            configuration.defaultWebpagePreferences.allowsContentJavaScript = true
            configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
            let controller = WKUserContentController()
            controller.add(self, name: "preview")
            configuration.userContentController = controller
            configuration.setURLSchemeHandler(self, forURLScheme: "inkfile")

            let webView = WKWebView(frame: .zero, configuration: configuration)
            webView.navigationDelegate = self
            webView.uiDelegate = self
            webView.allowsBackForwardNavigationGestures = false
            webView.allowsMagnification = false
            webView.underPageBackgroundColor = NSColor(srgbRed: 0.043, green: 0.067, blue: 0.098, alpha: 1)
            webView.setAccessibilityIdentifier("markdown-preview")
            self.webView = webView
            Coordinator.active = self
            loadRuntimePage()
            return webView
        }

        private func loadRuntimePage() {
            guard let webView else { return }
            pageReady = false
            applied = State()
            didAllowInitialNavigation = false
            do {
                let html = try PreviewResources.runtimeHTML()
                webView.loadHTMLString(html, baseURL: nil)
            } catch {
                webView.loadHTMLString(
                    PreviewResources.failureHTML(message: error.localizedDescription),
                    baseURL: nil
                )
            }
        }

        func tearDown() {
            if Coordinator.active === self {
                Coordinator.active = nil
            }
            isTornDown = true
            webView = nil
        }

        /// Prints the rendered preview using the system print panel. The
        /// pending source/theme/font state is applied first so printing from
        /// Edit mode includes the latest edits.
        static func printActiveDocument() {
            active?.printDocument()
        }

        private func printDocument() {
            Task { @MainActor [weak self] in
                guard let self, let webView = self.webView else { return }
                await applyLatestState()
                webView.layoutSubtreeIfNeeded()
                guard let window = webView.window else { return }
                let printInfo = NSPrintInfo.shared.copy() as? NSPrintInfo ?? NSPrintInfo.shared
                printInfo.topMargin = 36
                printInfo.bottomMargin = 36
                printInfo.leftMargin = 36
                printInfo.rightMargin = 36
                let operation = webView.printOperation(with: printInfo)
                printOperation = operation
                operation.showsPrintPanel = true
                operation.showsProgressPanel = true
                // WKWebView needs an asynchronous print operation. Calling
                // run() returns blank pages because WebKit is still paginating.
                operation.runModal(
                    for: window,
                    delegate: self,
                    didRun: #selector(printOperationDidRun(_:success:contextInfo:)),
                    contextInfo: nil
                )
            }
        }

        @objc private func printOperationDidRun(
            _ operation: NSPrintOperation,
            success: Bool,
            contextInfo: UnsafeMutableRawPointer?
        ) {
            if printOperation === operation {
                printOperation = nil
            }
        }

        // MARK: - SwiftUI updates

        func update(
            document: MarkdownDocument,
            isDark: Bool,
            fontSize: Int,
            scrollRequest: ScrollRequest?,
            isVisible: Bool
        ) {
            let folder = document.url
                .deletingLastPathComponent()
                .standardizedFileURL
                .resolvingSymlinksInPath()
            allowedRoot = folder

            let baseURL = folder.absoluteString.hasSuffix("/")
                ? folder.absoluteString
                : folder.absoluteString + "/"
            desired = State(
                documentID: document.id,
                source: document.content,
                baseURL: baseURL,
                theme: isDark ? "dark" : "light",
                fontSize: fontSize,
                scrollRequest: scrollRequest
            )
            self.isVisible = isVisible
            webView?.underPageBackgroundColor = isDark
                ? NSColor(srgbRed: 0.043, green: 0.067, blue: 0.098, alpha: 1)
                : NSColor(srgbRed: 0.961, green: 0.949, blue: 0.925, alpha: 1)

            if pageReady, isVisible {
                scheduleApply()
            }
        }

        private func needsApply() -> Bool {
            if applied.documentID != desired.documentID
                || applied.source != desired.source
                || applied.baseURL != desired.baseURL
                || applied.theme != desired.theme
                || applied.fontSize != desired.fontSize {
                return true
            }
            if let request = desired.scrollRequest,
               request.id != lastHandledScrollRequestID {
                return true
            }
            return false
        }

        private func scheduleApply() {
            guard pageReady, isVisible, !isTornDown, webView != nil else { return }
            if applyInFlight { return }
            applyInFlight = true
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.applyLatestState()
                self.applyInFlight = false
                if self.needsApply(), self.pageReady, self.isVisible, !self.isTornDown {
                    self.scheduleApply()
                }
            }
        }

        private func applyLatestState() async {
            guard let webView else { return }
            let target = desired

            let needsFullRender = applied.documentID != target.documentID
                || applied.source != target.source
                || applied.baseURL != target.baseURL
                || applied.theme != target.theme

            if needsFullRender {
                let scrollToTop = applied.documentID != target.documentID
                let options: [String: Any] = [
                    "baseURL": target.baseURL,
                    "theme": target.theme,
                    "fontSize": target.fontSize,
                    "scrollToTop": scrollToTop,
                ]
                do {
                    _ = try await webView.callAsyncJavaScript(
                        "window.MarkdownPreviewAPI.render(source, options);",
                        arguments: ["source": target.source, "options": options],
                        in: nil,
                        contentWorld: .page
                    )
                    lastRenderError = nil
                } catch {
                    lastRenderError = error.localizedDescription
                    NSLog("Markdown preview render error: %@", error.localizedDescription)
                }
                applied.documentID = target.documentID
                applied.source = target.source
                applied.baseURL = target.baseURL
                applied.theme = target.theme
                applied.fontSize = target.fontSize
            } else if applied.fontSize != target.fontSize {
                do {
                    _ = try await webView.callAsyncJavaScript(
                        "window.MarkdownPreviewAPI.setFontSize(size);",
                        arguments: ["size": target.fontSize],
                        in: nil,
                        contentWorld: .page
                    )
                } catch {
                    NSLog("Markdown preview font update error: %@", error.localizedDescription)
                }
                applied.fontSize = target.fontSize
            }

            if let request = target.scrollRequest,
               request.id != lastHandledScrollRequestID {
                do {
                    _ = try await webView.callAsyncJavaScript(
                        "window.MarkdownPreviewAPI.scrollToAnchor(anchor);",
                        arguments: ["anchor": request.anchor],
                        in: nil,
                        contentWorld: .page
                    )
                } catch {
                    NSLog("Markdown preview scroll error: %@", error.localizedDescription)
                }
                lastHandledScrollRequestID = request.id
                applied.scrollRequest = request
            }
        }

        // MARK: - JS bridge

        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            guard message.name == "preview", let body = message.body as? [String: Any],
                  let type = body["type"] as? String else { return }

            switch type {
            case "ready":
                pageReady = true
                scheduleApply()

            case "open-link":
                if let href = body["href"] as? String, !href.isEmpty {
                    onOpenLink?(href)
                }

            case "copy":
                if let text = body["text"] as? String, !text.isEmpty {
                    let pasteboard = NSPasteboard.general
                    pasteboard.clearContents()
                    pasteboard.setString(text, forType: .string)
                }

            case "error":
                let description = body["message"] as? String ?? "Unknown preview error"
                let detail = body["detail"] as? String ?? ""
                NSLog("Markdown preview: %@ %@", description, detail)

            default:
                break
            }
        }

        // MARK: - Navigation policy

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
        ) {
            if !didAllowInitialNavigation {
                didAllowInitialNavigation = true
                decisionHandler(.allow)
                return
            }

            decisionHandler(.cancel)
            if navigationAction.navigationType == .linkActivated,
               let url = navigationAction.request.url,
               url.scheme != "about" {
                onOpenLink?(url.absoluteString)
            }
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if let url = navigationAction.request.url, url.scheme != "about" {
                onOpenLink?(url.absoluteString)
            }
            return nil
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            loadRuntimePage()
        }

        // MARK: - Local image scheme (inkfile://asset?path=…)

        func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
            guard let url = urlSchemeTask.request.url,
                  url.scheme == "inkfile",
                  let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
                  let rawPath = components.queryItems?.first(where: { $0.name == "path" })?.value,
                  !rawPath.isEmpty else {
                failSchemeTask(urlSchemeTask, reason: "Malformed local image request.")
                return
            }

            guard let root = allowedRoot else {
                failSchemeTask(urlSchemeTask, reason: "No document folder is available.")
                return
            }

            let fileURL = URL(fileURLWithPath: rawPath)
                .standardizedFileURL
                .resolvingSymlinksInPath()
            let rootPath = root.path.hasSuffix("/") ? root.path : root.path + "/"
            guard fileURL.path.hasPrefix(rootPath) else {
                failSchemeTask(urlSchemeTask, reason: "The image is outside this document’s folder.")
                return
            }

            let data: Data
            do {
                data = try Data(contentsOf: fileURL, options: [.mappedIfSafe])
            } catch {
                failSchemeTask(urlSchemeTask, reason: "The image couldn’t be read.")
                return
            }

            let mime = UTType(filenameExtension: fileURL.pathExtension)?.preferredMIMEType
                ?? "application/octet-stream"
            let response = URLResponse(
                url: url,
                mimeType: mime,
                expectedContentLength: data.count,
                textEncodingName: nil
            )
            urlSchemeTask.didReceive(response)
            urlSchemeTask.didReceive(data)
            urlSchemeTask.didFinish()
        }

        func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {
            // Data is served synchronously above, so there is no in-flight read
            // to cancel.
        }

        private func failSchemeTask(_ task: WKURLSchemeTask, reason: String) {
            let error = NSError(
                domain: "MarkdownPreview",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: reason]
            )
            task.didFailWithError(error)
        }
    }
}
