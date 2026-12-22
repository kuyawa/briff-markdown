import AppKit
import XCTest
@testable import BriffMarkdown

@MainActor
final class AppModelTests: XCTestCase {
    private func makeDefaults() -> (defaults: UserDefaults, suite: String) {
        let suite = "BriffMarkdownTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return (defaults, suite)
    }

    private func makeModel(
        defaults: UserDefaults? = nil,
        launchArguments: [String] = []
    ) -> AppModel {
        let resolvedDefaults: UserDefaults
        if let defaults {
            resolvedDefaults = defaults
        } else {
            resolvedDefaults = makeDefaults().defaults
        }
        return AppModel(defaults: resolvedDefaults, launchArguments: launchArguments)
    }

    private func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    private func makeLibrary() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("MarkdownAppModelTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: root)
        }
        try write("# Alpha\n\nFirst paragraph.", to: root.appendingPathComponent("alpha.md"))
        try write("# Zeta\n\nLast paragraph.", to: root.appendingPathComponent("zeta.md"))
        try write("# Notes\n\nA plain-text file.", to: root.appendingPathComponent("notes.txt"))
        try write("# Beta\n\nNested note.", to: root.appendingPathComponent("nested/beta.markdown"))
        try write("# Hidden", to: root.appendingPathComponent(".hidden.md"))
        try write("# Dependency", to: root.appendingPathComponent("node_modules/pkg/README.md"))
        return root
    }

    private func waitForScan(_ model: AppModel, timeout: TimeInterval = 5) async {
        let deadline = Date().addingTimeInterval(timeout)
        while (model.isLoadingFolder || model.hasPendingDocumentLoads) && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertFalse(model.isLoadingFolder, "Folder scan did not finish within \(timeout)s")
        XCTAssertFalse(model.hasPendingDocumentLoads,
                       "Folder previews did not finish loading within \(timeout)s")
    }

    @discardableResult
    private func waitUntil(
        timeout: TimeInterval = 4,
        _ condition: @escaping () -> Bool
    ) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(25))
        }
        return condition()
    }

    func testOpenFolderShowsThumbnailsAndShowsTheFirstSortedFile() async throws {
        let root = try makeLibrary()
        let model = makeModel()

        model.openFolder(root)
        await waitForScan(model)

        XCTAssertEqual(
            model.documents.map(\.relativePath),
            ["alpha.md", "zeta.md"]
        )
        XCTAssertTrue(model.documents.allSatisfy(\.isLoaded))
        XCTAssertEqual(model.selectedDocument?.relativePath, "alpha.md")
        XCTAssertEqual(model.mode, .preview)
        XCTAssertTrue(model.isLibraryMode)
        XCTAssertTrue(model.showsFileSidebar)
        XCTAssertNil(model.alert)
        XCTAssertEqual(model.saveState, .saved)
    }

    func testPlaceholderCannotBeEditedUntilItsContentLoads() {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("MarkdownPlaceholder-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("unloaded.md")
        let placeholder = MarkdownDocument(
            placeholderAt: url,
            relativePath: "unloaded.md",
            modifiedAt: Date()
        )
        let model = makeModel()
        model.documents = [placeholder]
        model.selectedDocumentID = placeholder.id

        XCTAssertTrue(model.hasPendingDocumentLoads)
        XCTAssertFalse(model.isSelectedDocumentReady)

        model.setMode(.edit)
        XCTAssertEqual(model.mode, .preview)

        model.updateSource(for: placeholder.id, text: "# Replacement")
        XCTAssertEqual(model.selectedDocument?.content, "")
        XCTAssertEqual(model.selectedDocument?.isDirty, false)
    }

    func testOpeningASingleFileHidesTheLibrarySidebar() async throws {
        let root = try makeLibrary()
        let defaults = makeDefaults()
        defer { defaults.defaults.removePersistentDomain(forName: defaults.suite) }
        let model = makeModel(defaults: defaults.defaults)

        let didOpen = model.openFile(root.appendingPathComponent("alpha.md"))

        XCTAssertTrue(didOpen)
        XCTAssertEqual(model.documents.count, 1)
        XCTAssertEqual(model.selectedDocument?.relativePath, "alpha.md")
        XCTAssertTrue(model.folderURL == nil)
        XCTAssertFalse(model.isLibraryMode)
        XCTAssertFalse(model.showsFileSidebar)
        XCTAssertEqual(model.mode, .preview)

        model.setMode(.edit)
        XCTAssertEqual(model.mode, .edit)

        model.closeDocument()
        XCTAssertTrue(model.documents.isEmpty)
        XCTAssertNil(model.selectedDocumentID)
        XCTAssertNil(model.folderURL)
        XCTAssertEqual(model.mode, .preview)
        XCTAssertEqual(model.saveState, .idle)
    }

    func testClickingAThumbnailAlwaysReturnsToPreview() async throws {
        let root = try makeLibrary()
        let model = makeModel()
        model.openFolder(root)
        await waitForScan(model)

        model.searchText = "zeta"
        XCTAssertEqual(model.filteredDocuments.map(\.relativePath), ["zeta.md"])

        let zeta = try XCTUnwrap(model.filteredDocuments.first)
        model.setMode(.edit)
        model.selectDocument(zeta.id)

        XCTAssertEqual(model.selectedDocumentID, zeta.id)
        XCTAssertEqual(model.mode, .preview)
        XCTAssertEqual(model.selectedDocument?.title, "Zeta")
        XCTAssertEqual(model.searchText, "zeta")
        XCTAssertNil(model.scrollRequest)
    }

    func testAutosaveWritesTheEditedSourceAfterTheDebounce() async throws {
        let root = try makeLibrary()
        let model = makeModel()
        model.openFolder(root)
        await waitForScan(model)
        let id = try XCTUnwrap(model.selectedDocumentID)
        let alphaURL = root.appendingPathComponent("alpha.md")
        let changed = "# Alpha\n\nChanged and saved automatically."

        model.setMode(.edit)
        model.updateSource(for: id, text: changed)

        XCTAssertTrue(model.selectedDocument?.isDirty == true)
        XCTAssertEqual(model.saveState, .editing)

        let finished = await waitUntil(timeout: 5) {
            model.selectedDocument?.isDirty == false && model.saveState == .saved
        }
        XCTAssertTrue(finished)
        XCTAssertEqual(try String(contentsOf: alphaURL, encoding: .utf8), changed)
        XCTAssertEqual(model.selectedDocument?.content, changed)
    }

    func testSelectingAnotherFileFlushesPendingEditsAndSwitchesToPreview() async throws {
        let root = try makeLibrary()
        let model = makeModel()
        model.openFolder(root)
        await waitForScan(model)
        let alphaID = try XCTUnwrap(model.selectedDocumentID)
        let zeta = try XCTUnwrap(model.documents.first { $0.relativePath == "zeta.md" })
        let changed = "# Alpha\n\nSaved before moving on."

        model.setMode(.edit)
        model.updateSource(for: alphaID, text: changed)
        model.selectDocument(zeta.id)

        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("alpha.md"),
                                  encoding: .utf8), changed)
        XCTAssertEqual(model.selectedDocument?.relativePath, "zeta.md")
        XCTAssertEqual(model.mode, .preview)
        XCTAssertFalse(model.documents.first { $0.id == alphaID }!.isDirty)
    }

    func testSwitchingBackToPreviewFlushesEdits() async throws {
        let root = try makeLibrary()
        let model = makeModel()
        model.openFolder(root)
        await waitForScan(model)
        let id = try XCTUnwrap(model.selectedDocumentID)
        let changed = "# Alpha\n\nChanged just before preview."

        model.updateSource(for: id, text: changed)
        model.setMode(.edit)
        model.setMode(.preview)

        XCTAssertEqual(model.mode, .preview)
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("alpha.md"),
                                  encoding: .utf8), changed)
        XCTAssertEqual(model.saveState, .saved)
    }

    func testRefreshPreservesSelectionAndEditModeAndFindsNewFiles() async throws {
        let root = try makeLibrary()
        let model = makeModel()
        model.openFolder(root)
        await waitForScan(model)
        model.setMode(.edit)
        model.toggleFileSidebar()
        XCTAssertFalse(model.showsFileSidebar)

        try write("# A newly added note\n\nFresh.", to: root.appendingPathComponent("aa-new.md"))
        model.refreshFolder()
        await waitForScan(model)

        XCTAssertEqual(model.documents.count, 3)
        XCTAssertEqual(model.documents.first?.relativePath, "aa-new.md")
        XCTAssertEqual(model.selectedDocument?.relativePath, "alpha.md")
        XCTAssertEqual(model.mode, .edit)
        XCTAssertFalse(model.showsFileSidebar)
    }

    func testDroppingSeveralFilesFromOneFolderOpensTheirFolderAndSelectsTheDroppedFile() async throws {
        let root = try makeLibrary()
        let model = makeModel()
        let zeta = root.appendingPathComponent("zeta.md")
        let notes = root.appendingPathComponent("notes.txt")

        model.openDropped([zeta, notes])
        await waitForScan(model)

        XCTAssertEqual(model.documents.count, 2)
        XCTAssertEqual(model.selectedDocument?.relativePath, "zeta.md")
        XCTAssertEqual(model.folderURL?.standardizedFileURL, root.standardizedFileURL)
    }

    func testDroppingFilesFromDifferentFoldersMakesAMultiFileLibrary() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("MarkdownDroppedFiles-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let one = root.appendingPathComponent("one/one.md")
        let two = root.appendingPathComponent("two/two.md")
        try write("# One", to: one)
        try write("# Two", to: two)
        let model = makeModel()

        model.openDropped([two, one])

        XCTAssertEqual(model.documents.map(\.relativePath), ["one.md", "two.md"])
        XCTAssertEqual(model.selectedDocument?.relativePath, "one.md")
        XCTAssertNil(model.folderURL)
        XCTAssertTrue(model.isLibraryMode)
        XCTAssertTrue(model.showsFileSidebar)
        XCTAssertEqual(model.mode, .preview)
    }

    func testEmptyFolderIsAValidLibraryWithNoSelection() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("MarkdownEmptyFolder-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let model = makeModel()

        model.openFolder(root)
        await waitForScan(model)

        XCTAssertTrue(model.documents.isEmpty)
        XCTAssertNil(model.selectedDocumentID)
        XCTAssertEqual(model.folderURL?.standardizedFileURL, root.standardizedFileURL)
        XCTAssertTrue(model.showsFileSidebar)
        XCTAssertEqual(model.mode, .preview)
        XCTAssertEqual(model.saveState, .idle)
    }

    func testUnsortedSourceFolderIsSearchedByTitlePathAndTag() async throws {
        let root = try makeLibrary()
        let model = makeModel()
        model.openFolder(root)
        await waitForScan(model)

        model.searchText = "zeta"
        XCTAssertEqual(model.filteredDocuments.map(\.fileName), ["zeta.md"])

        model.searchText = "did not match"
        XCTAssertTrue(model.filteredDocuments.isEmpty)

        model.searchText = "  "
        XCTAssertEqual(model.filteredDocuments.count, 2)
    }

    func testFontAndThemePreferencesClampAndPersist() {
        let pair = makeDefaults()
        defer { pair.defaults.removePersistentDomain(forName: pair.suite) }
        let model = makeModel(defaults: pair.defaults)

        XCTAssertEqual(model.theme, .system)
        XCTAssertEqual(model.fontSize, 16)
        XCTAssertTrue(model.canIncreaseFontSize)

        model.cycleTheme()
        XCTAssertEqual(model.theme, .light)
        model.cycleTheme()
        XCTAssertEqual(model.theme, .dark)
        model.cycleTheme()
        XCTAssertEqual(model.theme, .system)
        model.setTheme(.dark)

        model.increaseFontSize()
        XCTAssertEqual(model.fontSize, 17)
        model.setFontSize(100)
        XCTAssertEqual(AppModel.maximumFontSize, 24)
        XCTAssertEqual(model.fontSize, AppModel.maximumFontSize)
        XCTAssertFalse(model.canIncreaseFontSize)
        model.setFontSize(-100)
        XCTAssertEqual(model.fontSize, AppModel.minimumFontSize)
        XCTAssertFalse(model.canDecreaseFontSize)
        model.resetFontSize()
        XCTAssertEqual(model.fontSize, AppModel.defaultFontSize)

        let reloaded = makeModel(defaults: pair.defaults)
        XCTAssertEqual(reloaded.theme, .dark)
        XCTAssertEqual(reloaded.fontSize, AppModel.defaultFontSize)
    }

    func testStoredFontSizeAbove24IsClampedWhenLoaded() {
        let pair = makeDefaults()
        defer { pair.defaults.removePersistentDomain(forName: pair.suite) }
        pair.defaults.set(30, forKey: "BriffMarkdown.fontSize")

        let model = makeModel(defaults: pair.defaults)

        XCTAssertEqual(model.fontSize, 24)
        XCTAssertFalse(model.canIncreaseFontSize)
        model.decreaseFontSize()
        XCTAssertEqual(model.fontSize, 23)
        XCTAssertTrue(model.canIncreaseFontSize)
    }

    func testLastWindowCloseTerminatesTheApp() {
        let delegate = AppDelegate()
        XCTAssertTrue(delegate.applicationShouldTerminateAfterLastWindowClosed(NSApplication.shared))
    }

    func testDefaultMarkdownHandlerCoversMarkdownExtensionsOnly() {
        XCTAssertEqual(MarkdownFileSupport.markdownExtensions,
                       ["md", "markdown", "mdown", "mkd", "mkdn", "mdwn", "mdtxt"])
        XCTAssertFalse(MarkdownFileSupport.markdownExtensions.contains("txt"))
        XCTAssertTrue(MarkdownFileSupport.extensions.contains("txt"))
    }

    func testDefaultMarkdownMenuActionAsksForConfirmation() {
        let pair = makeDefaults()
        defer { pair.defaults.removePersistentDomain(forName: pair.suite) }
        let model = makeModel(defaults: pair.defaults)

        XCTAssertNil(model.alert)
        model.promptToSetDefaultMarkdownApp()

        XCTAssertEqual(model.alert?.kind, .confirmDefaultMarkdownApp)
        XCTAssertEqual(model.alert?.title, "Set Briff Markdown as the default app?")
        XCTAssertTrue(model.alert?.message.contains(".mdtxt") == true)
        XCTAssertTrue(model.alert?.message.contains("You can change this later in Finder") == true)
    }

    func testBootstrapOpensAPathSuppliedForTerminalLaunch() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("MarkdownLaunchPath-\(UUID().uuidString).md")
        try write("# Launched note\n\nOpened from a command-line path.", to: root)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let model = makeModel(launchArguments: ["BriffMarkdown", "--open-path", root.path])

        model.bootstrap()

        XCTAssertEqual(model.documents.count, 1)
        XCTAssertEqual(model.selectedDocument?.title, "Launched note")
    }

    func testReopeningRestoresTheLastFolderAndSelectedFile() async throws {
        let root = try makeLibrary()
        let pair = makeDefaults()
        defer { pair.defaults.removePersistentDomain(forName: pair.suite) }
        let firstRun = makeModel(defaults: pair.defaults)
        firstRun.openFolder(root)
        await waitForScan(firstRun)
        let zeta = try XCTUnwrap(firstRun.documents.first { $0.relativePath == "zeta.md" })
        firstRun.selectDocument(zeta.id)
        XCTAssertNotNil(pair.defaults.data(forKey: "BriffMarkdown.lastFolderBookmark"))
        pair.defaults.removeObject(forKey: "BriffMarkdown.lastFolderPath")

        let secondRun = makeModel(defaults: pair.defaults)
        secondRun.bootstrap()
        await waitForScan(secondRun)

        XCTAssertEqual(secondRun.folderURL?.standardizedFileURL.path,
                       root.standardizedFileURL.path)
        XCTAssertEqual(secondRun.documents.count, 2)
        XCTAssertEqual(secondRun.selectedDocument?.relativePath, "zeta.md")
        XCTAssertEqual(secondRun.mode, .preview)
    }

    func testReopeningRestoresTheLastSingleFileWithoutTheFolderList() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("MarkdownLastFile-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        try write("# First\n\nOne file.", to: root.appendingPathComponent("first.md"))
        let file = root.appendingPathComponent("second.md")
        try write("# Second\n\nThe file to restore.", to: file)
        let pair = makeDefaults()
        defer { pair.defaults.removePersistentDomain(forName: pair.suite) }

        let firstRun = makeModel(defaults: pair.defaults)
        XCTAssertTrue(firstRun.openFile(file))
        XCTAssertEqual(firstRun.documents.count, 1)
        XCTAssertNotNil(pair.defaults.data(forKey: "BriffMarkdown.lastSingleFileBookmark"))
        pair.defaults.removeObject(forKey: "BriffMarkdown.lastSingleFilePath")
        pair.defaults.removeObject(forKey: "BriffMarkdown.lastFolderPath")

        let secondRun = makeModel(defaults: pair.defaults)
        secondRun.bootstrap()

        XCTAssertEqual(secondRun.documents.map(\.url).map(\.standardizedFileURL.path),
                       [file.standardizedFileURL.path])
        XCTAssertNil(secondRun.folderURL)
        XCTAssertFalse(secondRun.isLibraryMode)
    }

    func testCreatingANewFileInsideTheOpenFolderAddsItAndOpensEditMode() async throws {
        let root = try makeLibrary()
        let pair = makeDefaults()
        defer { pair.defaults.removePersistentDomain(forName: pair.suite) }
        let model = makeModel(defaults: pair.defaults)
        model.openFolder(root)
        await waitForScan(model)

        let requested = root.appendingPathComponent("new-note")
        let created = requested.appendingPathExtension("md")
        XCTAssertTrue(model.createNewDocument(at: requested))
        await waitForScan(model)

        XCTAssertEqual(model.folderURL?.standardizedFileURL.path, root.standardizedFileURL.path)
        XCTAssertEqual(model.documents.count, 3)
        XCTAssertEqual(model.selectedDocument?.url.standardizedFileURL.path,
                       created.standardizedFileURL.path)
        XCTAssertEqual(model.mode, .edit)
        XCTAssertEqual(try String(contentsOf: created, encoding: .utf8), "")
    }

    func testCreatingANewFileOutsideTheOpenFolderOpensAsASingleFileInEditMode() throws {
        let root = try makeLibrary()
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent("MarkdownNewFile-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: destination) }
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let model = makeModel()
        XCTAssertTrue(model.openFile(root.appendingPathComponent("alpha.md")))
        let newFile = destination.appendingPathComponent("new-note.md")

        XCTAssertTrue(model.createNewDocument(at: newFile))

        XCTAssertEqual(model.documents.count, 1)
        XCTAssertEqual(model.selectedDocument?.url.standardizedFileURL.path,
                       newFile.standardizedFileURL.path)
        XCTAssertNil(model.folderURL)
        XCTAssertEqual(model.mode, .edit)
        XCTAssertTrue(FileManager.default.fileExists(atPath: newFile.path))
    }

    func testUnsupportedFileShowsAnAlertInsteadOfChangingTheWorkspace() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("MarkdownUnsupported-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("picture.png")
        try Data([1, 2, 3]).write(to: file)
        let model = makeModel()

        let opened = model.openFile(file)

        XCTAssertFalse(opened)
        XCTAssertTrue(model.documents.isEmpty)
        XCTAssertEqual(model.alert?.title, "Couldn’t open “picture.png”")
        XCTAssertNotNil(model.alert?.message)
    }
}
