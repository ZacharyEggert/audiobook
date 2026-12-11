import SwiftUI

/// First-launch empty state: the ways to bring books in, what plays, and what doesn't (PLAN §5 Library and import).
struct ImportGuide: View {
    let importFiles: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(spacing: 12) {
                    Image(systemName: "headphones")
                        .font(.largeTitle)
                        .foregroundStyle(Theme.primary)
                        .accessibilityHidden(true)
                    Text("Add Your First Audiobook")
                        .font(.title2.bold())
                        .foregroundStyle(Theme.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text("Ear Reader plays DRM-free audiobooks you own. Books are copied into your library.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                    Button("Import from Files", systemImage: "folder", action: importFiles)
                        .buttonStyle(.glassProminent)
                        .controlSize(.large)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)

                VStack(alignment: .leading, spacing: 16) {
                    step(
                        "Files",
                        systemImage: "folder",
                        detail: "Tap Import and pick audio files, a folder of tracks or a ZIP from iCloud Drive or On My iPhone.",
                    )
                    step(
                        "Open In or AirDrop",
                        systemImage: "square.and.arrow.up",
                        detail: "In another app, share an audiobook and choose Ear Reader. AirDropped files work the same way.",
                    )
                    step(
                        "Finder",
                        systemImage: "macbook.and.iphone",
                        detail: "Connect to a Mac, open your iPhone in Finder, then drag books onto Ear Reader under Files.",
                    )
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Supported Formats")
                        .font(.headline)
                        .foregroundStyle(Theme.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text("M4B, M4A, AAC, MP3, FLAC, WAV, AIFF and CAF, as single files, folders of tracks or ZIP archives.")
                    Text("Chapters come from the files themselves or a CUE sheet.")
                    Text("Audible AAX and other DRM-protected files can't be played. Ogg and Opus aren't supported yet.")
                }
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.surface, in: .rect(cornerRadius: 16))
            }
            .padding()
        }
        .background(Theme.background)
    }

    private func step(_ title: LocalizedStringKey, systemImage: String, detail: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: systemImage)
                .foregroundStyle(Theme.primary)
                .frame(minWidth: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(Theme.textPrimary)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    ImportGuide {}
}
