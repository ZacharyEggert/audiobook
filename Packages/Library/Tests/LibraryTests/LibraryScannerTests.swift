import Foundation
@testable import Library
import SwiftData
import Testing

/// A temporary library with `multi-mp3` imported (Part 1, Part 2, Part 10).
private struct ScannedLibrary {
    let root = FileManager.default.temporaryDirectory.appending(path: "library-\(UUID())", directoryHint: .isDirectory)
    let container: ModelContainer
    let scanner: LibraryScanner
    let files: LibraryFiles
    let bookID: UUID

    init() async throws {
        container = try LibraryStore.makeContainer(directory: nil)
        let importer = LibraryImporter(modelContainer: container, root: root, availableCapacity: { _ in .max })
        bookID = try #require(try await importer.importItems([fixture("multi-mp3")]).bookIDs.first)
        files = LibraryFiles(root: root)
        scanner = LibraryScanner(modelContainer: container)
    }

    func book(in context: ModelContext) throws -> BookRecord {
        let id = bookID
        return try #require(try context.fetch(FetchDescriptor<BookRecord>(predicate: #Predicate { $0.id == id })).first)
    }

    func url(_ path: String) -> URL {
        files.folder(for: bookID).appending(path: path)
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }
}

@Test func `a file deleted outside the app is reported missing`() async throws {
    let library = try await ScannedLibrary()
    defer { library.remove() }
    try FileManager.default.removeItem(at: library.url("Part 2.mp3"))

    let report = try await library.scanner.scan(files: library.files)

    #expect(report.missing == [library.bookID: ["Part 2.mp3"]])
    #expect(library.files.missingAudio(bookID: library.bookID, audioPaths: ["Part 1.mp3", "Part 2.mp3"]) == ["Part 2.mp3"])
}

@Test func `re-importing a missing file puts it back`() async throws {
    let library = try await ScannedLibrary()
    defer { library.remove() }
    try FileManager.default.removeItem(at: library.url("Part 2.mp3"))

    let stillMissing = try await library.scanner.repair(bookID: library.bookID, with: [fixture("multi-mp3")], files: library.files)

    #expect(stillMissing.isEmpty)
    #expect(FileManager.default.fileExists(atPath: library.url("Part 2.mp3").path))
    #expect(try await library.scanner.scan(files: library.files).missing.isEmpty)
}

@Test func `repairing with unrelated files leaves the file missing`() async throws {
    let library = try await ScannedLibrary()
    defer { library.remove() }
    try FileManager.default.removeItem(at: library.url("Part 2.mp3"))

    let stillMissing = try await library.scanner.repair(bookID: library.bookID, with: [fixture("vbr.mp3")], files: library.files)

    #expect(stillMissing == ["Part 2.mp3"])
}

@Test func `a changed file is probed again and later positions follow their audio`() async throws {
    let library = try await ScannedLibrary()
    defer { library.remove() }
    let context = ModelContext(library.container)
    let before = try library.book(in: context)
    let part = before.orderedFiles[0].duration
    context.insert(BookmarkRecord(bookID: library.bookID, position: 2 * part + 0.5)) // 0.5 s into Part 10
    try context.save()
    try FileManager.default.removeItem(at: library.url("Part 2.mp3"))
    try FileManager.default.copyItem(at: fixture("vbr.mp3"), to: library.url("Part 2.mp3")) // 10 s

    let report = try await library.scanner.scan(files: library.files)

    #expect(report.updatedBookIDs == [library.bookID])
    let fresh = ModelContext(library.container)
    let book = try library.book(in: fresh)
    #expect(abs(book.orderedFiles[1].duration - 10) < 0.1)
    #expect(abs(book.duration - (2 * part + book.orderedFiles[1].duration)) < 0.01)
    let bookmark = try #require(try fresh.fetch(FetchDescriptor<BookmarkRecord>()).first)
    #expect(abs(bookmark.position - (part + book.orderedFiles[1].duration + 0.5)) < 0.01)
}

@Test func `a re-scan refreshes the files' tags but keeps the user's edits`() async throws {
    let library = try await ScannedLibrary()
    defer { library.remove() }
    let context = ModelContext(library.container)
    let book = try library.book(in: context)
    book.title = "Stale"
    book.authors = ["Stale Author"]
    var edits = book.edits
    edits.title = "Mine"
    book.apply(edits)
    try context.save()

    _ = try await library.scanner.scan(files: library.files)

    let fresh = try library.book(in: ModelContext(library.container))
    #expect(fresh.title == "Multi MP3 Fixture")
    #expect(fresh.displayTitle == "Mine")
    #expect(fresh.displayAuthors != ["Stale Author"])
}
