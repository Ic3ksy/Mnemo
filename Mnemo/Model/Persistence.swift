import CoreData
import os

final class Persistence {
    static let shared = Persistence()
    static let model = ClipItem.makeModel()
    static let log = Logger(subsystem: "Mnemo", category: "persistence")

    let container: NSPersistentCloudKitContainer
    /// Whether this launch mirrors the store to CloudKit.
    let cloudSyncActive: Bool
    private(set) var loadError: Error?

    /// iCloud needs signed entitlements, so it is only compiled into builds that define MNEMO_CLOUDKIT.
    static var cloudSyncAvailable: Bool {
        #if MNEMO_CLOUDKIT
        return cloudContainerIdentifier != nil
        #else
        return false
        #endif
    }

    static var cloudContainerIdentifier: String? {
        let value = Bundle.main.object(forInfoDictionaryKey: "MnemoCloudKitContainer") as? String
        return value?.isEmpty == false ? value : nil
    }

    init(inMemory: Bool = false) {
        container = NSPersistentCloudKitContainer(name: "Mnemo", managedObjectModel: Self.model)
        let description = container.persistentStoreDescriptions.first!
        if inMemory {
            description.url = URL(fileURLWithPath: "/dev/null")
        }
        // Kept on even without CloudKit so history stays consistent if sync is enabled later.
        description.setOption(true as NSNumber, forKey: NSPersistentHistoryTrackingKey)
        description.setOption(true as NSNumber, forKey: NSPersistentStoreRemoteChangeNotificationPostOptionKey)

        let syncEnabled = UserDefaults.standard.object(forKey: SettingsKey.iCloudSync) as? Bool ?? true
        if !inMemory, syncEnabled, Self.cloudSyncAvailable, let identifier = Self.cloudContainerIdentifier {
            description.cloudKitContainerOptions = NSPersistentCloudKitContainerOptions(containerIdentifier: identifier)
            cloudSyncActive = true
        } else {
            description.cloudKitContainerOptions = nil
            cloudSyncActive = false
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
        let leftovers = ["", "-wal", "-shm"].map { URL(fileURLWithPath: temporary.path + $0) }
        leftovers.forEach { try? FileManager.default.removeItem(at: $0) }
        let options = [NSPersistentHistoryTrackingKey: true as NSNumber]
        try NSMigrationManager(sourceModel: source, destinationModel: model)
            .migrateStore(from: url, type: .sqlite, options: options, mapping: mapping, to: temporary, type: .sqlite, options: options)
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        try coordinator.replacePersistentStore(at: url, withPersistentStoreFrom: temporary, type: .sqlite)
        leftovers.forEach { try? FileManager.default.removeItem(at: $0) }
    }
}
