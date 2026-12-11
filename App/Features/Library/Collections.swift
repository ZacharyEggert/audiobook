import Foundation
import Library
import SwiftData
import SwiftUI

/// User collections (PLAN §5): `CollectionRecord`s holding book IDs in the user's order. They sync with the library.
enum Collections {
    @discardableResult
    static func create(named name: String, in context: ModelContext) -> CollectionRecord {
        let collection = CollectionRecord(name: clean(name) ?? String(localized: "New Collection"))
        context.insert(collection)
        try? context.save() // ponytail: a failed save loses one edit; the user can redo it
        return collection
    }

    static func rename(_ collection: CollectionRecord, to name: String, in context: ModelContext) {
        guard let name = clean(name) else { return }
        collection.name = name
        try? context.save()
    }

    static func delete(_ collection: CollectionRecord, in context: ModelContext) {
        context.delete(collection)
        try? context.save()
    }

    static func add(_ bookID: UUID, to collection: CollectionRecord, in context: ModelContext) {
        guard !collection.bookIDs.contains(bookID) else { return }
        collection.bookIDs.append(bookID)
        try? context.save()
    }

    static func remove(_ bookID: UUID, from collection: CollectionRecord, in context: ModelContext) {
        collection.bookIDs.removeAll { $0 == bookID }
        try? context.save()
    }

    /// `List.onMove`'s indices, over `shown`: the collection's books as listed. Books not listed, e.g. not synced to
    /// this device yet, keep their place at the end rather than being dropped for every device.
    static func move(
        in collection: CollectionRecord, shown: [UUID], from source: IndexSet, to destination: Int, in context: ModelContext,
    ) {
        var ids = shown
        ids.move(fromOffsets: source, toOffset: destination)
        collection.bookIDs = ids + collection.bookIDs.filter { !shown.contains($0) }
        try? context.save()
    }

    private static func clean(_ name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// Toggles a book's place in each collection, or starts a new one with it. For book menus.
struct CollectionMenu: View {
    let bookID: UUID
    @Environment(\.modelContext) private var context
    @Query(sort: \CollectionRecord.name) private var collections: [CollectionRecord]

    var body: some View {
        Menu("Add to Collection", systemImage: "rectangle.stack.badge.plus") {
            ForEach(collections) { collection in
                Toggle(collection.name, isOn: Binding {
                    collection.bookIDs.contains(bookID)
                } set: { isIn in
                    if isIn {
                        Collections.add(bookID, to: collection, in: context)
                    } else {
                        Collections.remove(bookID, from: collection, in: context)
                    }
                })
            }
            // Menus can't host a text field; rename it in the Collections tab
            Button("New Collection", systemImage: "plus") {
                Collections.add(bookID, to: Collections.create(named: "", in: context), in: context)
            }
        }
    }
}
