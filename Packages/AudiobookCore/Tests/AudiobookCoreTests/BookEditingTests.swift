import AudiobookCore
import Foundation
import Testing

/// Three files: `a` (10 s, chapters at 0 and 4), `b` (6 s, none), `c` (8 s, chapters at 0 and 5).
private func fixture() -> Book {
    let files = [
        AudioFile(relativePath: "a.mp3", duration: 10, format: "mp3"),
        AudioFile(relativePath: "b.mp3", duration: 6, format: "mp3"),
        AudioFile(relativePath: "c.mp3", duration: 8, format: "mp3"),
    ]
    let chapters = Chapter.normalized([
        FileChapters(duration: 10, title: "A", chapters: [(0, "A1"), (4, "A2")]),
        FileChapters(duration: 6, title: "B"),
        FileChapters(duration: 8, title: "C", chapters: [(0, "C1"), (5, "C2")]),
    ])
    return Book(title: "Fixture", files: files, chapters: chapters)
}

@Test func `recovers each file's own chapters`() {
    let book = fixture()
    let byFile = book.fileChapters()
    let c = byFile[book.files[2].id]
    #expect(c?.duration == 8)
    #expect(c?.chapters.map(\.start) == [0, 5])
    #expect(c?.chapters.map(\.title) == ["C1", "C2"])
    #expect(byFile[book.files[1].id]?.chapters.map(\.title) == ["B"])
}

@Test func `reordering moves chapters with their files`() {
    let book = fixture()
    let reordered = book.rearranged(files: [book.files[2], book.files[0], book.files[1]])
    #expect(reordered.files.map(\.relativePath) == ["c.mp3", "a.mp3", "b.mp3"])
    #expect(reordered.files.map(\.globalOffset) == [0, 8, 18])
    #expect(reordered.chapters.map(\.title) == ["C1", "C2", "A1", "A2", "B"])
    #expect(reordered.chapters.map(\.start) == [0, 5, 8, 12, 18])
    #expect(reordered.chapters.last?.end == 24)
}

@Test func `remaps a position onto the same audio after reordering`() {
    let book = fixture()
    let reordered = book.rearranged(files: [book.files[2], book.files[0], book.files[1]])
    #expect(book.position(12, in: reordered) == 20) // 2 s into b, which now starts at 18
    #expect(book.position(3, in: reordered) == 11) // 3 s into a, which now starts at 8
    #expect(book.position(23, in: reordered) == 7) // 7 s into c, now first
}

@Test func `remapping a position in a removed file gives nil`() {
    let book = fixture()
    let without = book.rearranged(files: [book.files[0], book.files[2]])
    #expect(book.position(12, in: without) == nil)
    #expect(book.position(17, in: without) == 11)
}

@Test func `combines files from two books`() {
    let first = fixture()
    let second = Book(
        title: "Second", files: [AudioFile(relativePath: "x.mp3", duration: 5, format: "mp3")],
        chapters: [Chapter(index: 0, title: "X", start: 0, end: 5)],
    )
    let merged = first.rearranged(files: first.files + second.files, adding: [second])
    #expect(merged.duration == 29)
    #expect(merged.chapters.last?.title == "X")
    #expect(merged.chapters.last?.start == 24)
    #expect(second.position(2, in: merged) == 26)
}
