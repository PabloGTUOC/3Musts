import SwiftUI
import ThreeMustsKit

struct ProfileView: View {
    @Environment(AppStore.self) private var store

    @State private var sessions: [SessionInfoValue] = []
    @State private var sessionsLoading = false
    @State private var sessionsError: LocalizedStringKey?
    @State private var workTimeError: LocalizedStringKey?

    @State private var versionTapCount = 0
    @State private var showDebugServerCard = false
    @State private var healthErrorHint: LocalizedStringKey?

    private var weekdayItems: [(iso: Int, short: String, full: String)] {
        let formatter = DateFormatter()
        formatter.locale = L10n.locale(for: store.language)
        let veryShort = formatter.veryShortWeekdaySymbols ?? ["S", "M", "T", "W", "T", "F", "S"]
        let fullNames = formatter.weekdaySymbols ?? ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
        let order = [(1, 1), (2, 2), (3, 3), (4, 4), (5, 5), (6, 6), (7, 0)]
        return order.map { iso, idx in
            (iso: iso, short: veryShort[idx], full: fullNames[idx])
        }
    }
    private let languageItems: [(code: String, label: String)] = [
        ("en", "English"), ("de", "Deutsch"), ("es", "Español")
    ]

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
                VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                    headerView

                    workHoursCard

                    nudgesAndPracticeCard

                    sessionsCard

                    aboutSectionCard

                    #if DEBUG
                    if showDebugServerCard {
                        DebugServerCard()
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
                Group {
                    if store.isOffline {
                        Text("Offline")
                    } else {
                        Text("\(store.pendingSyncCount) pending")
                    }
                }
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
                    .accessibilityLabel(
                        active
                            ? Text("\(item.full), enabled")
                            : Text("\(item.full), disabled")
                    )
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
                            Text(DayRules.formattedMinutes(interval, locale: L10n.locale(for: store.language)))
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
                        .accessibilityIdentifier("language_option_\(item.code)")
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
                    .accessibilityLabel(Text("Refresh devices"))
                }
            }

            if let sessionsError {
                Text(sessionsError)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.secondaryText)
            } else if sessions.isEmpty {
                Text(
                    store.isOffline
                        ? LocalizedStringKey("Connect to manage signed-in devices.")
                        : LocalizedStringKey("No active sessions found.")
                )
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
        formatter.locale = L10n.locale(for: store.language)
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}
