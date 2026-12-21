import AppKit
import Foundation
import Observation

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

struct AppAlert: Identifiable, Sendable {
    let id = UUID()
    let title: String
    let message: String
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

    private enum DefaultsKey {
        static let theme = "BriffMarkdown.appearance"
        static let fontSize = "BriffMarkdown.fontSize"
    }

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
        }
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
        guard panel.runModal() == .OK, let url = panel.url else { return }
        _ = openFile(url)
    }

    func openFolderPanel() {
        flushAutosave()
        let panel = NSOpenPanel()
        panel.title = "Open Folder"
        panel.message = "Choose a folder. Every Markdown file inside it will appear as a thumbnail on the left."
        panel.prompt = "Open Folder"
        panel.allowedContentTypes = [.folder]
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        openFolder(url)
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
            return true
        } catch {
            presentError("Couldn’t open “\(url.lastPathComponent)”", error.localizedDescription)
            return false
        }
    }

    func openFolder(
        _ url: URL,
        selecting preferredSelection: URL? = nil,
        keepViewState: Bool = false
    ) {
        flushAutosave()
        cancelScan()

        let folder = url.standardizedFileURL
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
                    keepViewState: keepViewState ? self.mode : nil
                )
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
        keepViewState: ViewMode?
    ) {
        isLoadingFolder = false
        documents = result.documents
        folderURL = folder
        scanFailureCount = result.failures.count
        searchText = ""
        // A fresh folder opens the shelf; a refresh keeps the user's choice
        // to have tucked the sidebar away.
        if keepViewState == nil {
            isFileSidebarVisible = true
        }
        scrollRequest = nil

        let preferredPath = preferredSelection?.standardizedFileURL.path
        let selected = result.documents.first { $0.url.standardizedFileURL.path == preferredPath }
        selectedDocumentID = (selected ?? result.documents.first)?.id
        mode = keepViewState ?? .preview
        saveState = result.documents.isEmpty ? .idle : .saved
    }

    private func openScatteredFiles(_ urls: [URL]) {
        flushAutosave()
        cancelScan()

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
        if let anchor, !anchor.isEmpty {
            scrollRequest = ScrollRequest(anchor: anchor)
        } else {
            scrollRequest = nil
        }
    }

    func setMode(_ newMode: ViewMode) {
        if newMode == .edit, selectedDocument == nil { return }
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
