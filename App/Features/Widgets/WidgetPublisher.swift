import AudiobookCore
import Foundation
import Playback
import WidgetKit

/// Keeps the widgets' `WidgetSnapshot` current: rewrites it on every player change it's told about, and reloads the
/// widgets and control only when the book, play state or speed changes or the position jumps, since the system budgets
/// reloads. Between reloads the widget extrapolates progress itself (`WidgetSnapshot.timeline`).
@MainActor final class WidgetPublisher {
    private let player: PlayerController
    private let folder: URL
    private let cover: (Book) async -> Data?
    private let reload: () -> Void
    /// What the widgets last reloaded with, and extrapolate from.
    private var reloaded: WidgetSnapshot?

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

    /// Book seconds the widget's guess may be off before it's worth a reload, e.g. after a seek.
    static let drift: TimeInterval = 30

    func update() async {
        guard let snapshot = Self.snapshot(of: player), let book = player.book else { return }
        try? snapshot.save(to: folder) // ponytail: a failed write leaves the widget one update behind
        let previous = reloaded
        guard snapshot.bookID != previous?.bookID || snapshot.isPlaying != previous?.isPlaying
            || snapshot.rate != previous?.rate
            || abs(snapshot.position - (previous?.at(snapshot.savedAt).position ?? 0)) > Self.drift
        else { return }
        reloaded = snapshot // before awaiting, so an overlapping update doesn't reload twice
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
            position: player.position,
            duration: player.duration,
            rate: Double(player.rate),
            isPlaying: player.isPlaying,
            savedAt: .now,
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
