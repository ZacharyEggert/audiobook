import AppIntents
import Playback

/// Play or pause the current book. Shared with the widgets extension, whose buttons and Control Center toggle run it;
/// as an `AudioPlaybackIntent` it always performs in the app's process, launching it in the background if needed.
struct SetPlayingIntent: SetValueIntent, AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play or Pause Audiobook"
    static let isDiscoverable = false

    @Parameter(title: "Playing") var value: Bool

    init() {}

    init(playing: Bool) {
        value = playing
    }

    @Dependency private var player: PlayerController

    @MainActor func perform() async throws -> some IntentResult {
        if value {
            await player.resume()
        } else {
            player.pause()
        }
        return .result()
    }
}
