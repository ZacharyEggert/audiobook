import Foundation
@testable import Library
import Testing

struct LibraryLocationTests {
    let base = FileManager.default.temporaryDirectory.appending(path: "location-\(UUID())", directoryHint: .isDirectory)
    var local: URL {
        base.appending(path: "local", directoryHint: .isDirectory)
    }

    var cloud: URL {
        base.appending(path: "cloud", directoryHint: .isDirectory)
    }

    /// A book folder holding one file.
    func book(in root: URL) throws -> UUID {
        let id = UUID()
        let folder = root.appending(path: id.uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: folder.appending(path: "a.mp3").path, contents: Data("audio".utf8))
        return id
    }

    @Test func `signing in moves each local book into iCloud`() throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let first = try book(in: local)
        let second = try book(in: local)
        try FileManager.default.createDirectory(at: cloud, withIntermediateDirectories: true)
        let failures = LibraryLocation.moveBooks(from: local, to: cloud, move: FileManager.default.moveItem)
        #expect(failures.isEmpty)
        for id in [first, second] {
            #expect(FileManager.default.fileExists(atPath: cloud.appending(path: "\(id.uuidString)/a.mp3").path))
            #expect(!FileManager.default.fileExists(atPath: local.appending(path: id.uuidString).path))
        }
    }

    @Test func `a book that can't move stays local and still plays`() throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let stuck = try book(in: local)
        let moved = try book(in: local)
        try FileManager.default.createDirectory(at: cloud, withIntermediateDirectories: true)
        let full = CocoaError(.fileWriteOutOfSpace)
        let failures = LibraryLocation.moveBooks(from: local, to: cloud) { source, destination in
            if source.lastPathComponent == stuck.uuidString {
                throw full
            }
            try FileManager.default.moveItem(at: source, to: destination)
        }
        #expect(failures.count == 1)
        let files = LibraryFiles(root: cloud, fallback: local)
        #expect(files.folder(for: stuck).path == local.appending(path: stuck.uuidString).path)
        #expect(files.folder(for: moved).path == cloud.appending(path: moved.uuidString).path)
        #expect(files.isDownloaded(bookID: stuck, audioPaths: ["a.mp3"]))
    }

    @Test func `nothing to move without a local library`() {
        #expect(LibraryLocation.moveBooks(from: local, to: cloud, move: FileManager.default.moveItem).isEmpty)
    }

    @Test func `a new book goes in the primary root`() {
        let id = UUID()
        let files = LibraryFiles(root: cloud, fallback: local)
        #expect(files.folder(for: id).path == cloud.appending(path: id.uuidString).path)
    }

    @Test func `local books report downloaded and aren't downloading`() throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let id = try book(in: local)
        let files = LibraryFiles(root: local)
        #expect(files.downloadState(bookID: id, audioPaths: ["a.mp3"]) == .downloaded)
        #expect(files.downloadState(bookID: id, audioPaths: ["missing.mp3"]) == .notDownloaded)
    }

    @Test func `waiting for a file returns once it arrives`() async throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let id = try book(in: local)
        let files = LibraryFiles(root: local)
        #expect(await files.waitUntilDownloaded(bookID: id, path: "a.mp3"))
        let late = files.folder(for: id).appending(path: "b.mp3")
        Task {
            try await Task.sleep(for: .milliseconds(50))
            FileManager.default.createFile(atPath: late.path, contents: Data())
        }
        #expect(await files.waitUntilDownloaded(bookID: id, path: "b.mp3", poll: .milliseconds(10)))
    }

    @Test func `waiting for a file gives up after the timeout`() async {
        let files = LibraryFiles(root: local)
        #expect(await !files.waitUntilDownloaded(bookID: UUID(), path: "a.mp3", timeout: .milliseconds(30), poll: .milliseconds(10)))
    }

    @Test func `the remembered iCloud folder counts only while it exists`() throws {
        defer { try? FileManager.default.removeItem(at: base) }
        #expect(LibraryLocation.rememberedRoot(path: nil) == nil)
        #expect(LibraryLocation.rememberedRoot(path: cloud.path) == nil) // signed out: the container is gone
        try FileManager.default.createDirectory(at: cloud, withIntermediateDirectories: true)
        #expect(LibraryLocation.rememberedRoot(path: cloud.path)?.path == cloud.path)
    }
}
