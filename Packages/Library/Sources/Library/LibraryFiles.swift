import Foundation
import SwiftData

/// Where each book's files are, whether they're on this device, and what they take (PLAN §5, §11 storage).
public struct LibraryFiles: Sendable {
    public let root: URL
    /// Holds books that couldn't move into `root`, e.g. into a full iCloud.
    public let fallback: URL?

    public enum DownloadState: Equatable, Sendable {
        case downloaded, downloading, notDownloaded
    }

    /// The current library, falling back to the local folder for books that stayed there.
    public init() {
        self.init(root: LibraryLocation.root, fallback: LibraryLocation.local)
    }

    public init(root: URL, fallback: URL? = nil) {
        self.root = root
        self.fallback = fallback?.standardizedFileURL == root.standardizedFileURL ? nil : fallback
    }

    /// The book's folder in `root`, or in `fallback` when only there. New books go in `root`.
    public func folder(for bookID: UUID) -> URL {
        let primary = root.appending(path: bookID.uuidString, directoryHint: .isDirectory)
        guard let fallback, !FileManager.default.fileExists(atPath: primary.path) else { return primary }
        let local = fallback.appending(path: bookID.uuidString, directoryHint: .isDirectory)
        return FileManager.default.fileExists(atPath: local.path) ? local : primary
    }

    /// Bytes on disk under each book's folder.
    @concurrent public func usage(of bookIDs: [UUID]) async -> [UUID: Int64] {
        Dictionary(uniqueKeysWithValues: bookIDs.map { ($0, Self.allocatedSize(of: folder(for: $0))) })
    }

    /// Whether every audio file is on this device.
    /// - Parameter audioPaths: `FileRecord.relativePath`s.
    public func isDownloaded(bookID: UUID, audioPaths: [String]) -> Bool {
        downloadState(bookID: bookID, audioPaths: audioPaths) == .downloaded
    }

    /// Local files are always downloaded; iCloud ones only once their data is on this device.
    public func downloadState(bookID: UUID, audioPaths: [String]) -> DownloadState {
        guard !audioPaths.isEmpty else { return .notDownloaded }
        var isDownloading = false
        for url in urls(bookID: bookID, audioPaths: audioPaths) {
            guard FileManager.default.fileExists(atPath: url.path) else { return .notDownloaded }
            let keys: Set<URLResourceKey> = [.ubiquitousItemDownloadingStatusKey, .ubiquitousItemIsDownloadingKey]
            let values = try? url.resourceValues(forKeys: keys)
            guard values?.ubiquitousItemDownloadingStatus == .notDownloaded else { continue }
            guard values?.ubiquitousItemIsDownloading == true else { return .notDownloaded }
            isDownloading = true
        }
        return isDownloading ? .downloading : .downloaded
    }

    /// Asks iCloud for every file not yet on this device; a no-op for local files. Wait for the file playback starts in
    /// with `waitUntilDownloaded`.
    /// ponytail: fetches the whole book rather than prefetching the next file; per-file once books outgrow storage
    public func startDownloading(bookID: UUID, audioPaths: [String]) {
        for url in urls(bookID: bookID, audioPaths: audioPaths) where FileManager.default.isUbiquitousItem(at: url) {
            try? FileManager.default.startDownloadingUbiquitousItem(at: url)
        }
    }

    /// Waits until the file is on this device; false on timeout or cancellation. Returns at once for local files.
    /// ponytail: polls; an `NSMetadataQuery` on the file if this ever shows up in battery use
    public func waitUntilDownloaded(
        bookID: UUID, path: String, timeout: Duration = .seconds(60), poll: Duration = .milliseconds(250),
    ) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while downloadState(bookID: bookID, audioPaths: [path]) != .downloaded {
            guard ContinuousClock.now < deadline, await (try? Task.sleep(for: poll)) != nil else { return false }
        }
        return true
    }

    /// Why iCloud couldn't take the book's files, e.g. storage full. Until then they stay only on this device.
    public func uploadError(bookID: UUID, audioPaths: [String]) -> (any Error)? {
        urls(bookID: bookID, audioPaths: audioPaths).lazy
            .compactMap { try? $0.resourceValues(forKeys: [.ubiquitousItemUploadingErrorKey]).ubiquitousItemUploadingError }
            .first
    }

    /// Frees the book's audio but keeps its record, cover, progress and bookmarks. iCloud files are evicted, so they can
    /// download again; local files are deleted.
    public func removeDownload(bookID: UUID, audioPaths: [String]) throws {
        for url in urls(bookID: bookID, audioPaths: audioPaths) where FileManager.default.fileExists(atPath: url.path) {
            if FileManager.default.isUbiquitousItem(at: url) {
                let isUploaded = try url.resourceValues(forKeys: [.ubiquitousItemIsUploadedKey]).ubiquitousItemIsUploaded
                guard isUploaded == true else { throw NotInICloudError() }
                try FileManager.default.evictUbiquitousItem(at: url)
            } else {
                try FileManager.default.removeItem(at: url)
            }
        }
    }

    private func urls(bookID: UUID, audioPaths: [String]) -> [URL] {
        let folder = folder(for: bookID)
        return audioPaths.map { folder.appending(path: $0) }
    }

    static func allocatedSize(of folder: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys))
        var total: Int64 = 0
        while let file = files?.nextObject() as? URL {
            let values = try? file.resourceValues(forKeys: keys)
            total += Int64(values?.totalFileAllocatedSize ?? values?.fileAllocatedSize ?? 0)
        }
        return total
    }
}

/// Removing a download that iCloud doesn't have yet would lose the book.
public struct NotInICloudError: LocalizedError {
    public var errorDescription: String? {
        String(localized: "This book hasn't finished uploading to iCloud, so removing the download would lose it. Try again later.")
    }
}

public extension ModelContext {
    /// Deletes a book everywhere: its record, progress, bookmarks, place in collections, then its folder.
    func deleteBook(_ book: BookRecord, files: LibraryFiles) throws {
        let id = book.id
        try delete(model: ProgressRecord.self, where: #Predicate { $0.bookID == id })
        try delete(model: BookmarkRecord.self, where: #Predicate { $0.bookID == id })
        for collection in try fetch(FetchDescriptor<CollectionRecord>()) where collection.bookIDs.contains(id) {
            collection.bookIDs.removeAll { $0 == id }
        }
        delete(book)
        try save()
        try? FileManager.default.removeItem(at: files.folder(for: id))
    }
}
