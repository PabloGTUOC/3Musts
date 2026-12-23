import SwiftUI
import ThreeMustsKit

struct ContentView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedPage: Int = {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let idx = args.firstIndex(of: "--watch-page"),
           idx + 1 < args.count,
           let page = Int(args[idx + 1]) {
            return page
        }
        #endif
        return 0
    }()

    var body: some View {
        Group {
            if store.currentSession == nil {
                waitingForPhoneView
            } else {
                TabView(selection: $selectedPage) {
                    WatchRingsView()
                        .tag(0)
                    WatchMoveView()
                        .tag(1)
                    WatchStretchView()
                        .tag(2)
                    WatchMeditationView()
                        .tag(3)
                }
                .tabViewStyle(.verticalPage)
            }
        }
        .background(Color.black.ignoresSafeArea())
        .onAppear {
            store.onAppearOrForeground()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                store.onAppearOrForeground()
            }
        }
    }

    private var waitingForPhoneView: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Theme.Colors.stretch.opacity(0.88))
                    .frame(width: 24, height: 24)
                    .offset(y: -8)
                Circle()
                    .fill(Theme.Colors.meditate.opacity(0.88))
                    .frame(width: 24, height: 24)
                    .offset(x: -7, y: 6)
                Circle()
                    .fill(Theme.Colors.move.opacity(0.88))
                    .frame(width: 24, height: 24)
                    .offset(x: 7, y: 6)
            }
            .frame(width: 44, height: 44)

            Text("Open 3Musts on your iPhone to connect.")
                .font(.system(.footnote, design: .rounded, weight: .semibold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)

            Button {
                WatchConnectivityBridge.shared.requestAuthFromPhone()
            } label: {
                Text("Retry")
                    .font(.system(.caption, design: .rounded, weight: .bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 34)
                    .background(Capsule().fill(Theme.Colors.move))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
    }
}

#Preview {
    ContentView()
        .environment(AppStore(baseURL: URL(string: "http://localhost:8088")!, deviceName: "watch"))
}
