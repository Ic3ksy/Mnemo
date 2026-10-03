import CoreData
import os

final class Persistence {
    static let shared = Persistence()
    static let model = ClipItem.makeModel()
    static let log = Logger(subsystem: "Mnemo", category: "persistence")

    let container: NSPersistentContainer
    private(set) var loadError: Error?

    init(inMemory: Bool = false) {
        container = NSPersistentContainer(name: "Mnemo", managedObjectModel: Self.model)
        let description = container.persistentStoreDescriptions.first!
        if inMemory {
            description.url = URL(fileURLWithPath: "/dev/null")
        }

        var failure: Error?
        if !inMemory, let url = description.url {
            do {
                try Self.migrateIfNeeded(at: url)
            } catch {
                Self.log.error("Migration failed: \(error.localizedDescription)")
            }
        }
        container.loadPersistentStores { _, error in
            if let error {
                failure = error
                Self.log.error("Failed to load store: \(error.localizedDescription)")
            }
        }
        loadError = failure
        container.viewContext.automaticallyMergesChangesFromParent = true
        container.viewContext.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
    }

    /// The model is defined in code, so Core Data cannot find older versions by itself to migrate from.
    /// This rebuilds them and runs the lightweight migration by hand before the store is opened.
    static func migrateIfNeeded(at url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(type: .sqlite, at: url)
        guard !model.isConfiguration(withName: nil, compatibleWithStoreMetadata: metadata) else { return }

        let earlier = (1..<ClipItem.modelVersion).reversed().map { ClipItem.makeModel(version: $0) }
        guard let source = earlier.first(where: { $0.isConfiguration(withName: nil, compatibleWithStoreMetadata: metadata) }) else {
            throw CocoaError(.persistentStoreIncompatibleVersionHash)
        }
        let mapping = try NSMappingModel.inferredMappingModel(forSourceModel: source, destinationModel: model)
        let temporary = url.deletingLastPathComponent().appendingPathComponent("Mnemo-migrating.sqlite")
        // The store file, its journal files, and the folder Core Data keeps large binary values in.
        let leftovers = ["", "-wal", "-shm"].map { URL(fileURLWithPath: temporary.path + $0) }
            + [temporary.deletingLastPathComponent().appendingPathComponent(".Mnemo-migrating_SUPPORT")]
        leftovers.forEach { try? FileManager.default.removeItem(at: $0) }
        try NSMigrationManager(sourceModel: source, destinationModel: model)
            .migrateStore(from: url, type: .sqlite, options: nil, mapping: mapping, to: temporary, type: .sqlite, options: nil)
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        try coordinator.replacePersistentStore(at: url, withPersistentStoreFrom: temporary, type: .sqlite)
        leftovers.forEach { try? FileManager.default.removeItem(at: $0) }
    }
}
