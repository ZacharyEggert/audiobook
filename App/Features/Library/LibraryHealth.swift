import Foundation
import Library
import Observation
import SwiftData

/// Which books have audio missing on disk, from a check at launch and the Check Library action (PLAN §3.5, roadmap 7.4).
@Observable final class LibraryHealth {
    /// Missing audio paths, by book.
    private(set) var missing: [UUID: [String]] = [:]
    private(set) var isScanning = false

    private let container: ModelContainer

    init(container: ModelContainer) {
        self.container = container
    }

    /// Looks for missing files only: no reading, so it's quick enough for every launch.
    func check() async {
        await LibraryLocation.ready()
        let files = LibraryFiles()
        let books = (try? container.mainContext.fetch(FetchDescriptor<BookRecord>())) ?? []
        let paths = books.map { ($0.id, $0.orderedFiles.map(\.relativePath)) }
        missing = await Task.detached {
            paths.reduce(into: [:]) { result, book in
                let gone = files.missingAudio(bookID: book.0, audioPaths: book.1)
                if !gone.isEmpty {
                    result[book.0] = gone
                }
            }
        }.value
    }

    /// Probes the whole library again, keeping the user's edits.
    func scan() async throws -> ScanReport {
        isScanning = true
        defer { isScanning = false }
        await LibraryLocation.ready()
        let report = try await LibraryScanner(modelContainer: container).scan(files: LibraryFiles())
        missing = report.missing
        return report
    }

    /// Copies picked files over the book's missing ones. True when none is missing any more.
    func repair(bookID: UUID, with urls: [URL]) async throws -> Bool {
        let stillMissing = try await LibraryScanner(modelContainer: container).repair(bookID: bookID, with: urls, files: LibraryFiles())
        missing[bookID] = stillMissing.isEmpty ? nil : stillMissing
        return stillMissing.isEmpty
    }
}
