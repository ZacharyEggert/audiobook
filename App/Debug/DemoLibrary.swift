#if DEBUG
    import Foundation
    import Library
    import SwiftData

    /// A fixed library of public-domain classics for UI tests, snapshot tests and App Store screenshots. Launching with
    /// `-UITestSeedLibrary` swaps in an in-memory store holding it and a fake playback engine (PLAN §7).
    /// Covers are the generated placeholders, so no artwork rights are involved.
    enum DemoLibrary {
        static let launchArgument = "-UITestSeedLibrary"
        static let heroID = UUID(uuidString: "00000000-0000-0000-0000-00000000000A")! // swiftlint:disable:this force_unwrapping
        static let audioFile = "book.m4b"

        static var isRequested: Bool {
            ProcessInfo.processInfo.arguments.contains(launchArgument)
        }

        private enum State {
            case new
            /// Fraction played, and days since.
            case reading(Double, daysAgo: Double)
            case finished(daysAgo: Double)
        }

        private struct Demo {
            var id = UUID()
            let title: String
            let author: String
            let narrator: String
            var series: (String, Double)?
            let hours: Double
            let addedDaysAgo: Double
            let state: State
            var chapters: [String] = []
            var summary: String?
        }

        private static let books: [Demo] = [
            Demo(
                id: heroID, title: "Moby-Dick", author: "Herman Melville", narrator: "Thomas Reed", hours: 21.6, addedDaysAgo: 20,
                state: .reading(0.38, daysAgo: 0),
                chapters: [
                    "Loomings", "The Carpet-Bag", "The Spouter-Inn", "The Counterpane", "Breakfast", "The Street", "The Chapel",
                    "The Pulpit", "The Sermon", "A Bosom Friend", "Nightgown", "Biographical", "Wheelbarrow", "Nantucket",
                    "Chowder", "The Ship", "The Ramadan", "His Mark", "The Prophet", "All Astir",
                ],
                summary: "Ishmael signs on to the whaler Pequod and learns too late that Captain Ahab means to hunt one whale "
                    + "across every ocean: the white whale that took his leg.",
            ),
            Demo(
                title: "Pride and Prejudice", author: "Jane Austen", narrator: "Eleanor Hart", hours: 11.6, addedDaysAgo: 30,
                state: .reading(0.72, daysAgo: 2),
            ),
            Demo(
                title: "Treasure Island", author: "Robert Louis Stevenson", narrator: "Samuel Price", hours: 7.1, addedDaysAgo: 9,
                state: .reading(0.15, daysAgo: 4),
            ),
            Demo(
                title: "The Adventures of Sherlock Holmes", author: "Arthur Conan Doyle", narrator: "Samuel Price",
                series: ("Sherlock Holmes", 1), hours: 12.3, addedDaysAgo: 40, state: .finished(daysAgo: 5),
            ),
            Demo(
                title: "The Memoirs of Sherlock Holmes", author: "Arthur Conan Doyle", narrator: "Samuel Price",
                series: ("Sherlock Holmes", 2), hours: 10.4, addedDaysAgo: 40, state: .new,
            ),
            Demo(
                title: "The Return of Sherlock Holmes", author: "Arthur Conan Doyle", narrator: "Samuel Price",
                series: ("Sherlock Holmes", 3), hours: 12.9, addedDaysAgo: 40, state: .new,
            ),
            Demo(
                title: "Frankenstein", author: "Mary Shelley", narrator: "Margaret Lowe", hours: 8.6, addedDaysAgo: 25,
                state: .finished(daysAgo: 12),
            ),
            Demo(title: "The Time Machine", author: "H. G. Wells", narrator: "Thomas Reed", hours: 3.5, addedDaysAgo: 1, state: .new),
            Demo(title: "Little Women", author: "Louisa May Alcott", narrator: "Eleanor Hart", hours: 19.2, addedDaysAgo: 3, state: .new),
            Demo(
                title: "A Tale of Two Cities", author: "Charles Dickens", narrator: "Margaret Lowe", hours: 15.4, addedDaysAgo: 6,
                state: .new,
            ),
        ]

        /// Minutes listened per day, today first.
        private static let minutesPerDay: [Double] = [42, 30, 61, 0, 25, 78, 40, 55, 18, 0, 70, 33, 50, 64]

        static func seed(into context: ModelContext, now: Date = .now) {
            let day: TimeInterval = 86400
            var ids: [UUID] = []
            for demo in books {
                let duration = demo.hours * 3600
                let record = BookRecord(
                    id: demo.id, title: demo.title, authors: [demo.author], narrators: [demo.narrator],
                    series: demo.series?.0, seriesIndex: demo.series?.1, summary: demo.summary,
                    duration: duration, dateAdded: now - demo.addedDaysAgo * day,
                )
                context.insert(record)
                record.files = [FileRecord(index: 0, relativePath: audioFile, duration: duration, globalOffset: 0, format: "mp4")]
                let titles = demo.chapters.isEmpty ? (1 ... max(8, Int(demo.hours * 2))).map { "Chapter \($0)" } : demo.chapters
                let length = duration / Double(titles.count)
                record.chapters = titles.enumerated().map { index, title in
                    ChapterRecord(index: index, title: title, start: Double(index) * length, end: Double(index + 1) * length)
                }
                switch demo.state {
                case .new: break
                case let .reading(fraction, daysAgo):
                    context.insert(ProgressRecord(bookID: demo.id, position: duration * fraction, updatedAt: now - daysAgo * day))
                case let .finished(daysAgo):
                    context.insert(ProgressRecord(bookID: demo.id, position: duration, isFinished: true, updatedAt: now - daysAgo * day))
                }
                ids.append(demo.id)
            }
            context.insert(BookmarkRecord(bookID: heroID, position: 95, note: "Call me Ishmael.", createdAt: now - 18 * day))
            context.insert(BookmarkRecord(bookID: heroID, position: 21600, createdAt: now - 3 * day))
            context.insert(CollectionRecord(name: "Sea Stories", bookIDs: [heroID, ids[2]], createdAt: now - 10 * day))
            for (daysAgo, minutes) in minutesPerDay.enumerated() where minutes > 0 {
                let seconds = minutes * 60
                context.insert(ListeningSessionRecord(
                    bookID: daysAgo < 3 ? heroID : ids[daysAgo % ids.count],
                    start: now - Double(daysAgo) * day - 3600,
                    realSeconds: seconds,
                    contentSeconds: seconds * 1.25,
                ))
            }
            try? context.save()
        }

        /// Empty stand-ins for the audio, so the missing-audio check and download wait pass. The fake engine never reads them.
        static func writePlaceholderAudio(files: LibraryFiles = LibraryFiles()) {
            for demo in books {
                let folder = files.folder(for: demo.id)
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let url = folder.appending(path: audioFile)
                if !FileManager.default.fileExists(atPath: url.path) {
                    FileManager.default.createFile(atPath: url.path, contents: Data())
                }
            }
        }
    }
#endif
