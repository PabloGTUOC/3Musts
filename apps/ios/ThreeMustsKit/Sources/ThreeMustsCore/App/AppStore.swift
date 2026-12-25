import Foundation
import Observation
import SwiftData
import ThreeMustsAPI

#if canImport(WidgetKit)
import WidgetKit
#endif

@MainActor
@Observable
public final class AppStore {
    public enum AuthPhase: Equatable {
        case signedOut
        case bootstrapping(progress: Double, status: String)
        case ready
    }

    public private(set) var authPhase: AuthPhase = .signedOut
    public private(set) var currentSession: StoredSession?
    public private(set) var signInError: String?
    public var isAdmin: Bool { currentSession?.resolvedRole == "admin" }

    // Invite & Deep-link state
    public var pendingInviteInput: String?
    public var showJoinSheet: Bool = false
    public var alreadySignedInAlertEmail: String?

    public private(set) var todayDate: String = DateCutoff.localDateString(for: Date(), timeZone: .current)
    public private(set) var firstTrackedDate: String = DateCutoff.localDateString(for: Date(), timeZone: .current)
    public private(set) var todayPlan: CachedPlanRecord?
    public private(set) var catalogue: CataloguePayload?
    public private(set) var evaluation: DayEvaluation = DayRules.evaluateDay(
        localDate: DateCutoff.localDateString(for: Date(), timeZone: .current),
        targets: DayTargets(),
        repEntries: [],
        stretchSessions: [],
        meditationSessions: []
    )

    public private(set) var allStreaks: AllStreaks = AllStreaks()
    public var streakCurrent: Int { allStreaks.overall.current }
    public var streakBest: Int { allStreaks.overall.best }

    public private(set) var settings: UserSettingsValue = UserSettingsValue()
    public var breathHolds: Bool { settings.breathHolds }
    public var language: String { settings.language }
    public var voiceGuidanceDefault: Bool {
        didSet {
            UserDefaults.standard.set(voiceGuidanceDefault, forKey: Self.voiceGuidanceKey)
        }
    }

    public private(set) var pendingSyncCount: Int = 0
    public private(set) var isOffline: Bool = false
    public private(set) var isSyncingNow: Bool = false
    public private(set) var rejectedBanners: [RejectedEventBannerRecord] = []
    public private(set) var imageDataCache: [String: Data] = [:]
    public private(set) var serverBaseURLString: String
    public var shouldPromptNotificationPermission: Bool = false
    public var appleHealthEnabled: Bool {
        didSet {
            AppGroupConfig.appleHealthEnabled = appleHealthEnabled
        }
    }

    public var onRescheduleNudges: (@MainActor (UserSettingsValue, DayEvaluation) -> Void)?
    public var onStateDidChange: (@MainActor () -> Void)?
    public var onSyncDidFailOffline: (@MainActor () -> Void)?

    public let modelContainer: ModelContainer
    public let deviceName: String
    private let sessionStore: any SessionStoring
    private let api: APIService
    private let syncEngine: SyncEngine
    private let healthCoordinator: HealthExportCoordinator
    private let mediaCache: MediaCache
    private let networkMonitor = NetworkMonitor()
    private var debouncedSyncTask: Task<Void, Never>?

    private static let voiceGuidanceKey = "meditation_voice_guidance_enabled"
    private static let didPromptNotificationsKey = "did_prompt_notifications_after_signin"
    private static let languageChosenByUserKey = "languageChosenByUser"

    public var languageChosenByUser: Bool {
        get { UserDefaults.standard.bool(forKey: Self.languageChosenByUserKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.languageChosenByUserKey) }
    }

    public init(baseURL: URL, deviceName: String = SyncEngine.defaultDeviceName) {
        let container: ModelContainer
        do {
            container = try PersistenceContainer.makeContainer()
        } catch {
            fatalError("Failed to initialize SwiftData container: \(error)")
        }
        self.modelContainer = container
        self.deviceName = deviceName
        let keychain = KeychainSessionStore()
        self.sessionStore = keychain
        self.mediaCache = MediaCache()
        self.serverBaseURLString = baseURL.absoluteString
        AppGroupConfig.saveActiveBaseURL(baseURL)
        self.appleHealthEnabled = AppGroupConfig.appleHealthEnabled
        if UserDefaults.standard.object(forKey: Self.voiceGuidanceKey) == nil {
            UserDefaults.standard.set(deviceName != "watch", forKey: Self.voiceGuidanceKey)
        }
        self.voiceGuidanceDefault = UserDefaults.standard.bool(forKey: Self.voiceGuidanceKey)

        let service = APIService(
            baseURL: baseURL,
            sessionStore: keychain
        )
        self.api = service
        self.syncEngine = SyncEngine(modelContainer: container, transport: service, mediaCache: mediaCache)
        self.healthCoordinator = HealthExportCoordinator(modelContainer: container)
        self.isOffline = !networkMonitor.isSatisfied

        Task { [weak self] in
            await service.setOnSignOut { [weak self] in
                await self?.handleForcedSignOut()
            }
        }

        networkMonitor.start { [weak self] satisfied in
            Task { @MainActor [weak self] in
                self?.handleConnectivityChange(satisfied: satisfied)
            }
        }

        if let existing = keychain.load() {
            self.currentSession = existing
            self.authPhase = .ready
            reloadLocalState()
        } else {
            let initialLang = L10n.preferredDeviceLanguage()
            self.settings = UserSettingsValue(language: initialLang)
            AppGroupConfig.appLanguage = initialLang
        }
    }

    // MARK: - Connectivity & Debug Base URL

    private func handleConnectivityChange(satisfied: Bool) {
        let wasOffline = isOffline
        isOffline = !satisfied
        if satisfied && wasOffline && currentSession != nil, case .ready = authPhase {
            Task {
                await syncNow()
            }
        }
    }

    public func updateBaseURL(_ url: URL) async {
        serverBaseURLString = url.absoluteString
        AppGroupConfig.saveActiveBaseURL(url)
        await api.updateBaseURL(url)
        if currentSession != nil {
            await syncNow()
        }
    }

    // MARK: - Auth

    public func signIn(email: String, password: String) async {
        signInError = nil
        let uiLang = languageChosenByUser ? language : L10n.preferredDeviceLanguage()
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedEmail.isEmpty, !password.isEmpty else {
            signInError = L10n.string("Enter your email and password.", language: uiLang)
            return
        }

        authPhase = .bootstrapping(progress: 0.05, status: L10n.string("Signing in…", language: uiLang))
        do {
            let previousUserId = currentSession?.userId
            let session = try await api.login(
                email: trimmedEmail,
                password: password,
                deviceName: "iPhone"
            )
            if previousUserId != nil && previousUserId != session.userId {
                clearUserLocalData()
            }
            currentSession = session
            let today = DateCutoff.localDateString(for: Date(), timeZone: .current)
            todayDate = today

            try await syncEngine.bootstrap(today: today) { [weak self] progress, status in
                Task { @MainActor in
                    self?.authPhase = .bootstrapping(progress: progress, status: status)
                }
            }

            await applyFirstSignInLanguageIfNeeded()

            reloadLocalState()
            await refreshOnlineSummary()
            onStateDidChange?()
            reloadWidgets()
            authPhase = .ready
            if !UserDefaults.standard.bool(forKey: Self.didPromptNotificationsKey) {
                shouldPromptNotificationPermission = true
            }
        } catch {
            if currentSession == nil {
                authPhase = .signedOut
            } else {
                reloadLocalState()
                authPhase = .ready
            }
            if case APIError.invalidCredentials(let msg) = error {
                signInError = msg
            } else if case .signedOut = authPhase {
                signInError = error.localizedDescription
            }
        }
    }

    // MARK: - Invites & Deep Links

    public func handleIncomingURL(_ url: URL) {
        guard let code = InviteCodeParser.extractCode(from: url) else {
            return
        }
        if let session = currentSession, case .ready = authPhase {
            alreadySignedInAlertEmail = session.email
            return
        }
        if case .bootstrapping = authPhase, let session = currentSession {
            alreadySignedInAlertEmail = session.email
            return
        }
        pendingInviteInput = code
        showJoinSheet = true
    }

    public func lookupInvite(code: String) async throws -> InvitePreviewValue {
        try await api.lookupInvite(code: code)
    }

    public func acceptInviteAndBootstrap(
        code: String,
        name: String,
        password: String,
        timezone: String
    ) async throws {
        let uiLang = languageChosenByUser ? language : L10n.preferredDeviceLanguage()
        let session = try await api.acceptInvite(
            code: code,
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            password: password,
            timezone: timezone,
            deviceName: "iPhone"
        )
        clearUserLocalData()
        currentSession = session
        showJoinSheet = false
        pendingInviteInput = nil
        signInError = nil
        authPhase = .bootstrapping(progress: 0.10, status: L10n.string("Creating account…", language: uiLang))

        let today = DateCutoff.localDateString(for: Date(), timeZone: .current)
        todayDate = today
        do {
            try await syncEngine.bootstrap(today: today) { [weak self] progress, status in
                Task { @MainActor in
                    self?.authPhase = .bootstrapping(progress: progress, status: status)
                }
            }
            await applyFirstSignInLanguageIfNeeded()
            reloadLocalState()
            await refreshOnlineSummary()
            onStateDidChange?()
            reloadWidgets()
            authPhase = .ready
            if !UserDefaults.standard.bool(forKey: Self.didPromptNotificationsKey) {
                shouldPromptNotificationPermission = true
            }
        } catch {
            reloadLocalState()
            onStateDidChange?()
            reloadWidgets()
            authPhase = .ready
        }
    }

    public func listInvites() async throws -> InviteListValue {
        try await api.listInvites()
    }

    public func createInvite(email: String) async throws -> CreatedInviteValue {
        try await api.createInvite(email: email.trimmingCharacters(in: .whitespacesAndNewlines), role: "member")
    }

    public func revokeInvite(code: String) async throws {
        try await api.revokeInvite(code: code)
    }

    private func applyFirstSignInLanguageIfNeeded() async {
        guard !languageChosenByUser else { return }
        let preferred = L10n.preferredDeviceLanguage()
        languageChosenByUser = true

        let context = modelContainer.mainContext
        let record = (try? context.fetch(FetchDescriptor<UserSettingsRecord>()).first) ?? {
            let created = UserSettingsRecord()
            context.insert(created)
            return created
        }()
        record.language = preferred
        record.timezone = TimeZone.current.identifier
        record.updatedAt = Date()
        record.pendingPatch = true

        if let cursor = try? context.fetch(FetchDescriptor<SyncCursorRecord>()).first {
            cursor.language = preferred
        }
        AppGroupConfig.appLanguage = preferred
        try? context.save()

        if let langPayload = Components.Schemas.UserSettingsPatch.LanguagePayload(rawValue: preferred) {
            let patch = Components.Schemas.UserSettingsPatch(
                workHours: .init(days: record.workDays, start: record.workStart, end: record.workEnd),
                nudgeInterval: record.nudgeInterval,
                equipment: record.equipment,
                breathHolds: record.breathHolds,
                language: langPayload,
                timezone: record.timezone
            )
            if let updated = try? await api.updateSettings(patch) {
                record.language = updated.language.rawValue
                record.updatedAt = updated.updatedAt
                record.pendingPatch = false
                if let cursor = try? context.fetch(FetchDescriptor<SyncCursorRecord>()).first {
                    cursor.language = updated.language.rawValue
                }
                try? context.save()
            }
        }
    }

    public func markNotificationPromptHandled() {
        UserDefaults.standard.set(true, forKey: Self.didPromptNotificationsKey)
        shouldPromptNotificationPermission = false
    }

    public func signOut() {
        debouncedSyncTask?.cancel()
        let tokenToRevoke = currentSession?.accessToken
        sessionStore.clear()
        if let tokenToRevoke {
            Task { [api] in
                try? await api.logout(bearerToken: tokenToRevoke)
            }
        }
        currentSession = nil
        clearUserLocalData()
        authPhase = .signedOut
        signInError = nil
        onStateDidChange?()
        reloadWidgets()
    }

    private func handleForcedSignOut() {
        debouncedSyncTask?.cancel()
        sessionStore.clear()
        currentSession = nil
        clearUserLocalData()
        authPhase = .signedOut
        signInError = L10n.string("Your session expired. Please sign in again.", language: language)
        onStateDidChange?()
        reloadWidgets()
    }

    private func clearUserLocalData() {
        let context = modelContainer.mainContext
        try? context.delete(model: RepEntryRecord.self)
        try? context.delete(model: StretchSessionRecord.self)
        try? context.delete(model: MeditationSessionRecord.self)
        try? context.delete(model: CachedPlanRecord.self)
        try? context.delete(model: SyncCursorRecord.self)
        try? context.delete(model: RejectedEventBannerRecord.self)
        try? context.delete(model: PendingSwapRecord.self)
        try? context.delete(model: CachedDaySummaryRecord.self)
        try? context.delete(model: UserSettingsRecord.self)
        try? context.delete(model: CachedStreaksRecord.self)
        try? context.save()

        let today = DateCutoff.localDateString(for: Date(), timeZone: .current)
        todayDate = today
        firstTrackedDate = today
        todayPlan = nil
        allStreaks = AllStreaks()
        rejectedBanners = []
        pendingSyncCount = 0
        evaluation = DayRules.evaluateDay(
            localDate: today,
            targets: DayTargets(),
            repEntries: [],
            stretchSessions: [],
            meditationSessions: []
        )
        let preferredLang = languageChosenByUser ? language : L10n.preferredDeviceLanguage()
        settings = UserSettingsValue(language: preferredLang)
        AppGroupConfig.appLanguage = preferredLang
    }

    // MARK: - Lifecycle & Sync

    public func onAppearOrForeground() {
        guard currentSession != nil, case .ready = authPhase else { return }
        reloadLocalState()
        onRescheduleNudges?(settings, evaluation)
        Task {
            await syncNow()
        }
    }

    public func syncNow() async {
        guard currentSession != nil else { return }
        isSyncingNow = true
        defer { isSyncingNow = false }

        let today = DateCutoff.localDateString(for: Date(), timeZone: .current)
        todayDate = today

        do {
            _ = try await syncEngine.sync(today: today)
            isOffline = !networkMonitor.isSatisfied
            reloadLocalState()
            await refreshOnlineSummary()
            onRescheduleNudges?(settings, evaluation)
            onStateDidChange?()
            reloadWidgets()
        } catch {
            isOffline = true
            reloadLocalState()
            onSyncDidFailOffline?()
        }
    }

    private func scheduleDebouncedSync() {
        debouncedSyncTask?.cancel()
        debouncedSyncTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            await self?.syncNow()
        }
    }

    private func refreshOnlineSummary() async {
        let today = DateCutoff.localDateString(for: Date(), timeZone: .current)
        do {
            let summary = try await api.fetchStatsSummary(today: today)
            let fetched = AllStreaks(
                overall: StreakCounts(current: summary.streaks.overall.current, best: summary.streaks.overall.best),
                stretch: StreakCounts(current: summary.streaks.stretch.current, best: summary.streaks.stretch.best),
                meditate: StreakCounts(current: summary.streaks.meditate.current, best: summary.streaks.meditate.best),
                move: StreakCounts(current: summary.streaks.move.current, best: summary.streaks.move.best)
            )
            allStreaks = fetched

            let context = modelContainer.mainContext
            if let cursor = try? context.fetch(FetchDescriptor<SyncCursorRecord>()).first {
                cursor.cachedStreakCurrent = fetched.overall.current
                cursor.cachedStreakBest = fetched.overall.best
            }
            let streaksRecord = (try? context.fetch(FetchDescriptor<CachedStreaksRecord>()).first) ?? {
                let rec = CachedStreaksRecord()
                context.insert(rec)
                return rec
            }()
            streaksRecord.overallCurrent = fetched.overall.current
            streaksRecord.overallBest = fetched.overall.best
            streaksRecord.stretchCurrent = fetched.stretch.current
            streaksRecord.stretchBest = fetched.stretch.best
            streaksRecord.meditateCurrent = fetched.meditate.current
            streaksRecord.meditateBest = fetched.meditate.best
            streaksRecord.moveCurrent = fetched.move.current
            streaksRecord.moveBest = fetched.move.best
            streaksRecord.updatedAt = Date()
            try? context.save()
            isOffline = false
        } catch {
            // Keep cached/local fallback streaks
        }
    }

    // MARK: - Logging (always local-first, never blocks on network)

    public func logReps(block: Block, reps: Int) {
        guard reps > 0 else { return }
        let now = Date()
        let tz = TimeZone.current
        let localDate = DateCutoff.localDateString(for: now, timeZone: tz)
        todayDate = localDate

        let exerciseId = currentExerciseId(for: block)
        let entry = RepEntryRecord(
            localDate: localDate,
            timezone: tz.identifier,
            block: block,
            exerciseId: exerciseId,
            reps: reps,
            occurredAt: now,
            device: deviceName,
            syncState: .pending
        )
        let context = modelContainer.mainContext
        context.insert(entry)
        try? context.save()

        reloadLocalState()
        onRescheduleNudges?(settings, evaluation)
        onStateDidChange?()
        reloadWidgets()
        scheduleDebouncedSync()
    }

    /// Deletes the last own (non-deleted) rep entry of `block` today via a delete event.
    @discardableResult
    public func undoLastRep(block: Block) -> Bool {
        let now = Date()
        let localDate = DateCutoff.localDateString(for: now, timeZone: .current)
        let blockRaw = block.rawValue
        let device = deviceName
        let context = modelContainer.mainContext

        let descriptor = FetchDescriptor<RepEntryRecord>(
            predicate: #Predicate {
                $0.localDate == localDate &&
                $0.blockRaw == blockRaw &&
                $0.deletedAt == nil &&
                $0.device == device
            },
            sortBy: [SortDescriptor(\.occurredAt, order: .reverse)]
        )

        guard let target = try? context.fetch(descriptor).first else {
            return false
        }

        target.deletedAt = now
        target.deleteSyncState = .pending
        try? context.save()

        reloadLocalState()
        onRescheduleNudges?(settings, evaluation)
        onStateDidChange?()
        reloadWidgets()
        scheduleDebouncedSync()
        return true
    }

    /// Deletes any specific rep chunk on today's date (used in History Day Detail corrections).
    @discardableResult
    public func deleteRepEntry(_ entry: RepEntryRecord) -> Bool {
        let now = Date()
        let localDate = DateCutoff.localDateString(for: now, timeZone: .current)
        guard entry.localDate == localDate, entry.deletedAt == nil else {
            return false
        }
        entry.deletedAt = now
        entry.deleteSyncState = .pending
        try? modelContainer.mainContext.save()

        reloadLocalState()
        onRescheduleNudges?(settings, evaluation)
        onStateDidChange?()
        reloadWidgets()
        scheduleDebouncedSync()
        return true
    }

    public func canUndo(block: Block) -> Bool {
        let localDate = todayDate
        let blockRaw = block.rawValue
        let device = deviceName
        let context = modelContainer.mainContext

        let descriptor = FetchDescriptor<RepEntryRecord>(
            predicate: #Predicate {
                $0.localDate == localDate &&
                $0.blockRaw == blockRaw &&
                $0.deletedAt == nil &&
                $0.device == device
            }
        )
        return ((try? context.fetchCount(descriptor)) ?? 0) > 0
    }

    @discardableResult
    public func logStretchSession(
        setName: String,
        activeSeconds: Int,
        startedAt: Date,
        endedAt: Date,
        alreadyWrittenToHealth: Bool = false
    ) -> UUID {
        let now = endedAt
        let tz = TimeZone.current
        let localDate = DateCutoff.localDateString(for: startedAt, timeZone: tz)
        todayDate = localDate

        let session = StretchSessionRecord(
            localDate: localDate,
            timezone: tz.identifier,
            setName: setName,
            activeSeconds: max(0, activeSeconds),
            startedAt: startedAt,
            endedAt: endedAt,
            occurredAt: now,
            device: deviceName,
            syncState: .pending,
            healthWritten: alreadyWrittenToHealth
        )
        let context = modelContainer.mainContext
        context.insert(session)
        try? context.save()

        reloadLocalState()
        onRescheduleNudges?(settings, evaluation)
        onStateDidChange?()
        reloadWidgets()
        scheduleDebouncedSync()

        if !alreadyWrittenToHealth && appleHealthEnabled {
            let sid = session.id
            Task { [healthCoordinator] in
                await healthCoordinator.exportStretchIfNeeded(sessionId: sid, enabled: true)
            }
        }
        return session.id
    }

    @discardableResult
    public func logMeditationSession(
        practice: MeditationPracticeKind,
        seconds: Int,
        startedAt: Date,
        endedAt: Date
    ) -> UUID {
        let now = endedAt
        let tz = TimeZone.current
        let localDate = DateCutoff.localDateString(for: startedAt, timeZone: tz)
        todayDate = localDate

        let session = MeditationSessionRecord(
            localDate: localDate,
            timezone: tz.identifier,
            practice: practice,
            seconds: max(0, seconds),
            startedAt: startedAt,
            endedAt: endedAt,
            occurredAt: now,
            device: deviceName,
            syncState: .pending
        )
        let context = modelContainer.mainContext
        context.insert(session)
        try? context.save()

        reloadLocalState()
        onRescheduleNudges?(settings, evaluation)
        onStateDidChange?()
        reloadWidgets()
        scheduleDebouncedSync()

        if appleHealthEnabled {
            let sid = session.id
            Task { [healthCoordinator] in
                await healthCoordinator.exportMeditationIfNeeded(sessionId: sid, enabled: true)
            }
        }
        return session.id
    }

    public func dismissRejectedBanner(_ banner: RejectedEventBannerRecord) {
        banner.dismissed = true
        try? modelContainer.mainContext.save()
        reloadLocalState()
    }

    // MARK: - Swap (README §3.3)

    public func loadSwapAlternatives(
        date: String,
        block: Block,
        standingOnly: Bool
    ) async -> [SwapAlternativeItem] {
        let currentId = plan(for: date)?.exerciseId(for: block) ?? currentExerciseId(for: block)
        let currentEx = catalogueExercise(id: currentId)
        let recentIds = recentlyUsedExerciseIds(before: date, block: block)

        let ids: [String]
        do {
            ids = try await api.fetchPlanAlternatives(
                date: date,
                block: block,
                standingOnly: standingOnly,
                today: todayDate
            )
        } catch {
            // Offline fallback from cached catalogue
            let pool = (catalogue?.exercises ?? []).filter { ex in
                ex.block == block &&
                ex.id != currentId &&
                (!standingOnly || ex.standing == true)
            }
            let sorted = pool.sorted { lhs, rhs in
                let lhsRecent = recentIds[lhs.id] ?? ""
                let rhsRecent = recentIds[rhs.id] ?? ""
                if lhsRecent != rhsRecent {
                    return lhsRecent < rhsRecent
                }
                return lhs.id < rhs.id
            }
            ids = Array(sorted.prefix(3).map(\.id))
        }

        return ids.compactMap { id -> SwapAlternativeItem? in
            guard let ex = catalogueExercise(id: id) else { return nil }
            let hint = swapReasonHint(
                candidate: ex,
                current: currentEx,
                standingOnly: standingOnly,
                lastUsedDate: recentIds[ex.id]
            )
            return SwapAlternativeItem(exercise: ex, reasonHint: hint)
        }
    }

    public func swapExercise(
        date: String,
        block: Block,
        exerciseId: String,
        standingOnly: Bool
    ) {
        let context = modelContainer.mainContext
        if let existing = (try? context.fetch(FetchDescriptor<CachedPlanRecord>(
            predicate: #Predicate { $0.localDate == date }
        )).first) {
            existing.setExerciseId(exerciseId, for: block, markSwapped: true)
        } else {
            let newPlan = CachedPlanRecord(
                localDate: date,
                stretchSet: DateCutoff.stretchSetForDate(date),
                legsExerciseId: block == .legs ? exerciseId : currentExerciseId(for: .legs),
                coreExerciseId: block == .core ? exerciseId : currentExerciseId(for: .core),
                upperExerciseId: block == .upper ? exerciseId : currentExerciseId(for: .upper),
                stretchTargetSeconds: evaluation.stretch.targetSeconds,
                meditateTargetSeconds: evaluation.meditate.targetSeconds,
                moveTargetReps: evaluation.move.targetReps,
                legsSwapped: block == .legs,
                coreSwapped: block == .core,
                upperSwapped: block == .upper
            )
            context.insert(newPlan)
        }

        let swapKey = "\(date):\(block.rawValue)"
        if let queued = try? context.fetch(FetchDescriptor<PendingSwapRecord>(
            predicate: #Predicate { $0.key == swapKey }
        )).first {
            queued.exerciseId = exerciseId
            queued.standingOnly = standingOnly
            queued.createdAt = Date()
        } else {
            context.insert(PendingSwapRecord(
                localDate: date,
                block: block,
                exerciseId: exerciseId,
                standingOnly: standingOnly
            ))
        }
        try? context.save()

        reloadLocalState()
        reloadWidgets()
        onStateDidChange?()
        Task {
            await syncNow()
        }
    }

    public func earlierRepsBreakdown(
        localDate: String,
        block: Block,
        excludingExerciseId: String
    ) -> [(exerciseName: String, reps: Int)] {
        let context = modelContainer.mainContext
        let blockRaw = block.rawValue
        let entries = (try? context.fetch(FetchDescriptor<RepEntryRecord>(
            predicate: #Predicate {
                $0.localDate == localDate &&
                $0.blockRaw == blockRaw &&
                $0.deletedAt == nil
            },
            sortBy: [SortDescriptor(\.occurredAt)]
        ))) ?? []

        var totals: [String: Int] = [:]
        var order: [String] = []
        for entry in entries where entry.exerciseId != excludingExerciseId {
            if totals[entry.exerciseId] == nil {
                order.append(entry.exerciseId)
            }
            totals[entry.exerciseId, default: 0] += entry.reps
        }
        return order.compactMap { exId in
            guard let count = totals[exId], count > 0 else { return nil }
            let name = catalogueExercise(id: exId)?.localizedName(language: language) ?? exId
            return (exerciseName: name, reps: count)
        }
    }

    private func recentlyUsedExerciseIds(before date: String, block: Block) -> [String: String] {
        let context = modelContainer.mainContext
        let plans = (try? context.fetch(FetchDescriptor<CachedPlanRecord>(
            predicate: #Predicate { $0.localDate < date },
            sortBy: [SortDescriptor(\.localDate)]
        ))) ?? []
        var map: [String: String] = [:]
        for p in plans {
            map[p.exerciseId(for: block)] = p.localDate
        }
        return map
    }

    private func swapReasonHint(
        candidate: CatalogueExercise,
        current: CatalogueExercise?,
        standingOnly: Bool,
        lastUsedDate: String?
    ) -> String {
        var reasons: [String] = []
        if lastUsedDate == nil {
            reasons.append(L10n.string("Least recently used", language: language))
        }
        if standingOnly || (candidate.standing == true && current?.standing != true) {
            reasons.append(L10n.string("Standing", language: language))
        }
        if let candLoad = candidate.load, let curLoad = current?.load, loadRank(candLoad) < loadRank(curLoad) {
            reasons.append(L10n.string("Lower load", language: language))
        }
        if reasons.isEmpty {
            reasons.append(L10n.string("Least recently used", language: language))
        }
        let joined = reasons.prefix(2).joined(separator: " · ")
        return L10n.format("Why: %@", language: language, joined)
    }

    private func loadRank(_ load: String) -> Int {
        switch load {
        case "L": return 0
        case "M": return 1
        case "H": return 2
        default: return 1
        }
    }

    // MARK: - History & Day Detail

    public func cachedMonthEvaluations(year: Int, month: Int) -> [String: DayEvaluation] {
        let (from, to) = monthDateBounds(year: year, month: month)
        return mergedEvaluations(from: from, to: to)
    }

    public func fetchMonthHistory(year: Int, month: Int) async -> [String: DayEvaluation] {
        let (from, to) = monthDateBounds(year: year, month: month)
        if let remoteDays = try? await api.fetchStatsDays(from: from, to: to) {
            let context = modelContainer.mainContext
            for day in remoteDays {
                let date = day.localDate
                let rec = (try? context.fetch(FetchDescriptor<CachedDaySummaryRecord>(
                    predicate: #Predicate { $0.localDate == date }
                )).first) ?? {
                    let created = CachedDaySummaryRecord(localDate: date)
                    context.insert(created)
                    return created
                }()
                rec.stretchDone = day.stretch.done
                rec.stretchBestSeconds = day.stretch.bestSeconds
                rec.stretchTotalSeconds = day.stretch.totalSeconds
                rec.stretchTargetSeconds = day.stretch.targetSeconds
                rec.meditateDone = day.meditate.done
                rec.meditateBestSeconds = day.meditate.bestSeconds
                rec.meditateTotalSeconds = day.meditate.totalSeconds
                rec.meditateTargetSeconds = day.meditate.targetSeconds
                rec.moveDone = day.move.done
                rec.moveTargetReps = day.move.targetReps
                rec.moveLegs = day.move.legs
                rec.moveCore = day.move.core
                rec.moveUpper = day.move.upper
                rec.complete = day.complete
                rec.mustsDone = day.mustsDone
                rec.updatedAt = Date()
            }
            try? context.save()
        }
        return mergedEvaluations(from: from, to: to)
    }

    private func mergedEvaluations(from: String, to: String) -> [String: DayEvaluation] {
        let context = modelContainer.mainContext
        let cached = (try? context.fetch(FetchDescriptor<CachedDaySummaryRecord>(
            predicate: #Predicate { $0.localDate >= from && $0.localDate <= to }
        ))) ?? []

        var map: [String: DayEvaluation] = [:]
        for item in cached {
            map[item.localDate] = item.toEvaluation()
        }

        // Overlay local events for any day with local records (especially today + offline events)
        let localReps = (try? context.fetch(FetchDescriptor<RepEntryRecord>(
            predicate: #Predicate { $0.localDate >= from && $0.localDate <= to }
        ))) ?? []
        let localStretches = (try? context.fetch(FetchDescriptor<StretchSessionRecord>(
            predicate: #Predicate { $0.localDate >= from && $0.localDate <= to }
        ))) ?? []
        let localMeds = (try? context.fetch(FetchDescriptor<MeditationSessionRecord>(
            predicate: #Predicate { $0.localDate >= from && $0.localDate <= to }
        ))) ?? []

        let plans = (try? context.fetch(FetchDescriptor<CachedPlanRecord>(
            predicate: #Predicate { $0.localDate >= from && $0.localDate <= to }
        ))) ?? []
        let planTargets = Dictionary(uniqueKeysWithValues: plans.map { ($0.localDate, $0.targets) })

        var localDates = Set(localReps.map(\.localDate) + localStretches.map(\.localDate) + localMeds.map(\.localDate))
        if todayDate >= from && todayDate <= to {
            localDates.insert(todayDate)
        }

        for date in localDates {
            let targets = planTargets[date]
                ?? map[date].map { DayTargets(stretchSeconds: $0.stretch.targetSeconds, meditateSeconds: $0.meditate.targetSeconds, moveReps: $0.move.targetReps) }
                ?? DayTargets()
            let hasPendingOnDate =
                localReps.contains { $0.localDate == date && ($0.syncState == .pending || $0.deleteSyncState == .pending) } ||
                localStretches.contains { $0.localDate == date && ($0.syncState == .pending || $0.deleteSyncState == .pending) } ||
                localMeds.contains { $0.localDate == date && ($0.syncState == .pending || $0.deleteSyncState == .pending) }

            if date == todayDate || map[date] == nil || hasPendingOnDate {
                map[date] = DayRules.evaluateDay(
                    localDate: date,
                    targets: targets,
                    repEntries: localReps.filter { $0.localDate == date }.map {
                        RepEventInput(localDate: $0.localDate, block: $0.block, exerciseId: $0.exerciseId, reps: $0.reps, isDeleted: $0.deletedAt != nil)
                    },
                    stretchSessions: localStretches.filter { $0.localDate == date }.map {
                        StretchEventInput(localDate: $0.localDate, activeSeconds: $0.activeSeconds, isDeleted: $0.deletedAt != nil)
                    },
                    meditationSessions: localMeds.filter { $0.localDate == date }.map {
                        MeditationEventInput(localDate: $0.localDate, seconds: $0.seconds, isDeleted: $0.deletedAt != nil)
                    }
                )
            }
        }
        return map
    }

    public func dayEntries(for localDate: String) -> (
        reps: [RepEntryRecord],
        stretches: [StretchSessionRecord],
        meditations: [MeditationSessionRecord]
    ) {
        let context = modelContainer.mainContext
        let reps = (try? context.fetch(FetchDescriptor<RepEntryRecord>(
            predicate: #Predicate { $0.localDate == localDate && $0.deletedAt == nil },
            sortBy: [SortDescriptor(\.occurredAt, order: .reverse)]
        ))) ?? []
        let stretches = (try? context.fetch(FetchDescriptor<StretchSessionRecord>(
            predicate: #Predicate { $0.localDate == localDate && $0.deletedAt == nil },
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
        ))) ?? []
        let meditations = (try? context.fetch(FetchDescriptor<MeditationSessionRecord>(
            predicate: #Predicate { $0.localDate == localDate && $0.deletedAt == nil },
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
        ))) ?? []
        return (reps, stretches, meditations)
    }

    public func plan(for localDate: String) -> CachedPlanRecord? {
        let context = modelContainer.mainContext
        return try? context.fetch(FetchDescriptor<CachedPlanRecord>(
            predicate: #Predicate { $0.localDate == localDate }
        )).first
    }

    public func ensurePlanLoaded(for localDate: String) async -> CachedPlanRecord? {
        if let cached = plan(for: localDate) {
            return cached
        }
        guard let fetched = try? await api.fetchPlans(from: localDate, to: localDate, today: todayDate),
              let first = fetched.first else {
            return nil
        }
        let context = modelContainer.mainContext
        let record = CachedPlanRecord(
            localDate: first.localDate,
            stretchSet: first.stretchSet.rawValue,
            legsExerciseId: first.legsExerciseId,
            coreExerciseId: first.coreExerciseId,
            upperExerciseId: first.upperExerciseId,
            stretchTargetSeconds: first.stretchTargetSeconds,
            meditateTargetSeconds: first.meditateTargetSeconds,
            moveTargetReps: first.moveTargetReps,
            legsSwapped: first.swapped.legs,
            coreSwapped: first.swapped.core,
            upperSwapped: first.swapped.upper,
            updatedAt: first.updatedAt
        )
        context.insert(record)
        try? context.save()
        return record
    }

    private func monthDateBounds(year: Int, month: Int) -> (from: String, to: String) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let comps = DateComponents(year: year, month: month, day: 1, hour: 12)
        let firstDate = cal.date(from: comps) ?? Date()
        let dayCount = cal.range(of: .day, in: .month, for: firstDate)?.count ?? 30
        let from = String(format: "%04d-%02d-01", year, month)
        let to = String(format: "%04d-%02d-%02d", year, month, dayCount)
        return (from, to)
    }

    // MARK: - Settings & Sessions

    public func updateSettings(
        workDays: [Int]? = nil,
        workStart: String? = nil,
        workEnd: String? = nil,
        nudgeInterval: Int? = nil,
        breathHolds: Bool? = nil,
        language: String? = nil,
        voiceGuidance: Bool? = nil
    ) {
        if let voiceGuidance {
            voiceGuidanceDefault = voiceGuidance
        }

        let context = modelContainer.mainContext
        let record = (try? context.fetch(FetchDescriptor<UserSettingsRecord>()).first) ?? {
            let created = UserSettingsRecord()
            context.insert(created)
            return created
        }()

        if let workDays { record.workDays = workDays }
        if let workStart { record.workStart = workStart }
        if let workEnd { record.workEnd = workEnd }
        if let nudgeInterval { record.nudgeInterval = nudgeInterval }
        if let breathHolds { record.breathHolds = breathHolds }
        if let language {
            let normalized = L10n.normalizedLanguage(language)
            record.language = normalized
            languageChosenByUser = true
            AppGroupConfig.appLanguage = normalized
        }
        record.timezone = TimeZone.current.identifier
        record.updatedAt = Date()
        record.pendingPatch = true

        if let cursor = try? context.fetch(FetchDescriptor<SyncCursorRecord>()).first {
            cursor.breathHolds = record.breathHolds
            cursor.language = record.language
        }

        try? context.save()
        reloadLocalState()
        onRescheduleNudges?(settings, evaluation)
        onStateDidChange?()
        reloadWidgets()
        scheduleDebouncedSync()
    }

    public func fetchSessions() async throws -> [SessionInfoValue] {
        let rows = try await api.listSessions()
        return rows.map {
            SessionInfoValue(
                id: $0.id,
                deviceName: $0.deviceName,
                createdAt: $0.createdAt,
                expiresAt: $0.expiresAt,
                current: $0.current
            )
        }
    }

    public func revokeSession(id: String) async throws {
        try await api.revokeSession(id: id)
    }

    // MARK: - Helpers & State Reload

    public func currentExerciseId(for block: Block) -> String {
        if let plan = todayPlan {
            return plan.exerciseId(for: block)
        }
        switch block {
        case .legs: return "repdb:bodyweight-squat"
        case .core: return "repdb:dead-bug"
        case .upper: return "repdb:push-up"
        }
    }

    public func catalogueExercise(id: String) -> CatalogueExercise? {
        catalogue?.exercise(id: id)
    }

    public func exercise(for block: Block) -> CatalogueExercise? {
        catalogue?.exercise(id: currentExerciseId(for: block))
    }

    public func todayStretchSetName() -> String {
        todayPlan?.stretchSet ?? DateCutoff.stretchSetForDate(todayDate)
    }

    public func todayStretchTimeline() -> StretchTimeline? {
        let setName = todayStretchSetName()
        guard let cat = catalogue, let stretchSet = cat.stretchSets[setName] else {
            return nil
        }
        let dict = Dictionary(uniqueKeysWithValues: cat.exercises.map { ($0.id, $0) })
        return StretchTimeline(
            setName: setName,
            stretchSet: stretchSet,
            exercisesById: dict,
            language: language
        )
    }

    public func cachedImageData(for relativePath: String) -> Data? {
        if let mem = imageDataCache[relativePath] {
            return mem
        }
        return nil
    }

    public func preloadVisibleImages() {
        var paths: [String] = []
        for block in Block.allCases {
            if let ex = exercise(for: block) {
                paths.append(contentsOf: ex.images.map(\.path))
            }
        }
        if let timeline = todayStretchTimeline() {
            for seg in timeline.segments {
                if case .work(_, _, _, _, _, _, let imgs, _, _, _) = seg.kind {
                    paths.append(contentsOf: imgs)
                }
            }
        }
        let unique = Array(Set(paths))
        Task {
            var loaded: [String: Data] = [:]
            for path in unique {
                if let data = await mediaCache.cachedImageData(for: path) {
                    loaded[path] = data
                }
            }
            if !loaded.isEmpty {
                await MainActor.run {
                    for (k, v) in loaded {
                        self.imageDataCache[k] = v
                    }
                }
            }
        }
    }

    public func reloadLocalState() {
        let context = modelContainer.mainContext
        let today = DateCutoff.localDateString(for: Date(), timeZone: .current)
        todayDate = today

        // Plan (fallback to repeating cached plans if offline > 14 days per README §6)
        let allPlans = (try? context.fetch(FetchDescriptor<CachedPlanRecord>(
            sortBy: [SortDescriptor(\.localDate)]
        ))) ?? []

        if let exact = allPlans.first(where: { $0.localDate == today }) {
            todayPlan = exact
        } else if !allPlans.isEmpty {
            let delta = DateCutoff.daysBetween(allPlans[0].localDate, today)
            let offset = ((delta % allPlans.count) + allPlans.count) % allPlans.count
            todayPlan = allPlans[offset]
        } else {
            todayPlan = nil
        }

        // Catalogue
        if let catCache = try? context.fetch(FetchDescriptor<CatalogueCacheRecord>()).first {
            catalogue = try? JSONDecoder().decode(CataloguePayload.self, from: catCache.jsonData)
        }

        // Settings
        if let settingsRecord = try? context.fetch(FetchDescriptor<UserSettingsRecord>()).first {
            settings = settingsRecord.toValue()
        } else if let cursor = try? context.fetch(FetchDescriptor<SyncCursorRecord>()).first {
            settings = UserSettingsValue(
                breathHolds: cursor.breathHolds,
                language: cursor.language
            )
        }
        AppGroupConfig.appLanguage = settings.language

        // Cached streaks
        if let cachedStreaks = try? context.fetch(FetchDescriptor<CachedStreaksRecord>()).first {
            allStreaks = cachedStreaks.toAllStreaks()
        } else if let cursor = try? context.fetch(FetchDescriptor<SyncCursorRecord>()).first,
                  allStreaks.overall.current == 0 && cursor.cachedStreakCurrent > 0 {
            allStreaks = AllStreaks(
                overall: StreakCounts(current: cursor.cachedStreakCurrent, best: cursor.cachedStreakBest)
            )
        }

        // Events for today
        let repsToday = (try? context.fetch(FetchDescriptor<RepEntryRecord>(
            predicate: #Predicate { $0.localDate == today }
        ))) ?? []
        let stretchToday = (try? context.fetch(FetchDescriptor<StretchSessionRecord>(
            predicate: #Predicate { $0.localDate == today }
        ))) ?? []
        let medToday = (try? context.fetch(FetchDescriptor<MeditationSessionRecord>(
            predicate: #Predicate { $0.localDate == today }
        ))) ?? []

        let targets = todayPlan?.targets ?? DayTargets()
        evaluation = DayRules.evaluateDay(
            localDate: today,
            targets: targets,
            repEntries: repsToday.map {
                RepEventInput(
                    localDate: $0.localDate,
                    block: $0.block,
                    exerciseId: $0.exerciseId,
                    reps: $0.reps,
                    isDeleted: $0.deletedAt != nil
                )
            },
            stretchSessions: stretchToday.map {
                StretchEventInput(
                    localDate: $0.localDate,
                    activeSeconds: $0.activeSeconds,
                    isDeleted: $0.deletedAt != nil
                )
            },
            meditationSessions: medToday.map {
                MeditationEventInput(
                    localDate: $0.localDate,
                    seconds: $0.seconds,
                    isDeleted: $0.deletedAt != nil
                )
            }
        )

        // Pending count (events + queued swaps + pending settings)
        let pendingStatus = SyncState.pending.rawValue
        let pReps = (try? context.fetchCount(FetchDescriptor<RepEntryRecord>(
            predicate: #Predicate { $0.syncStateRaw == pendingStatus || $0.deleteSyncStateRaw == pendingStatus }
        ))) ?? 0
        let pStretch = (try? context.fetchCount(FetchDescriptor<StretchSessionRecord>(
            predicate: #Predicate { $0.syncStateRaw == pendingStatus || $0.deleteSyncStateRaw == pendingStatus }
        ))) ?? 0
        let pMed = (try? context.fetchCount(FetchDescriptor<MeditationSessionRecord>(
            predicate: #Predicate { $0.syncStateRaw == pendingStatus || $0.deleteSyncStateRaw == pendingStatus }
        ))) ?? 0
        let pSwaps = (try? context.fetchCount(FetchDescriptor<PendingSwapRecord>())) ?? 0
        let pSettings = (try? context.fetchCount(FetchDescriptor<UserSettingsRecord>(
            predicate: #Predicate { $0.pendingPatch == true }
        ))) ?? 0
        pendingSyncCount = pReps + pStretch + pMed + pSwaps + pSettings

        // Rejected banners
        rejectedBanners = (try? context.fetch(FetchDescriptor<RejectedEventBannerRecord>(
            predicate: #Predicate { $0.dismissed == false },
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        ))) ?? []

        // Offline streak fallback
        let localStreaks = computeLocalStreaksFallback(in: context, today: today)
        allStreaks = AllStreaks(
            overall: StreakCounts(
                current: max(allStreaks.overall.current, localStreaks.overall.current),
                best: max(allStreaks.overall.best, localStreaks.overall.best)
            ),
            stretch: StreakCounts(
                current: max(allStreaks.stretch.current, localStreaks.stretch.current),
                best: max(allStreaks.stretch.best, localStreaks.stretch.best)
            ),
            meditate: StreakCounts(
                current: max(allStreaks.meditate.current, localStreaks.meditate.current),
                best: max(allStreaks.meditate.best, localStreaks.meditate.best)
            ),
            move: StreakCounts(
                current: max(allStreaks.move.current, localStreaks.move.current),
                best: max(allStreaks.move.best, localStreaks.move.best)
            )
        )

        firstTrackedDate = computeFirstTrackedDate(in: context, today: today)
        preloadVisibleImages()
    }

    // MARK: - Apple Health Toggle

    @discardableResult
    public func setAppleHealthEnabled(_ enabled: Bool) async -> Bool {
        guard enabled else {
            appleHealthEnabled = false
            onStateDidChange?()
            return false
        }
        do {
            let granted = try await LiveHealthKitWriter.shared.requestAuthorization()
            appleHealthEnabled = granted
            onStateDidChange?()
            return granted
        } catch {
            appleHealthEnabled = false
            onStateDidChange?()
            return false
        }
    }

    // MARK: - Watch Connectivity Bridge Helpers

    public func fetchWatchDeviceToken() async throws -> StoredSession {
        try await api.createDeviceToken(deviceName: "Apple Watch")
    }

    public func installWatchSession(_ session: StoredSession, baseURL: URL) async {
        let existing = sessionStore.load()
        let baseChanged = serverBaseURLString != baseURL.absoluteString
        let sessionChanged = existing?.userId != session.userId || existing?.refreshToken != session.refreshToken

        if baseChanged {
            serverBaseURLString = baseURL.absoluteString
            AppGroupConfig.saveActiveBaseURL(baseURL)
            await api.updateBaseURL(baseURL)
        }
        if existing == nil || sessionChanged {
            try? sessionStore.save(session)
            currentSession = session
            authPhase = .ready
            reloadLocalState()
            reloadWidgets()
            Task { [weak self] in
                await self?.bootstrapWatchIfPossible()
            }
        } else if baseChanged {
            await syncNow()
        }
    }

    private func bootstrapWatchIfPossible() async {
        let today = DateCutoff.localDateString(for: Date(), timeZone: .current)
        todayDate = today
        do {
            try await syncEngine.bootstrap(today: today) { _, _ in }
            reloadLocalState()
            await refreshOnlineSummary()
            reloadWidgets()
        } catch {
            // Keep pushed plans/catalogue from iPhone applicationContext when offline
        }
    }

    public func applyWatchContext(_ payload: WatchContextPayload) async {
        if payload.signedOut {
            debouncedSyncTask?.cancel()
            sessionStore.clear()
            currentSession = nil
            authPhase = .signedOut
            reloadWidgets()
            return
        }

        if let auth = payload.auth, let url = URL(string: auth.baseURL) {
            await installWatchSession(auth.session, baseURL: url)
        } else if let url = URL(string: payload.baseURL), url.absoluteString != serverBaseURLString {
            serverBaseURLString = url.absoluteString
            AppGroupConfig.saveActiveBaseURL(url)
            await api.updateBaseURL(url)
        }

        let context = modelContainer.mainContext
        for p in payload.plans {
            let date = p.localDate
            if let existing = try? context.fetch(FetchDescriptor<CachedPlanRecord>(
                predicate: #Predicate { $0.localDate == date }
            )).first {
                existing.stretchSet = p.stretchSet
                existing.legsExerciseId = p.legsExerciseId
                existing.coreExerciseId = p.coreExerciseId
                existing.upperExerciseId = p.upperExerciseId
                existing.stretchTargetSeconds = p.stretchTargetSeconds
                existing.meditateTargetSeconds = p.meditateTargetSeconds
                existing.moveTargetReps = p.moveTargetReps
                existing.legsSwapped = p.legsSwapped
                existing.coreSwapped = p.coreSwapped
                existing.upperSwapped = p.upperSwapped
                existing.updatedAt = payload.updatedAt
            } else {
                context.insert(CachedPlanRecord(
                    localDate: p.localDate,
                    stretchSet: p.stretchSet,
                    legsExerciseId: p.legsExerciseId,
                    coreExerciseId: p.coreExerciseId,
                    upperExerciseId: p.upperExerciseId,
                    stretchTargetSeconds: p.stretchTargetSeconds,
                    meditateTargetSeconds: p.meditateTargetSeconds,
                    moveTargetReps: p.moveTargetReps,
                    legsSwapped: p.legsSwapped,
                    coreSwapped: p.coreSwapped,
                    upperSwapped: p.upperSwapped,
                    updatedAt: payload.updatedAt
                ))
            }
        }

        if let cat = payload.catalogue, let data = try? JSONEncoder().encode(cat) {
            if let existingCat = try? context.fetch(FetchDescriptor<CatalogueCacheRecord>()).first {
                // Only overwrite if we don't already have a fuller catalogue or if empty
                if existingCat.jsonData.isEmpty || (try? JSONDecoder().decode(CataloguePayload.self, from: existingCat.jsonData))?.exercises.isEmpty == true {
                    existingCat.jsonData = data
                    existingCat.updatedAt = payload.updatedAt
                }
            } else {
                context.insert(CatalogueCacheRecord(key: "default", jsonData: data, etag: ""))
            }
        }

        let settingsRec = (try? context.fetch(FetchDescriptor<UserSettingsRecord>()).first) ?? {
            let rec = UserSettingsRecord()
            context.insert(rec)
            return rec
        }()
        if !settingsRec.pendingPatch && payload.updatedAt > settingsRec.updatedAt {
            settingsRec.breathHolds = payload.breathHolds
            settingsRec.language = payload.language
            settingsRec.updatedAt = payload.updatedAt
        }
        appleHealthEnabled = payload.appleHealthEnabled
        try? context.save()
        reloadLocalState()
        reloadWidgets()
    }

    public func exportWatchContextPayload(auth: WatchAuthPayload? = nil) -> WatchContextPayload {
        let context = modelContainer.mainContext
        let today = todayDate
        let plans = (try? context.fetch(FetchDescriptor<CachedPlanRecord>(
            predicate: #Predicate { $0.localDate >= today },
            sortBy: [SortDescriptor(\.localDate)]
        ))) ?? []
        let slimPlans = Array(plans.prefix(14)).map(WatchSlimPlan.init(record:))

        return WatchContextPayload(
            baseURL: serverBaseURLString,
            plans: slimPlans,
            catalogue: WatchContextPayload.slimCatalogue(from: catalogue),
            breathHolds: breathHolds,
            language: language,
            appleHealthEnabled: appleHealthEnabled,
            auth: auth,
            signedOut: currentSession == nil
        )
    }

    public func collectPendingWatchEvents() -> [WatchForwardedEvent] {
        (try? WatchEventForwarding.collectPendingEvents(from: modelContainer.mainContext)) ?? []
    }

    @discardableResult
    public func ingestForwardedWatchEvents(_ events: [WatchForwardedEvent]) -> Int {
        guard !events.isEmpty else { return 0 }
        let applied = (try? WatchEventForwarding.ingestForwardedEvents(events, into: modelContainer.mainContext)) ?? 0
        if applied > 0 {
            reloadLocalState()
            onRescheduleNudges?(settings, evaluation)
            reloadWidgets()
            Task {
                await syncNow()
            }
        }
        return applied
    }

    public func reloadWidgets() {
        #if canImport(WidgetKit) && (os(iOS) || os(watchOS))
        WidgetCenter.shared.reloadAllTimelines()
        #if os(iOS)
        ControlCenter.shared.reloadAllControls()
        #endif
        #endif
    }

    private func computeFirstTrackedDate(in context: ModelContext, today: String) -> String {
        var earliest = today

        if let cursor = try? context.fetch(FetchDescriptor<SyncCursorRecord>()).first,
           let tracked = cursor.firstTrackedDate,
           tracked < earliest {
            earliest = tracked
        }

        let reps = (try? context.fetch(FetchDescriptor<RepEntryRecord>(
            predicate: #Predicate { $0.deletedAt == nil }
        ))) ?? []
        for r in reps where r.localDate < earliest {
            earliest = r.localDate
        }

        let stretches = (try? context.fetch(FetchDescriptor<StretchSessionRecord>(
            predicate: #Predicate { $0.deletedAt == nil }
        ))) ?? []
        for s in stretches where s.localDate < earliest {
            earliest = s.localDate
        }

        let meds = (try? context.fetch(FetchDescriptor<MeditationSessionRecord>(
            predicate: #Predicate { $0.deletedAt == nil }
        ))) ?? []
        for m in meds where m.localDate < earliest {
            earliest = m.localDate
        }

        let cachedDays = (try? context.fetch(FetchDescriptor<CachedDaySummaryRecord>())) ?? []
        for d in cachedDays where (d.mustsDone > 0 || d.stretchTotalSeconds > 0 || d.meditateTotalSeconds > 0 || d.moveLegs > 0 || d.moveCore > 0 || d.moveUpper > 0) {
            if d.localDate < earliest {
                earliest = d.localDate
            }
        }

        return earliest
    }

    private func computeLocalStreaksFallback(in context: ModelContext, today: String) -> AllStreaks {
        let allReps = (try? context.fetch(FetchDescriptor<RepEntryRecord>())) ?? []
        let allStretch = (try? context.fetch(FetchDescriptor<StretchSessionRecord>())) ?? []
        let allMed = (try? context.fetch(FetchDescriptor<MeditationSessionRecord>())) ?? []
        let plans = (try? context.fetch(FetchDescriptor<CachedPlanRecord>())) ?? []
        let cachedDays = (try? context.fetch(FetchDescriptor<CachedDaySummaryRecord>())) ?? []
        let planTargets = Dictionary(uniqueKeysWithValues: plans.map { ($0.localDate, $0.targets) })

        var evaluations: [String: DayEvaluation] = [:]
        for item in cachedDays {
            evaluations[item.localDate] = item.toEvaluation()
        }

        let dates = Set(allReps.map(\.localDate) + allStretch.map(\.localDate) + allMed.map(\.localDate) + [today])
        for d in dates {
            let eval = DayRules.evaluateDay(
                localDate: d,
                targets: planTargets[d] ?? evaluations[d].map {
                    DayTargets(stretchSeconds: $0.stretch.targetSeconds, meditateSeconds: $0.meditate.targetSeconds, moveReps: $0.move.targetReps)
                } ?? DayTargets(),
                repEntries: allReps.filter { $0.localDate == d }.map {
                    RepEventInput(localDate: $0.localDate, block: $0.block, exerciseId: $0.exerciseId, reps: $0.reps, isDeleted: $0.deletedAt != nil)
                },
                stretchSessions: allStretch.filter { $0.localDate == d }.map {
                    StretchEventInput(localDate: $0.localDate, activeSeconds: $0.activeSeconds, isDeleted: $0.deletedAt != nil)
                },
                meditationSessions: allMed.filter { $0.localDate == d }.map {
                    MeditationEventInput(localDate: $0.localDate, seconds: $0.seconds, isDeleted: $0.deletedAt != nil)
                }
            )
            evaluations[d] = eval
        }
        return DayRules.computeAllStreaks(evaluationsByDate: evaluations, today: today)
    }
}
