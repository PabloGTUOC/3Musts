import Foundation
import SwiftData
import ThreeMustsKit
import UserNotifications

@MainActor
final class NotificationManager: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationManager()

    private weak var store: AppStore?
    private var baseURL: URL = URL(string: "http://localhost:8088")!

    private override init() {
        super.init()
    }

    func configure(store: AppStore, baseURL: URL) {
        self.store = store
        self.baseURL = baseURL
        registerCategories()
        UNUserNotificationCenter.current().delegate = self
    }

    func updateBaseURL(_ baseURL: URL) {
        self.baseURL = baseURL
    }

    func registerCategories() {
        let add10 = UNNotificationAction(
            identifier: NudgeCategory.add10Action,
            title: "+10",
            options: [] // Runs in background without opening the app
        )
        let repsCategory = UNNotificationCategory(
            identifier: NudgeCategory.reps,
            actions: [add10],
            intentIdentifiers: [],
            options: []
        )
        let eveningCategory = UNNotificationCategory(
            identifier: NudgeCategory.evening,
            actions: [],
            intentIdentifiers: [],
            options: []
        )
        UNUserNotificationCenter.current().setNotificationCategories([repsCategory, eveningCategory])
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return settings.authorizationStatus
    }

    @discardableResult
    func requestAuthorization() async -> Bool {
        registerCategories()
        do {
            let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
            #if DEBUG
            if granted && ProcessInfo.processInfo.arguments.contains("--schedule-test-nudge") {
                await scheduleTestNudgeNow()
            }
            #endif
            return granted
        } catch {
            return false
        }
    }

    #if DEBUG
    func scheduleTestNudgeNow() async {
        registerCategories()
        let lang = store?.language ?? AppGroupConfig.appLanguage
        let content = UNMutableNotificationContent()
        content.title = L10n.string("Time to move", language: lang)
        content.body = NudgeScheduler.repNudgeBody(
            remaining: RemainingRepsByBlock(legs: 40, core: 100, upper: 65),
            language: lang
        )
        content.sound = .default
        content.categoryIdentifier = NudgeCategory.reps
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 2, repeats: false)
        let req = UNNotificationRequest(identifier: "nudge.debug.preview", content: content, trigger: trigger)
        try? await UNUserNotificationCenter.current().add(req)
    }
    #endif

    func reschedule(settings: UserSettingsValue, evaluation: DayEvaluation) {
        Task { @MainActor in
            await rescheduleAsync(settings: settings, evaluation: evaluation)
        }
    }

    func rescheduleAsync(settings: UserSettingsValue, evaluation: DayEvaluation) async {
        let center = UNUserNotificationCenter.current()
        let notifSettings = await center.notificationSettings()
        let status = notifSettings.authorizationStatus
        guard status == .authorized || status == .provisional || status == .ephemeral else {
            return
        }

        // Remove all previously scheduled 3Musts nudges before adding updated ones
        let pending = await center.pendingNotificationRequests()
        let oldIds = pending.map(\.identifier).filter { $0.hasPrefix("nudge.") }
        if !oldIds.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: oldIds)
        }

        let target = max(1, evaluation.move.targetReps)
        let remaining = RemainingRepsByBlock(
            legs: max(0, target - evaluation.move.legs),
            core: max(0, target - evaluation.move.core),
            upper: max(0, target - evaluation.move.upper)
        )
        var missing: [Must] = []
        if !evaluation.stretch.done { missing.append(.stretch) }
        if !evaluation.meditate.done { missing.append(.meditate) }
        if !evaluation.move.done { missing.append(.move) }

        let schedule = NudgeScheduler.buildSchedule(
            settings: settings,
            now: Date(),
            timeZone: .current,
            remainingReps: remaining,
            missingMusts: missing,
            isDayComplete: evaluation.complete,
            horizonDays: 3,
            defaultBlockTarget: target,
            language: settings.language
        )

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current

        for item in schedule {
            let content = UNMutableNotificationContent()
            content.title = item.title
            content.body = item.body
            content.sound = .default
            content.categoryIdentifier = item.categoryIdentifier

            let comps = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: item.fireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            let request = UNNotificationRequest(identifier: item.identifier, content: content, trigger: trigger)
            try? await center.add(request)
        }
    }

    // MARK: - UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    private struct CompletionBox: @unchecked Sendable {
        let call: () -> Void
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let actionId = response.actionIdentifier
        let categoryId = response.notification.request.content.categoryIdentifier

        guard actionId == NudgeCategory.add10Action, categoryId == NudgeCategory.reps else {
            completionHandler()
            return
        }

        let box = CompletionBox(call: completionHandler)
        Task { @MainActor in
            await self.handleAdd10Action()
            box.call()
        }
    }

    private func handleAdd10Action() async {
        let container: ModelContainer
        if let store {
            container = store.modelContainer
        } else if let created = try? PersistenceContainer.makeContainer() {
            container = created
        } else {
            return
        }

        _ = try? NotificationQuickLogHandler.logTenRepsToFirstIncompleteBlock(modelContainer: container)

        if let store {
            store.reloadLocalState()
            await rescheduleAsync(settings: store.settings, evaluation: store.evaluation)
            await store.syncNow()
        } else {
            let keychain = KeychainSessionStore()
            if keychain.load() != nil {
                let api = APIService(baseURL: baseURL, sessionStore: keychain)
                let engine = SyncEngine(modelContainer: container, transport: api)
                let today = DateCutoff.localDateString(for: Date(), timeZone: .current)
                _ = try? await engine.sync(today: today)
            }
        }
    }
}
