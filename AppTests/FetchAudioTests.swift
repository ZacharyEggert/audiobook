@testable import EarReader
import Foundation
import Library
import Playback
import Testing

@MainActor struct FetchAudioTests {
    let files = LibraryFiles(root: URL.temporaryDirectory.appending(path: UUID().uuidString))
    let book = BookRecord(title: "Two Files")

    /// Two 60 s files; only the first is on this device.
    init() throws {
        book.files = [
            FileRecord(index: 0, relativePath: "1.mp3", duration: 60, globalOffset: 0, format: "mp3"),
            FileRecord(index: 1, relativePath: "2.mp3", duration: 60, globalOffset: 60, format: "mp3"),
        ]
        try FileManager.default.createDirectory(at: files.folder(for: book.id), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: files.folder(for: book.id).appending(path: "1.mp3").path, contents: Data())
    }

    @Test func `ready when the file at the position is here`() async {
        #expect(await PlayerController.fetchAudio(book, at: 30, timeout: .milliseconds(30), files: files))
    }

    @Test func `gives up when the file at the position doesn't arrive in time`() async {
        #expect(await !PlayerController.fetchAudio(book, at: 90, timeout: .milliseconds(30), files: files))
    }
}
