import AudiobookCore
import Foundation
import MediaParsing
import SwiftData

/// What `LibraryScanner.scan` found.
public struct ScanReport: Equatable, Sendable {
    /// Audio paths no longer on disk, by book.
    public var missing: [UUID: [String]] = [:]
    /// Books whose files changed length, so their timing was rebuilt.
    public var updatedBookIDs: [UUID] = []
}

/// Checks the library against its folder (PLAN §3.5): finds audio deleted outside the app, probes the files again and
/// puts missing files back from ones the user picks. The user's edits are overrides, so they survive.
public actor LibraryScanner: ModelActor {
    public nonisolated let modelContainer: ModelContainer
    public nonisolated let modelExecutor: any ModelExecutor

    public init(modelContainer: ModelContainer) {
        self.modelContainer = modelContainer
        modelExecutor = DefaultSerialModelExecutor(modelContext: ModelContext(modelContainer))
    }

    /// Re-reads every book whose audio is all on this device: refreshes tags and, for files whose length changed,
    /// durations and chapters, keeping positions and bookmarks on their audio. iCloud files not downloaded are skipped.
    public func scan(files: LibraryFiles) async throws -> ScanReport {
        var report = ScanReport()
        for book in try modelContext.fetch(FetchDescriptor<BookRecord>()) {
            try Task.checkCancellation()
            let paths = book.orderedFiles.map(\.relativePath)
            let missing = files.missingAudio(bookID: book.id, audioPaths: paths)
            if !missing.isEmpty {
                report.missing[book.id] = missing
            } else if files.isDownloaded(bookID: book.id, audioPaths: paths), try await reprobe(book, files: files) {
                report.updatedBookIDs.append(book.id)
            }
        }
        try modelContext.save()
        return report
    }

    /// Copies picked files over the book's missing ones, matched by file name; folders are searched. Picked URLs may
    /// be security-scoped.
    /// - Returns: The paths still missing.
    public func repair(bookID: UUID, with picked: [URL], files: LibraryFiles) async throws -> [String] {
        guard let book = try modelContext.fetch(FetchDescriptor<BookRecord>(predicate: #Predicate { $0.id == bookID })).first
        else { return [] }
        let scoped = picked.filter { $0.startAccessingSecurityScopedResource() }
        defer { scoped.forEach { $0.stopAccessingSecurityScopedResource() } }

        var byName: [String: URL] = [:]
        for url in picked {
            if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                let found = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
                while let file = found?.nextObject() as? URL {
                    byName[file.lastPathComponent.lowercased()] = byName[file.lastPathComponent.lowercased()] ?? file
                }
            } else {
                byName[url.lastPathComponent.lowercased()] = url
            }
        }

        let folder = files.folder(for: bookID)
        let paths = book.orderedFiles.map(\.relativePath)
        for path in files.missingAudio(bookID: bookID, audioPaths: paths) {
            guard let source = byName[(path as NSString).lastPathComponent.lowercased()] else { continue }
            let target = folder.appending(path: path)
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: source, to: target)
        }
        let stillMissing = files.missingAudio(bookID: bookID, audioPaths: paths)
        if stillMissing.isEmpty {
            _ = try await reprobe(book, files: files)
            try modelContext.save()
        }
        return stillMissing
    }

    /// Probes every file of `book`, sets its tags, and rebuilds its timing if a length changed. True if one did.
    /// A file that no longer reads keeps its old values.
    private func reprobe(_ book: BookRecord, files: LibraryFiles) async throws -> Bool {
        let folder = files.folder(for: book.id)
        let old = book.book
        var probes: [ProbeResult] = [], changed: [UUID: FileChapters] = [:]
        var newFiles = old.files
        for (index, file) in old.files.enumerated() {
            guard let probe = try? await AudioProbe.probe(folder.appending(path: file.relativePath)) else { continue }
            probes.append(probe)
            if let duration = probe.duration, duration > 0, abs(duration - file.duration) > 0.01 {
                newFiles[index] = AudioFile(id: file.id, relativePath: file.relativePath, duration: duration, format: probe.format.rawValue)
                changed[file.id] = FileChapters(
                    duration: duration, title: probe.trackTitle ?? file.stem, chapters: probe.chapters.map { ($0.start, $0.title) },
                )
            }
        }
        if probes.count == old.files.count {
            book.setTags(from: probes)
        }
        guard !changed.isEmpty else { return false }
        let new = old.rearranged(files: newFiles, replacing: changed)
        book.lay(out: new, in: modelContext)
        try modelContext.remap(from: [old], to: [new])
        return true
    }
}

public extension LibraryFiles {
    /// The paths whose file is gone. iCloud files not yet downloaded still count as present.
    func missingAudio(bookID: UUID, audioPaths: [String]) -> [String] {
        let folder = folder(for: bookID)
        return audioPaths.filter { !FileManager.default.fileExists(atPath: folder.appending(path: $0).path) }
    }
}
