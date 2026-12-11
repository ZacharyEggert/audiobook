import AudiobookCore
import Foundation
import SwiftData

/// The metadata the user can edit, as shown.
public struct MetadataEdits: Equatable, Sendable {
    public var title: String
    public var authors: [String]
    public var narrators: [String]
    /// Empty hides the series.
    public var series: String
    public var seriesIndex: Double?
    public var summary: String

    public init(
        title: String, authors: [String], narrators: [String], series: String, seriesIndex: Double?, summary: String,
    ) {
        self.title = title
        self.authors = authors
        self.narrators = narrators
        self.series = series
        self.seriesIndex = seriesIndex
        self.summary = summary
    }
}

public extension BookRecord {
    /// The displayed metadata, to start editing from.
    var edits: MetadataEdits {
        MetadataEdits(
            title: displayTitle, authors: displayAuthors, narrators: displayNarrators, series: displaySeries ?? "",
            seriesIndex: displaySeriesIndex, summary: displaySummary ?? "",
        )
    }

    /// Keeps each edited field as an override, so a re-scan that rewrites the files' fields doesn't undo it (PLAN §3.5).
    /// A field edited back to the files' value drops its override. A blank title keeps the files' title.
    /// ponytail: clearing the series index can't hide the files' index; it only matters while a series shows
    func apply(_ edits: MetadataEdits) {
        func names(_ list: [String]) -> [String] {
            list.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        }
        func trimmed(_ text: String) -> String {
            text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let override = override ?? MetadataOverride()
        self.override = override
        let title = trimmed(edits.title)
        override.title = title.isEmpty || title == self.title ? nil : title
        let authors = names(edits.authors)
        override.authors = authors == self.authors ? nil : authors
        let narrators = names(edits.narrators)
        override.narrators = narrators == self.narrators ? nil : narrators
        let series = trimmed(edits.series)
        override.series = series == (self.series ?? "") ? nil : series
        override.seriesIndex = edits.seriesIndex == seriesIndex ? nil : edits.seriesIndex
        let summary = trimmed(edits.summary)
        override.summary = summary == (self.summary ?? "") ? nil : summary
    }
}

/// Fields to set on many books at once. Nil leaves a field as each book has it.
public struct BulkEdits: Equatable, Sendable {
    public var authors: [String]?
    public var narrators: [String]?
    /// Empty clears the series.
    public var series: String?
    /// Number the books 1…n in the order given, when setting a series.
    public var numbersSeries: Bool

    public init(authors: [String]? = nil, narrators: [String]? = nil, series: String? = nil, numbersSeries: Bool = false) {
        self.authors = authors
        self.narrators = narrators
        self.series = series
        self.numbersSeries = numbersSeries
    }
}

public extension [BookRecord] {
    /// Sets `bulk`'s fields on every book, as overrides (see `BookRecord.apply`).
    func apply(_ bulk: BulkEdits) {
        for book in self {
            var edits = book.edits
            edits.authors = bulk.authors ?? edits.authors
            edits.narrators = bulk.narrators ?? edits.narrators
            edits.series = bulk.series ?? edits.series
            book.apply(edits)
        }
        if bulk.numbersSeries, bulk.series?.trimmingCharacters(in: .whitespaces).isEmpty == false {
            numberSeries()
        }
    }

    /// Numbers the books 1…n in this order, as overrides, so a re-scan keeps the order.
    func numberSeries() {
        for (position, book) in enumerated() {
            var edits = book.edits
            edits.seriesIndex = Double(position + 1)
            book.apply(edits)
        }
    }
}

public extension ModelContext {
    /// Makes `image` (JPEG or PNG) the book's cover. A new file name each time, so cached sizes rebuild.
    func setCover(_ image: Data, for book: BookRecord, files: LibraryFiles) throws {
        let isPNG = image.starts(with: [0x89, 0x50, 0x4E, 0x47])
        let name = "cover-\(UUID().uuidString.prefix(8)).\(isPNG ? "png" : "jpg")"
        let folder = files.folder(for: book.id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try image.write(to: folder.appending(path: name))
        let old = book.coverRef
        book.coverRef = "\(book.id.uuidString)/\(name)"
        try save()
        let prefix = "\(book.id.uuidString)/"
        if let old, old.hasPrefix(prefix + "cover-") { // only replace our own picks, never the files' art
            try? FileManager.default.removeItem(at: folder.appending(path: String(old.dropFirst(prefix.count))))
        }
    }

    /// Puts the book's files in `order`, positions in the current order. Chapters, position and bookmarks follow the audio.
    func reorderFiles(of book: BookRecord, to order: [Int]) throws {
        let old = book.book
        let new = old.rearranged(files: order.map { old.files[$0] })
        book.lay(out: new, in: self)
        try remap(from: [old], to: [new])
        try save()
    }

    /// Moves `others`' files to the end of `primary`, which keeps its metadata and cover, then deletes `others`.
    /// Positions, bookmarks, listening history and collections move to `primary`.
    /// ponytail: files moved before a failed save aren't moved back; the books then show them as missing
    func mergeBooks(_ others: [BookRecord], into primary: BookRecord, files: LibraryFiles) throws {
        let others = others.filter { $0.id != primary.id }
        guard !others.isEmpty else { return }
        let fileManager = FileManager.default
        let destination = files.folder(for: primary.id)
        let base = primary.book
        var taken = Set(base.files.map(\.relativePath))
        var combined = base.files
        var sources: [Book] = []
        for other in others {
            let book = other.book
            sources.append(book)
            let folder = files.folder(for: other.id)
            for file in book.files {
                var path = file.relativePath, number = 2
                while taken.contains(path) {
                    path = "Part \(number)/\(file.relativePath)"
                    number += 1
                }
                taken.insert(path)
                try Self.move(folder.appending(path: file.relativePath), to: destination.appending(path: path))
                combined.append(AudioFile(id: file.id, relativePath: path, duration: file.duration, format: file.format))
            }
        }
        let merged = base.rearranged(files: combined, adding: sources)
        primary.lay(out: merged, in: self)
        try remap(from: [base] + sources, to: [merged])
        try collapseProgress(of: primary.id)

        try reassign(Set(others.map(\.id)), to: primary.id)
        for other in others {
            delete(other)
        }
        try save()
        for other in others {
            try? fileManager.removeItem(at: files.folder(for: other.id))
        }
    }

    /// Moves the files at `fileIndices` (in the current order) into a new book with the same metadata and cover.
    /// Position and bookmarks in those files go with them.
    /// - Returns: The new book.
    func splitBook(_ book: BookRecord, fileIndices: Set<Int>, files: LibraryFiles) throws -> BookRecord {
        let old = book.book
        guard !fileIndices.isEmpty, fileIndices.count < old.files.count else { throw SplitError() }
        let fileManager = FileManager.default
        let id = UUID()
        let source = files.folder(for: book.id)
        let destination = files.folder(for: id)
        let moving = old.files.enumerated().filter { fileIndices.contains($0.offset) }.map(\.element)
        let staying = old.files.enumerated().filter { !fileIndices.contains($0.offset) }.map(\.element)
        for file in moving {
            try Self.move(source.appending(path: file.relativePath), to: destination.appending(path: file.relativePath))
        }
        var coverRef: String?
        if let ref = book.coverRef, ref.hasPrefix("\(book.id.uuidString)/") {
            let relative = String(ref.dropFirst(book.id.uuidString.count + 1))
            let target = destination.appending(path: relative)
            try? fileManager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            if (try? fileManager.copyItem(at: source.appending(path: relative), to: target)) != nil {
                coverRef = "\(id.uuidString)/\(relative)"
            }
        }

        let remaining = old.rearranged(files: staying)
        var split = old.rearranged(files: moving)
        split.id = id
        let record = BookRecord(
            id: id, title: book.title, authors: book.authors, narrators: book.narrators, series: book.series,
            seriesIndex: book.seriesIndex, summary: book.summary, year: book.year, genre: book.genre, publisher: book.publisher,
            coverRef: coverRef,
        )
        insert(record)
        record.apply(book.edits)
        record.override?.title = "\(book.displayTitle), Part 2"
        book.lay(out: remaining, in: self)
        record.lay(out: split, in: self)
        try remap(from: [old], to: [remaining, split])
        for collection in try fetch(FetchDescriptor<CollectionRecord>()) {
            if let index = collection.bookIDs.firstIndex(of: book.id) { // the new book sits right after its source
                collection.bookIDs.insert(id, at: index + 1)
            }
        }
        try save()
        return record
    }

    /// One progress record per device for a merged book: the newest, unfinished since the book grew. Merging gives
    /// each device a record per source book, and a stale one could otherwise win later.
    private func collapseProgress(of bookID: UUID) throws {
        let records = try fetch(FetchDescriptor<ProgressRecord>(
            predicate: #Predicate { $0.bookID == bookID }, sortBy: [SortDescriptor(\.updatedAt, order: .reverse)],
        ))
        var devices: Set<String> = []
        for record in records {
            if devices.insert(record.deviceID ?? "").inserted {
                record.isFinished = false
            } else {
                delete(record)
            }
        }
    }

    /// Moves a file, making folders as needed. A file already gone is left for the books to show as missing.
    private static func move(_ source: URL, to target: URL) throws {
        guard FileManager.default.fileExists(atPath: source.path) else { return }
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: source, to: target)
    }

    /// Points listening history and collections at `bookID` instead of `oldIDs`, once per collection.
    private func reassign(_ oldIDs: Set<UUID>, to bookID: UUID) throws {
        for session in try fetch(FetchDescriptor<ListeningSessionRecord>()) where oldIDs.contains(session.bookID) {
            session.bookID = bookID
        }
        for collection in try fetch(FetchDescriptor<CollectionRecord>()) {
            var ids: [UUID] = []
            for id in collection.bookIDs.map({ oldIDs.contains($0) ? bookID : $0 }) where !ids.contains(id) {
                ids.append(id)
            }
            if ids != collection.bookIDs {
                collection.bookIDs = ids
            }
        }
    }

    /// Moves every position and bookmark in `old` books onto the `new` book holding the same audio. A position that
    /// changes book is no longer finished.
    func remap(from old: [Book], to new: [Book]) throws {
        let byID = Dictionary(uniqueKeysWithValues: old.map { ($0.id, $0) })
        func target(_ bookID: UUID, _ position: TimeInterval) -> (UUID, TimeInterval)? {
            guard let book = byID[bookID] else { return nil }
            return new.lazy.compactMap { other in book.position(position, in: other).map { (other.id, $0) } }.first
        }
        for record in try fetch(FetchDescriptor<ProgressRecord>()) {
            guard let (bookID, position) = target(record.bookID, record.position) else { continue }
            if bookID != record.bookID {
                record.isFinished = false
            }
            record.bookID = bookID
            record.position = position
        }
        for bookmark in try fetch(FetchDescriptor<BookmarkRecord>()) {
            guard let (bookID, position) = target(bookmark.bookID, bookmark.position) else { continue }
            bookmark.bookID = bookID
            bookmark.position = position
        }
    }
}

/// A split needs at least one file to move and one to stay.
public struct SplitError: LocalizedError {
    public var errorDescription: String? {
        String(localized: "Choose some, but not all, of the book's files to split off.")
    }
}

extension BookRecord {
    /// Replaces the files and chapters with `book`'s.
    func lay(out book: Book, in context: ModelContext) {
        for file in files ?? [] {
            context.delete(file)
        }
        for chapter in chapters ?? [] {
            context.delete(chapter)
        }
        files = book.files.enumerated().map { index, file in
            FileRecord(
                index: index, relativePath: file.relativePath, duration: file.duration, globalOffset: file.globalOffset,
                format: file.format,
            )
        }
        chapters = book.chapters.map { ChapterRecord(index: $0.index, title: $0.title, start: $0.start, end: $0.end) }
        duration = book.duration
    }
}
