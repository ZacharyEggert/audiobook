import Library
import SwiftData
import SwiftUI

/// Sets authors, narrators or a series on many books at once, optionally numbering the series in the order shown.
struct BulkEditSheet: View {
    /// In the order they were listed, which numbering follows.
    let books: [BookRecord]
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var changesAuthors = false
    @State private var authors = ""
    @State private var changesNarrators = false
    @State private var narrators = ""
    @State private var changesSeries = false
    @State private var series = ""
    @State private var numbersSeries = true

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Change Authors", isOn: $changesAuthors)
                    if changesAuthors {
                        TextField("Authors", text: $authors)
                    }
                    Toggle("Change Narrators", isOn: $changesNarrators)
                    if changesNarrators {
                        TextField("Narrators", text: $narrators)
                    }
                } footer: {
                    Text("Separate names with commas. Each book's other details stay as they are.")
                }
                Section {
                    Toggle("Change Series", isOn: $changesSeries)
                    if changesSeries {
                        TextField("Series (empty removes it)", text: $series)
                        Toggle("Number in This Order", isOn: $numbersSeries)
                            .disabled(series.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                Section("\(books.count) \(books.count == 1 ? "Book" : "Books")") {
                    ForEach(Array(books.enumerated()), id: \.element.id) { position, book in
                        LabeledContent {
                            if changesSeries, numbersSeries, !series.trimmingCharacters(in: .whitespaces).isEmpty {
                                Text("Book \(position + 1)").monospacedDigit()
                            }
                        } label: {
                            Text(book.displayTitle).foregroundStyle(Theme.textPrimary)
                        }
                    }
                }
            }
            .navigationTitle("Edit Books")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(!changesAuthors && !changesNarrators && !changesSeries)
                }
            }
        }
    }

    private func save() {
        func names(_ text: String) -> [String] {
            text.split(separator: ",").map(String.init)
        }
        books.apply(BulkEdits(
            authors: changesAuthors ? names(authors) : nil, narrators: changesNarrators ? names(narrators) : nil,
            series: changesSeries ? series : nil, numbersSeries: numbersSeries,
        ))
        try? context.save() // ponytail: a failed save loses the edit; the user can redo it
        dismiss()
    }
}

extension View {
    /// A Select button that turns on `selection`, then edits the selected books together, in `shown` order.
    func bulkSelection(isSelecting: Binding<Bool>, selection: Binding<Set<UUID>>, shown: [BookRecord]) -> some View {
        modifier(BulkSelection(isSelecting: isSelecting, selection: selection, shown: shown))
    }
}

private struct BulkSelection: ViewModifier {
    @Binding var isSelecting: Bool
    @Binding var selection: Set<UUID>
    let shown: [BookRecord]
    @State private var isEditing = false

    func body(content: Content) -> some View {
        content
            .environment(\.editMode, .constant(isSelecting ? .active : .inactive))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(isSelecting ? "Done" : "Select") {
                        isSelecting.toggle()
                        selection = []
                    }
                    .disabled(shown.isEmpty)
                }
                // Top bar, not bottom: the tab bar and mini player cover a bottom bar
                if isSelecting {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(selection.count == shown.count ? "Deselect All" : "Select All") {
                            selection = selection.count == shown.count ? [] : Set(shown.map(\.id))
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Edit (\(selection.count))") { isEditing = true }
                            .buttonStyle(.glassProminent)
                            .disabled(selection.isEmpty)
                            .accessibilityLabel("Edit \(selection.count) \(selection.count == 1 ? "Book" : "Books")")
                    }
                }
            }
            .sheet(isPresented: $isEditing, onDismiss: endSelecting) {
                BulkEditSheet(books: shown.filter { selection.contains($0.id) })
            }
    }

    private func endSelecting() {
        isSelecting = false
        selection = []
    }
}
