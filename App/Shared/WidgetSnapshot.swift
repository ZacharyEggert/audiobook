import Foundation

/// What the widgets and the Control Center control show, written by the app to the App Group container. A snapshot
/// rather than the SwiftData store, so the extension never opens the store the app is syncing.
struct WidgetSnapshot: Codable, Equatable {
    var bookID: UUID
    var title: String
    var author: String
    /// 0...1 through the book.
    var progress: Double
    /// Book seconds left.
    var remaining: TimeInterval
    var isPlaying: Bool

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
