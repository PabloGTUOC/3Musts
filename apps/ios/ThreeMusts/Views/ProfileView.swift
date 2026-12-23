import SwiftUI
import ThreeMustsKit

struct ProfileView: View {
    @Environment(AppStore.self) private var store

    @State private var sessions: [SessionInfoValue] = []
    @State private var sessionsLoading = false
    @State private var sessionsError: String?
    @State private var workTimeError: String?

    @State private var versionTapCount = 0
    @State private var showDebugServerCard = false
    @State private var serverInput: String = ""
    @State private var serverSavedHint: String?
    @State private var healthErrorHint: String?

    private let weekdayItems: [(iso: Int, short: String)] = [
        (1, "M"), (2, "T"), (3, "W"), (4, "T"), (5, "F"), (6, "S"), (7, "S")
    ]
    private let languageItems: [(code: String, label: String)] = [
        ("en", "English"), ("de", "Deutsch"), ("es", "Español")
    ]

    private var appVersion: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "Version \(short) (\(build))"
    }

    var body: some View {
        ZStack {
            Theme.Colors.background
                .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                    headerView

                    workHoursCard

                    nudgesAndPracticeCard

                    sessionsCard

                    aboutSectionCard

                    #if DEBUG
                    if showDebugServerCard {
                        debugServerCard
                    }
                    #endif
                }
                .padding(.horizontal, Theme.Spacing.lg)
                .padding(.top, Theme.Spacing.xs)
                .padding(.bottom, Theme.Spacing.xxl)
            }
            .refreshable {
                await store.syncNow()
                await loadSessions()
            }
        }
        .task {
            serverInput = store.serverBaseURLString
            await loadSessions()
        }
    }

    // MARK: - Header

    private var headerView: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                if let session = store.currentSession {
                    Text(session.email)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Colors.secondaryText)
                }
                Text("Profile")
                    .font(Theme.Typography.screenTitle)
                    .foregroundStyle(Theme.Colors.primaryText)
                    .accessibilityIdentifier("profile_title")
            }

            Spacer()

            if store.pendingSyncCount > 0 || store.isOffline {
                Text(store.isOffline ? "Offline" : "\(store.pendingSyncCount) pending")
                    .font(.caption2.weight(.semibold))
                    .roundedDigits()
                    .foregroundStyle(Theme.Colors.secondaryText)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Theme.Colors.surface))
            }
        }
    }

    // MARK: - Work Hours Card

    private var workHoursCard: some View {
        let startBinding = Binding<Date>(
            get: { dateFromHHMM(store.settings.workStart) },
            set: { newDate in
                let formatted = hhmmFromDate(newDate)
                if formatted >= store.settings.workEnd {
                    workTimeError = "Start time must be before end time."
                    return
                }
                workTimeError = nil
                store.updateSettings(workStart: formatted)
            }
        )

        let endBinding = Binding<Date>(
            get: { dateFromHHMM(store.settings.workEnd) },
            set: { newDate in
                let formatted = hhmmFromDate(newDate)
                if formatted <= store.settings.workStart {
                    workTimeError = "End time must be after start time."
                    return
                }
                workTimeError = nil
                store.updateSettings(workEnd: formatted)
            }
        )

        return VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text("Work hours")
                .font(Theme.Typography.cardTitle)
                .foregroundStyle(Theme.Colors.primaryText)

            HStack(spacing: 6) {
                ForEach(weekdayItems, id: \.iso) { item in
                    let active = store.settings.workDays.contains(item.iso)
                    Button {
                        toggleWeekday(item.iso)
                    } label: {
                        Text(item.short)
                            .font(.system(.subheadline, design: .rounded, weight: .bold))
                            .foregroundStyle(active ? .white : Theme.Colors.secondaryText)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 44)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(active ? Theme.Colors.move : Theme.Colors.surfaceSubtle)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Weekday \(item.iso), \(active ? "enabled" : "disabled")")
                }
            }

            HStack(spacing: Theme.Spacing.md) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Start")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Colors.secondaryText)
                    DatePicker("Start", selection: startBinding, displayedComponents: .hourAndMinute)
                        .labelsHidden()
                        .roundedDigits()
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 4) {
                    Text("End")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Colors.secondaryText)
                    DatePicker("End", selection: endBinding, displayedComponents: .hourAndMinute)
                        .labelsHidden()
                        .roundedDigits()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let workTimeError {
                Text(workTimeError)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.stretch)
            }
        }
        .threeMustsCard()
    }

    // MARK: - Nudges & Practice Card

    private var nudgesAndPracticeCard: some View {
        let breathHoldsBinding = Binding<Bool>(
            get: { store.settings.breathHolds },
            set: { store.updateSettings(breathHolds: $0) }
        )
        let voiceBinding = Binding<Bool>(
            get: { store.voiceGuidanceDefault },
            set: { store.updateSettings(voiceGuidance: $0) }
        )
        let healthBinding = Binding<Bool>(
            get: { store.appleHealthEnabled },
            set: { newValue in
                Task {
                    let enabled = await store.setAppleHealthEnabled(newValue)
                    if newValue && !enabled {
                        healthErrorHint = "Could not enable Apple Health access. Check Privacy → Health in Settings."
                    } else {
                        healthErrorHint = nil
                    }
                }
            }
        )

        return VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text("Nudges & Practice")
                .font(Theme.Typography.cardTitle)
                .foregroundStyle(Theme.Colors.primaryText)

            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text("Nudge interval")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.secondaryText)

                HStack(spacing: Theme.Spacing.sm) {
                    ForEach([60, 90, 120], id: \.self) { interval in
                        let selected = store.settings.nudgeInterval == interval
                        Button {
                            Haptics.impact(.light)
                            store.updateSettings(nudgeInterval: interval)
                        } label: {
                            Text("\(interval) min")
                                .font(.system(.subheadline, design: .rounded, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(selected ? .white : Theme.Colors.primaryText)
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 44)
                                .background(
                                    Capsule().fill(selected ? Theme.Colors.move : Theme.Colors.surfaceSubtle)
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("nudge_interval_\(interval)")
                    }
                }
            }

            Divider()

            Toggle(isOn: breathHoldsBinding) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Breath holds")
                        .font(Theme.Typography.roundedBody)
                        .foregroundStyle(Theme.Colors.primaryText)
                    Text("Include hold phases in Box and 4-7-8 openers")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Colors.secondaryText)
                }
            }
            .tint(Theme.Colors.meditate)

            Divider()

            Toggle(isOn: voiceBinding) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Voice guidance default")
                        .font(Theme.Typography.roundedBody)
                        .foregroundStyle(Theme.Colors.primaryText)
                    Text("Speak meditation cues aloud by default")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Colors.secondaryText)
                }
            }
            .tint(Theme.Colors.meditate)

            Divider()

            Toggle(isOn: healthBinding) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Apple Health")
                        .font(Theme.Typography.roundedBody)
                        .foregroundStyle(Theme.Colors.primaryText)
                    Text("Write meditations as mindful minutes and stretches as flexibility workouts")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Colors.secondaryText)
                }
            }
            .tint(Theme.Colors.stretch)
            .accessibilityIdentifier("apple_health_toggle")

            if let healthErrorHint {
                Text(healthErrorHint)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.stretch)
            }

            Divider()

            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text("Language")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.secondaryText)

                HStack(spacing: Theme.Spacing.sm) {
                    ForEach(languageItems, id: \.code) { item in
                        let selected = store.settings.language == item.code
                        Button {
                            Haptics.impact(.light)
                            store.updateSettings(language: item.code)
                        } label: {
                            Text(item.label)
                                .font(.system(.footnote, design: .rounded, weight: .semibold))
                                .foregroundStyle(selected ? .white : Theme.Colors.primaryText)
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 44)
                                .background(
                                    Capsule().fill(selected ? Theme.Colors.meditate : Theme.Colors.surfaceSubtle)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .threeMustsCard()
    }

    // MARK: - Sessions Card

    private var sessionsCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack {
                Text("Devices")
                    .font(Theme.Typography.cardTitle)
                    .foregroundStyle(Theme.Colors.primaryText)
                Spacer()
                if sessionsLoading {
                    ProgressView()
                } else {
                    Button {
                        Task { await loadSessions() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.Colors.secondaryText)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Refresh devices")
                }
            }

            if let sessionsError {
                Text(sessionsError)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.secondaryText)
            } else if sessions.isEmpty {
                Text(store.isOffline ? "Connect to manage signed-in devices." : "No active sessions found.")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.secondaryText)
            } else {
                ForEach(sessions) { session in
                    HStack(spacing: Theme.Spacing.md) {
                        Image(systemName: session.deviceName.lowercased().contains("watch") ? "applewatch" : "iphone")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(session.current ? Theme.Colors.move : Theme.Colors.secondaryText)
                            .frame(width: 28)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(session.deviceName)
                                    .font(Theme.Typography.roundedBody)
                                    .foregroundStyle(Theme.Colors.primaryText)
                                if session.current {
                                    Text("This device")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(Theme.Colors.move)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(Theme.Colors.move.opacity(0.14)))
                                }
                            }
                            Text("Signed in \(formattedSessionDate(session.createdAt))")
                                .font(.caption2)
                                .roundedDigits()
                                .foregroundStyle(Theme.Colors.secondaryText)
                        }

                        Spacer()

                        Button {
                            Task { await revoke(session) }
                        } label: {
                            Text("Revoke")
                                .font(.system(.caption, design: .rounded, weight: .bold))
                                .foregroundStyle(Theme.Colors.stretch)
                                .padding(.horizontal, 12)
                                .frame(minHeight: 36)
                                .background(Capsule().fill(Theme.Colors.stretch.opacity(0.14)))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 4)
                }
            }

            Button {
                store.signOut()
            } label: {
                Text("Sign out")
                    .font(.system(.body, design: .rounded, weight: .semibold))
                    .foregroundStyle(Theme.Colors.stretch)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 48)
                    .background(Capsule().fill(Theme.Colors.stretch.opacity(0.14)))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("sign_out_button")
        }
        .threeMustsCard()
    }

    // MARK: - About Card

    private var aboutSectionCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(spacing: Theme.Spacing.md) {
                ThreeCirclesMark(size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text("3Musts")
                        .font(Theme.Typography.cardTitle)
                        .foregroundStyle(Theme.Colors.primaryText)

                    Text(appVersion)
                        .font(Theme.Typography.caption)
                        .roundedDigits()
                        .foregroundStyle(Theme.Colors.secondaryText)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            #if DEBUG
                            versionTapCount += 1
                            if versionTapCount >= 5 {
                                withAnimation(.snappy) {
                                    showDebugServerCard.toggle()
                                }
                                versionTapCount = 0
                                Haptics.impact(.medium)
                            }
                            #endif
                        }
                        .accessibilityIdentifier("profile_version_label")
                }
                Spacer()
            }

            Divider()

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

            Divider()

            Text("3Musts is a personal habit tracker, not medical advice. Stop if you feel pain. The rib cues are general movement cues and not a treatment for rib flare.")
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Colors.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .threeMustsCard()
    }

    // MARK: - Debug Server Override Card

    #if DEBUG
    private var debugServerCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack {
                Text("Server (Debug)")
                    .font(Theme.Typography.cardTitle)
                    .foregroundStyle(Theme.Colors.primaryText)
                Spacer()
                Text("LAN test")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Theme.Colors.streakText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Theme.Colors.streak.opacity(0.18)))
            }

            TextField("http://192.168.1.10:8088", text: $serverInput)
                .textInputAutocapitalization(.never)
                .keyboardType(.URL)
                .autocorrectionDisabled()
                .font(.system(.subheadline, design: .monospaced))
                .padding(.horizontal, Theme.Spacing.md)
                .frame(minHeight: 46)
                .background(
                    RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous)
                        .fill(Theme.Colors.surfaceSubtle)
                )
                .accessibilityIdentifier("debug_server_field")

            HStack(spacing: Theme.Spacing.sm) {
                Button {
                    let trimmed = serverInput.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard let url = URL(string: trimmed), url.scheme != nil, url.host != nil else {
                        serverSavedHint = "Enter a valid http(s) URL."
                        return
                    }
                    UserDefaults.standard.set(trimmed, forKey: ServerConfig.debugOverrideKey)
                    NotificationManager.shared.updateBaseURL(url)
                    serverSavedHint = "Using \(trimmed)"
                    Task {
                        await store.updateBaseURL(url)
                    }
                } label: {
                    Text("Save & Sync")
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(Theme.Colors.move))
                }
                .buttonStyle(.plain)

                Button {
                    UserDefaults.standard.removeObject(forKey: ServerConfig.debugOverrideKey)
                    let def = ServerConfig.defaultBaseURL
                    serverInput = def.absoluteString
                    NotificationManager.shared.updateBaseURL(def)
                    serverSavedHint = "Reset to default"
                    Task {
                        await store.updateBaseURL(def)
                    }
                } label: {
                    Text("Reset")
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .foregroundStyle(Theme.Colors.secondaryText)
                        .padding(.horizontal, Theme.Spacing.lg)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(Theme.Colors.surfaceSubtle))
                }
                .buttonStyle(.plain)
            }

            if let serverSavedHint {
                Text(serverSavedHint)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.secondaryText)
            }
        }
        .threeMustsCard()
    }
    #endif

    // MARK: - Helpers

    private func toggleWeekday(_ isoDay: Int) {
        var days = Set(store.settings.workDays)
        if days.contains(isoDay) {
            if days.count > 1 {
                days.remove(isoDay)
            }
        } else {
            days.insert(isoDay)
        }
        Haptics.impact(.light)
        store.updateSettings(workDays: Array(days).sorted())
    }

    private func dateFromHHMM(_ hhmm: String) -> Date {
        let parts = hhmm.split(separator: ":")
        let h = parts.count == 2 ? (Int(parts[0]) ?? 9) : 9
        let m = parts.count == 2 ? (Int(parts[1]) ?? 0) : 0
        var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        comps.hour = h
        comps.minute = m
        return Calendar.current.date(from: comps) ?? Date()
    }

    private func hhmmFromDate(_ date: Date) -> String {
        let comps = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", comps.hour ?? 9, comps.minute ?? 0)
    }

    private func loadSessions() async {
        sessionsLoading = true
        sessionsError = nil
        defer { sessionsLoading = false }
        do {
            sessions = try await store.fetchSessions()
        } catch {
            sessionsError = store.isOffline ? "Offline — connect to view devices." : "Could not load sessions."
        }
    }

    private func revoke(_ session: SessionInfoValue) async {
        do {
            try await store.revokeSession(id: session.id)
            if session.current {
                store.signOut()
            } else {
                sessions.removeAll { $0.id == session.id }
            }
        } catch {
            sessionsError = "Could not revoke session."
        }
    }

    private func formattedSessionDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}
