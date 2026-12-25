import AppIntents
import SwiftData
import SwiftUI
import ThreeMustsKit
import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        NotificationManager.shared.registerCategories()
        UNUserNotificationCenter.current().delegate = NotificationManager.shared
        return true
    }
}

enum ServerConfig {
    static let debugOverrideKey = "debug_api_base_url_override"

    static var defaultBaseURL: URL {
        let urlString = Bundle.main.infoDictionary?["API_BASE_URL"] as? String ?? "http://localhost:8088"
        return URL(string: urlString) ?? URL(string: "http://localhost:8088")!
    }

    static var activeBaseURL: URL {
        #if DEBUG
        if let override = UserDefaults.standard.string(forKey: debugOverrideKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !override.isEmpty,
           let url = URL(string: override) {
            return url
        }
        #endif
        return defaultBaseURL
    }
}

@main
struct ThreeMustsApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store: AppStore

    init() {
        let baseURL = ServerConfig.activeBaseURL
        let appStore = AppStore(baseURL: baseURL)
        NotificationManager.shared.configure(store: appStore, baseURL: baseURL)
        PhoneWatchConnector.shared.configure(store: appStore)
        appStore.onRescheduleNudges = { settings, evaluation in
            NotificationManager.shared.reschedule(settings: settings, evaluation: evaluation)
        }
        appStore.onStateDidChange = {
            PhoneWatchConnector.shared.syncStateToWatch()
        }
        ThreeMustsShortcuts.updateAppShortcutParameters()
        _store = State(initialValue: appStore)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(store)
                .environment(\.locale, L10n.locale(for: store.language))
                .onOpenURL { url in
                    store.handleIncomingURL(url)
                }
        }
        .modelContainer(store.modelContainer)
    }
}
