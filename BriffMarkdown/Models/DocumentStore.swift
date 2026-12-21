import Foundation
import UniformTypeIdentifiers

enum MarkdownFileSupport {
    static let markdownExtensions = [
        "md", "markdown", "mdown", "mkd", "mkdn", "mdwn", "mdtxt",
    ]
    static let extensions: Set<String> = Set(markdownExtensions + ["txt"])

    /// A single content type per Markdown extension family.
    static var markdownContentTypes: [UTType] {
        var seen = Set<String>()
        var types: [UTType] = []
        for ext in markdownExtensions {
            guard let type = UTType(filenameExtension: ext),
                  seen.insert(type.identifier).inserted else { continue }
            types.append(type)
        }
        return types
    }

    /// Directories that never contain notes worth listing and often contain
    /// thousands of dependency READMEs. Skipping them keeps a folder scan
    /// quick on real project folders.
    static let skippedDirectoryNames: Set<String> = [
        ".git", ".hg", ".svn", ".build", ".next", ".venv",
        "node_modules", "deriveddata", "pods", "__pycache__", "venv",
    ]

    /// 12 MB is far beyond a normal Markdown note and keeps an accidental
    /// selection of a huge plain-text log from blocking the UI.
    static let maximumFileSize = 12_000_000

    static func isSupported(_ url: URL) -> Bool {
        extensions.contains(url.pathExtension.lowercased())
    }

    static var openPanelContentTypes: [UTType] {
        var types: [UTType] = [.plainText]
        for ext in ["md", "markdown", "mdown", "mkd", "mkdn", "mdwn", "txt"] {
            if let type = UTType(filenameExtension: ext), !types.contains(type) {
                types.append(type)
            }
        }
        return types
    }

    static var savePanelContentType: UTType {
        UTType(filenameExtension: "md") ?? .plainText
    }
}

struct DocumentScanResult: Sendable {
    let documents: [MarkdownDocument]
    let failures: [DocumentLoadFailure]
}

struct DocumentLoadFailure: Sendable {
    let url: URL
    let message: String
}

enum DocumentStoreError: LocalizedError, Sendable {
    case notFound(String)
    case notRegularFile(String)
    case notDirectory(String)
    case unsupportedFile(String)
    case fileTooLarge(String, Int)
    case unreadable(String, String)
    case writeFailed(String, String)

    var errorDescription: String? {
        switch self {
        case .notFound(let name):
            return "“\(name)” no longer exists at that location."
        case .notRegularFile(let name):
            return "“\(name)” isn’t a regular file."
        case .notDirectory(let name):
            return "“\(name)” isn’t a folder."
        case .unsupportedFile(let name):
            return "“\(name)” isn’t a Markdown or plain-text file."
        case .fileTooLarge(let name, let limit):
            let megabytes = Double(limit) / 1_000_000
            return "“\(name)” is larger than the \(megabytes.formatted(.number.precision(.fractionLength(0...1)))) MB limit for one document."
        case .unreadable(let name, let detail):
            return "“\(name)” couldn’t be read. \(detail)"
        case .writeFailed(let name, let detail):
            return "“\(name)” couldn’t be saved. \(detail)"
        }
    }
}

/// All disk access for opening files lives here. It is deliberately free of
/// UI state so it can run off the main actor and be tested with temp folders.
enum DocumentStore {
    static func scanFolder(at folder: URL) throws -> DocumentScanResult {
        let manager = FileManager.default
        var isDirectory: ObjCBool = false
        guard manager.fileExists(atPath: folder.path, isDirectory: &isDirectory) else {
            throw DocumentStoreError.notFound(folder.lastPathComponent)
        }
        guard isDirectory.boolValue else {
            throw DocumentStoreError.notDirectory(folder.lastPathComponent)
        }

        let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey,
                                      .contentModificationDateKey, .fileSizeKey]
        guard let enumerator = manager.enumerator(
            at: folder,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            throw DocumentStoreError.unreadable(folder.lastPathComponent,
                                                "The folder couldn’t be enumerated.")
        }

        var candidates: [URL] = []
        for case let item as URL in enumerator {
            try Task.checkCancellation()
            let values = try? item.resourceValues(forKeys: Set(keys))
            if values?.isDirectory == true {
                if MarkdownFileSupport.skippedDirectoryNames.contains(item.lastPathComponent.lowercased()) {
                    enumerator.skipDescendants()
                }
                continue
            }
            if values?.isRegularFile == true, MarkdownFileSupport.isSupported(item) {
                candidates.append(item)
            }
        }

        candidates.sort {
            $0.path.localizedStandardCompare($1.path) == .orderedAscending
        }

        var documents: [MarkdownDocument] = []
        var failures: [DocumentLoadFailure] = []
        for url in candidates {
            try Task.checkCancellation()
            do {
                documents.append(try loadDocument(at: url, relativeTo: folder))
            } catch {
                failures.append(DocumentLoadFailure(url: url,
                                                    message: error.localizedDescription))
            }
        }

        return DocumentScanResult(documents: documents, failures: failures)
    }

    static func loadDocument(at url: URL, relativeTo root: URL? = nil) throws -> MarkdownDocument {
        let standardized = url.standardizedFileURL
        let name = standardized.lastPathComponent
        guard FileManager.default.fileExists(atPath: standardized.path) else {
            throw DocumentStoreError.notFound(name)
        }
        guard MarkdownFileSupport.isSupported(standardized) else {
            throw DocumentStoreError.unsupportedFile(name)
        }

        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
        let values = try? standardized.resourceValues(forKeys: keys)
        if values?.isRegularFile == false {
            throw DocumentStoreError.notRegularFile(name)
        }
        if let size = values?.fileSize, size > MarkdownFileSupport.maximumFileSize {
            throw DocumentStoreError.fileTooLarge(name, MarkdownFileSupport.maximumFileSize)
        }

        let data: Data
        do {
            data = try Data(contentsOf: standardized, options: [.mappedIfSafe])
        } catch {
            throw DocumentStoreError.unreadable(name, error.localizedDescription)
        }

        let text = decode(data: data) ?? ""
        let modified = values?.contentModificationDate ?? Date.distantPast
        let relative = relativePath(of: standardized, from: root)
        return MarkdownDocument(
            url: standardized,
            relativePath: relative,
            modifiedAt: modified,
            content: text
        )
    }

    /// Writes UTF-8 atomically so a crash halfway through a save cannot leave
    /// a half-written note behind.
    static func save(_ text: String, to url: URL) throws {
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            throw DocumentStoreError.writeFailed(url.lastPathComponent, error.localizedDescription)
        }
    }

    static func relativePath(of url: URL, from root: URL?) -> String {
        guard let root else { return url.lastPathComponent }
        let rootPath = root.standardizedFileURL.path
        let filePath = url.standardizedFileURL.path
        if filePath == rootPath {
            return url.lastPathComponent
        }
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        if filePath.hasPrefix(prefix) {
            return String(filePath.dropFirst(prefix.count))
        }
        return url.lastPathComponent
    }

    static func decode(data: Data) -> String? {
        if data.isEmpty { return "" }

        let bytes = [UInt8](data.prefix(4))
        if bytes.starts(with: [0xFF, 0xFE]) || bytes.starts(with: [0xFE, 0xFF]) {
            if let text = String(data: data, encoding: .utf16) { return text }
        }
        if let text = String(data: data, encoding: .utf8) {
            return text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        }
        // UTF-16 is only safe to try when a BOM identified it above. Without a
        // BOM, an even-length Latin-1 file would otherwise decode as CJK junk.
        if let text = String(data: data, encoding: .isoLatin1) { return text }
        return nil
    }
}
