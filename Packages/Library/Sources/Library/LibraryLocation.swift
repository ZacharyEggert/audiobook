import Foundation
import Synchronization

/// Where the library folder lives (PLAN §5): `Library/` in the iCloud Drive container when signed in to iCloud, so the
/// audio syncs with the store, else `Application Support/Library/` on this device.
public enum LibraryLocation {
    public static let containerID = "iCloud.llc.ex-nihilo.audiobook"

    public static var local: URL {
        .applicationSupportDirectory.appending(path: "Library", directoryHint: .isDirectory)
    }

    /// The library folder: iCloud's once found this launch, or as remembered from the last one, else local.
    public static var root: URL {
        cloudRoot.withLock { $0 } ?? rememberedRoot(path: UserDefaults.standard.string(forKey: rememberedKey)) ?? local
    }

    /// Returns once `root` is right: at once when the last launch found iCloud and its folder is still here, else
    /// after this launch's lookup. Await it before reading `root` at launch.
    public static func ready() async {
        guard rememberedRoot(path: UserDefaults.standard.string(forKey: rememberedKey)) == nil else { return }
        _ = await found.value
    }

    /// Looks for iCloud once, on first use; nil when signed out. Can take seconds, hence `ready()`.
    /// ponytail: looked up once per launch; signing in or out while running takes effect at the next launch
    public static let found = Task { await find() }

    /// Moves local books into iCloud once it's found. The errors are books that couldn't move, e.g. iCloud is full;
    /// they stay on this device, where `LibraryFiles` still finds them. Nothing waits on it but the launch alert.
    public static let migrated = Task { () -> [any Error] in
        guard let cloud = await found.value else { return [] }
        return await move(to: cloud)
    }

    private static let cloudRoot = Mutex<URL?>(nil)
    private static let rememberedKey = "libraryICloudRoot"

    /// The folder found at an earlier launch, while it exists: signing out removes the container.
    static func rememberedRoot(path: String?) -> URL? {
        guard let path, FileManager.default.fileExists(atPath: path) else { return nil }
        return URL(filePath: path, directoryHint: .isDirectory)
    }

    @concurrent private static func find() async -> URL? {
        // Can block, so never on the main thread.
        guard let container = FileManager.default.url(forUbiquityContainerIdentifier: containerID) else {
            UserDefaults.standard.removeObject(forKey: rememberedKey)
            return nil
        }
        let cloud = container.appending(path: "Library", directoryHint: .isDirectory)
        guard (try? FileManager.default.createDirectory(at: cloud, withIntermediateDirectories: true)) != nil else { return nil }
        cloudRoot.withLock { $0 = cloud }
        UserDefaults.standard.set(cloud.path, forKey: rememberedKey)
        return cloud
    }

    @concurrent private static func move(to cloud: URL) async -> [any Error] {
        moveBooks(from: local, to: cloud) { try FileManager.default.setUbiquitous(true, itemAt: $0, destinationURL: $1) }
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
