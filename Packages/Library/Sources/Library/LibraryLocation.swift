import Foundation
import Synchronization

/// Where the library folder lives (PLAN §5): `Library/` in the iCloud Drive container when signed in to iCloud, so the
/// audio syncs with the store, else `Application Support/Library/` on this device.
public enum LibraryLocation {
    public static let containerID = "iCloud.llc.ex-nihilo.audiobook"

    public static var local: URL {
        .applicationSupportDirectory.appending(path: "Library", directoryHint: .isDirectory)
    }

    /// The library folder: local until `resolved` finds iCloud.
    public static var root: URL {
        cloudRoot.withLock { $0 } ?? local
    }

    /// Looks for iCloud once, on first use, moving local books into it. Await it at launch before reading `root`.
    /// The errors are books that couldn't move, e.g. iCloud is full; they stay on this device.
    /// ponytail: resolved once per launch; signing in or out while running takes effect at the next launch
    public static let resolved = Task { await resolve() }

    private static let cloudRoot = Mutex<URL?>(nil)

    @concurrent private static func resolve() async -> [any Error] {
        // Can block, so never on the main thread.
        guard let container = FileManager.default.url(forUbiquityContainerIdentifier: containerID) else { return [] }
        let cloud = container.appending(path: "Library", directoryHint: .isDirectory)
        do {
            try FileManager.default.createDirectory(at: cloud, withIntermediateDirectories: true)
        } catch {
            return [error]
        }
        let failures = moveBooks(from: local, to: cloud) {
            try FileManager.default.setUbiquitous(true, itemAt: $0, destinationURL: $1)
        }
        cloudRoot.withLock { $0 = cloud }
        return failures
    }

    /// Moves each book folder in `local` to `cloud`, skipping ones already there. A folder that fails stays where it
    /// is; `LibraryFiles` still finds it.
    static func moveBooks(from local: URL, to cloud: URL, move: (URL, URL) throws -> Void) -> [any Error] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: local, includingPropertiesForKeys: nil)) ?? []
        var failures: [any Error] = []
        for folder in folders where UUID(uuidString: folder.lastPathComponent) != nil {
            let destination = cloud.appending(path: folder.lastPathComponent, directoryHint: .isDirectory)
            guard !FileManager.default.fileExists(atPath: destination.path) else { continue }
            do {
                try move(folder, destination)
            } catch {
                failures.append(error)
            }
        }
        return failures
    }
}
