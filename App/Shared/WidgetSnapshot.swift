import Foundation

/// What the widgets and the Control Center control show, written by the app to the App Group container. A snapshot
/// rather than the SwiftData store, so the extension never opens the store the app is syncing.
struct WidgetSnapshot: Codable, Equatable {
    var bookID: UUID
    var title: String
    var author: String
    /// Global book seconds when saved.
    var position: TimeInterval
    var duration: TimeInterval
    var rate: Double
    var isPlaying: Bool
    var savedAt: Date

    /// 0...1 through the book.
    var progress: Double {
        duration > 0 ? position / duration : 0
    }

    /// Book seconds left.
    var remaining: TimeInterval {
        max(duration - position, 0)
    }

    /// Where playback should be at `date`, if it carried on at `rate` since the save.
    func at(_ date: Date) -> WidgetSnapshot {
        guard isPlaying else { return self }
        var later = self
        later.position = min(position + max(date.timeIntervalSince(savedAt), 0) * rate, duration)
        later.savedAt = date
        return later
    }

    /// Entries every `step` seconds from `now` until the book would end, capped at `count`; one entry when paused.
    /// While playing, the widget moves on by itself, so the app only reloads it when that guess breaks.
    func timeline(from now: Date, step: TimeInterval = 60, count: Int = 60) -> [(date: Date, snapshot: WidgetSnapshot)] {
        var entries = [(now, at(now))]
        while isPlaying, entries.count < count, let last = entries.last?.1, last.remaining > 0 {
            let date = entries[entries.count - 1].0.addingTimeInterval(step)
            entries.append((date, at(date)))
        }
        return entries
    }

    static let appGroup = "group.llc.ex-nihilo.audiobook"
    static let widgetKind = "llc.ex-nihilo.audiobook.continue-listening"
    static let controlKind = "llc.ex-nihilo.audiobook.playback"

    static var folder: URL {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) ?? .temporaryDirectory
    }

    static func load(from folder: URL = folder) -> WidgetSnapshot? {
        guard let data = try? Data(contentsOf: folder.appending(path: "snapshot.json")) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    func save(to folder: URL = Self.folder) throws {
        try JSONEncoder().encode(self).write(to: folder.appending(path: "snapshot.json"), options: .atomic)
    }

    /// The cover thumbnail, written next to the snapshot when the book changes.
    static func coverURL(in folder: URL = folder) -> URL {
        folder.appending(path: "cover.jpg")
    }
}
