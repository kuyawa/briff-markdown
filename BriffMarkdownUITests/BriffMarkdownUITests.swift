import XCTest

final class BriffMarkdownUITests: XCTestCase {
    private var app: XCUIApplication!
    // The UI-test runner is sandboxed for file writes, so fixtures and
    // screenshots live in its temporary directory. build.sh copies them out.
    private static let outputDirectory: URL = {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("BriffMarkdownUITests-Output", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    override func setUpWithError() throws {
        continueAfterFailure = false
        print("MARKDOWN_UI_OUTPUT=\(Self.outputDirectory.path)")
        app = XCUIApplication()
        app.launchEnvironment["MARKDOWN_TEST_SUITE"] = "BriffMarkdown.UITests.\(UUID().uuidString)"
        let isolatedSampleRoot = Self.outputDirectory
            .appendingPathComponent("vault-\(UUID().uuidString)", isDirectory: true)
        let isolatedSampleVault = isolatedSampleRoot
            .appendingPathComponent("Sample Vault", isDirectory: true)
        app.launchEnvironment["MARKDOWN_SAMPLE_VAULT_PATH"] = isolatedSampleVault.path
    }

    override func tearDownWithError() throws {
        app?.terminate()
        app = nil
    }

    // MARK: - Helpers

    private var screensDirectory: URL {
        Self.outputDirectory.appendingPathComponent("screens", isDirectory: true)
    }

    private func launch(_ arguments: [String] = []) {
        app.launchArguments = arguments
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 15))
    }

    private func shot(_ name: String) {
        try? FileManager.default.createDirectory(at: screensDirectory, withIntermediateDirectories: true)
        let png = app.windows.firstMatch.screenshot().pngRepresentation
        let url = screensDirectory.appendingPathComponent(name + ".png")
        do {
            try png.write(to: url)
        } catch {
            XCTFail("Could not save screenshot \(name): \(error)")
        }
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func waitFor(_ element: XCUIElement, _ message: String, timeout: TimeInterval = 12) {
        XCTAssertTrue(element.waitForExistence(timeout: timeout), message)
    }

    private func waitForDisappearance(_ element: XCUIElement, timeout: TimeInterval = 8) {
        let predicate = NSPredicate(format: "exists == false")
        expectation(for: predicate, evaluatedWith: element)
        waitForExpectations(timeout: timeout)
    }

    private func waitForLabel(
        _ label: String,
        on element: XCUIElement,
        timeout: TimeInterval = 8
    ) {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if element.exists && element.label == label { return }
            Thread.sleep(forTimeInterval: 0.12)
        }
        XCTAssertEqual(element.label, label, "Unexpected label for \(element)")
    }

    private func waitForFontSize(_ value: String, timeout: TimeInterval = 6) {
        let element = element("font-controls")
        let expected = "Text size \(value) pixels"
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if element.exists, element.label == expected {
                return
            }
            Thread.sleep(forTimeInterval: 0.12)
        }
        XCTFail("Expected the top bar to report “\(expected)”, found “\(element.label)”")
    }

    private func setTheme(_ name: String) {
        let button = element("theme-cycle")
        waitFor(button, "Theme button should be in the top bar")
        for _ in 0..<3 {
            if button.label == "Appearance: \(name)" { return }
            button.click()
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTAssertEqual(button.label, "Appearance: \(name)")
    }

    private func cardCount() -> Int {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "file-card-")).count
    }

    @discardableResult
    private func waitForCardCount(_ expected: Int, timeout: TimeInterval = 10) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if cardCount() == expected { return true }
            Thread.sleep(forTimeInterval: 0.15)
        }
        return cardCount() == expected
    }

    private func webText(_ text: String) -> XCUIElement {
        app.webViews.staticTexts
            .matching(NSPredicate(
                format: "label == %@ OR title == %@ OR value == %@",
                text, text, text
            ))
            .firstMatch
    }

    // MARK: - Tests

    func testOpenFolderPanelLoadsThumbnailsAndSelectsTheFirstFile() throws {
        let folder = Self.outputDirectory
            .appendingPathComponent("fixtures", isDirectory: true)
            .appendingPathComponent("folder-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "# First note\n\nOpened with the folder panel.".write(
            to: folder.appendingPathComponent("first.md"), atomically: true, encoding: .utf8
        )
        try "# Second note\n\nAnother file.".write(
            to: folder.appendingPathComponent("second.md"), atomically: true, encoding: .utf8
        )
        defer { try? FileManager.default.removeItem(at: folder) }

        launch()
        waitFor(element("welcome-view"), "Welcome should appear")
        element("welcome-open-folder").click()
        Thread.sleep(forTimeInterval: 1.2)
        app.typeKey("g", modifierFlags: [.command, .shift])
        XCTAssertTrue(app.sheets.firstMatch.waitForExistence(timeout: 5),
                      "The folder panel should accept a Go to Folder shortcut")
        app.typeText(folder.path)
        Thread.sleep(forTimeInterval: 0.5)
        app.typeKey(XCUIKeyboardKey.return.rawValue, modifierFlags: [])
        Thread.sleep(forTimeInterval: 1.0)
        if !element("file-sidebar").exists {
            app.typeKey(XCUIKeyboardKey.return.rawValue, modifierFlags: [])
            Thread.sleep(forTimeInterval: 1.5)
        }
        XCTAssertTrue(element("file-sidebar").waitForExistence(timeout: 10))
        XCTAssertTrue(waitForCardCount(2))
        waitFor(webText("First note"), "The first sorted file should be shown in Preview")
        XCTAssertTrue(element("file-card-first.md").isSelected)
        XCTAssertFalse(element("welcome-view").exists)
    }

    func testWelcomeSampleFolderPreviewEditingControlsAndSearch() throws {
        launch()

        let welcome = element("welcome-view")
        waitFor(welcome, "Welcome screen should appear when no file is open")
        waitFor(element("welcome-open-file"), "Welcome should offer Open File")
        waitFor(element("welcome-open-folder"), "Welcome should offer Open Folder")
        waitFor(element("welcome-samples"), "Welcome should offer the Sample Vault")
        XCTAssertFalse(element("mode-preview").isEnabled)
        XCTAssertFalse(element("mode-edit").isEnabled)
        XCTAssertFalse(element("font-increase").isEnabled)
        XCTAssertTrue(element("new-document").isEnabled)
        XCTAssertFalse(element("save-document").isEnabled)
        XCTAssertFalse(element("print-document").isEnabled)
        shot("01-welcome-system")

        setTheme("Light")
        waitForLabel("Appearance: Light", on: element("theme-cycle"))
        shot("02-welcome-light")

        setTheme("Dark")
        waitForLabel("Appearance: Dark", on: element("theme-cycle"))
        shot("03-welcome-dark")

        setTheme("System")
        waitForLabel("Appearance: System", on: element("theme-cycle"))

        element("welcome-samples").click()

        let sidebar = element("file-sidebar")
        waitFor(sidebar, "Sample folder should show the thumbnail sidebar")
        let windowFrame = app.windows.firstMatch.frame
        XCTAssertLessThan(sidebar.frame.midX, windowFrame.midX,
                          "The file sidebar should sit on the left of the workspace")
        XCTAssertFalse(element("sidebar-toggle").exists,
                       "The top bar should no longer carry a sidebar toggle")
        let newDocument = element("new-document")
        let openMenu = element("open-menu")
        let saveDocument = element("save-document")
        let printDocument = element("print-document")
        waitFor(newDocument, "The New button should be in the top bar")
        waitFor(openMenu, "The Open menu should be in the top bar")
        waitFor(saveDocument, "The Save button should be in the top bar")
        waitFor(printDocument, "The Print button should be in the top bar")
        XCTAssertEqual(newDocument.label, "New")
        XCTAssertEqual(openMenu.label, "Open")
        XCTAssertEqual(saveDocument.label, "Save")
        XCTAssertEqual(printDocument.label, "Print")
        XCTAssertGreaterThan(newDocument.frame.minX, sidebar.frame.maxX,
                             "New, Open and Save should sit in the view top bar, not the sidebar lane")
        XCTAssertGreaterThan(newDocument.frame.midX, windowFrame.midX,
                             "New, Open and Save should sit in the fixed right-hand toolbar group")
        XCTAssertLessThanOrEqual(newDocument.frame.maxX, openMenu.frame.minX,
                                 "New should be grouped with Open")
        XCTAssertLessThanOrEqual(openMenu.frame.maxX, saveDocument.frame.minX,
                                 "Save should be grouped with Open")
        XCTAssertTrue(saveDocument.isEnabled, "Save should be available for an open document")
        XCTAssertLessThanOrEqual(saveDocument.frame.maxX, printDocument.frame.minX,
                                 "Print should come immediately after Save")
        XCTAssertTrue(printDocument.isEnabled, "Print should be available for an open document")
        let appBrand = element("app-brand")
        waitFor(appBrand, "The app title should be in the sidebar's top-bar area")
        XCTAssertEqual(appBrand.label, "Briff Markdown")
        XCTAssertLessThanOrEqual(appBrand.frame.maxX, sidebar.frame.maxX,
                                 "The complete Briff Markdown title should fit within the sidebar lane")
        let viewMode = element("mode-preview")
        let editMode = element("mode-edit")
        let fontResizer = element("font-controls")
        XCTAssertEqual(viewMode.label, "View")
        XCTAssertEqual(editMode.label, "Edit")
        XCTAssertGreaterThan(viewMode.frame.midX, windowFrame.midX,
                             "View and Edit should sit in the right-hand toolbar group")
        XCTAssertLessThanOrEqual(editMode.frame.maxX, fontResizer.frame.minX,
                                 "View and Edit should come immediately before the font resizer")
        XCTAssertLessThan(fontResizer.frame.minX - editMode.frame.maxX, 20,
                          "View and Edit should be adjacent to the font resizer")
        XCTAssertLessThanOrEqual(printDocument.frame.maxX, viewMode.frame.minX,
                                 "New, Open, Save and Print should come immediately before View and Edit")
        XCTAssertLessThan(viewMode.frame.minX - printDocument.frame.maxX, 20,
                          "New, Open, Save and Print should be adjacent to View and Edit")
        XCTAssertTrue(waitForCardCount(7), "Sample Vault should have seven thumbnail cards")
        let firstCard = element("file-card-01-welcome.md")
        waitFor(firstCard, "The welcome sample thumbnail should exist")
        XCTAssertTrue(firstCard.isSelected, "The first sorted file should be selected")
        waitFor(webText("Welcome to Briff Markdown"), "The first file should be rendered in Preview")
        element("mode-preview").click()
        Thread.sleep(forTimeInterval: 0.25)
        shot("04-sample-folder-system")

        setTheme("Dark")
        shot("05-sample-folder-dark")

        setTheme("Light")
        shot("06-sample-folder-light")

        // Filter narrows the shelf without losing the rendered preview.
        let search = element("sidebar-search")
        waitFor(search, "File search should be available")
        search.click()
        search.typeText("diagram")
        XCTAssertTrue(waitForCardCount(1), "Searching for diagram should leave one sample")
        waitFor(element("file-card-03-math-and-diagrams.md"), "The math and diagrams file should match")
        shot("07-search-light")
        element("Clear file filter").click()
        XCTAssertTrue(waitForCardCount(7), "Clearing search should restore all cards")

        // Clicking a thumbnail while editing must take the user to the viewer.
        element("mode-edit").click()
        waitFor(element("editor-pane"), "The pencil button should show the editor")
        element("file-card-03-math-and-diagrams.md").click()
        waitFor(webText("Math & diagrams"), "Clicking a thumbnail should show that file in Preview")
        XCTAssertTrue(element("mode-preview").isSelected, "Clicking a thumbnail should select Preview")
        XCTAssertFalse(element("editor-pane").exists)
        element("mode-preview").click()
        Thread.sleep(forTimeInterval: 0.25)
        shot("08-math-preview-light")

        setTheme("Dark")
        element("mode-preview").click()
        let web = app.webViews.firstMatch
        waitFor(web, "Rendered web content should exist")
        web.swipeUp()
        web.swipeUp()
        Thread.sleep(forTimeInterval: 0.8)
        shot("09-math-diagrams-dark")

        element("file-card-04-code-samples.md").click()
        waitFor(webText("Code, with a little colour"), "A second thumbnail should replace the preview")
        element("mode-preview").click()
        Thread.sleep(forTimeInterval: 0.5)
        shot("10-code-samples-dark")

        // The font pair changes both the native editor and the rendered page.
        waitForFontSize("16")
        element("font-increase").click()
        waitForFontSize("17")
        element("mode-preview").click()
        shot("11-larger-text-dark")
        element("font-decrease").click()
        waitForFontSize("16")
        element("mode-preview").click()

        // The max text size is 24 px, and the top bar reflects the limit.
        for _ in 0..<8 {
            element("font-increase").click()
        }
        waitForFontSize("24")
        XCTAssertFalse(element("font-increase").isEnabled, "24 should be the maximum text size")
        for _ in 0..<8 {
            element("font-decrease").click()
        }
        waitForFontSize("16")

        // The left sidebar can be tucked away and brought back by shortcut.
        let fixedActionsX = newDocument.frame.minX
        app.typeKey("s", modifierFlags: [.command, .control])
        waitForDisappearance(sidebar)
        XCTAssertEqual(newDocument.frame.minX, fixedActionsX, accuracy: 1,
                       "New, Open and Save should stay fixed when the sidebar is hidden")
        element("mode-preview").click()
        shot("12-sidebar-hidden-dark")
        app.typeKey("s", modifierFlags: [.command, .control])
        waitFor(sidebar, "The file sidebar should be restorable with the View menu shortcut")

        // The editor gets real focus and shows the selected file's source.
        element("mode-edit").click()
        let editor = element("markdown-editor")
        waitFor(editor, "Edit mode should expose the native text editor")
        Thread.sleep(forTimeInterval: 0.3)
        shot("13-editor-dark")
        XCTAssertTrue(editor.value is String && !(editor.value as? String ?? "").isEmpty)
    }

    func testSingleFileEditPreviewRoundTripAndAutosave() throws {
        let fixtureDirectory = Self.outputDirectory
            .appendingPathComponent("fixtures", isDirectory: true)
            .appendingPathComponent("run-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("Drafts", isDirectory: true)
        try FileManager.default.createDirectory(at: fixtureDirectory, withIntermediateDirectories: true)
        let fixture = fixtureDirectory.appendingPathComponent("Edit UI test.md")
        let original = "# Edit UI test\n\nOriginal paragraph.\n"
        try original.write(to: fixture, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: fixture) }

        launch(["--open-path", fixture.path])

        waitFor(webText("Edit UI test"), "A single file given on the command line should render")
        XCTAssertFalse(element("file-sidebar").exists, "A single file should not show the folder sidebar")
        waitFor(element("mode-preview"), "Preview control should exist for a single file")
        XCTAssertTrue(element("mode-preview").isSelected)
        shot("20-single-file-light")

        element("mode-edit").click()
        let editor = element("markdown-editor")
        waitFor(editor, "The pencil should open the source editor")
        editor.click()
        // Clicking below the last line in a tall text view places the caret at
        // the end; then type a new paragraph.
        editor.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.82)).click()
        app.typeText("\n\nAdded in the UI test.")
        Thread.sleep(forTimeInterval: 0.3)
        shot("21-editor-light")

        element("mode-preview").click()
        waitFor(webText("Added in the UI test."),
                "Edits should appear in Preview after pressing the eye")
        XCTAssertFalse(element("editor-pane").exists)
        shot("22-edited-preview-light")

        let deadline = Date().addingTimeInterval(6)
        var saved = ""
        while Date() < deadline {
            saved = (try? String(contentsOf: fixture, encoding: .utf8)) ?? ""
            if saved.contains("Added in the UI test.") { break }
            Thread.sleep(forTimeInterval: 0.15)
        }
        XCTAssertTrue(saved.contains("Added in the UI test."), "Preview switch should flush the edit to disk")
        XCTAssertTrue(saved.hasPrefix("# Edit UI test"), "The original content should be preserved")

        element("mode-edit").click()
        let reopenedEditor = element("markdown-editor")
        waitFor(reopenedEditor, "The editor should reopen with the saved source")
        XCTAssertTrue((reopenedEditor.value as? String)?.contains("Added in the UI test.") == true)
    }
}
