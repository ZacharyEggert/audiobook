import Library
import SwiftData
import SwiftUI

/// Picks books to merge with this one, and whose details to keep (roadmap 7.2).
struct MergeSheet: View {
    let book: BookRecord
    /// Merges the books into the primary, reloading the player if needed.
    let merge: (_ others: [BookRecord], _ primary: BookRecord) async -> Void
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \BookRecord.title) private var books: [BookRecord]
    @State private var selection: Set<UUID> = []
    @State private var primaryID: UUID

    init(book: BookRecord, merge: @escaping (_ others: [BookRecord], _ primary: BookRecord) async -> Void) {
        self.book = book
        self.merge = merge
        _primaryID = State(initialValue: book.id)
    }

    var body: some View {
        let others = books.filter { $0.id != book.id }
        let chosen = [book] + others.filter { selection.contains($0.id) }
        NavigationStack {
            List(selection: $selection) {
                Section {
                    Picker("Keep Details From", selection: $primaryID) {
                        ForEach(chosen) { Text($0.displayTitle).tag($0.id) }
                    }
                } footer: {
                    Text("The merged book keeps the chosen book's title, people and cover. The other books' files are added at the end.")
                }
                Section("Merge With") {
                    ForEach(others) { other in
                        VStack(alignment: .leading) {
                            Text(other.displayTitle).foregroundStyle(Theme.textPrimary)
                            if !other.displayAuthors.isEmpty {
                                Text(other.displayAuthors.formatted(.list(type: .and)))
                                    .font(.caption)
                                    .foregroundStyle(Theme.textSecondary)
                            }
                        }
                        .tag(other.id)
                    }
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Merge Books")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: selection) {
                if !chosen.contains(where: { $0.id == primaryID }) {
                    primaryID = book.id
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Merge") {
                        guard let primary = chosen.first(where: { $0.id == primaryID }) else { return }
                        Task {
                            await merge(chosen.filter { $0.id != primaryID }, primary)
                            dismiss()
                        }
                    }
                    .disabled(selection.isEmpty)
                }
            }
        }
    }
}
