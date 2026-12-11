import Library
import SwiftData
import SwiftUI

/// One author, narrator, series or collection, to drill into.
struct LibraryGroup: Hashable, Identifiable {
    enum Kind: Hashable {
        case author, narrator, series
        case collection(UUID)
    }

    var kind: Kind
    var name: String
    var count = 0

    var id: Self {
        self
    }
}

extension [BookRecord] {
    /// Authors, narrators or series, by name, with how many books each has. A book with no author or narrator is
    /// grouped under "Unknown"; one with no series isn't in any.
    func groups(_ kind: LibraryGroup.Kind) -> [LibraryGroup] {
        var counts: [String: Int] = [:]
        for book in self {
            for name in book.groupNames(kind) {
                counts[name, default: 0] += 1
            }
        }
        return counts
            .map { LibraryGroup(kind: kind, name: $0.key, count: $0.value) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The group's books: a series by its index (unnumbered last), a collection in its own order, others by title.
    func books(in group: LibraryGroup, collections: [CollectionRecord]) -> [BookRecord] {
        func byTitle(_ a: BookRecord, _ b: BookRecord) -> Bool {
            a.displayTitle.localizedStandardCompare(b.displayTitle) == .orderedAscending
        }
        switch group.kind {
        case let .collection(id):
            let byID = Dictionary(map { ($0.id, $0) }) { first, _ in first }
            return collections.first { $0.id == id }?.bookIDs.compactMap { byID[$0] } ?? []
        case .series:
            return filter { $0.displaySeries == group.name }.sorted { a, b in
                let (left, right) = (a.displaySeriesIndex ?? .infinity, b.displaySeriesIndex ?? .infinity)
                return left == right ? byTitle(a, b) : left < right
            }
        case .author, .narrator:
            return filter { $0.groupNames(group.kind).contains(group.name) }.sorted(by: byTitle)
        }
    }
}

extension [BookRecord] {
    /// The book after `book` in its series order, if it has a series and isn't the last.
    func nextInSeries(after book: BookRecord) -> BookRecord? {
        guard let series = book.displaySeries else { return nil }
        let ordered = books(in: LibraryGroup(kind: .series, name: series), collections: [])
        guard let index = ordered.firstIndex(where: { $0.id == book.id }) else { return nil }
        return ordered[(index + 1)...].first
    }
}

private extension BookRecord {
    func groupNames(_ kind: LibraryGroup.Kind) -> [String] {
        switch kind {
        case .author: displayAuthors.isEmpty ? ["Unknown Author"] : displayAuthors
        case .narrator: displayNarrators.isEmpty ? ["Unknown Narrator"] : displayNarrators
        case .series: displaySeries.map { [$0] } ?? []
        case .collection: []
        }
    }
}

/// The Authors, Series, Narrators and Collections tabs: names with counts.
struct GroupListView: View {
    let tab: LibraryTab
    @Environment(\.modelContext) private var context
    @Query private var books: [BookRecord]
    @Query(sort: \CollectionRecord.name) private var collections: [CollectionRecord]
    /// The collection being named; a new one has none yet.
    @State private var naming: Naming?
    @State private var name = ""

    private enum Naming {
        case new
        case rename(CollectionRecord)
    }

    var body: some View {
        let groups = groups
        Group {
            if groups.isEmpty {
                ContentUnavailableView {
                    Label(emptyTitle, systemImage: emptyImage)
                } description: {
                    Text(emptyDescription)
                } actions: {
                    if tab == .collections {
                        Button("New Collection") { startNaming(.new) }
                            .buttonStyle(.glassProminent)
                    }
                }
            } else {
                List(groups) { group in
                    NavigationLink(value: group) {
                        LabeledContent(group.name) {
                            Text(group.count, format: .number).monospacedDigit()
                        }
                        .foregroundStyle(Theme.textPrimary)
                    }
                    .accessibilityValue("\(group.count) books")
                    .listRowBackground(Theme.background)
                    .swipeActions {
                        if let collection = collection(group) {
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                Collections.delete(collection, in: context)
                            }
                            Button("Rename", systemImage: "pencil") { startNaming(.rename(collection)) }
                        }
                    }
                    .contextMenu {
                        if let collection = collection(group) {
                            Button("Rename", systemImage: "pencil") { startNaming(.rename(collection)) }
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                Collections.delete(collection, in: context)
                            }
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
        .toolbar {
            if tab == .collections {
                ToolbarItem(placement: .topBarLeading) {
                    Button("New Collection", systemImage: "rectangle.stack.badge.plus") { startNaming(.new) }
                }
            }
        }
        .alert(isNamingNew ? "New Collection" : "Rename Collection", isPresented: Binding { naming != nil } set: {
            if !$0 {
                naming = nil
            }
        }) {
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button(isNamingNew ? "Create" : "Rename") {
                switch naming {
                case .new: Collections.create(named: name, in: context)
                case let .rename(collection): Collections.rename(collection, to: name, in: context)
                case nil: break
                }
            }
        }
    }

    private var isNamingNew: Bool {
        if case .new = naming {
            true
        } else {
            false
        }
    }

    private func startNaming(_ target: Naming) {
        if case let .rename(collection) = target {
            name = collection.name
        } else {
            name = ""
        }
        naming = target
    }

    private func collection(_ group: LibraryGroup) -> CollectionRecord? {
        guard case let .collection(id) = group.kind else { return nil }
        return collections.first { $0.id == id }
    }

    private var groups: [LibraryGroup] {
        switch tab {
        case .titles: []
        case .authors: books.groups(.author)
        case .narrators: books.groups(.narrator)
        case .series: books.groups(.series)
        case .collections:
            collections.map { collection in
                let group = LibraryGroup(kind: .collection(collection.id), name: collection.name)
                return LibraryGroup(kind: group.kind, name: group.name, count: books.books(in: group, collections: collections).count)
            }
        }
    }

    private var emptyTitle: String {
        switch tab {
        case .titles: String(localized: "No Books")
        case .authors: String(localized: "No Authors")
        case .series: String(localized: "No Series")
        case .narrators: String(localized: "No Narrators")
        case .collections: String(localized: "No Collections")
        }
    }

    private var emptyImage: String {
        switch tab {
        case .collections: "rectangle.stack"
        case .series: "books.vertical"
        default: "person.2"
        }
    }

    private var emptyDescription: String {
        switch tab {
        case .collections: String(localized: "Collections you make will appear here.")
        case .series: String(localized: "Books tagged with a series will appear here.")
        default: String(localized: "Import audiobooks to see them here.")
        }
    }
}

/// The books in one author, narrator, series or collection.
struct GroupBooksScreen: View {
    let group: LibraryGroup
    @Environment(\.modelContext) private var context
    @Query private var books: [BookRecord]
    @Query private var collections: [CollectionRecord]
    @Query private var progressRecords: [ProgressRecord]
    @State private var isSelecting = false
    @State private var selection: Set<UUID> = []
    @State private var isOrdering = false

    private var collection: CollectionRecord? {
        guard case let .collection(id) = group.kind else { return nil }
        return collections.first { $0.id == id }
    }

    var body: some View {
        let progress = progressRecords.latestByBook
        let shown = books.books(in: group, collections: collections)
        List(selection: $selection) {
            ForEach(shown) { book in
                NavigationLink(value: book) {
                    VStack(alignment: .leading, spacing: 4) {
                        if group.kind == .series, let index = book.displaySeriesIndex {
                            Text("Book \(index.formatted())")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Theme.textSecondary)
                        }
                        BookRow(book: book, progress: BookProgress(book: book, record: progress[book.id]))
                    }
                }
                .contextMenu { CollectionMenu(bookID: book.id) }
                .listRowBackground(Theme.background)
            }
            .onMove(perform: collection.map { collection in
                { Collections.move(in: collection, shown: shown.map(\.id), from: $0, to: $1, in: context) }
            })
            .onDelete(perform: collection.map { collection in
                { offsets in
                    for offset in offsets {
                        Collections.remove(shown[offset].id, from: collection, in: context)
                    }
                }
            })
        }
        .bulkSelection(isSelecting: $isSelecting, selection: $selection, shown: shown)
        .toolbar {
            if group.kind == .series, shown.count > 1, !isSelecting {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Order Series", systemImage: "list.number") { isOrdering = true }
                }
            }
        }
        .sheet(isPresented: $isOrdering) { SeriesOrderSheet(series: group.name, books: shown) }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .overlay {
            if books.books(in: group, collections: collections).isEmpty {
                ContentUnavailableView("No Books", systemImage: "books.vertical")
            }
        }
        .navigationTitle(group.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}
