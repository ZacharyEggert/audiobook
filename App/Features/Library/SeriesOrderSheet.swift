import Library
import SwiftData
import SwiftUI

/// Drag a series' books into reading order; saving numbers them 1…n (kept as overrides, so a re-scan keeps them).
struct SeriesOrderSheet: View {
    let series: String
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var order: [BookRecord]

    /// - Parameter books: In their current series order.
    init(series: String, books: [BookRecord]) {
        self.series = series
        _order = State(initialValue: books)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(Array(order.enumerated()), id: \.element.id) { position, book in
                        HStack(spacing: 12) {
                            Text(position + 1, format: .number)
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(Theme.textSecondary)
                                .frame(minWidth: 24, alignment: .trailing)
                            CoverView(bookID: book.id, coverRef: book.coverRef, title: book.displayTitle, size: .list, cornerRadius: 4)
                                .frame(width: 36)
                            Text(book.displayTitle)
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(2)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    .onMove { order.move(fromOffsets: $0, toOffset: $1) }
                } footer: {
                    Text("Drag books into reading order. Saving numbers them from 1.")
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle(series)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        order.numberSeries()
                        try? context.save() // ponytail: a failed save loses the order; the user can redo it
                        dismiss()
                    }
                }
            }
        }
    }
}
