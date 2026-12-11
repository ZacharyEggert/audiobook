import Foundation

/// Restructuring a book after import (PLAN §3.5): reordering, merging and splitting files, keeping chapters with their
/// files and positions on the same audio. Files are matched across books by `AudioFile.id`.
public extension Book {
    /// Each file's own chapters, in file-local seconds, keyed by file ID: the book's chapters that start inside it.
    func fileChapters() -> [UUID: FileChapters] {
        Dictionary(uniqueKeysWithValues: files.map { file in
            let end = file.globalOffset + file.duration
            let own = chapters.filter { $0.start >= file.globalOffset && $0.start < end }
                .map { (start: $0.start - file.globalOffset, title: $0.title) }
            return (file.id, FileChapters(duration: file.duration, title: own.first?.title ?? file.stem, chapters: own))
        })
    }

    /// This book's metadata over `files`, in that order, with each file's chapters carried along.
    /// - Parameters:
    ///   - others: Books that some of `files` come from, as when merging.
    ///   - replacing: Chapters to use instead for some files, e.g. ones probed again.
    func rearranged(files newFiles: [AudioFile], adding others: [Book] = [], replacing: [UUID: FileChapters] = [:]) -> Book {
        var byFile = fileChapters()
        for other in others {
            byFile.merge(other.fileChapters()) { mine, _ in mine }
        }
        byFile.merge(replacing) { _, new in new }
        let chapters = Chapter.normalized(newFiles.map { file in
            byFile[file.id].map { FileChapters(duration: file.duration, title: $0.title, chapters: $0.chapters) }
                ?? FileChapters(duration: file.duration, title: file.stem)
        })
        return Book(
            id: id, title: title, authors: authors, narrators: narrators, series: series, seriesIndex: seriesIndex,
            coverRef: coverRef, files: newFiles, chapters: chapters,
        )
    }

    /// Where `position` in this book plays in `other`: the same moment of the same file. Nil when that file isn't in it.
    func position(_ position: TimeInterval, in other: Book) -> TimeInterval? {
        guard let (index, local) = timeline.locate(position),
              let target = other.files.first(where: { $0.id == files[index].id })
        else { return nil }
        return target.globalOffset + min(local, target.duration)
    }
}

public extension AudioFile {
    /// The file name without folders or extension.
    var stem: String {
        ((relativePath as NSString).lastPathComponent as NSString).deletingPathExtension
    }
}
