import SwiftUI
import ThreeMustsKit

struct ContentView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let alreadySignedInPresented = Binding<Bool>(
            get: { store.alreadySignedInAlertEmail != nil },
            set: { presented in
                if !presented {
                    store.alreadySignedInAlertEmail = nil
                }
            }
        )

        Group {
            switch store.authPhase {
            case .signedOut, .bootstrapping:
                SignInView()
            case .ready:
                MainTabView()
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
        .alert("Already signed in", isPresented: alreadySignedInPresented) {
            Button("OK", role: .cancel) {
                store.alreadySignedInAlertEmail = nil
            }
        } message: {
            if let email = store.alreadySignedInAlertEmail {
                Text("You're already signed in as \(email).")
            }
        }
    }
}

enum AppTab: String, CaseIterable, Identifiable {
    case today
    case history
    case profile

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .today: return "Today"
        case .history: return "History"
        case .profile: return "Profile"
        }
    }

    var symbol: String {
        switch self {
        case .today: return "sun.max.fill"
        case .history: return "calendar"
        case .profile: return "person.crop.circle"
        }
    }

    var accentColor: Color {
        switch self {
        case .today: return Theme.Colors.move
        case .history: return Theme.Colors.meditate
        case .profile: return Theme.Colors.stretch
        }
    }
}

struct MainTabView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedTab: AppTab = .today
    /// Height of the floating tab bar, so the last card scrolls clear of it.
    static let tabBarClearance: CGFloat = 76

    var body: some View {
        TabView(selection: $selectedTab) {
            TodayView()
                .safeAreaPadding(.bottom, Self.tabBarClearance)
                .tag(AppTab.today)
                .toolbarVisibility(.hidden, for: .tabBar)

            HistoryView()
                .safeAreaPadding(.bottom, Self.tabBarClearance)
                .tag(AppTab.history)
                .toolbarVisibility(.hidden, for: .tabBar)

            ProfileView()
                .safeAreaPadding(.bottom, Self.tabBarClearance)
                .tag(AppTab.profile)
                .toolbarVisibility(.hidden, for: .tabBar)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            customTabBar
        }
    }

    private var customTabBar: some View {
        HStack(spacing: Theme.Spacing.sm) {
            ForEach(AppTab.allCases) { tab in
                let isSelected = selectedTab == tab
                Button {
                    withAnimation(.snappy(duration: 0.22)) {
                        selectedTab = tab
                    }
                    Haptics.impact(.light)
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.symbol)
                            .font(.system(size: 18, weight: isSelected ? .bold : .medium))
                            .symbolRenderingMode(.hierarchical)
                        Text(tab.title)
                            .font(.system(size: 11, weight: isSelected ? .bold : .medium, design: .rounded))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .foregroundStyle(isSelected ? tab.accentColor : Theme.Colors.secondaryText)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 48)
                    .background(
                        RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous)
                            .fill(isSelected ? tab.accentColor.opacity(0.13) : Color.clear)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("tab_\(tab.rawValue)")
            }
        }
        .padding(.horizontal, Theme.Spacing.sm)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .fill(Theme.Colors.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                        .strokeBorder(
                            colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.04),
                            lineWidth: 1
                        )
                )
                .shadow(
                    color: colorScheme == .dark ? .clear : Color.black.opacity(0.08),
                    radius: 16,
                    x: 0,
                    y: 4
                )
        )
        .padding(.horizontal, Theme.Spacing.lg)
        .padding(.bottom, Theme.Spacing.xs)
        .background(
            LinearGradient(
                colors: [Theme.Colors.background.opacity(0), Theme.Colors.background.opacity(0.92), Theme.Colors.background],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea(edges: .bottom)
            .allowsHitTesting(false)
        )
    }
}
