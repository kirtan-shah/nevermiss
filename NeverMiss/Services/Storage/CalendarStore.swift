import CoreData
import Foundation
import SwiftData

/// The sync cache is the only writer of calendar events and sync tokens.
@MainActor
struct CalendarStore {
    private static let models: [any PersistentModel.Type] = [CalendarEvent.self, SyncMetadata.self]
    let context: ModelContext

    init(container: ModelContainer) {
        // SwiftUI manages autosave on mainContext. Keep sync independent of that
        // timer so a failed batch is never retried in the background.
        context = ModelContext(container)
        context.autosaveEnabled = false
    }

    func write(_ changes: (ModelContext) throws -> Void) throws {
        do {
            try changes(context)
            if context.hasChanges {
                try context.save()
            }
        } catch {
            context.rollback()
            throw error
        }
    }

    static func makeContainer(in applicationSupport: URL = .applicationSupportDirectory) throws -> ModelContainer {
        let directory = applicationSupport.appending(path: "codes.maker.NeverMiss", directoryHint: .isDirectory)
        let url = directory.appending(path: "Calendar.store")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        if !FileManager.default.fileExists(atPath: url.path) {
            importLegacyCache(from: applicationSupport.appending(path: "default.store"), to: url)
        }

        let schema = Schema(models)
        let configuration = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    // Unsandboxed apps can share SwiftData's default URL. Only copy a compatible
    // NeverMiss cache, never open the shared path as a writable ModelContainer.
    private static func importLegacyCache(from source: URL, to destination: URL) {
        let readOnly = [NSReadOnlyPersistentStoreOption: true]
        guard FileManager.default.fileExists(atPath: source.path),
              let metadata = try? NSPersistentStoreCoordinator.metadataForPersistentStore(
                  ofType: NSSQLiteStoreType, at: source, options: readOnly
              ),
              let model = NSManagedObjectModel.makeManagedObjectModel(for: models),
              model.isConfiguration(withName: nil, compatibleWithStoreMetadata: metadata)
        else { return }

        // Core Data includes outstanding WAL transactions. If the old cache is
        // unavailable the normal initial sync can populate a fresh store.
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        try? coordinator.replacePersistentStore(
            at: destination, destinationOptions: nil,
            withPersistentStoreFrom: source, sourceOptions: readOnly, ofType: NSSQLiteStoreType
        )
    }
}
