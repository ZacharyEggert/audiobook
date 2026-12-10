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
        #expect(snapshot.rate == 1)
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

    @Test func `while playing the timeline moves on at the playback rate`() {
        let start = Date(timeIntervalSince1970: 1000)
        let snapshot = WidgetSnapshot(
            bookID: UUID(), title: "Dune", author: "", position: 100, duration: 400, rate: 2, isPlaying: true, savedAt: start,
        )
        let timeline = snapshot.timeline(from: start.addingTimeInterval(30), step: 60)
        #expect(timeline.first?.date == start.addingTimeInterval(30))
        #expect(timeline.first?.snapshot.position == 160)
        #expect(timeline[1].snapshot.position == 280)
        #expect(timeline.last?.snapshot.position == 400) // stops at the end of the book
        #expect(timeline.count == 3)
        #expect(timeline.last?.snapshot.remaining == 0)
    }

    @Test func `paused, the timeline holds still`() {
        let snapshot = WidgetSnapshot(
            bookID: UUID(), title: "Dune", author: "", position: 100, duration: 400, rate: 1, isPlaying: false, savedAt: .now,
        )
        let timeline = snapshot.timeline(from: .now.addingTimeInterval(600))
        #expect(timeline.count == 1)
        #expect(timeline.first?.snapshot.position == 100)
    }

    @Test func `reloads when a seek or speed change breaks the extrapolation`() async {
        let player = PlayerController(engine: engine)
        var reloads = 0
        let publisher = WidgetPublisher(player: player, folder: folder, cover: { _ in nil }, reload: { reloads += 1 })
        await player.load(book, folder: folder, at: 0)
        player.play()
        await publisher.update()
        engine.advance(by: 5) // playing along: still where the widget expects
        await publisher.update()
        #expect(reloads == 1)
        await player.seek(to: 80)
        await publisher.update()
        #expect(reloads == 2)
        player.rate = 1.5
        await publisher.update()
        #expect(reloads == 3)
    }
}
