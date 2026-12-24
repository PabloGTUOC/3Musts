import SwiftData
import SwiftUI
import ThreeMustsKit

private enum WatchServerConfig {
    static var activeBaseURL: URL {
        let plistString = Bundle.main.infoDictionary?["API_BASE_URL"] as? String ?? "http://localhost:8088"
        let fallback = URL(string: plistString) ?? URL(string: "http://localhost:8088")!
        return AppGroupConfig.activeBaseURL(fallback: fallback)
    }
}

@main
struct ThreeMustsWatchApp: App {
    @State private var store: AppStore

    init() {
        let appStore = AppStore(
            baseURL: WatchServerConfig.activeBaseURL,
            deviceName: "watch"
        )
        WatchConnectivityBridge.shared.configure(store: appStore)
        appStore.onSyncDidFailOffline = {
            WatchConnectivityBridge.shared.forwardPendingEventsToPhoneIfNeeded()
        }
        appStore.onStateDidChange = {
            if appStore.isOffline && appStore.pendingSyncCount > 0 {
                WatchConnectivityBridge.shared.forwardPendingEventsToPhoneIfNeeded()
            }
        }
        _store = State(initialValue: appStore)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(store)
                .environment(\.locale, L10n.locale(for: store.language))
        }
        .modelContainer(store.modelContainer)
    }
}
