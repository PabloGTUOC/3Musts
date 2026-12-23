import Foundation
import SwiftData

public enum AppGroupConfig {
    public static let identifier = "group.es.opinasdeque.threemusts"

    /// Returns the App Group container URL when provisioned, falling back to Application Support.
    public static func containerURL() -> URL {
        if let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier) {
            return groupURL
        }
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = appSupport.appendingPathComponent("ThreeMusts", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public static func mediaCacheDirectory() -> URL {
        let dir = containerURL().appendingPathComponent("MediaCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}

public enum PersistenceContainer {
    public static let schema = Schema([
        RepEntryRecord.self,
        StretchSessionRecord.self,
        MeditationSessionRecord.self,
        CachedPlanRecord.self,
        CatalogueCacheRecord.self,
        SyncCursorRecord.self,
        RejectedEventBannerRecord.self,
        PendingSwapRecord.self,
        CachedDaySummaryRecord.self,
        UserSettingsRecord.self,
        CachedStreaksRecord.self
    ])

    /// Creates the SwiftData ModelContainer inside the App Group (or in-memory for tests).
    public static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        if inMemory {
            let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            return try ModelContainer(for: schema, configurations: [config])
        }

        let storeURL = AppGroupConfig.containerURL().appendingPathComponent("ThreeMusts.sqlite")
        let config = ModelConfiguration(schema: schema, url: storeURL)
        return try ModelContainer(for: schema, configurations: [config])
    }
}
