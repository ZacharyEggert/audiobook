import Library
import SwiftData
import SwiftUI

/// Reorders a book's files, or splits some off into a new book (roadmap 7.2). Position and bookmarks follow the audio.
struct FilesEditor: View {
    let book: BookRecord
    /// A change to the book's files, returning the book the player should reload if not this one.
    typealias Change = () throws -> BookRecord?
    /// Runs a change, reloading the player if needed.
    let restructure: (@escaping Change) async -> Void
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    /// Positions in `book.orderedFiles`, in the order shown.
    @State private var order: [Int]
    @State private var selection: Set<Int> = []
    @State private var isConfirmingSplit = false

    init(book: BookRecord, restructure: @escaping (@escaping Change) async -> Void) {
        self.book = book
        self.restructure = restructure
        _order = State(initialValue: Array(book.orderedFiles.indices))
    }

    var body: some View {
        let files = book.orderedFiles
        NavigationStack {
            List(selection: $selection) {
                Section {
                    ForEach(order, id: \.self) { index in
                        LabeledContent(files[index].relativePath, value: BookProgress.format(files[index].duration))
                            .tag(index)
                    }
                    .onMove { order.move(fromOffsets: $0, toOffset: $1) }
                } footer: {
                    Text("Drag to change the order. Select files to split them off into a new book.")
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Files")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { run(split: false) }
                        .disabled(order == Array(files.indices))
                }
                ToolbarItem(placement: .bottomBar) {
                    Button("Split Off \(selection.count) \(selection.count == 1 ? "File" : "Files")") { isConfirmingSplit = true }
                        .disabled(selection.isEmpty || selection.count == files.count)
                }
            }
            .confirmationDialog("Split into a New Book?", isPresented: $isConfirmingSplit, titleVisibility: .visible) {
                Button("Split Off \(selection.count) \(selection.count == 1 ? "File" : "Files")") { run(split: true) }
            } message: {
                Text("The selected files become a new book with the same details. Your place and bookmarks in them move too.")
            }
        }
    }

    /// Saves the order, then splits off the selection if asked.
    private func run(split: Bool) {
        let (order, selection) = (order, selection)
        Task {
            await restructure {
                if order != Array(order.indices) {
                    try context.reorderFiles(of: book, to: order)
                }
                guard split else { return nil }
                let positions = Set(order.enumerated().filter { selection.contains($0.element) }.map(\.offset))
                let new = try context.splitBook(book, fileIndices: positions, files: LibraryFiles())
                let newID = new.id
                // The place went with its audio when that was split off
                let moved = try context.fetchCount(FetchDescriptor<ProgressRecord>(predicate: #Predicate { $0.bookID == newID }))
                return moved > 0 ? new : nil
            }
            dismiss()
        }
    }
}
