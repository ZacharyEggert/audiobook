import AudiobookCore
@testable import EarReader
import Foundation
import Playback
import Testing

@MainActor struct WidgetPublisherTests {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let engine = FakeEngine()
    let book = Book(
        title: "Dune",
        authors: ["Frank Herbert"],
        files: [AudioFile(relativePath: "a.mp3", duration: 100, format: "mp3")],
        chapters: [],
    )

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    @Test func `snapshot reflects the loaded book and survives a round trip`() async throws {
        let player = PlayerController(engine: engine)
        await player.load(book, folder: folder, at: 25)
        player.play()
        let snapshot = try #require(WidgetPublisher.snapshot(of: player))
        #expect(snapshot.title == "Dune")
        #expect(snapshot.author == "Frank Herbert")
        #expect(snapshot.progress == 0.25)
        #expect(snapshot.remaining == 75)
        #expect(snapshot.isPlaying)
        try snapshot.save(to: folder)
        #expect(WidgetSnapshot.load(from: folder) == snapshot)
    }

    @Test func `no snapshot without a book`() {
        #expect(WidgetPublisher.snapshot(of: PlayerController(engine: engine)) == nil)
    }

    @Test func `reloads widgets only when the book or play state changes`() async {
        let player = PlayerController(engine: engine)
        var reloads = 0
        let publisher = WidgetPublisher(player: player, folder: folder, cover: { _ in nil }, reload: { reloads += 1 })
        await player.load(book, folder: folder, at: 0)
        await publisher.update()
        #expect(reloads == 1)
        await player.seek(to: 10)
        await publisher.update()
        #expect(reloads == 1)
        #expect(WidgetSnapshot.load(from: folder)?.progress == 0.1)
        player.play()
        await publisher.update()
        #expect(reloads == 2)
    }
}
