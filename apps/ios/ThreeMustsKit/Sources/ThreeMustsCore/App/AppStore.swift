import Foundation
import Observation
import SwiftData
import ThreeMustsAPI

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

    public private(set) var todayDate: String = DateCutoff.localDateString(for: Date(), timeZone: .current)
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

    public var onRescheduleNudges: (@MainActor (UserSettingsValue, DayEvaluation) -> Void)?

    public let modelContainer: ModelContainer
    private let sessionStore: any SessionStoring
    private let api: APIService
    private let syncEngine: SyncEngine
    private let mediaCache: MediaCache
    private let networkMonitor = NetworkMonitor()
    private var debouncedSyncTask: Task<Void, Never>?

    private static let voiceGuidanceKey = "meditation_voice_guidance_enabled"
    private static let didPromptNotificationsKey = "did_prompt_notifications_after_signin"

    public init(baseURL: URL) {
        let container: ModelContainer
        do {
            container = try PersistenceContainer.makeContainer()
        } catch {
            fatalError("Failed to initialize SwiftData container: \(error)")
        }
        self.modelContainer = container
        let keychain = KeychainSessionStore()
        self.sessionStore = keychain
        self.mediaCache = MediaCache()
        self.serverBaseURLString = baseURL.absoluteString
        if UserDefaults.standard.object(forKey: Self.voiceGuidanceKey) == nil {
            UserDefaults.standard.set(true, forKey: Self.voiceGuidanceKey)
        }
        self.voiceGuidanceDefault = UserDefaults.standard.bool(forKey: Self.voiceGuidanceKey)

        let service = APIService(
            baseURL: baseURL,
            sessionStore: keychain
        )
        self.api = service
        self.syncEngine = SyncEngine(modelContainer: container, transport: service, mediaCache: mediaCache)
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
        await api.updateBaseURL(url)
        if currentSession != nil {
            await syncNow()
        }
    }

    // MARK: - Auth

    public func signIn(email: String, password: String) async {
        signInError = nil
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedEmail.isEmpty, !password.isEmpty else {
            signInError = "Enter your email and password."
            return
        }

        authPhase = .bootstrapping(progress: 0.05, status: "Signing in…")
        do {
            let session = try await api.login(
                email: trimmedEmail,
                password: password,
                deviceName: "iPhone"
            )
            currentSession = session
            let today = DateCutoff.localDateString(for: Date(), timeZone: .current)
            todayDate = today

            try await syncEngine.bootstrap(today: today) { [weak self] progress, status in
                Task { @MainActor in
                    self?.authPhase = .bootstrapping(progress: progress, status: status)
                }
            }

            reloadLocalState()
            await refreshOnlineSummary()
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

    public func markNotificationPromptHandled() {
        UserDefaults.standard.set(true, forKey: Self.didPromptNotificationsKey)
        shouldPromptNotificationPermission = false
    }

    public func signOut() {
        debouncedSyncTask?.cancel()
        let hadSession = currentSession != nil
        if hadSession {
            Task { [api] in
                try? await api.logout()
            }
        }
        sessionStore.clear()
        currentSession = nil
        authPhase = .signedOut
        signInError = nil
    }

    private func handleForcedSignOut() {
        debouncedSyncTask?.cancel()
        sessionStore.clear()
        currentSession = nil
        authPhase = .signedOut
        signInError = "Your session expired. Please sign in again."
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
        } catch {
            isOffline = true
            reloadLocalState()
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
            device: SyncEngine.deviceName,
            syncState: .pending
        )
        let context = modelContainer.mainContext
        context.insert(entry)
        try? context.save()

        reloadLocalState()
        onRescheduleNudges?(settings, evaluation)
        scheduleDebouncedSync()
    }

    /// Deletes the last own (non-deleted) rep entry of `block` today via a delete event.
    @discardableResult
    public func undoLastRep(block: Block) -> Bool {
        let now = Date()
        let localDate = DateCutoff.localDateString(for: now, timeZone: .current)
        let blockRaw = block.rawValue
        let device = SyncEngine.deviceName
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
        scheduleDebouncedSync()
        return true
    }

    public func canUndo(block: Block) -> Bool {
        let localDate = todayDate
        let blockRaw = block.rawValue
        let device = SyncEngine.deviceName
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

    public func logStretchSession(setName: String, activeSeconds: Int, startedAt: Date, endedAt: Date) {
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
            device: SyncEngine.deviceName,
            syncState: .pending
        )
        let context = modelContainer.mainContext
        context.insert(session)
        try? context.save()

        reloadLocalState()
        onRescheduleNudges?(settings, evaluation)
        scheduleDebouncedSync()
    }

    public func logMeditationSession(
        practice: MeditationPracticeKind,
        seconds: Int,
        startedAt: Date,
        endedAt: Date
    ) {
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
            device: SyncEngine.deviceName,
            syncState: .pending
        )
        let context = modelContainer.mainContext
        context.insert(session)
        try? context.save()

        reloadLocalState()
        onRescheduleNudges?(settings, evaluation)
        scheduleDebouncedSync()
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
            reasons.append("Least recently used")
        }
        if standingOnly || (candidate.standing == true && current?.standing != true) {
            reasons.append("Standing")
        }
        if let candLoad = candidate.load, let curLoad = current?.load, loadRank(candLoad) < loadRank(curLoad) {
            reasons.append("Lower load")
        }
        if reasons.isEmpty {
            reasons.append("Least recently used")
        }
        return "Why: " + reasons.prefix(2).joined(separator: " · ")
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
        if let language { record.language = language }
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

        preloadVisibleImages()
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
