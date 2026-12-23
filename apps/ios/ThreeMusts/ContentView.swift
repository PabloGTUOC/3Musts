import SwiftUI
import ThreeMustsKit

struct ContentView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            switch store.authPhase {
            case .signedOut, .bootstrapping:
                SignInView()
            case .ready:
                TodayView()
            }
        }
        .onAppear {
            store.onAppearOrForeground()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                store.onAppearOrForeground()
            }
        }
    }
}
