import SwiftUI
import ThreeMustsKit

struct SignInView: View {
    @Environment(AppStore.self) private var store
    @State private var email: String = ""
    @State private var password: String = ""
    @State private var logoTapCount = 0
    @State private var showDebugServerCard = false
    @FocusState private var focusedField: Field?

    private enum Field {
        case email
        case password
    }

    var body: some View {
        ZStack {
            Theme.Colors.background
                .ignoresSafeArea()

            if case .bootstrapping(let progress, let status) = store.authPhase {
                bootstrappingView(progress: progress, status: status)
            } else {
                signInFormView
            }
        }
    }

    private var signInFormView: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.xl) {
                Spacer(minLength: Theme.Spacing.xxl)

                VStack(spacing: Theme.Spacing.md) {
                    ThreeCirclesMark(size: 72)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            #if DEBUG
                            logoTapCount += 1
                            if logoTapCount >= 5 {
                                withAnimation(.snappy) {
                                    showDebugServerCard.toggle()
                                }
                                logoTapCount = 0
                                Haptics.impact(.medium)
                            }
                            #endif
                        }

                    Text("3Musts")
                        .font(.system(size: 38, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.Colors.primaryText)

                    Text("Stretch. Meditate. Move. Every day.")
                        .font(Theme.Typography.roundedBody)
                        .foregroundStyle(Theme.Colors.secondaryText)
                        .multilineTextAlignment(.center)
                }

                VStack(spacing: Theme.Spacing.md) {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                        Text("Email")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(Theme.Colors.secondaryText)

                        TextField("you@example.com", text: $email)
                            .accessibilityIdentifier("email_field")
                            .textInputAutocapitalization(.never)
                            .keyboardType(.emailAddress)
                            .textContentType(.emailAddress)
                            .autocorrectionDisabled()
                            .focused($focusedField, equals: .email)
                            .submitLabel(.next)
                            .onSubmit { focusedField = .password }
                            .padding(.horizontal, Theme.Spacing.lg)
                            .frame(minHeight: 50)
                            .background(
                                RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous)
                                    .fill(Theme.Colors.surfaceSubtle)
                            )
                            .foregroundStyle(Theme.Colors.primaryText)
                    }

                    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                        Text("Password")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(Theme.Colors.secondaryText)

                        SecureField("Password", text: $password)
                            .accessibilityIdentifier("password_field")
                            .textContentType(.password)
                            .focused($focusedField, equals: .password)
                            .submitLabel(.go)
                            .onSubmit { submit() }
                            .padding(.horizontal, Theme.Spacing.lg)
                            .frame(minHeight: 50)
                            .background(
                                RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous)
                                    .fill(Theme.Colors.surfaceSubtle)
                            )
                            .foregroundStyle(Theme.Colors.primaryText)
                    }

                    if let error = store.signInError {
                        HStack(spacing: Theme.Spacing.sm) {
                            Image(systemName: "exclamationmark.circle.fill")
                            Text(error)
                                .font(Theme.Typography.caption)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .foregroundStyle(Theme.Colors.stretch)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, Theme.Spacing.xs)
                    }
                }
                .threeMustsCard()

                Button(action: submit) {
                    Text("Sign in")
                        .font(.system(.headline, design: .rounded, weight: .semibold))
                        .foregroundStyle(Theme.Colors.background)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 54)
                        .background(Capsule().fill(Theme.Colors.primaryText))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("sign_in_button")

                Button {
                    store.pendingInviteInput = nil
                    store.showJoinSheet = true
                } label: {
                    Text("I have an invite")
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .foregroundStyle(Theme.Colors.meditate)
                        .frame(minHeight: 44)
                        .padding(.horizontal, Theme.Spacing.lg)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("have_invite_button")

                #if DEBUG
                if showDebugServerCard {
                    DebugServerCard()
                }
                #endif

                Spacer(minLength: Theme.Spacing.xxl)
            }
            .padding(.horizontal, Theme.Spacing.xl)
        }
        .scrollDismissesKeyboard(.interactively)
        .sheet(isPresented: Bindable(store).showJoinSheet) {
            JoinSheetView()
                .environment(store)
                .environment(\.locale, L10n.locale(for: store.language))
        }
    }

    private func bootstrappingView(progress: Double, status: String) -> some View {
        VStack(spacing: Theme.Spacing.xl) {
            ThreeCirclesMark(size: 84, isPulsing: true)

            VStack(spacing: Theme.Spacing.sm) {
                Text("Getting today ready…")
                    .font(Theme.Typography.title)
                    .foregroundStyle(Theme.Colors.primaryText)

                Text(status)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.secondaryText)
            }

            ProgressView(value: progress)
                .tint(Theme.Colors.move)
                .frame(maxWidth: 240)
        }
        .padding(Theme.Spacing.xl)
    }

    private func submit() {
        focusedField = nil
        Task {
            await store.signIn(email: email, password: password)
        }
    }
}
