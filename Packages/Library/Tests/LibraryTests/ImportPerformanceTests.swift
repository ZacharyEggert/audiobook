import Foundation
import Library
import Testing

/// Times a 1,000-file import: 100 folders of 10 MP3s. Opt-in, as it takes a while: `IMPORT_BENCHMARK=1 swift test`.
@Test(.enabled(if: ProcessInfo.processInfo.environment["IMPORT_BENCHMARK"] != nil))
func `imports a thousand files`() async throws {
    let temp = FileManager.default.temporaryDirectory.appending(path: "benchmark-\(UUID())", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: temp) }
    let sources = temp.appending(path: "sources")
    for book in 1 ... 100 {
        let folder = sources.appending(path: "Book \(book)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for track in 1 ... 10 {
            try FileManager.default.copyItem(at: fixture("vbr.mp3"), to: folder.appending(path: "\(track).mp3"))
        }
    }
    let importer = try LibraryImporter(
        modelContainer: LibraryStore.makeContainer(directory: nil), root: temp.appending(path: "library"),
        availableCapacity: { _ in .max },
    )
    let items = try FileManager.default.contentsOfDirectory(at: sources, includingPropertiesForKeys: nil)

    let start = ContinuousClock.now
    let summary = try await importer.importItems(items)
    print("Imported 1,000 files into \(summary.bookIDs.count) books in \(ContinuousClock.now - start)")

    #expect(summary.bookIDs.count == 100)
    #expect(summary.failures.isEmpty)
}
