import Library
import Playback
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Cover extended behind the toolbar, metadata, description, chapters and files, with a floating Play button (PLAN §6).
struct BookDetailScreen: View {
    let book: BookRecord
    @Environment(PlayerController.self) private var player
    @Environment(\.modelContext) private var context
    @Environment(LibraryHealth.self) private var health
    @Environment(\.dismiss) private var dismiss
    @Query private var progressRecords: [ProgressRecord]
    @State private var sheet: Sheet?
    @State private var isRepairing = false
    @State private var editError: String?

    private enum Sheet: Identifiable {
        case details, files, merge
        var id: Self {
            self
        }
    }

    init(book: BookRecord) {
        self.book = book
        let id = book.id
        _progressRecords = Query(filter: #Predicate { $0.bookID == id }, sort: \.updatedAt, order: .reverse)
    }

    private var progress: BookProgress {
        BookProgress(book: book, record: progressRecords.first)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                if let missing = health.missing[book.id] {
                    missingBanner(count: missing.count)
                }
                if book.needsReview {
                    Label(
                        "These files had different album or artist tags, so they may not all belong to this book.",
                        systemImage: "exclamationmark.triangle",
                    )
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.horizontal)
                }
                if let summary = book.displaySummary, !summary.isEmpty {
                    SummaryText(summary: summary)
                }
                details
                chapters
                files
            }
            .padding(.bottom, 96) // clear of the Play button
        }
        .background(Theme.background)
        .ignoresSafeArea(edges: .top)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu("More", systemImage: "ellipsis.circle") {
                    Section {
                        Button("Edit Details", systemImage: "pencil") { sheet = .details }
                        Button("Edit Files", systemImage: "list.number") { sheet = .files }
                        Button("Merge With Other Books", systemImage: "arrow.triangle.merge") { sheet = .merge }
                        CollectionMenu(bookID: book.id)
                    }
                    if progress.status == .finished {
                        Button("Mark as Unfinished", systemImage: "arrow.uturn.backward") { setFinished(false) }
                    } else {
                        Button("Mark as Finished", systemImage: "checkmark.circle") { setFinished(true) }
                    }
                    if progress.status != .notStarted {
                        Button("Reset Progress", systemImage: "arrow.counterclockwise", role: .destructive, action: reset)
                    }
                }
            }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .details: MetadataEditor(book: book)
            case .files: FilesEditor(book: book) { await restructure([book], reloading: book, $0) }
            case .merge: MergeSheet(book: book) { others, primary in
                    await restructure(others + [primary], reloading: primary) {
                        try context.mergeBooks(others, into: primary, files: LibraryFiles())
                        return nil
                    }
                    if primary.id != book.id {
                        dismiss() // this book is gone
                    }
                }
            }
        }
        .fileImporter(isPresented: $isRepairing, allowedContentTypes: [.audio, .folder], allowsMultipleSelection: true) { result in
            guard case let .success(urls) = result else { return }
            Task {
                do {
                    if try await !health.repair(bookID: book.id, with: urls) {
                        editError = String(localized: "Some files are still missing. Pick files or a folder with the same file names.")
                    }
                } catch {
                    editError = error.localizedDescription
                }
            }
        }
        .alert("Couldn't Change the Book", isPresented: Binding { editError != nil } set: { _ in editError = nil }) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(editError ?? "")
        }
        .overlay(alignment: .bottom) {
            Button(action: play) {
                Label(playLabel, systemImage: isCurrent && player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.headline)
                    .padding(.horizontal, 24)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .padding(.bottom, 8)
        }
    }

    private var isCurrent: Bool {
        player.book?.id == book.id
    }

    private var playLabel: String {
        if isCurrent, player.isPlaying {
            return String(localized: "Pause")
        }
        if !isCurrent, progress.status == .notStarted {
            return String(localized: "Play")
        }
        return String(localized: "Resume")
    }

    /// Toggles the loaded book; otherwise loads this one where it was left (from the start once finished) and plays.
    private func play() {
        guard !isCurrent else { return player.toggle() }
        let position = progress.status == .finished ? 0 : progress.position
        if progress.status == .finished {
            PlaybackProgress.reset(bookID: book.id, in: context) // listening again
        }
        Task {
            await player.load(book, at: position)
            player.play()
        }
    }

    /// Pauses first when this is the loaded book, so a pending position save can't undo the change.
    private func setFinished(_ finished: Bool) {
        if isCurrent {
            player.pause()
        }
        PlaybackProgress.setFinished(finished, bookID: book.id, duration: book.duration, in: context)
    }

    private func reset() {
        Task {
            if isCurrent {
                player.pause()
                await player.seek(to: 0)
            }
            PlaybackProgress.reset(bookID: book.id, in: context)
        }
    }

    // MARK: - Sections

    private var header: some View {
        VStack(spacing: 16) {
            CoverView(bookID: book.id, coverRef: book.coverRef, title: book.displayTitle, size: .player, cornerRadius: 0)
                .backgroundExtensionEffect()
            VStack(spacing: 6) {
                Text(book.displayTitle)
                    .font(.title2.bold())
                    .foregroundStyle(Theme.textPrimary)
                    .multilineTextAlignment(.center)
                if !book.displayAuthors.isEmpty {
                    Text(book.displayAuthors.formatted(.list(type: .and)))
                        .font(.headline)
                        .foregroundStyle(Theme.accent)
                }
                if !book.displayNarrators.isEmpty {
                    Text("Narrated by \(book.displayNarrators.formatted(.list(type: .and)))")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                }
                if progress.status != .notStarted {
                    HStack(spacing: 8) {
                        // Hidden: the summary beside it says the same, and a 4 pt element fails the hit-area audit
                        ProgressBar(fraction: progress.fraction, isFinished: progress.status == .finished).frame(width: 120)
                            .accessibilityHidden(true)
                        Text(progress.summary).font(.caption.monospacedDigit()).foregroundStyle(Theme.textSecondary)
                    }
                    .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal)
        }
    }

    private var details: some View {
        Section {
            VStack(spacing: 0) {
                if let series = book.displaySeries {
                    let index = book.displaySeriesIndex.map { String(localized: ", Book \($0.formatted())") } ?? ""
                    DetailRow(label: String(localized: "Series"), value: series + index)
                }
                DetailRow(label: String(localized: "Length"), value: BookProgress.format(book.duration))
                if let year = book.year {
                    DetailRow(label: String(localized: "Year"), value: String(year))
                }
                if let genre = book.genre {
                    DetailRow(label: String(localized: "Genre"), value: genre)
                }
                if let publisher = book.publisher {
                    DetailRow(label: String(localized: "Publisher"), value: publisher)
                }
                DetailRow(label: String(localized: "Added"), value: book.dateAdded.formatted(date: .abbreviated, time: .omitted))
            }
            .card()
        } header: {
            SectionHeader("Details")
        }
    }

    private var chapters: some View {
        let chapters = book.orderedChapters
        return Section {
            LazyVStack(spacing: 0) {
                ForEach(chapters, id: \.index) { chapter in
                    DetailRow(label: chapter.title, value: BookProgress.format(chapter.end - chapter.start), leading: chapter.index + 1)
                        .accessibilityElement(children: .combine)
                }
            }
            .card()
        } header: {
            SectionHeader("\(chapters.count) Chapters")
        }
    }

    private var files: some View {
        let files = book.orderedFiles
        return Section {
            LazyVStack(spacing: 0) {
                ForEach(files, id: \.index) { file in
                    DetailRow(label: file.relativePath, value: "\(file.format.uppercased()) · \(BookProgress.format(file.duration))")
                }
            }
            .card()
        } header: {
            SectionHeader("\(files.count) Files")
        }
    }
}

private extension BookDetailScreen {
    /// Runs a change to `books`' files, positions or bookmarks. If one is loaded, it's saved and paused first, then
    /// `target` (or the book `change` returns) is loaded where its saved position now is, so the player follows the audio.
    func restructure(
        _ books: [BookRecord], reloading target: BookRecord, _ change: () throws -> BookRecord?,
    ) async {
        var target = target
        let ids = Set(books.map(\.id))
        let wasLoaded = player.book.map { ids.contains($0.id) } ?? false
        let wasPlaying = wasLoaded && player.isPlaying
        if wasLoaded {
            player.saveNow()
            player.pause()
        }
        do {
            target = try change() ?? target
        } catch {
            context.rollback()
            editError = error.localizedDescription
        }
        await health.check()
        guard wasLoaded else { return }
        await player.load(target, at: PlaybackProgress.position(of: target.id, in: context))
        if wasPlaying {
            player.play()
        }
    }

    func missingBanner(count: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(
                "\(count) of this book's audio files are missing.",
                systemImage: "exclamationmark.triangle.fill",
            )
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.textPrimary)
            Text("Pick the files, or the folder they're in, to put them back.")
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
            Button("Re-import Files") { isRepairing = true }
                .buttonStyle(.glass)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .card()
    }
}

/// A label and value on one line, with an optional number in front (chapter lists).
private struct DetailRow: View {
    let label: String
    let value: String
    var leading: Int?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            if let leading {
                Text(leading, format: .number)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(Theme.textSecondary)
                    .frame(minWidth: 24, alignment: .trailing)
            }
            Text(label)
                .font(.subheadline)
                .foregroundStyle(leading == nil ? Theme.textSecondary : Theme.textPrimary)
            Spacer(minLength: 12)
            Text(value)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(leading == nil ? Theme.textPrimary : Theme.textSecondary)
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 10)
        .padding(.horizontal)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.separator).frame(height: 0.5).padding(.leading)
        }
    }
}

/// A section title above a card.
/// The book's description, four lines until expanded.
private struct SummaryText: View {
    let summary: String
    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(summary)
                .font(.body)
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(isExpanded ? nil : 4)
            Button {
                withAnimation { isExpanded.toggle() }
            } label: {
                Text(isExpanded ? "Less" : "More")
                    .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                    .contentShape(.rect)
            }
            .font(.subheadline.weight(.semibold))
            .accessibilityLabel(isExpanded ? "Show less of the description" : "Show the whole description")
        }
        .padding(.horizontal)
    }
}

struct SectionHeader: View {
    let title: LocalizedStringKey

    init(_ title: LocalizedStringKey) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(.title3.bold())
            .foregroundStyle(Theme.textPrimary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal)
            .accessibilityAddTraits(.isHeader)
    }
}

private extension View {
    /// Content on the solid surface layer; never glass (PLAN §6).
    func card() -> some View {
        background(Theme.surface, in: .rect(cornerRadius: 12))
            .clipShape(.rect(cornerRadius: 12))
            .padding(.horizontal)
    }
}
