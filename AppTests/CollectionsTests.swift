@testable import EarReader
import Foundation
import Library
import SwiftData
import Testing

@MainActor struct CollectionsTests {
    let container = try! LibraryStore.makeContainer(directory: nil) // swiftlint:disable:this force_try
    let a = UUID(), b = UUID(), c = UUID()

    var context: ModelContext {
        container.mainContext
    }

    @Test func `create trims the name and blank names get a default`() {
        #expect(Collections.create(named: "  Road Trip ", in: context).name == "Road Trip")
        #expect(Collections.create(named: " ", in: context).name == "New Collection")
    }

    @Test func `rename ignores blank names`() {
        let collection = Collections.create(named: "Old", in: context)
        Collections.rename(collection, to: "  ", in: context)
        #expect(collection.name == "Old")
        Collections.rename(collection, to: "New", in: context)
        #expect(collection.name == "New")
    }

    @Test func `adding a book twice keeps one copy, at the end`() {
        let collection = Collections.create(named: "Mine", in: context)
        Collections.add(a, to: collection, in: context)
        Collections.add(b, to: collection, in: context)
        Collections.add(a, to: collection, in: context)
        #expect(collection.bookIDs == [a, b])
    }

    @Test func `remove and move change only the books' order`() {
        let collection = Collections.create(named: "Mine", in: context)
        for id in [a, b, c] {
            Collections.add(id, to: collection, in: context)
        }
        Collections.move(in: collection, shown: [a, b, c], from: IndexSet(integer: 2), to: 0, in: context)
        #expect(collection.bookIDs == [c, a, b])
        Collections.remove(a, from: collection, in: context)
        #expect(collection.bookIDs == [c, b])
    }

    @Test func `moving keeps books this device hasn't synced yet`() {
        let collection = Collections.create(named: "Mine", in: context)
        for id in [a, b, c] {
            Collections.add(id, to: collection, in: context)
        }
        Collections.move(in: collection, shown: [a, c], from: IndexSet(integer: 1), to: 0, in: context)
        #expect(collection.bookIDs == [c, a, b])
    }

    @Test func `delete removes the collection, not its books`() throws {
        let collection = Collections.create(named: "Gone", in: context)
        Collections.add(a, to: collection, in: context)
        Collections.delete(collection, in: context)
        #expect(try context.fetchCount(FetchDescriptor<CollectionRecord>()) == 0)
    }
}
