import Foundation
import Library
import Playback
import SwiftData

/// Where `PlayerController`'s position saves land: one `ProgressRecord` per book and device (PLAN §4). Reads take the
/// newest record across devices, so the most recent listening wins however late CloudKit delivers it.
enum PlaybackProgress {
    /// This install's ID, made once. Not `identifierForVendor`, which changes when all the vendor's apps are removed.
    static let deviceID: String = {
        let key = "progressDeviceID"
        if let id = UserDefaults.standard.string(forKey: key) {
            return id
        }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: key)
        return id
    }()

    static func save(
        bookID: UUID, position: TimeInterval, finished: Bool = false, device: String = deviceID, in context: ModelContext,
    ) {
        let record = record(bookID: bookID, device: device, in: context)
        record.position = position
        record.updatedAt = .now
        if finished {
            record.isFinished = true
        }
        try? context.save() // ponytail: a failed save loses at most 5 s of position; the next one retries
    }

    /// Manual finished/unfinished. Unfinishing a book left at its end restarts it, so it doesn't read as 100% in progress.
    static func setFinished(
        _ finished: Bool, bookID: UUID, duration: TimeInterval, device: String = deviceID, in context: ModelContext,
    ) {
        let record = record(bookID: bookID, device: device, in: context)
        record.isFinished = finished
        if !finished, record.position >= duration {
            record.position = 0
        }
        record.updatedAt = .now
        try? context.save()
    }

    /// Where to start a book: where it was left, or the beginning once finished.
    static func position(of bookID: UUID, in context: ModelContext) -> TimeInterval {
        guard let record = latest(bookID: bookID, in: context), !record.isFinished else { return 0 }
        return record.position
    }

    /// Back to not started.
    static func reset(bookID: UUID, device: String = deviceID, in context: ModelContext) {
        let record = record(bookID: bookID, device: device, in: context)
        record.isFinished = false
        record.position = 0
        record.updatedAt = .now
        try? context.save()
    }

    /// The most recently played book that is still on this device, and where it was left.
    static func lastBook(in context: ModelContext, files: LibraryFiles) -> (book: BookRecord, position: TimeInterval)? {
        let newestFirst = FetchDescriptor<ProgressRecord>(sortBy: [SortDescriptor(\.updatedAt, order: .reverse)])
        for record in (try? context.fetch(newestFirst)) ?? [] {
            let id = record.bookID
            guard let book = try? context.fetch(FetchDescriptor<BookRecord>(predicate: #Predicate { $0.id == id })).first,
                  files.isDownloaded(bookID: id, audioPaths: book.orderedFiles.map(\.relativePath))
            else { continue }
            return (book, record.position)
        }
        return nil
    }

    /// This device's record, made from the newest one when it has none yet.
    private static func record(bookID: UUID, device: String, in context: ModelContext) -> ProgressRecord {
        var mine = FetchDescriptor<ProgressRecord>(predicate: #Predicate { $0.bookID == bookID && $0.deviceID == device })
        mine.fetchLimit = 1
        if let record = try? context.fetch(mine).first {
            return record
        }
        let newest = latest(bookID: bookID, in: context)
        let record = ProgressRecord(
            bookID: bookID, position: newest?.position ?? 0, isFinished: newest?.isFinished ?? false, deviceID: device,
        )
        context.insert(record)
        return record
    }

    private static func latest(bookID: UUID, in context: ModelContext) -> ProgressRecord? {
        var descriptor = FetchDescriptor<ProgressRecord>(
            predicate: #Predicate { $0.bookID == bookID },
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)],
        )
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }
}

extension PlayerController {
    /// Asks iCloud for any of the book's audio not on this device, then waits up to `timeout` for the file `position`
    /// is in. True once that file is here.
    static func fetchAudio(
        _ record: BookRecord, at position: TimeInterval, timeout: Duration, files: LibraryFiles = LibraryFiles(),
    ) async -> Bool {
        let book = record.book
        let paths = book.files.map(\.relativePath)
        files.startDownloading(bookID: record.id, audioPaths: paths)
        guard let index = book.timeline.locate(position)?.fileIndex else { return false }
        return await files.waitUntilDownloaded(bookID: record.id, path: paths[index], timeout: timeout)
    }

    /// Loads a library book from its folder, after up to a minute's wait for its audio (`fetchAudio`). On timeout it
    /// loads anyway and the engine reports the failure.
    func load(_ record: BookRecord, at position: TimeInterval) async {
        _ = await Self.fetchAudio(record, at: position, timeout: .seconds(60))
        await load(record.book, folder: LibraryFiles().folder(for: record.id), at: position)
    }

    /// Plays a library book from where it was left, loading it first unless it's the current one.
    func play(_ record: BookRecord, in context: ModelContext) async {
        if book?.id != record.id {
            await load(record, at: PlaybackProgress.position(of: record.id, in: context))
        }
        play()
    }
}
