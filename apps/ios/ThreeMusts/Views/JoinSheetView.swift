import SwiftUI
import ThreeMustsKit
import UIKit

struct JoinSheetView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var inviteInput: String = ""
    @State private var isCheckingInvite: Bool = false
    @State private var invitePreview: InvitePreviewValue?
    @State private var resolvedCode: String?
    @State private var lookupError: LocalizedStringKey?

    @State private var name: String = ""
    @State private var password: String = ""
    @State private var showPassword: Bool = false
    @State private var isSubmitting: Bool = false
    @State private var submitError: LocalizedStringKey?

    @State private var lookupTask: Task<Void, Never>?
    @FocusState private var focusedField: Field?

    private enum Field {
        case invite
        case name
        case password
    }

    private var deviceTimezone: String {
        TimeZone.current.identifier
    }

    private var canSubmit: Bool {
        resolvedCode != nil
            && invitePreview != nil
            && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && password.count >= 10
            && !isSubmitting
    }

    var body: some View {
        ZStack {
            Theme.Colors.background
                .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                    headerView

                    inviteCodeCard

                    if let preview = invitePreview {
                        accountDetailsCard(email: preview.email)
                    }
                }
                .padding(Theme.Spacing.lg)
                .padding(.bottom, Theme.Spacing.xxl)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .onAppear {
            if let pending = store.pendingInviteInput, !pending.isEmpty, inviteInput.isEmpty {
                inviteInput = pending
                triggerLookup(immediate: true)
            }
        }
        .onChange(of: store.pendingInviteInput) { _, newValue in
            if let newValue, !newValue.isEmpty, newValue != inviteInput {
                inviteInput = newValue
                triggerLookup(immediate: true)
            }
        }
        .onChange(of: inviteInput) { _, _ in
            triggerLookup(immediate: false)
        }
    }

    // MARK: - Header

    private var headerView: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Join 3Musts")
                    .font(Theme.Typography.screenTitle)
                    .foregroundStyle(Theme.Colors.primaryText)
                    .accessibilityIdentifier("join_sheet_title")
            }
            Spacer()
            Button {
                store.pendingInviteInput = nil
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.Colors.primaryText)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Theme.Colors.surface))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Close"))
            .accessibilityIdentifier("join_close_button")
        }
    }

    // MARK: - Invite Code Card

    private var inviteCodeCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text("Invite link or code")
                .font(Theme.Typography.cardTitle)
                .foregroundStyle(Theme.Colors.primaryText)

            HStack(spacing: Theme.Spacing.sm) {
                TextField("Invite link or code", text: $inviteInput)
                    .accessibilityIdentifier("invite_code_field")
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .focused($focusedField, equals: .invite)
                    .submitLabel(.search)
                    .onSubmit { triggerLookup(immediate: true) }
                    .padding(.horizontal, Theme.Spacing.md)
                    .frame(minHeight: 48)
                    .background(
                        RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous)
                            .fill(Theme.Colors.surfaceSubtle)
                    )
                    .foregroundStyle(Theme.Colors.primaryText)

                Button {
                    if let pasted = UIPasteboard.general.string {
                        inviteInput = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
                        triggerLookup(immediate: true)
                    }
                } label: {
                    Text("Paste")
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(Theme.Colors.meditate)
                        .padding(.horizontal, Theme.Spacing.md)
                        .frame(minHeight: 48)
                        .background(
                            Capsule().fill(Theme.Colors.meditate.opacity(0.14))
                        )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("invite_paste_button")
            }

            if isCheckingInvite {
                HStack(spacing: Theme.Spacing.sm) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Checking invite…")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Colors.secondaryText)
                }
            }

            if let lookupError {
                HStack(alignment: .top, spacing: Theme.Spacing.sm) {
                    Image(systemName: "exclamationmark.circle.fill")
                    Text(lookupError)
                        .font(Theme.Typography.caption)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(Theme.Colors.stretch)
                .accessibilityIdentifier("invite_lookup_error")
            }
        }
        .threeMustsCard()
    }

    // MARK: - Account Details Card

    private func accountDetailsCard(email: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text("Account details")
                .font(Theme.Typography.cardTitle)
                .foregroundStyle(Theme.Colors.primaryText)

            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text("Email")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.secondaryText)

                HStack(spacing: Theme.Spacing.sm) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Theme.Colors.move)
                    Text(email)
                        .font(Theme.Typography.roundedBody)
                        .foregroundStyle(Theme.Colors.primaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer()
                }
                .padding(.horizontal, Theme.Spacing.lg)
                .frame(minHeight: 48)
                .background(
                    RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous)
                        .fill(Theme.Colors.surfaceSubtle)
                )
                .accessibilityIdentifier("join_email_readonly")
            }

            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text("Name")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.secondaryText)

                TextField("Your name", text: $name)
                    .accessibilityIdentifier("join_name_field")
                    .textContentType(.name)
                    .focused($focusedField, equals: .name)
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
                HStack {
                    Text("Password")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Colors.secondaryText)
                    Spacer()
                    Text("At least 10 characters")
                        .font(.caption2)
                        .foregroundStyle(Theme.Colors.secondaryText)
                }

                HStack(spacing: Theme.Spacing.sm) {
                    Group {
                        if showPassword {
                            TextField("Password", text: $password)
                        } else {
                            SecureField("Password", text: $password)
                        }
                    }
                    .accessibilityIdentifier("join_password_field")
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .focused($focusedField, equals: .password)
                    .submitLabel(.go)
                    .onSubmit { submit() }

                    Button {
                        showPassword.toggle()
                    } label: {
                        Image(systemName: showPassword ? "eye.slash" : "eye")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Theme.Colors.secondaryText)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(showPassword ? Text("Hide password") : Text("Show password"))
                    .accessibilityIdentifier("toggle_password_visibility")
                }
                .padding(.leading, Theme.Spacing.lg)
                .padding(.trailing, Theme.Spacing.xs)
                .frame(minHeight: 50)
                .background(
                    RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous)
                        .fill(Theme.Colors.surfaceSubtle)
                )
                .foregroundStyle(Theme.Colors.primaryText)
            }

            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text("Timezone")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.secondaryText)

                HStack(spacing: Theme.Spacing.sm) {
                    Image(systemName: "globe")
                        .foregroundStyle(Theme.Colors.secondaryText)
                    Text(deviceTimezone)
                        .font(Theme.Typography.roundedBody)
                        .foregroundStyle(Theme.Colors.secondaryText)
                    Spacer()
                }
                .padding(.horizontal, Theme.Spacing.lg)
                .frame(minHeight: 46)
                .background(
                    RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous)
                        .fill(Theme.Colors.surfaceSubtle)
                )
            }

            if let submitError {
                HStack(alignment: .top, spacing: Theme.Spacing.sm) {
                    Image(systemName: "exclamationmark.circle.fill")
                    Text(submitError)
                        .font(Theme.Typography.caption)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(Theme.Colors.stretch)
                .accessibilityIdentifier("join_submit_error")
            }

            Button(action: submit) {
                Group {
                    if isSubmitting {
                        ProgressView()
                            .tint(Theme.Colors.background)
                    } else {
                        Text("Create account")
                    }
                }
                .font(.system(.headline, design: .rounded, weight: .semibold))
                .foregroundStyle(Theme.Colors.background)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 54)
                .background(Capsule().fill(Theme.Colors.primaryText.opacity(canSubmit ? 1.0 : 0.35)))
            }
            .buttonStyle(.plain)
            .disabled(!canSubmit)
            .accessibilityIdentifier("create_account_button")
        }
        .threeMustsCard()
    }

    // MARK: - Actions

    private func triggerLookup(immediate: Bool) {
        lookupTask?.cancel()
        submitError = nil

        guard let code = InviteCodeParser.extractCode(from: inviteInput) else {
            isCheckingInvite = false
            invitePreview = nil
            resolvedCode = nil
            lookupError = nil
            return
        }

        // Only auto-lookup short bare codes once they look like a full code or after user stops typing;
        // URLs or Paste trigger immediately.
        let delayNanos: UInt64 = immediate ? 0 : 350_000_000

        lookupTask = Task {
            if delayNanos > 0 {
                try? await Task.sleep(nanoseconds: delayNanos)
            }
            guard !Task.isCancelled else { return }
            await performLookup(code: code)
        }
    }

    @MainActor
    private func performLookup(code: String) async {
        isCheckingInvite = true
        lookupError = nil
        defer { isCheckingInvite = false }

        do {
            let preview = try await store.lookupInvite(code: code)
            guard !Task.isCancelled else { return }
            resolvedCode = code
            invitePreview = preview
            lookupError = nil
        } catch APIError.notFound {
            guard !Task.isCancelled else { return }
            resolvedCode = nil
            invitePreview = nil
            lookupError = "This invite has expired or was already used. Ask for a new one."
        } catch {
            guard !Task.isCancelled else { return }
            resolvedCode = nil
            invitePreview = nil
            lookupError = LocalizedStringKey(error.localizedDescription)
        }
    }

    private func submit() {
        guard canSubmit, let code = resolvedCode else { return }
        focusedField = nil
        submitError = nil
        isSubmitting = true

        Task {
            do {
                try await store.acceptInviteAndBootstrap(
                    code: code,
                    name: name,
                    password: password,
                    timezone: deviceTimezone
                )
            } catch APIError.notFound {
                isSubmitting = false
                submitError = "This invite has expired or was already used. Ask for a new one."
            } catch {
                isSubmitting = false
                submitError = LocalizedStringKey(error.localizedDescription)
            }
        }
    }
}
