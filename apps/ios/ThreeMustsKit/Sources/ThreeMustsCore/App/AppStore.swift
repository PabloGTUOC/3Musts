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

    public private(set) var streakCurrent: Int = 0
    public private(set) var streakBest: Int = 0
    public private(set) var pendingSyncCount: Int = 0
    public private(set) var isOffline: Bool = false
    public private(set) var isSyncingNow: Bool = false
    public private(set) var breathHolds: Bool = true
    public private(set) var language: String = "en"
    public private(set) var rejectedBanners: [RejectedEventBannerRecord] = []
    public private(set) var imageDataCache: [String: Data] = [:]

    public let modelContainer: ModelContainer
    private let sessionStore: any SessionStoring
    private let api: APIService
    private let syncEngine: SyncEngine
    private let mediaCache: MediaCache
    private var debouncedSyncTask: Task<Void, Never>?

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

        let service = APIService(
            baseURL: baseURL,
            sessionStore: keychain
        )
        self.api = service
        self.syncEngine = SyncEngine(modelContainer: container, transport: service, mediaCache: mediaCache)

        Task { [weak self] in
            await service.setOnSignOut { [weak self] in
                await self?.handleForcedSignOut()
            }
        }

        if let existing = keychain.load() {
            self.currentSession = existing
            self.authPhase = .ready
            reloadLocalState()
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
        } catch {
            if currentSession == nil {
                authPhase = .signedOut
            } else {
                // Login succeeded, bootstrap had partial network issue — allow entering app offline-ready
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

    public func signOut() {
        debouncedSyncTask?.cancel()
        sessionStore.clear()
        currentSession = nil
        authPhase = .signedOut
        signInError = nil
    }

    private func handleForcedSignOut() {
        signOut()
        signInError = "Your session expired. Please sign in again."
    }

    // MARK: - Lifecycle & Sync

    public func onAppearOrForeground() {
        guard currentSession != nil, case .ready = authPhase else { return }
        reloadLocalState()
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
            isOffline = false
            reloadLocalState()
            await refreshOnlineSummary()
        } catch {
            isOffline = true
            reloadLocalState()
        }
    }

    private func scheduleDebouncedSync() {
        debouncedSyncTask?.cancel()
        debouncedSyncTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            await self?.syncNow()
        }
    }

    private func refreshOnlineSummary() async {
        let today = DateCutoff.localDateString(for: Date(), timeZone: .current)
        do {
            let summary = try await api.fetchStatsSummary(today: today)
            streakCurrent = summary.streaks.overall.current
            streakBest = summary.streaks.overall.best
            let context = modelContainer.mainContext
            if let cursor = try? context.fetch(FetchDescriptor<SyncCursorRecord>()).first {
                cursor.cachedStreakCurrent = streakCurrent
                cursor.cachedStreakBest = streakBest
                try? context.save()
            }
            isOffline = false
        } catch {
            // Stay silent offline; local fallback streak is already loaded
        }
    }

    // MARK: - Logging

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
        scheduleDebouncedSync()
    }

    public func dismissRejectedBanner(_ banner: RejectedEventBannerRecord) {
        banner.dismissed = true
        try? modelContainer.mainContext.save()
        reloadLocalState()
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
            let offset = abs(DateCutoff.daysBetween(allPlans[0].localDate, today)) % allPlans.count
            todayPlan = allPlans[offset]
        } else {
            todayPlan = nil
        }

        // Catalogue
        if let catCache = try? context.fetch(FetchDescriptor<CatalogueCacheRecord>()).first {
            catalogue = try? JSONDecoder().decode(CataloguePayload.self, from: catCache.jsonData)
        }

        // Settings & Cursor
        if let cursor = try? context.fetch(FetchDescriptor<SyncCursorRecord>()).first {
            breathHolds = cursor.breathHolds
            language = cursor.language
            if streakCurrent == 0 && cursor.cachedStreakCurrent > 0 {
                streakCurrent = cursor.cachedStreakCurrent
                streakBest = cursor.cachedStreakBest
            }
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

        // Pending count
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
        pendingSyncCount = pReps + pStretch + pMed

        // Rejected banners
        rejectedBanners = (try? context.fetch(FetchDescriptor<RejectedEventBannerRecord>(
            predicate: #Predicate { $0.dismissed == false },
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        ))) ?? []

        // Offline streak fallback if never fetched online
        if isOffline || streakCurrent == 0 {
            let localStreak = computeLocalStreakFallback(in: context, today: today)
            if localStreak.current > streakCurrent {
                streakCurrent = localStreak.current
                streakBest = max(streakBest, localStreak.best)
            }
        }

        preloadVisibleImages()
    }

    private func computeLocalStreakFallback(in context: ModelContext, today: String) -> StreakCounts {
        let allReps = (try? context.fetch(FetchDescriptor<RepEntryRecord>())) ?? []
        let allStretch = (try? context.fetch(FetchDescriptor<StretchSessionRecord>())) ?? []
        let allMed = (try? context.fetch(FetchDescriptor<MeditationSessionRecord>())) ?? []
        let plans = (try? context.fetch(FetchDescriptor<CachedPlanRecord>())) ?? []
        let planTargets = Dictionary(uniqueKeysWithValues: plans.map { ($0.localDate, $0.targets) })

        let dates = Set(allReps.map(\.localDate) + allStretch.map(\.localDate) + allMed.map(\.localDate) + [today])
        var completion: [String: Bool] = [:]
        for d in dates {
            let eval = DayRules.evaluateDay(
                localDate: d,
                targets: planTargets[d] ?? DayTargets(),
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
            completion[d] = eval.complete
        }
        return DayRules.computeOverallStreak(completionByDate: completion, today: today)
    }
}
