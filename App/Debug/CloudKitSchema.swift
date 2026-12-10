#if DEBUG
    import CoreData
    import Library
    import OSLog
    import SwiftData

    /// Launch with `-initCloudKitSchema` (Debug, signed into iCloud) to create every record type and field in the
    /// container's Development environment, ready for Deploy Schema Changes in the CloudKit Console. SwiftData only makes
    /// a record type when it first uploads one, so a type with no records yet (e.g. collections) would be missing.
    enum CloudKitSchema {
        static func initializeIfRequested() {
            guard ProcessInfo.processInfo.arguments.contains("-initCloudKitSchema") else { return }
            let log = Logger(subsystem: "llc.ex-nihilo.audiobook", category: "CloudKitSchema")
            // A throwaway store: the schema comes from the models, so the library's own store isn't touched.
            let url = URL.temporaryDirectory.appending(path: "CloudKitSchema-\(UUID()).store")
            defer {
                for suffix in ["", "-shm", "-wal"] {
                    try? FileManager.default.removeItem(at: URL(filePath: url.path + suffix))
                }
            }
            guard let model = NSManagedObjectModel.makeManagedObjectModel(for: LibrarySchemaV3.models) else {
                return log.error("Couldn't build a Core Data model from the SwiftData models")
            }
            let description = NSPersistentStoreDescription(url: url)
            description.cloudKitContainerOptions = NSPersistentCloudKitContainerOptions(containerIdentifier: LibraryLocation.containerID)
            description.shouldAddStoreAsynchronously = false
            let container = NSPersistentCloudKitContainer(name: "Library", managedObjectModel: model)
            container.persistentStoreDescriptions = [description]
            var loadError: (any Error)?
            container.loadPersistentStores { _, error in loadError = error }
            do {
                if let loadError {
                    throw loadError
                }
                try container.initializeCloudKitSchema()
                log.notice("CloudKit schema initialized in Development")
            } catch {
                log.error("CloudKit schema init failed: \(error)")
            }
            for store in container.persistentStoreCoordinator.persistentStores {
                try? container.persistentStoreCoordinator.remove(store)
            }
        }
    }
#endif
