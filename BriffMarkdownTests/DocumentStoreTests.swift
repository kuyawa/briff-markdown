import XCTest
@testable import BriffMarkdown

final class DocumentStoreTests: XCTestCase {
    private func makeTemporaryFolder() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("MarkdownDocumentStoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: url)
        }
        return url
    }

    private func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    private func library() throws -> (root: URL, alpha: URL, beta: URL) {
        let root = try makeTemporaryFolder()
        let alpha = root.appendingPathComponent("alpha.md")
        let beta = root.appendingPathComponent("nested/beta.markdown")
        try write("# Alpha\n\nFirst paragraph.", to: alpha)
        try write("# Zeta\n\nLast paragraph.", to: root.appendingPathComponent("zeta.md"))
        try write("# Notes\n\nA plain-text file.", to: root.appendingPathComponent("notes.txt"))
        try write("# Beta\n\nNested note.", to: beta)
        try write("# Hidden", to: root.appendingPathComponent(".hidden.md"))
        try write("# Dependency readme", to: root.appendingPathComponent("node_modules/pkg/README.md"))
        try write("not markdown", to: root.appendingPathComponent("image.png"))
        return (root, alpha, beta)
    }

    func testScanFolderListsOnlyTopLevelMarkdownFilesAsPlaceholders() throws {
        let (root, _, _) = try library()

        let result = try DocumentStore.scanFolder(at: root)

        XCTAssertEqual(result.documents.map(\.relativePath), ["alpha.md", "zeta.md"])
        XCTAssertTrue(result.failures.isEmpty)
        XCTAssertTrue(result.documents.allSatisfy(\.isLoading))
        XCTAssertTrue(result.documents.allSatisfy { $0.content.isEmpty && $0.outline.lines.isEmpty })
        XCTAssertEqual(result.documents.first?.outline.title, "Alpha")
        XCTAssertEqual(result.documents.map(\.fileName), ["alpha.md", "zeta.md"])
    }

    func testLoadSingleFileUsesFileNameAsFallbackTitleAndHasNoRelativeParents() throws {
        let (root, alpha, _) = try library()
        let document = try DocumentStore.loadDocument(at: alpha, relativeTo: nil)

        XCTAssertEqual(document.relativePath, "alpha.md")
        XCTAssertEqual(document.title, "Alpha")
        XCTAssertFalse(document.url.path.hasPrefix(root.path + "/nested"))
        XCTAssertFalse(document.isDirty)
    }

    func testUnsupportedAndMissingFilesReturnReadableErrors() throws {
        let root = try makeTemporaryFolder()
        let image = root.appendingPathComponent("picture.png")
        try Data([1, 2, 3]).write(to: image)

        XCTAssertThrowsError(try DocumentStore.loadDocument(at: image)) { error in
            guard case DocumentStoreError.unsupportedFile = error else {
                return XCTFail("Expected unsupportedFile, got \(error)")
            }
        }

        XCTAssertThrowsError(
            try DocumentStore.loadDocument(at: root.appendingPathComponent("missing.md"))
        ) { error in
            guard case DocumentStoreError.notFound = error else {
                return XCTFail("Expected notFound, got \(error)")
            }
        }
    }

    func testBOMIsRemovedAndLegacyEncodingStillDecodes() {
        var bom = Data([0xEF, 0xBB, 0xBF])
        bom.append(Data("# Hello".utf8))
        XCTAssertEqual(DocumentStore.decode(data: bom), "# Hello")

        let latin1 = Data([0x23, 0x20, 0x43, 0x61, 0x66, 0xE9]) // "# Café" in Latin-1
        XCTAssertEqual(DocumentStore.decode(data: latin1), "# Café")
        XCTAssertEqual(DocumentStore.decode(data: Data()), "")
    }

    func testFilesLargerThanTheLimitAreRejectedWithoutReadingThem() throws {
        let root = try makeTemporaryFolder()
        let file = root.appendingPathComponent("huge.md")
        FileManager.default.createFile(atPath: file.path, contents: nil)
        let handle = try FileHandle(forWritingTo: file)
        try handle.truncate(atOffset: UInt64(MarkdownFileSupport.maximumFileSize + 1))
        try handle.close()

        XCTAssertThrowsError(try DocumentStore.loadDocument(at: file)) { error in
            guard case DocumentStoreError.fileTooLarge = error else {
                return XCTFail("Expected fileTooLarge, got \(error)")
            }
        }
    }

    func testSavingWritesUTF8Text() throws {
        let root = try makeTemporaryFolder()
        let file = root.appendingPathComponent("note.md")
        try DocumentStore.save("# Héllo → world\n", to: file)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "# Héllo → world\n")
    }
}
