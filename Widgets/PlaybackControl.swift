import AppIntents
import SwiftUI
import WidgetKit

/// Control Center toggle: play or pause the current book.
struct PlaybackControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: WidgetSnapshot.controlKind, provider: Provider()) { value in
            ControlWidgetToggle("Ear Reader", isOn: value.isPlaying, action: SetPlayingIntent()) { isOn in
                Label(value.title, systemImage: isOn ? "pause.fill" : "play.fill")
            }
        }
        .displayName("Play Audiobook")
        .description("Plays or pauses the book you're listening to.")
    }

    struct Value {
        var isPlaying: Bool
        var title: String
    }

    struct Provider: ControlValueProvider {
        var previewValue: Value {
            Value(isPlaying: false, title: String(localized: "Audiobook"))
        }

        func currentValue() async throws -> Value {
            let snapshot = WidgetSnapshot.load()
            return Value(isPlaying: snapshot?.isPlaying ?? false, title: snapshot?.title ?? String(localized: "No Book"))
        }
    }
}

@main struct EarReaderWidgets: WidgetBundle {
    var body: some Widget {
        ContinueListeningWidget()
        PlaybackControl()
    }
}
