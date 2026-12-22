import AppKit
import Foundation
import Observation
import UniformTypeIdentifiers

enum AppTheme: String, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var symbolName: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max"
        case .dark: "moon"
        }
    }

    var next: AppTheme {
        switch self {
        case .system: .light
        case .light: .dark
        case .dark: .system
        }
    }

    var followingName: String { next.displayName }
}

enum ViewMode: String, Sendable {
    case preview
    case edit
}

enum SaveState: Equatable, Sendable {
    case idle
    case saved
    case editing
    case saving
    case failed
}

enum AppAlertKind: Equatable, Sendable {
    case message
    case confirmDefaultMarkdownApp
}

struct AppAlert: Identifiable, Sendable {
    let id = UUID()
    let title: String
    let message: String
    var kind: AppAlertKind = .message
}

/// A one-shot request for the preview web view to scroll an anchor into view.
/// The UUID lets SwiftUI tell a fresh request apart from the previous one.
struct ScrollRequest: Equatable, Sendable {
    let id = UUID()
    let anchor: String
}

@Observable
@MainActor
final class AppModel {
    static let minimumFontSize = 12
    static let maximumFontSize = 24
    static let defaultFontSize = 16

    var documents: [MarkdownDocument] = []
    var selectedDocumentID: UUID?
    var folderURL: URL?
    var mode: ViewMode = .preview
    var theme: AppTheme
    var fontSize: Int
    var isFileSidebarVisible = true
    var searchText = ""
    var isLoadingFolder = false
    var alert: AppAlert?
    var saveState: SaveState = .idle
    var scanFailureCount = 0
    var scrollRequest: ScrollRequest?

    private let defaults: UserDefaults
    private let launchArguments: [String]
    private var didBootstrap = false
    private var autosaveTask: Task<Void, Never>?
    private var scanTask: Task<Void, Never>?
    private var scanToken: UUID?
    private var isSettingDefaultMarkdownApp = false

    private enum DefaultsKey {
        static let theme = "BriffMarkdown.appearance"
        static let fontSize = "BriffMarkdown.fontSize"
        static let lastFolderPath = "BriffMarkdown.lastFolderPath"
        static let lastFolderSelectionPath = "BriffMarkdown.lastFolderSelectionPath"
        static let lastSingleFilePath = "BriffMarkdown.lastSingleFilePath"
        static let lastFolderBookmark = "BriffMarkdown.lastFolderBookmark"
        static let lastSingleFileBookmark = "BriffMarkdown.lastSingleFileBookmark"
    }

    private var securityScopedURLs: [URL] = []

    init(defaults: UserDefaults = .standard, launchArguments: [String]? = nil) {
        self.defaults = defaults
        self.launchArguments = launchArguments ?? CommandLine.arguments
        self.theme = AppTheme(rawValue: defaults.string(forKey: DefaultsKey.theme) ?? "") ?? .system

        let savedSize = defaults.integer(forKey: DefaultsKey.fontSize)
        if savedSize == 0 {
            self.fontSize = Self.defaultFontSize
        } else {
            self.fontSize = min(Self.maximumFontSize, max(Self.minimumFontSize, savedSize))
        }
    }

    // MARK: - Derived state

    var selectedDocument: MarkdownDocument? {
        guard let selectedDocumentID else { return nil }
        return documents.first { $0.id == selectedDocumentID }
    }

    var isLibraryMode: Bool {
        folderURL != nil || documents.count > 1
    }

    var showsFileSidebar: Bool {
        isLibraryMode && isFileSidebarVisible
    }

    var libraryTitle: String {
        folderURL?.lastPathComponent ?? "Open documents"
    }

    var filteredDocuments: [MarkdownDocument] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return documents }
        return documents.filter { document in
            document.title.localizedCaseInsensitiveContains(query)
                || document.fileName.localizedCaseInsensitiveContains(query)
                || document.relativePath.localizedCaseInsensitiveContains(query)
                || document.outline.tags.contains { $0.localizedCaseInsensitiveContains(query) }
                || document.outline.lines.contains { $0.text.localizedCaseInsensitiveContains(query) }
        }
    }

    var hasPendingDocumentLoads: Bool {
        documents.contains { $0.isLoading }
    }

    var isSelectedDocumentReady: Bool {
        selectedDocument?.isLoaded == true
    }

    var canDecreaseFontSize: Bool { fontSize > Self.minimumFontSize }
    var canIncreaseFontSize: Bool { fontSize < Self.maximumFontSize }

    /// A short, human location line used under the filename in the top bar.
    func locationText(for document: MarkdownDocument) -> String {
        if let folderURL {
            let parent = (document.relativePath as NSString).deletingLastPathComponent
            if !parent.isEmpty {
                return "\(folderURL.lastPathComponent) › \(parent)"
            }
            return folderURL.lastPathComponent
        }
        if documents.count > 1 {
            return "Multiple files"
        }
        return document.url.deletingLastPathComponent().lastPathComponent
    }

    // MARK: - Launch

    /// Opens a path supplied on the command line (useful for terminal launches
    /// and UI smoke tests): `--open-path <path>` or `--sample`.
    func bootstrap() {
        guard !didBootstrap else { return }
        didBootstrap = true

        if launchArguments.contains("--sample") {
            openSampleVault()
            return
        }
        if let flag = launchArguments.firstIndex(of: "--open-path"),
           flag + 1 < launchArguments.count {
            let path = (launchArguments[flag + 1] as NSString).expandingTildeInPath
            let url = URL(fileURLWithPath: path).standardizedFileURL
            openDropped([url])
            return
        }
        restoreLastContext()
    }

    private func restoreLastContext() {
        let manager = FileManager.default

        if let data = defaults.data(forKey: DefaultsKey.lastSingleFileBookmark),
           let resolved = Self.resolveBookmark(data) {
            let url = resolved.url.standardizedFileURL
            beginAccessingSecurityScopedResource(url)
            var isDirectory: ObjCBool = false
            if manager.fileExists(atPath: url.path, isDirectory: &isDirectory),
               !isDirectory.boolValue,
               MarkdownFileSupport.isSupported(url),
               openFile(url) {
                return
            }
            defaults.removeObject(forKey: DefaultsKey.lastSingleFileBookmark)
        }

        // Migration from state written before the app was sandboxed.
        if let path = defaults.string(forKey: DefaultsKey.lastSingleFilePath),
           !path.isEmpty {
            let url = URL(fileURLWithPath: path).standardizedFileURL
            var isDirectory: ObjCBool = false
            if manager.fileExists(atPath: url.path, isDirectory: &isDirectory),
               !isDirectory.boolValue,
               MarkdownFileSupport.isSupported(url) {
                beginAccessingSecurityScopedResource(url)
                if openFile(url) { return }
            }
            defaults.removeObject(forKey: DefaultsKey.lastSingleFilePath)
        }

        if let data = defaults.data(forKey: DefaultsKey.lastFolderBookmark),
           let resolved = Self.resolveBookmark(data) {
            let url = resolved.url.standardizedFileURL
            beginAccessingSecurityScopedResource(url)
            var isDirectory: ObjCBool = false
            if manager.fileExists(atPath: url.path, isDirectory: &isDirectory),
               isDirectory.boolValue {
                let selection = defaults.string(forKey: DefaultsKey.lastFolderSelectionPath)
                    .map { URL(fileURLWithPath: $0) }
                openFolder(url, selecting: selection)
                return
            }
            defaults.removeObject(forKey: DefaultsKey.lastFolderBookmark)
        }

        // Migration from state written before the app was sandboxed.
        if let path = defaults.string(forKey: DefaultsKey.lastFolderPath),
           !path.isEmpty {
            let url = URL(fileURLWithPath: path).standardizedFileURL
            var isDirectory: ObjCBool = false
            if manager.fileExists(atPath: url.path, isDirectory: &isDirectory),
               isDirectory.boolValue {
                let selection = defaults.string(forKey: DefaultsKey.lastFolderSelectionPath)
                    .map { URL(fileURLWithPath: $0) }
                beginAccessingSecurityScopedResource(url)
                openFolder(url, selecting: selection)
                return
            }
        }

        clearRememberedContext()
    }

    private func rememberSingleFile(_ url: URL) {
        let file = url.standardizedFileURL
        defaults.set(file.path, forKey: DefaultsKey.lastSingleFilePath)
        defaults.set(file.deletingLastPathComponent().path, forKey: DefaultsKey.lastFolderPath)
        defaults.removeObject(forKey: DefaultsKey.lastFolderSelectionPath)
        if let bookmark = Self.bookmarkData(for: file) {
            defaults.set(bookmark, forKey: DefaultsKey.lastSingleFileBookmark)
        } else {
            defaults.removeObject(forKey: DefaultsKey.lastSingleFileBookmark)
        }
        defaults.removeObject(forKey: DefaultsKey.lastFolderBookmark)
    }

    private func rememberFolder(_ folder: URL, selecting document: MarkdownDocument?) {
        let folder = folder.standardizedFileURL
        defaults.set(folder.path, forKey: DefaultsKey.lastFolderPath)
        if let bookmark = Self.bookmarkData(for: folder) {
            defaults.set(bookmark, forKey: DefaultsKey.lastFolderBookmark)
        } else {
            defaults.removeObject(forKey: DefaultsKey.lastFolderBookmark)
        }
        if let document {
            defaults.set(document.url.standardizedFileURL.path,
                         forKey: DefaultsKey.lastFolderSelectionPath)
        } else {
            defaults.removeObject(forKey: DefaultsKey.lastFolderSelectionPath)
        }
        defaults.removeObject(forKey: DefaultsKey.lastSingleFilePath)
        defaults.removeObject(forKey: DefaultsKey.lastSingleFileBookmark)
    }

    private func clearRememberedContext() {
        defaults.removeObject(forKey: DefaultsKey.lastFolderPath)
        defaults.removeObject(forKey: DefaultsKey.lastFolderSelectionPath)
        defaults.removeObject(forKey: DefaultsKey.lastSingleFilePath)
        defaults.removeObject(forKey: DefaultsKey.lastFolderBookmark)
        defaults.removeObject(forKey: DefaultsKey.lastSingleFileBookmark)
    }

    private static func bookmarkData(for url: URL) -> Data? {
        try? url.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
    }

    private static func resolveBookmark(_ data: Data) -> (url: URL, isStale: Bool)? {
        var isStale = false
        do {
            let url = try URL(
                resolvingBookmarkData: data,
                options: [.withSecurityScope],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )
            return (url, isStale)
        } catch {
            return nil
        }
    }

    private func beginAccessingSecurityScopedResource(_ url: URL) {
        let url = url.standardizedFileURL
        guard !securityScopedURLs.contains(where: {
            $0.standardizedFileURL.path == url.path
        }) else { return }
        if url.startAccessingSecurityScopedResource() {
            securityScopedURLs.append(url)
        }
    }

    private func endAccessingSecurityScopedResources() {
        for url in securityScopedURLs {
            url.stopAccessingSecurityScopedResource()
        }
        securityScopedURLs.removeAll()
    }

    /// Starting point for file panels: the open folder, the current file's
    /// folder, or the last folder the user browsed.
    private var lastUsedDirectoryURL: URL? {
        if let folderURL { return folderURL }
        if let selectedDocument { return selectedDocument.url.deletingLastPathComponent() }
        let manager = FileManager.default
        if let path = defaults.string(forKey: DefaultsKey.lastFolderPath),
           !path.isEmpty {
            var isDirectory: ObjCBool = false
            if manager.fileExists(atPath: path, isDirectory: &isDirectory),
               isDirectory.boolValue {
                return URL(fileURLWithPath: path, isDirectory: true)
            }
        }
        return nil
    }

    // MARK: - Preferences

    func setTheme(_ newTheme: AppTheme) {
        theme = newTheme
        defaults.set(newTheme.rawValue, forKey: DefaultsKey.theme)
    }

    func cycleTheme() {
        setTheme(theme.next)
    }

    func setFontSize(_ newSize: Int) {
        let clamped = min(Self.maximumFontSize, max(Self.minimumFontSize, newSize))
        guard clamped != fontSize else { return }
        fontSize = clamped
        defaults.set(clamped, forKey: DefaultsKey.fontSize)
    }

    func increaseFontSize() { setFontSize(fontSize + 1) }
    func decreaseFontSize() { setFontSize(fontSize - 1) }
    func resetFontSize() { setFontSize(Self.defaultFontSize) }

    func toggleFileSidebar() {
        guard isLibraryMode else { return }
        isFileSidebarVisible.toggle()
    }

    // MARK: - Default Markdown app

    /// Called from the Briff Markdown menu. Nothing changes until the user
    /// confirms the alert it presents.
    func promptToSetDefaultMarkdownApp() {
        let extensions = MarkdownFileSupport.markdownExtensions
            .map { ".\($0)" }
            .joined(separator: ", ")
        alert = AppAlert(
            title: "Set Briff Markdown as the default app?",
            message: "Markdown files (\(extensions)) will open in Briff Markdown. You can change this later in Finder.",
            kind: .confirmDefaultMarkdownApp
        )
    }

    func setDefaultMarkdownApp() {
        guard !isSettingDefaultMarkdownApp else { return }
        isSettingDefaultMarkdownApp = true
        let appURL = Bundle.main.bundleURL
        let types = MarkdownFileSupport.markdownContentTypes
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isSettingDefaultMarkdownApp = false }
            do {
                for type in types {
                    try await NSWorkspace.shared.setDefaultApplication(at: appURL, toOpen: type)
                }
                self.alert = AppAlert(
                    title: "Default app updated",
                    message: "Briff Markdown is now the default app for Markdown files."
                )
            } catch {
                self.alert = AppAlert(
                    title: "Couldn’t set the default app",
                    message: "Briff Markdown couldn’t become the default app for Markdown files. \(error.localizedDescription)"
                )
            }
        }
    }

    // MARK: - Opening

    func openFilePanel() {
        flushAutosave()
        let panel = NSOpenPanel()
        panel.title = "Open Markdown File"
        panel.message = "Choose a Markdown or plain-text file to read or edit."
        panel.prompt = "Open"
        panel.allowedContentTypes = MarkdownFileSupport.openPanelContentTypes
        panel.allowsOtherFileTypes = false
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        if let directory = lastUsedDirectoryURL {
            panel.directoryURL = directory
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        _ = openFile(url)
    }

    func openFolderPanel() {
        flushAutosave()
        let panel = NSOpenPanel()
        panel.title = "Open Folder"
        panel.message = "Choose a folder. Its top-level .md files will appear as thumbnails on the left."
        panel.prompt = "Open Folder"
        panel.allowedContentTypes = [.folder]
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        if let directory = lastUsedDirectoryURL {
            panel.directoryURL = directory
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        openFolder(url)
    }

    /// Presents a save panel for a new Markdown file, starting in the last
    /// folder used if there is one.
    func newDocument() {
        flushAutosave()
        let panel = NSSavePanel()
        panel.title = "New Markdown File"
        panel.message = "Choose a name and location for the new file."
        panel.prompt = "Create"
        panel.allowedContentTypes = [MarkdownFileSupport.savePanelContentType]
        panel.allowsOtherFileTypes = false
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = "Untitled.md"
        panel.isExtensionHidden = false
        if let directory = lastUsedDirectoryURL {
            panel.directoryURL = directory
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        createNewDocument(at: url)
    }

    /// Creates an empty Markdown document and opens it for editing. If the file
    /// belongs to the folder already open, it joins that library; otherwise it
    /// opens as a single file.
    @discardableResult
    func createNewDocument(at rawURL: URL) -> Bool {
        flushAutosave()
        var destination = rawURL.standardizedFileURL
        if destination.pathExtension.isEmpty {
            destination = destination.appendingPathExtension("md")
        }
        guard MarkdownFileSupport.isSupported(destination) else {
            presentError("Couldn’t create “\(destination.lastPathComponent)”",
                         "Use a Markdown file name ending in .md.")
            return false
        }
        beginAccessingSecurityScopedResource(destination)

        do {
            try DocumentStore.save("", to: destination)
        } catch {
            presentError("Couldn’t create “\(destination.lastPathComponent)”",
                         error.localizedDescription)
            return false
        }

        if let folderURL, Self.fileIsDirectlyInFolder(destination, folderURL) {
            openFolder(folderURL, selecting: destination, preferredMode: .edit)
        } else {
            guard openFile(destination) else { return false }
            setMode(.edit)
        }
        return true
    }

    private static func fileIsDirectlyInFolder(_ file: URL, _ folder: URL) -> Bool {
        file.deletingLastPathComponent().standardizedFileURL
            == folder.standardizedFileURL
    }

    func open(url: URL) {
        let standardized = url.standardizedFileURL
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: standardized.path, isDirectory: &isDirectory),
           isDirectory.boolValue {
            openFolder(standardized)
        } else {
            _ = openFile(standardized)
        }
    }

    func openDropped(_ urls: [URL]) {
        let localURLs = urls.filter(\.isFileURL)
        guard !localURLs.isEmpty else { return }

        if localURLs.count == 1 {
            open(url: localURLs[0])
            return
        }

        for url in localURLs {
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
               isDirectory.boolValue {
                openFolder(url.standardizedFileURL)
                return
            }
        }

        let markdownFiles = localURLs
            .filter(MarkdownFileSupport.isSupported)
            .map(\.standardizedFileURL)
        guard !markdownFiles.isEmpty else {
            presentError("Nothing to open",
                         "Drop a Markdown file or a folder of Markdown files.")
            return
        }

        let parents = Set(markdownFiles.map { $0.deletingLastPathComponent().path })
        if parents.count == 1, let parent = markdownFiles.first?.deletingLastPathComponent() {
            openFolder(parent, selecting: markdownFiles[0])
        } else {
            openScatteredFiles(markdownFiles)
        }
    }

    @discardableResult
    func openFile(_ url: URL) -> Bool {
        flushAutosave()
        cancelScan()
        beginAccessingSecurityScopedResource(url)
        do {
            let document = try DocumentStore.loadDocument(at: url, relativeTo: nil)
            documents = [document]
            folderURL = nil
            selectedDocumentID = document.id
            mode = .preview
            searchText = ""
            scanFailureCount = 0
            saveState = .saved
            scrollRequest = nil
            rememberSingleFile(document.url)
            return true
        } catch {
            presentError("Couldn’t open “\(url.lastPathComponent)”", error.localizedDescription)
            return false
        }
    }

    func openFolder(
        _ url: URL,
        selecting preferredSelection: URL? = nil,
        keepViewState: Bool = false,
        preferredMode: ViewMode? = nil
    ) {
        flushAutosave()
        cancelScan()
        beginAccessingSecurityScopedResource(url)

        let folder = url.standardizedFileURL
        let modeAfterLoading = preferredMode ?? (keepViewState ? mode : nil)
        let token = UUID()
        scanToken = token
        isLoadingFolder = true

        scanTask = Task { [weak self] in
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try DocumentStore.scanFolder(at: folder)
                }.value

                guard let self, !Task.isCancelled, self.scanToken == token else { return }
                self.applyScan(
                    result,
                    folder: folder,
                    preferredSelection: preferredSelection,
                    preserveSidebarVisibility: keepViewState
                )
                await self.loadFolderPreviews(token: token, preferredMode: modeAfterLoading)
            } catch is CancellationError {
                return
            } catch {
                guard let self, self.scanToken == token else { return }
                self.isLoadingFolder = false
                self.presentError("Couldn’t open “\(folder.lastPathComponent)”",
                                  error.localizedDescription)
            }
        }
    }

    private func applyScan(
        _ result: DocumentScanResult,
        folder: URL,
        preferredSelection: URL?,
        preserveSidebarVisibility: Bool
    ) {
        isLoadingFolder = false
        documents = result.documents
        folderURL = folder
        scanFailureCount = result.failures.count
        searchText = ""
        // A fresh folder opens the shelf; a refresh keeps the user's choice
        // to have tucked the sidebar away.
        if !preserveSidebarVisibility {
            isFileSidebarVisible = true
        }
        scrollRequest = nil

        let preferredPath = preferredSelection?.standardizedFileURL.path
        let selected = result.documents.first { $0.url.standardizedFileURL.path == preferredPath }
        selectedDocumentID = (selected ?? result.documents.first)?.id
        // Hold off on restoring Edit mode until the first document is loaded.
        mode = .preview
        saveState = result.documents.isEmpty ? .idle : .saved
        rememberFolder(folder, selecting: selected ?? result.documents.first)
    }

    /// Loads the selected placeholder first, then fills the rest of the cards
    /// in asynchronously. Selecting a pending card makes it the next one.
    private func loadFolderPreviews(token: UUID, preferredMode: ViewMode?) async {
        var hasShownFirstDocument = false
        while !Task.isCancelled, scanToken == token {
            guard let id = nextPendingPreviewID else { return }
            let loaded = await loadPreview(for: id, token: token)
            guard !Task.isCancelled, scanToken == token else { return }

            if loaded, selectedDocumentID == id, !hasShownFirstDocument {
                mode = preferredMode ?? .preview
                hasShownFirstDocument = true
            } else if loaded, selectedDocument?.loadState.failureMessage != nil {
                // The originally selected file couldn't be read. Show the
                // first file that did load rather than leaving a dead pane.
                selectedDocumentID = id
                mode = preferredMode ?? .preview
                hasShownFirstDocument = true
            } else if loaded, selectedDocumentID == nil {
                selectedDocumentID = id
                mode = preferredMode ?? .preview
                hasShownFirstDocument = true
            }
        }
    }

    private var nextPendingPreviewID: UUID? {
        if let selected = selectedDocument, selected.isLoading {
            return selected.id
        }
        return documents.first { $0.isLoading }?.id
    }

    @discardableResult
    private func loadPreview(for id: UUID, token: UUID) async -> Bool {
        guard let url = documents.first(where: { $0.id == id })?.url else { return false }
        do {
            let loaded = try await Task.detached(priority: .utility) {
                try DocumentStore.loadDocument(at: url, relativeTo: nil)
            }.value
            guard !Task.isCancelled, scanToken == token,
                  let index = documents.firstIndex(where: { $0.id == id }) else { return false }
            documents[index].applyLoaded(loaded)
            return true
        } catch {
            guard !Task.isCancelled, scanToken == token,
                  let index = documents.firstIndex(where: { $0.id == id }) else { return false }
            documents[index].markLoadFailed(error.localizedDescription)
            scanFailureCount += 1
            return false
        }
    }

    private func openScatteredFiles(_ urls: [URL]) {
        flushAutosave()
        cancelScan()
        for url in urls {
            beginAccessingSecurityScopedResource(url)
        }

        var loaded: [MarkdownDocument] = []
        var failures: [DocumentLoadFailure] = []
        for url in urls {
            do {
                loaded.append(try DocumentStore.loadDocument(at: url, relativeTo: nil))
            } catch {
                failures.append(DocumentLoadFailure(url: url, message: error.localizedDescription))
            }
        }

        guard !loaded.isEmpty else {
            presentError("Couldn’t open the dropped files",
                         failures.first?.message ?? "None of the files could be read.")
            return
        }

        loaded.sort {
            $0.relativePath.localizedStandardCompare($1.relativePath) == .orderedAscending
        }
        // Make duplicate filenames from different folders distinguishable in
        // the sidebar without inventing a common root folder.
        let nameCounts = Dictionary(grouping: loaded, by: \.fileName).mapValues(\.count)
        documents = loaded.map { document in
            guard nameCounts[document.fileName, default: 0] > 1 else { return document }
            let parent = document.url.deletingLastPathComponent().lastPathComponent
            return MarkdownDocument(
                id: document.id,
                url: document.url,
                relativePath: "\(parent)/\(document.fileName)",
                modifiedAt: document.modifiedAt,
                content: document.content,
                savedContent: document.savedContent
            )
        }
        folderURL = nil
        selectedDocumentID = documents.first?.id
        mode = .preview
        searchText = ""
        isFileSidebarVisible = true
        scanFailureCount = failures.count
        saveState = .saved
        scrollRequest = nil
        clearRememberedContext()
    }

    func refreshFolder() {
        guard let folderURL else { return }
        let selection = selectedDocument?.url
        openFolder(folderURL, selecting: selection, keepViewState: true)
    }

    func openSampleVault() {
        do {
            let vault = try SampleVault.prepare()
            openFolder(vault)
        } catch {
            presentError("Couldn’t open the Sample Vault", error.localizedDescription)
        }
    }

    func closeDocument() {
        flushAutosave()
        cancelScan()
        endAccessingSecurityScopedResources()
        documents = []
        folderURL = nil
        selectedDocumentID = nil
        mode = .preview
        searchText = ""
        scanFailureCount = 0
        saveState = .idle
        scrollRequest = nil
    }

    private func cancelScan() {
        scanToken = UUID()
        scanTask?.cancel()
        scanTask = nil
        isLoadingFolder = false
    }

    // MARK: - Selection and mode

    func selectDocument(_ id: UUID, anchor: String? = nil) {
        guard let document = documents.first(where: { $0.id == id }) else { return }
        flushAutosave()
        selectedDocumentID = document.id
        mode = .preview
        if folderURL != nil {
            defaults.set(document.url.standardizedFileURL.path,
                         forKey: DefaultsKey.lastFolderSelectionPath)
        }
        if let anchor, !anchor.isEmpty {
            scrollRequest = ScrollRequest(anchor: anchor)
        } else {
            scrollRequest = nil
        }
    }

    func setMode(_ newMode: ViewMode) {
        if newMode == .edit, !isSelectedDocumentReady { return }
        guard newMode != mode else { return }
        if newMode == .preview { flushAutosave() }
        mode = newMode
    }

    func handleOpenLink(_ href: String, from document: MarkdownDocument) {
        guard let url = URL(string: href)
            ?? URL(string: href, relativeTo: document.url)?.absoluteURL else {
            return
        }
        let scheme = url.scheme?.lowercased() ?? ""
        if ["http", "https", "mailto", "tel"].contains(scheme) {
            NSWorkspace.shared.open(url)
            return
        }

        guard url.isFileURL else {
            NSWorkspace.shared.open(url)
            return
        }

        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let anchor = components?.fragment
        components?.fragment = nil
        guard let cleanURL = components?.url?.standardizedFileURL else { return }

        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: cleanURL.path, isDirectory: &isDirectory) else {
            presentError("Link target not found",
                         "“\(cleanURL.lastPathComponent)” doesn’t exist next to this document.")
            return
        }
        if isDirectory.boolValue {
            openFolder(cleanURL)
            return
        }
        if MarkdownFileSupport.isSupported(cleanURL) {
            if let existing = documents.first(where: {
                $0.url.standardizedFileURL.path == cleanURL.path
            }) {
                selectDocument(existing.id, anchor: anchor)
            } else if openFile(cleanURL), let anchor, !anchor.isEmpty {
                scrollRequest = ScrollRequest(anchor: anchor)
            }
        } else {
            NSWorkspace.shared.open(cleanURL)
        }
    }

    // MARK: - Editing and saving

    func updateSource(for id: UUID, text: String) {
        guard let index = documents.firstIndex(where: { $0.id == id }) else { return }
        guard documents[index].isLoaded else { return }
        guard documents[index].content != text else { return }

        documents[index].replaceContent(with: text)
        if documents[index].isDirty {
            saveState = .editing
            scheduleAutosave(for: id)
        } else {
            autosaveTask?.cancel()
            autosaveTask = nil
            saveState = .saved
        }
    }

    private func scheduleAutosave(for id: UUID) {
        autosaveTask?.cancel()
        autosaveTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(650))
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            _ = self.saveDocument(id)
        }
    }

    @discardableResult
    func saveSelectedNow() -> Bool {
        autosaveTask?.cancel()
        autosaveTask = nil
        guard let id = selectedDocumentID else { return true }
        if self.documents.first(where: { $0.id == id })?.isDirty == true {
            return saveDocument(id)
        }
        saveState = .saved
        return true
    }

    func printDocument() {
        guard isSelectedDocumentReady else { return }
        flushAutosave()
        MarkdownPreviewView.Coordinator.printActiveDocument()
    }

    func flushAutosave() {
        _ = saveSelectedNow()
    }

    @discardableResult
    private func saveDocument(_ id: UUID) -> Bool {
        guard let index = documents.firstIndex(where: { $0.id == id }) else { return false }
        let document = documents[index]
        guard document.isDirty else {
            if selectedDocumentID == id { saveState = .saved }
            return true
        }

        if selectedDocumentID == id { saveState = .saving }
        do {
            try DocumentStore.save(document.content, to: document.url)
            if let latest = documents.firstIndex(where: { $0.id == id }) {
                documents[latest].savedContent = document.content
                documents[latest].modifiedAt = Date()
            }
            if selectedDocumentID == id { saveState = .saved }
            return true
        } catch {
            if selectedDocumentID == id { saveState = .failed }
            presentError("Couldn’t save “\(document.fileName)”", error.localizedDescription)
            return false
        }
    }

    // MARK: - Alerts

    func presentError(_ title: String, _ message: String) {
        alert = AppAlert(title: title, message: message)
    }
}
