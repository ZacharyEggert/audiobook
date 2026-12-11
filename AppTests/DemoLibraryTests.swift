@testable import EarReader
import Library
import SwiftData
import Testing

@MainActor struct DemoLibraryTests {
    let container = try! LibraryStore.makeContainer(directory: nil) // swiftlint:disable:this force_try

    @Test func `fills every Home row`() throws {
        DemoLibrary.seed(into: container.mainContext)
        let context = container.mainContext
        let books = try context.fetch(FetchDescriptor<BookRecord>())
        let rows = try HomeRows(books: books, progress: context.fetch(FetchDescriptor<ProgressRecord>()).latestByBook)

        #expect(rows.hero?.id == DemoLibrary.heroID)
        #expect(!rows.recentlyAdded.isEmpty)
        #expect(!rows.inProgress.isEmpty)
        #expect(!rows.nextInSeries.isEmpty)
        #expect(!rows.finishedRecently.isEmpty)
    }

    @Test func `hero has named chapters, a bookmark and listening history`() throws {
        DemoLibrary.seed(into: container.mainContext)
        let context = container.mainContext
        let hero = try #require(try context.fetch(FetchDescriptor<BookRecord>()).first { $0.id == DemoLibrary.heroID })

        #expect(hero.orderedChapters.count >= 10)
        #expect(hero.orderedChapters.first?.title == "Loomings")
        #expect(try context.fetchCount(FetchDescriptor<BookmarkRecord>()) > 0)
        #expect(try context.fetchCount(FetchDescriptor<ListeningSessionRecord>()) > 0)
    }
}
