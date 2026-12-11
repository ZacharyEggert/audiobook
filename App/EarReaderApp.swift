import AppIntents
import Library
import Playback
import SwiftData
import SwiftUI

@main
struct EarReaderApp: App {
    @Environment(\.scenePhase) private var scenePhase
    private let container: ModelContainer
    @State private var imports: ImportCoordinator
    @State private var health: LibraryHealth
    @State private var player: PlayerController
    @State private var nowPlaying: NowPlaying
    @State private var audioSession: AudioSession
    @State private var shake = ShakeDetector()
    @State private var libraryError: String?

    init() {
        #if DEBUG
            CloudKitSchema.initializeIfRequested() // before SwiftData opens its own CloudKit mirror
        #endif
        container = Self.openLibrary()
        _imports = State(initialValue: ImportCoordinator(container: container))
        _health = State(initialValue: LibraryHealth(container: container))
        let isDemo = Self.isDemo
        let player = PlayerController(makeEngine: { isDemo ? FakeEngine() as any PlaybackEngine : AVPlayerEngine() })
        PlayerSettings.apply(to: player) // also wires per-book speeds
        let context = container.mainContext
        player.onBookFinished = { id in
            PlaybackProgress.save(bookID: id, position: player.duration, finished: true, in: context)
            guard UserDefaults.standard.bool(forKey: PlayerSettings.autoPlayNextKey),
                  let books = try? context.fetch(FetchDescriptor<BookRecord>()),
                  let finished = books.first(where: { $0.id == id }),
                  let next = books.nextInSeries(after: finished)
            else { return }
            Task {
                await player.load(next, at: PlaybackProgress.position(of: next.id, in: context))
                player.play()
            }
        }
        player.onListeningSample = { ListeningLog.record($0, in: context) }
        player.onAddBookmark = { Bookmarks.add(bookID: $0, position: $1, in: context) }
        let store = container
        player.restoreLastBook = { await EarReaderApp.restoreLastBook(player, container: store) }
        AppDependencyManager.shared.add(dependency: player)
        AppDependencyManager.shared.add(dependency: store)
        AppServices.player = player
        AppServices.container = store
        _player = State(initialValue: player)
        let nowPlaying = NowPlaying(player: player) { book in
            await CoverCache.image(bookID: book.id, coverRef: book.coverRef, size: .player)?.cgImage
        }
        _nowPlaying = State(initialValue: nowPlaying)
        let widgets = WidgetPublisher(player: player, cover: WidgetPublisher.coverJPEG)
        let updateNowPlaying = player.onTimingChange
        player.onTimingChange = {
            updateNowPlaying?()
            Task { await widgets.update() }
        }
        player.onPositionSave = {
            PlaybackProgress.save(bookID: $0, position: $1, in: context)
            Task { await widgets.update() }
        }
        _audioSession = State(initialValue: AudioSession(player: player))
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .tint(Theme.primary)
                .environment(imports)
                .environment(health)
                .environment(player)
                .onOpenURL { imports.open($0) }
                .task {
                    let stuck = await LibraryLocation.migrated.value.count
                    if stuck > 0 {
                        libraryError = String(localized: """
                        iCloud couldn't take \(stuck) of your books, so they stay on this device. \
                        Free up iCloud storage, then reopen Ear Reader to try again.
                        """)
                    }
                    #if DEBUG
                        if Self.isDemo {
                            await LibraryLocation.ready()
                            DemoLibrary.writePlaceholderAudio()
                        }
                    #endif
                    await Self.restoreLastBook(player, container: container)
                    await health.check()
                }
                .alert("Not in iCloud", isPresented: Binding { libraryError != nil } set: { _ in libraryError = nil }) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(libraryError ?? "")
                }
                .onChange(of: player.sleepTimer.isActive, initial: true) {
                    shake.onShake = { player.extendSleepTimer() }
                    if player.sleepTimer.isActive {
                        shake.start()
                    } else {
                        shake.stop()
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.willTerminateNotification)) { _ in
                    player.saveNow()
                }
        }
        .modelContainer(container)
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active: imports.importSharedDocuments()
            case .background: player.saveNow()
            default: break
            }
        }
    }

    /// The library store, or with `-UITestSeedLibrary` the demo library in memory, with settings reset.
    private static func openLibrary() -> ModelContainer {
        do {
            guard isDemo else { return try LibraryStore.makeContainer() }
            let container = try LibraryStore.makeContainer(directory: nil)
            #if DEBUG
                UserDefaults.standard.removePersistentDomain(forName: Bundle.main.bundleIdentifier ?? "")
                DemoLibrary.seed(into: container.mainContext)
            #endif
            return container
        } catch {
            fatalError("Couldn't open the library store: \(error)")
        }
    }

    /// Launched with `-UITestSeedLibrary`: the demo library in memory, played by a fake engine. Debug builds only.
    private static var isDemo: Bool {
        #if DEBUG
            DemoLibrary.isRequested
        #else
            false
        #endif
    }

    /// Loads the last book paused where it was left, so the mini player shows it.
    private static func restoreLastBook(_ player: PlayerController, container: ModelContainer) async {
        await LibraryLocation.ready()
        guard player.book == nil,
              let (record, position) = PlaybackProgress.lastBook(in: container.mainContext, files: LibraryFiles())
        else { return }
        await player.load(record, at: position)
    }
}
