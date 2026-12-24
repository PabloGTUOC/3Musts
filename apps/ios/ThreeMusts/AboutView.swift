import SwiftUI
import ThreeMustsKit

struct AboutView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private var appVersion: LocalizedStringKey {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "Version \(short) (\(build))"
    }

    var body: some View {
        ZStack {
            Theme.Colors.background
                .ignoresSafeArea()

            ScrollView {
                VStack(spacing: Theme.Spacing.lg) {
                    // Header bar
                    HStack {
                        Text("About")
                            .font(Theme.Typography.screenTitle)
                            .foregroundStyle(Theme.Colors.primaryText)
                        Spacer()
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Theme.Colors.primaryText)
                                .frame(width: 44, height: 44)
                                .background(Circle().fill(Theme.Colors.surface))
                        }
                        .buttonStyle(.plain)
                    }

                    // Identity card
                    VStack(spacing: Theme.Spacing.md) {
                        ThreeCirclesMark(size: 64)
                        Text("3Musts")
                            .font(Theme.Typography.title)
                            .foregroundStyle(Theme.Colors.primaryText)
                        Text(appVersion)
                            .font(Theme.Typography.caption)
                            .roundedDigits()
                            .foregroundStyle(Theme.Colors.secondaryText)
                    }
                    .frame(maxWidth: .infinity)
                    .threeMustsCard()

                    // Exercise Data credits card
                    VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                        Text("Exercise Data")
                            .font(Theme.Typography.cardTitle)
                            .foregroundStyle(Theme.Colors.primaryText)

                        Link(destination: URL(string: "https://repdb.co")!) {
                            HStack {
                                Text("Exercise data by RepDB (repdb.co)")
                                    .font(Theme.Typography.roundedBody)
                                Spacer()
                                Image(systemName: "arrow.up.right")
                                    .font(.footnote.weight(.semibold))
                            }
                            .foregroundStyle(Theme.Colors.meditate)
                            .frame(minHeight: 44)
                        }

                        Divider()

                        Link(destination: URL(string: "https://github.com/yuhonas/free-exercise-db")!) {
                            HStack {
                                Text("Additional exercises from free-exercise-db")
                                    .font(Theme.Typography.roundedBody)
                                Spacer()
                                Image(systemName: "arrow.up.right")
                                    .font(.footnote.weight(.semibold))
                            }
                            .foregroundStyle(Theme.Colors.meditate)
                            .frame(minHeight: 44)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .threeMustsCard()

                    // Safety card
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        Text("Safety")
                            .font(Theme.Typography.cardTitle)
                            .foregroundStyle(Theme.Colors.primaryText)

                        Text("3Musts is a personal habit tracker, not medical advice. Stop if you feel pain. The rib cues are general movement cues and not a treatment for rib flare.")
                            .font(Theme.Typography.body)
                            .foregroundStyle(Theme.Colors.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .threeMustsCard()

                    // Session card
                    if let session = store.currentSession {
                        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                            Text("Account")
                                .font(Theme.Typography.cardTitle)
                                .foregroundStyle(Theme.Colors.primaryText)

                            Text(session.email)
                                .font(Theme.Typography.roundedBody)
                                .foregroundStyle(Theme.Colors.secondaryText)

                            Button {
                                store.signOut()
                                dismiss()
                            } label: {
                                Text("Sign out")
                                    .font(.system(.body, design: .rounded, weight: .semibold))
                                    .foregroundStyle(Theme.Colors.stretch)
                                    .frame(maxWidth: .infinity)
                                    .frame(minHeight: 48)
                                    .background(
                                        Capsule().fill(Theme.Colors.stretch.opacity(0.14))
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .threeMustsCard()
                    }
                }
                .padding(Theme.Spacing.lg)
            }
        }
    }
}
