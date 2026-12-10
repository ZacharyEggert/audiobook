import AppIntents
import Foundation
import Library
import Playback
import SwiftData

/// A library book, for Siri and Shortcuts.
struct BookEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Audiobook"
    static let defaultQuery = BookQuery()

    let id: UUID
    let title: String
    let author: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(author)")
    }

    init(_ record: BookRecord) {
        id = record.id
        title = record.displayTitle
        author = record.displayAuthors.joined(separator: ", ")
    }
}

struct BookQuery: EntityStringQuery {
    @Dependency private var container: ModelContainer

    @MainActor func entities(for identifiers: [UUID]) async throws -> [BookEntity] {
        try books().filter { identifiers.contains($0.id) }.map(BookEntity.init)
    }

    @MainActor func entities(matching string: String) async throws -> [BookEntity] {
        try books().filter {
            $0.displayTitle.localizedStandardContains(string)
                || $0.displayAuthors.contains { $0.localizedStandardContains(string) }
        }.map(BookEntity.init)
    }

    @MainActor func suggestedEntities() async throws -> [BookEntity] {
        try books().map(BookEntity.init)
    }

    // ponytail: fetches the whole library and filters in memory; fine for hundreds of books
    @MainActor private func books() throws -> [BookRecord] {
        try container.mainContext.fetch(FetchDescriptor<BookRecord>(sortBy: [SortDescriptor(\.title)]))
    }
}

struct ResumeIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Resume Audiobook"
    static let description = IntentDescription("Plays the audiobook you were last listening to.")

    @Dependency private var player: PlayerController

    @MainActor func perform() async throws -> some IntentResult {
        await player.resume()
        return .result()
    }
}

struct PlayBookIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play Audiobook"
    static let description = IntentDescription("Plays a book from where you left it.")

    @Parameter(title: "Book") var book: BookEntity

    @Dependency private var player: PlayerController
    @Dependency private var container: ModelContainer

    init() {}

    init(book: BookEntity) {
        self.book = book
    }

    @MainActor func perform() async throws -> some IntentResult {
        let id = book.id
        let context = container.mainContext
        if player.book?.id != id {
            guard let record = try context.fetch(FetchDescriptor<BookRecord>(predicate: #Predicate { $0.id == id })).first
            else { throw IntentError.bookMissing }
            await player.load(record, at: PlaybackProgress.position(of: id, in: context))
        }
        player.play()
        return .result()
    }
}

struct PauseIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Pause Audiobook"

    @Dependency private var player: PlayerController

    @MainActor func perform() async throws -> some IntentResult {
        player.pause()
        return .result()
    }
}

struct SkipBackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Skip Back"
    static let description = IntentDescription("Jumps back by your skip-back interval.")

    @Dependency private var player: PlayerController

    @MainActor func perform() async throws -> some IntentResult {
        await player.skipBack()
        return .result()
    }
}

struct SetSleepTimerIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Set Sleep Timer"

    @Parameter(title: "Minutes", default: 30, inclusiveRange: (1, 240)) var minutes: Int

    @Dependency private var player: PlayerController

    static var parameterSummary: some ParameterSummary {
        Summary("Stop playback in \(\.$minutes) minutes")
    }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        player.startSleepTimer(.duration(TimeInterval(minutes) * 60))
        return .result(dialog: "Sleep timer set for \(minutes) minutes.")
    }
}

enum IntentError: Error, CustomLocalizedStringResourceConvertible {
    case bookMissing

    var localizedStringResource: LocalizedStringResource {
        "That book is no longer in your library."
    }
}

struct EarReaderShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ResumeIntent(),
            phrases: ["Resume my audiobook in \(.applicationName)", "Continue listening in \(.applicationName)"],
            shortTitle: "Resume",
            systemImageName: "play.fill",
        )
        AppShortcut(
            intent: PlayBookIntent(),
            phrases: ["Play \(\.$book) in \(.applicationName)", "Listen to \(\.$book) in \(.applicationName)"],
            shortTitle: "Play Book",
            systemImageName: "book",
        )
        AppShortcut(
            intent: PauseIntent(),
            phrases: ["Pause \(.applicationName)", "Pause my audiobook in \(.applicationName)"],
            shortTitle: "Pause",
            systemImageName: "pause.fill",
        )
        AppShortcut(
            intent: SkipBackIntent(),
            phrases: ["Skip back in \(.applicationName)"],
            shortTitle: "Skip Back",
            systemImageName: "gobackward",
        )
        AppShortcut(
            intent: SetSleepTimerIntent(),
            phrases: ["Set a sleep timer in \(.applicationName)"],
            shortTitle: "Sleep Timer",
            systemImageName: "moon.zzz",
        )
    }
}
