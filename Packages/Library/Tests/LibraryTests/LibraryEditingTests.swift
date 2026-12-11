import Foundation
@testable import Library
import SwiftData
import Testing

/// A temporary library with `multi-mp3` (3 files of `part` ≈ 2 s: Part 1, Part 2, Part 10) and `chapters.m4b` (6 s, 3 chapters).
private struct TestLibrary {
    let root = FileManager.default.temporaryDirectory.appending(path: "library-\(UUID())", directoryHint: .isDirectory)
    let context: ModelContext
    let files: LibraryFiles
    let multi: BookRecord
    let m4b: BookRecord

    init() async throws {
        let container = try LibraryStore.makeContainer(directory: nil)
        let importer = LibraryImporter(modelContainer: container, root: root, availableCapacity: { _ in .max })
        _ = try await importer.importItems([fixture("multi-mp3"), fixture("chapters.m4b")])
        context = ModelContext(container)
        let books = try context.fetch(FetchDescriptor<BookRecord>())
        multi = try #require(books.first { $0.files?.count == 3 })
        m4b = try #require(books.first { $0.files?.count == 1 })
        files = LibraryFiles(root: root)
    }

    /// Each `multi-mp3` file's length; MP3 framing makes it a little over 2 s.
    var part: TimeInterval {
        multi.orderedFiles[0].duration
    }

    func books() throws -> [BookRecord] {
        try context.fetch(FetchDescriptor<BookRecord>())
    }

    func progress(_ bookID: UUID) throws -> [ProgressRecord] {
        try context.fetch(FetchDescriptor<ProgressRecord>(predicate: #Predicate { $0.bookID == bookID }))
    }

    func bookmarks(_ bookID: UUID) throws -> [BookmarkRecord] {
        try context.fetch(FetchDescriptor<BookmarkRecord>(predicate: #Predicate { $0.bookID == bookID }))
    }

    func audioExists(_ book: BookRecord) -> Bool {
        book.orderedFiles
            .allSatisfy { FileManager.default.fileExists(atPath: files.folder(for: book.id).appending(path: $0.relativePath).path) }
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }
}

private func near(_ a: TimeInterval?, _ b: TimeInterval) -> Bool {
    a.map { abs($0 - b) < 0.05 } ?? false
}

// MARK: - Metadata

@Test func `edits are stored as overrides and survive the files' fields changing`() async throws {
    let library = try await TestLibrary()
    defer { library.remove() }
    let book = library.multi
    let probedAuthors = book.authors

    var edits = book.edits
    edits.title = "  My Title "
    edits.narrators = ["Ann", " ", "Bo"]
    edits.series = "Saga"
    edits.seriesIndex = 2
    book.apply(edits)

    #expect(book.override?.title == "My Title")
    #expect(book.override?.authors == nil) // unchanged fields stay with the files
    #expect(book.displayNarrators == ["Ann", "Bo"])
    #expect(book.displaySeries == "Saga")
    #expect(book.displaySeriesIndex == 2)

    book.title = "Re-scanned Title" // as a re-scan does
    book.authors = ["Someone Else"]
    #expect(book.displayTitle == "My Title")
    #expect(book.displayAuthors == ["Someone Else"])
    #expect(probedAuthors != ["Someone Else"])
}

@Test func `editing a field back to the files' value clears its override`() async throws {
    let library = try await TestLibrary()
    defer { library.remove() }
    let book = library.multi
    var edits = book.edits
    edits.title = "Other"
    book.apply(edits)
    edits.title = book.title
    book.apply(edits)
    #expect(book.override?.title == nil)
}

@Test func `clearing the series hides it even when the files name one`() async throws {
    let library = try await TestLibrary()
    defer { library.remove() }
    let book = library.multi
    book.series = "Tagged"
    var edits = book.edits
    edits.series = ""
    book.apply(edits)
    #expect(book.displaySeries == nil)
}

@Test func `a new cover replaces the old one`() async throws {
    let library = try await TestLibrary()
    defer { library.remove() }
    let book = library.multi
    let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    try library.context.setCover(png, for: book, files: library.files)
    let ref = try #require(book.coverRef)
    #expect(ref.hasPrefix("\(book.id.uuidString)/"))
    #expect(ref.hasSuffix(".png"))
    #expect(FileManager.default.fileExists(atPath: library.root.appending(path: ref).path))
}

// MARK: - Reorder

@Test func `reordering keeps position and bookmarks on the same audio`() async throws {
    let library = try await TestLibrary()
    defer { library.remove() }
    let book = library.multi
    let id = book.id
    let part = library.part
    // 0.5 s into Part 2 and Part 10
    library.context.insert(ProgressRecord(bookID: id, position: part + 0.5, deviceID: "a"))
    library.context.insert(BookmarkRecord(bookID: id, position: 2 * part + 0.5))

    try library.context.reorderFiles(of: book, to: [2, 0, 1])

    #expect(book.orderedFiles.map(\.relativePath) == ["Part 10.mp3", "Part 1.mp3", "Part 2.mp3"])
    #expect(book.orderedChapters.map(\.title) == ["Part Ten", "Part One", "Part Two"])
    #expect(try near(library.progress(id).first?.position, 2 * part + 0.5)) // Part 2 is now last
    #expect(try near(library.bookmarks(id).first?.position, 0.5)) // Part 10 is now first
    #expect(near(book.orderedChapters.last?.start, 2 * part))
}

// MARK: - Merge

@Test func `merging moves the audio, position and bookmarks into the primary book`() async throws {
    let library = try await TestLibrary()
    defer { library.remove() }
    let (primary, other) = (library.multi, library.m4b)
    let otherID = other.id, part = library.part, m4bLength = other.duration
    library.context.insert(BookmarkRecord(bookID: otherID, position: 3)) // into "Middle"
    library.context.insert(ProgressRecord(bookID: primary.id, position: 0.5, isFinished: true, updatedAt: .distantPast, deviceID: "a"))
    library.context.insert(ProgressRecord(bookID: otherID, position: 1, isFinished: true, deviceID: "a"))
    library.context.insert(CollectionRecord(name: "Mine", bookIDs: [otherID]))

    try library.context.mergeBooks([other], into: primary, files: library.files)

    #expect(try library.books().map(\.id) == [primary.id])
    #expect(primary.orderedFiles.count == 4)
    #expect(near(primary.duration, 3 * part + m4bLength))
    #expect(primary.orderedChapters.map(\.title).suffix(3) == ["Opening", "Middle", "Ending"])
    #expect(library.audioExists(primary))
    #expect(!FileManager.default.fileExists(atPath: library.files.folder(for: otherID).path))
    let bookmark = try #require(try library.bookmarks(primary.id).first)
    #expect(near(bookmark.position, 3 * part + 3))
    let progress = try library.progress(primary.id)
    #expect(progress.count == 1) // one per device; the newest wins
    #expect(near(progress.first?.position, 3 * part + 1))
    #expect(progress.first?.isFinished == false) // finishing part of a book isn't finishing it
    let collection = try #require(try library.context.fetch(FetchDescriptor<CollectionRecord>()).first)
    #expect(collection.bookIDs == [primary.id])
}

@Test func `merging books with the same file names keeps both files`() async throws {
    let library = try await TestLibrary()
    defer { library.remove() }
    let container = library.context.container
    let importer = LibraryImporter(modelContainer: container, root: library.root, availableCapacity: { _ in .max })
    _ = try await importer.importItems([fixture("multi-mp3")]) // a second copy, same file names
    let copies = try library.books().filter { $0.files?.count == 3 }
    let (primary, other) = try (#require(copies.first), #require(copies.last))

    try library.context.mergeBooks([other], into: primary, files: library.files)

    #expect(Set(primary.orderedFiles.map(\.relativePath)).count == 6)
    #expect(library.audioExists(primary))
}

// MARK: - Split

@Test func `splitting moves the chosen files, with their position and bookmarks, into a new book`() async throws {
    let library = try await TestLibrary()
    defer { library.remove() }
    let book = library.multi
    let id = book.id, part = library.part
    library.context.insert(ProgressRecord(bookID: id, position: 2 * part + 0.5, deviceID: "a")) // in Part 10
    library.context.insert(BookmarkRecord(bookID: id, position: 0.5)) // in Part 1

    library.context.insert(CollectionRecord(name: "Mine", bookIDs: [id, UUID()]))
    let new = try library.context.splitBook(book, fileIndices: [2], files: library.files)

    #expect(book.orderedFiles.map(\.relativePath) == ["Part 1.mp3", "Part 2.mp3"])
    #expect(new.orderedFiles.map(\.relativePath) == ["Part 10.mp3"])
    #expect(new.orderedChapters.map(\.title) == ["Part Ten"])
    #expect(near(new.duration, part))
    #expect(library.audioExists(book))
    #expect(library.audioExists(new))
    #expect(new.displayAuthors == book.displayAuthors)
    #expect(try near(library.progress(new.id).first?.position, 0.5))
    #expect(try library.progress(id).isEmpty)
    #expect(try near(library.bookmarks(id).first?.position, 0.5))
    #expect(try library.context.fetch(FetchDescriptor<CollectionRecord>()).first?.bookIDs.prefix(2) == [id, new.id])
    if let ref = new.coverRef {
        #expect(FileManager.default.fileExists(atPath: library.root.appending(path: ref).path))
    }
}
