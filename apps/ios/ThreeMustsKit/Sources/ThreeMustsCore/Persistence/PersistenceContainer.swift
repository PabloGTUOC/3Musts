import Foundation
import SwiftData

public enum AppGroupConfig {
    public static let identifier = "group.es.opinasdeque.threemusts"
    private static let activeBaseURLKey = "app_group_active_api_base_url"
    private static let appleHealthEnabledKey = "apple_health_enabled"
    private static let appLanguageKey = "appLanguage"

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

    public static var sharedDefaults: UserDefaults {
        UserDefaults(suiteName: identifier) ?? .standard
    }

    public static func saveActiveBaseURL(_ url: URL) {
        sharedDefaults.set(url.absoluteString, forKey: activeBaseURLKey)
    }

    public static func activeBaseURL(fallback: URL? = nil) -> URL {
        if let str = sharedDefaults.string(forKey: activeBaseURLKey),
           let url = URL(string: str) {
            return url
        }
        if let fallback {
            return fallback
        }
        if let plistURL = Bundle.main.infoDictionary?["API_BASE_URL"] as? String,
           let url = URL(string: plistURL) {
            return url
        }
        return URL(string: "http://localhost:8088")!
    }

    public static var appleHealthEnabled: Bool {
        get { sharedDefaults.bool(forKey: appleHealthEnabledKey) }
        set { sharedDefaults.set(newValue, forKey: appleHealthEnabledKey) }
    }

    public static var appLanguage: String {
        get {
            let stored = sharedDefaults.string(forKey: appLanguageKey) ?? "en"
            return L10n.normalizedLanguage(stored)
        }
        set {
            sharedDefaults.set(L10n.normalizedLanguage(newValue), forKey: appLanguageKey)
        }
    }
}

public enum PersistenceContainer {
    private static let lock = NSLock()
    private nonisolated(unsafe) static var sharedOnDiskContainer: ModelContainer?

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

    /// Creates or returns the shared SwiftData ModelContainer inside the App Group (or a fresh in-memory container for tests).
    public static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        if inMemory {
            let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            return try ModelContainer(for: schema, configurations: [config])
        }

        lock.lock()
        defer { lock.unlock() }
        if let existing = sharedOnDiskContainer {
            return existing
        }

        let storeURL = AppGroupConfig.containerURL().appendingPathComponent("ThreeMusts.sqlite")
        let config = ModelConfiguration(schema: schema, url: storeURL)
        let container = try ModelContainer(for: schema, configurations: [config])
        sharedOnDiskContainer = container
        return container
    }
}
