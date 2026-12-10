import AudiobookCore
import Foundation
import Playback
import WidgetKit

/// Keeps the widgets' `WidgetSnapshot` current: rewrites it on every player change it's told about, and reloads the
/// widgets and control only when the book or play state changes, since the system budgets reloads.
@MainActor final class WidgetPublisher {
    private let player: PlayerController
    private let folder: URL
    private let cover: (Book) async -> Data?
    private let reload: () -> Void
    private var last: WidgetSnapshot?

    /// - Parameter cover: The book's cover as JPEG, written once per book.
    init(
        player: PlayerController, folder: URL = WidgetSnapshot.folder, cover: @escaping (Book) async -> Data?,
        reload: @escaping () -> Void = { WidgetPublisher.reloadAll() },
    ) {
        self.player = player
        self.folder = folder
        self.cover = cover
        self.reload = reload
    }

    func update() async {
        guard let snapshot = Self.snapshot(of: player), let book = player.book else { return }
        try? snapshot.save(to: folder) // ponytail: a failed write leaves the widget one update behind
        let previous = last
        last = snapshot // before awaiting, so an overlapping update doesn't reload twice
        guard snapshot.bookID != previous?.bookID || snapshot.isPlaying != previous?.isPlaying else { return }
        if snapshot.bookID != previous?.bookID {
            let url = WidgetSnapshot.coverURL(in: folder)
            if let data = await cover(book) {
                try? data.write(to: url, options: .atomic)
            } else {
                try? FileManager.default.removeItem(at: url)
            }
        }
        reload()
    }

    static func snapshot(of player: PlayerController) -> WidgetSnapshot? {
        guard let book = player.book else { return nil }
        return WidgetSnapshot(
            bookID: book.id,
            title: book.title,
            author: book.authors.joined(separator: ", "),
            progress: player.duration > 0 ? player.position / player.duration : 0,
            remaining: max(player.duration - player.position, 0),
            isPlaying: player.isPlaying,
        )
    }

    /// The book's grid-size cover thumbnail.
    static func coverJPEG(_ book: Book) async -> Data? {
        guard let coverRef = book.coverRef,
              let url = await CoverCache.store.thumbnail(bookID: book.id, coverRef: coverRef, size: .grid)
        else { return nil }
        return try? Data(contentsOf: url)
    }

    static func reloadAll() {
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshot.widgetKind)
        ControlCenter.shared.reloadControls(ofKind: WidgetSnapshot.controlKind)
    }
}
