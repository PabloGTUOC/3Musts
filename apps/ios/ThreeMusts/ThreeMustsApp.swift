import SwiftData
import SwiftUI
import ThreeMustsKit

@main
struct ThreeMustsApp: App {
    @State private var store: AppStore

    init() {
        let urlString = Bundle.main.infoDictionary?["API_BASE_URL"] as? String ?? "http://localhost:8088"
        let baseURL = URL(string: urlString) ?? URL(string: "http://localhost:8088")!
        _store = State(initialValue: AppStore(baseURL: baseURL))
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(store)
        }
        .modelContainer(store.modelContainer)
    }
}
