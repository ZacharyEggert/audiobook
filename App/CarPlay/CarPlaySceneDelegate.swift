import CarPlay
import Library
import Playback
import SwiftData

/// The player and library, for the CarPlay scene, which UIKit creates outside SwiftUI. Set by `EarReaderApp.init`.
enum AppServices {
    static var player: PlayerController?
    static var container: ModelContainer?
}

/// CarPlay audio app (PLAN §5): Continue Listening and Library tabs, Now Playing with speed and a chapters list.
/// Connects only once the `com.apple.developer.carplay-audio` entitlement is in `project.yml` (6.1).
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate, CPTabBarTemplateDelegate {
    private var interface: CPInterfaceController?
    private let continueTab = CPListTemplate(title: "Continue", sections: [])
    private let libraryTab = CPListTemplate(title: "Library", sections: [])

    func templateApplicationScene(_: CPTemplateApplicationScene, didConnect interface: CPInterfaceController) {
        self.interface = interface
        continueTab.tabImage = UIImage(systemName: "play.circle")
        libraryTab.tabImage = UIImage(systemName: "books.vertical")
        let tabs = CPTabBarTemplate(templates: [continueTab, libraryTab])
        tabs.delegate = self
        interface.setRootTemplate(tabs, animated: false, completion: nil)
        let nowPlaying = CPNowPlayingTemplate.shared
        nowPlaying.isUpNextButtonEnabled = true
        nowPlaying.upNextTitle = "Chapters"
        nowPlaying.updateNowPlayingButtons([CPNowPlayingPlaybackRateButton { [weak self] _ in self?.cycleRate() }])
        nowPlaying.add(self)
        reload()
    }

    func templateApplicationScene(_: CPTemplateApplicationScene, didDisconnect _: CPInterfaceController) {
        CPNowPlayingTemplate.shared.remove(self)
        interface = nil
    }

    func tabBarTemplate(_: CPTabBarTemplate, didSelect _: CPTemplate) {
        reload()
    }

    /// Rebuilds both lists from the library.
    private func reload() {
        guard let context = AppServices.container?.mainContext,
              let books = try? context.fetch(FetchDescriptor<BookRecord>(sortBy: [SortDescriptor(\.title)]))
        else { return }
        let progress = Dictionary(
            ((try? context.fetch(FetchDescriptor<ProgressRecord>())) ?? []).map { ($0.bookID, $0) },
            uniquingKeysWith: { $0.updatedAt > $1.updatedAt ? $0 : $1 },
        )
        let rows = HomeRows(books: books, progress: progress)
        let reading = [rows.hero].compactMap(\.self) + rows.inProgress + rows.nextInSeries
        continueTab.updateSections([CPListSection(items: reading.map(item))])
        libraryTab.updateSections([CPListSection(items: books.map(item))])
    }

    private func item(_ book: BookRecord) -> CPListItem {
        let item = CPListItem(text: book.displayTitle, detailText: book.displayAuthors.joined(separator: ", "))
        item.isPlaying = AppServices.player?.book?.id == book.id
        item.handler = { [weak self] _, completion in
            Task {
                await self?.play(book)
                completion()
            }
        }
        Task {
            await item.setImage(CoverCache.image(bookID: book.id, coverRef: book.coverRef, size: .list))
        }
        return item
    }

    private func play(_ book: BookRecord) async {
        guard let player = AppServices.player, let context = AppServices.container?.mainContext else { return }
        if player.book?.id != book.id {
            await player.load(book, at: PlaybackProgress.position(of: book.id, in: context))
        }
        player.play()
        _ = try? await interface?.pushTemplate(CPNowPlayingTemplate.shared, animated: true)
    }

    private func cycleRate() {
        guard let player = AppServices.player else { return }
        player.rate = PlaybackSpeed.presets.first { $0 > player.rate } ?? PlaybackSpeed.presets[0]
    }

    private static func duration(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }
}

extension CarPlaySceneDelegate: CPNowPlayingTemplateObserver {
    func nowPlayingTemplateUpNextButtonTapped(_: CPNowPlayingTemplate) {
        guard let player = AppServices.player, let book = player.book else { return }
        let items = book.chapters.map { chapter in
            let item = CPListItem(text: chapter.title, detailText: Self.duration(chapter.duration))
            item.isPlaying = chapter == player.chapter
            item.handler = { _, completion in
                Task {
                    await player.jump(to: chapter)
                    player.play()
                    _ = try? await self.interface?.popTemplate(animated: true)
                    completion()
                }
            }
            return item
        }
        interface?.pushTemplate(CPListTemplate(title: "Chapters", sections: [CPListSection(items: items)]), animated: true, completion: nil)
    }
}
