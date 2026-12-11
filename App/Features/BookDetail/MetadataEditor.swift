import Library
import PhotosUI
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Edits a book's title, people, series, description and cover (roadmap 7.1). Saved as overrides, so a re-scan keeps them.
struct MetadataEditor: View {
    let book: BookRecord
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var edits: MetadataEdits
    @State private var authors: String
    @State private var narrators: String
    @State private var cover: UIImage?
    @State private var photo: PhotosPickerItem?
    @State private var isPickingFile = false
    @State private var error: String?

    init(book: BookRecord) {
        self.book = book
        let edits = book.edits
        _edits = State(initialValue: edits)
        _authors = State(initialValue: edits.authors.joined(separator: ", "))
        _narrators = State(initialValue: edits.narrators.joined(separator: ", "))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Spacer()
                        Group {
                            if let cover {
                                Image(uiImage: cover).resizable().scaledToFill()
                                    .aspectRatio(1, contentMode: .fit)
                                    .clipShape(.rect(cornerRadius: 8))
                            } else {
                                CoverView(bookID: book.id, coverRef: book.coverRef, title: edits.title, size: .grid)
                            }
                        }
                        .frame(width: 140)
                        Spacer()
                    }
                    .listRowBackground(Color.clear)
                    PhotosPicker("Choose from Photos", selection: $photo, matching: .images)
                    Button("Choose from Files") { isPickingFile = true }
                } header: {
                    Text("Cover")
                }
                Section("Title") {
                    TextField("Title", text: $edits.title)
                }
                Section {
                    TextField("Authors", text: $authors)
                    TextField("Narrators", text: $narrators)
                } header: {
                    Text("People")
                } footer: {
                    Text("Separate names with commas.")
                }
                Section("Series") {
                    TextField("Series", text: $edits.series)
                    TextField("Number", value: $edits.seriesIndex, format: .number)
                        .keyboardType(.decimalPad)
                }
                Section("Description") {
                    TextEditor(text: $edits.summary)
                        .frame(minHeight: 120)
                }
            }
            .navigationTitle("Edit Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                }
            }
            .task(id: photo) {
                guard let data = try? await photo?.loadTransferable(type: Data.self) else { return }
                cover = UIImage(data: data)
            }
            .fileImporter(isPresented: $isPickingFile, allowedContentTypes: [.image]) { result in
                guard case let .success(url) = result else { return }
                let scoped = url.startAccessingSecurityScopedResource()
                defer {
                    if scoped {
                        url.stopAccessingSecurityScopedResource()
                    }
                }
                cover = (try? Data(contentsOf: url)).flatMap(UIImage.init(data:))
            }
            .alert("Couldn't Save", isPresented: Binding { error != nil } set: { _ in error = nil }) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(error ?? "")
            }
        }
    }

    private func save() {
        edits.authors = authors.split(separator: ",").map(String.init)
        edits.narrators = narrators.split(separator: ",").map(String.init)
        book.apply(edits)
        do {
            if let jpeg = cover?.jpegData(compressionQuality: 0.9) { // also converts HEIC from Photos
                try context.setCover(jpeg, for: book, files: LibraryFiles())
            }
            try context.save()
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
