import AppIntents
import SwiftUI
import WidgetKit

struct ContinueListeningEntry: TimelineEntry {
    var date = Date.now
    let snapshot: WidgetSnapshot?
    var cover: UIImage?

    static let placeholder = ContinueListeningEntry(snapshot: WidgetSnapshot(
        bookID: UUID(), title: "The Book You're Reading", author: "Author", position: 4 * 3600, duration: 10 * 3600, rate: 1,
        isPlaying: false,
        savedAt: .now,
    ))
}

/// One entry from the app's snapshot; the app reloads the timeline when the book or play state changes.
struct ContinueListeningProvider: TimelineProvider {
    func placeholder(in _: Context) -> ContinueListeningEntry {
        .placeholder
    }

    func getSnapshot(in context: Context, completion: @escaping (ContinueListeningEntry) -> Void) {
        completion(context.isPreview ? .placeholder : current())
    }

    /// While playing, an entry a minute moves the progress on until the app's next reload.
    func getTimeline(in _: Context, completion: @escaping (Timeline<ContinueListeningEntry>) -> Void) {
        let current = current()
        guard let snapshot = current.snapshot else {
            return completion(Timeline(entries: [current], policy: .never))
        }
        let entries = snapshot.timeline(from: .now).map {
            ContinueListeningEntry(date: $0.date, snapshot: $0.snapshot, cover: current.cover)
        }
        completion(Timeline(entries: entries, policy: snapshot.isPlaying ? .atEnd : .never))
    }

    private func current() -> ContinueListeningEntry {
        ContinueListeningEntry(
            snapshot: WidgetSnapshot.load(),
            cover: UIImage(contentsOfFile: WidgetSnapshot.coverURL().path),
        )
    }
}

struct ContinueListeningWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshot.widgetKind, provider: ContinueListeningProvider()) { entry in
            ContinueListeningView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Continue Listening")
        .description("The book you're listening to, with play and pause.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}

/// ponytail: system styles instead of `Theme` (CLAUDE.md), which the extension doesn't compile; they also follow the
/// tinted and clear Home Screen modes. Share `Theme` and its color sets with the extension if the widget needs brand color.
struct ContinueListeningView: View {
    let entry: ContinueListeningEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let snapshot = entry.snapshot {
            switch family {
            case .accessoryCircular: circular(snapshot)
            case .accessoryRectangular: rectangular(snapshot)
            case .systemMedium: medium(snapshot)
            default: small(snapshot)
            }
        } else {
            Label("Import a book in Ear Reader", systemImage: "books.vertical")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func small(_ snapshot: WidgetSnapshot) -> some View {
        VStack(alignment: .leading) {
            HStack(alignment: .top) {
                cover.frame(width: 64, height: 64)
                Spacer()
                playButton(snapshot)
            }
            Spacer()
            Text(snapshot.title).font(.headline).lineLimit(2)
            ProgressView(value: snapshot.progress).widgetAccentable()
        }
    }

    private func medium(_ snapshot: WidgetSnapshot) -> some View {
        HStack(spacing: 12) {
            cover.frame(width: 120, height: 120)
            VStack(alignment: .leading, spacing: 4) {
                Text(snapshot.title).font(.headline).lineLimit(2)
                Text(snapshot.author).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                ProgressView(value: snapshot.progress).widgetAccentable()
                HStack {
                    Text(remaining(snapshot)).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    playButton(snapshot)
                }
            }
        }
    }

    private func circular(_ snapshot: WidgetSnapshot) -> some View {
        Button(intent: SetPlayingIntent(playing: !snapshot.isPlaying)) {
            Gauge(value: snapshot.progress) {
                Image(systemName: snapshot.isPlaying ? "pause.fill" : "play.fill")
            }
            .gaugeStyle(.accessoryCircularCapacity)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(snapshot.isPlaying ? "Pause \(snapshot.title)" : "Play \(snapshot.title)")
    }

    private func rectangular(_ snapshot: WidgetSnapshot) -> some View {
        VStack(alignment: .leading) {
            Text(snapshot.title).font(.headline).lineLimit(1).widgetAccentable()
            Text(remaining(snapshot)).font(.caption)
            ProgressView(value: snapshot.progress)
        }
    }

    @ViewBuilder private var cover: some View {
        if let image = entry.cover {
            Image(uiImage: image)
                .resizable()
                .widgetAccentedRenderingMode(.desaturated)
                .scaledToFill()
                .clipShape(.rect(cornerRadius: 8))
                .accessibilityHidden(true)
        } else {
            RoundedRectangle(cornerRadius: 8)
                .fill(.quaternary)
                .overlay(Image(systemName: "book.closed").foregroundStyle(.secondary))
                .accessibilityHidden(true)
        }
    }

    private func playButton(_ snapshot: WidgetSnapshot) -> some View {
        Button(intent: SetPlayingIntent(playing: !snapshot.isPlaying)) {
            Image(systemName: snapshot.isPlaying ? "pause.fill" : "play.fill")
                .font(.title2)
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .widgetAccentable()
        .accessibilityLabel(snapshot.isPlaying ? "Pause" : "Play")
    }

    private func remaining(_ snapshot: WidgetSnapshot) -> String {
        let left = Duration.seconds(snapshot.remaining).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
        return String(localized: "\(left) left")
    }
}
