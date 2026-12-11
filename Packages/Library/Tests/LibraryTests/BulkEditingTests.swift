import Foundation
import Library
import SwiftData
import Testing

/// Books as the files tagged them, in an in-memory store.
@MainActor private func books(_ titles: [String], series: String? = nil) throws -> (ModelContext, [BookRecord]) {
    let context = try ModelContext(LibraryStore.makeContainer(directory: nil))
    let books = titles.enumerated().map { index, title in
        BookRecord(
            title: title,
            authors: ["Tagged Author"],
            narrators: ["Tagged Narrator"],
            series: series,
            seriesIndex: Double(index + 10),
        )
    }
    books.forEach(context.insert)
    return (context, books)
}

@MainActor @Test func `bulk edit sets the chosen fields on every book and leaves the rest`() throws {
    let (_, books) = try books(["A", "B"])
    books[0].apply(MetadataEdits(
        title: "Edited A", authors: ["Tagged Author"], narrators: ["Mine"], series: "", seriesIndex: nil, summary: "",
    ))

    books.apply(BulkEdits(authors: [" Ann Leckie ", ""], series: "Imperial Radch"))

    #expect(books.map(\.displayAuthors) == [["Ann Leckie"], ["Ann Leckie"]])
    #expect(books.map(\.displaySeries) == ["Imperial Radch", "Imperial Radch"])
    #expect(books.map(\.displayNarrators) == [["Mine"], ["Tagged Narrator"]]) // untouched
    #expect(books[0].displayTitle == "Edited A")
    #expect(books.map(\.authors) == [["Tagged Author"], ["Tagged Author"]]) // stored as overrides
}

@MainActor @Test func `bulk edit can clear a series`() throws {
    let (_, books) = try books(["A", "B"], series: "Tagged Series")
    books.apply(BulkEdits(series: ""))
    #expect(books.allSatisfy { $0.displaySeries == nil })
}

@MainActor @Test func `bulk edit numbers the series in the given order`() throws {
    let (_, books) = try books(["A", "B", "C"])
    let ordered = [books[2], books[0], books[1]]
    ordered.apply(BulkEdits(narrators: ["Adjoa Andoh"], series: "Radch", numbersSeries: true))
    #expect(ordered.map(\.displaySeriesIndex) == [1, 2, 3])
    #expect(ordered.allSatisfy { $0.displayNarrators == ["Adjoa Andoh"] })
}

@MainActor @Test func `numbering a series gives each book its position and survives the files changing`() throws {
    let (_, books) = try books(["A", "B", "C"], series: "Saga")
    let ordered = [books[1], books[2], books[0]]

    ordered.numberSeries()

    #expect(ordered.map(\.displaySeriesIndex) == [1, 2, 3])
    for book in books {
        book.seriesIndex = 99 // as a re-scan reading new tags does
    }
    #expect(ordered.map(\.displaySeriesIndex) == [1, 2, 3])
}
