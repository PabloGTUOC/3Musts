import Foundation
import SwiftData

#if canImport(HealthKit)
import HealthKit
#endif

// MARK: - HealthKit Writer Protocol

public protocol HealthKitWriting: Sendable {
    func requestAuthorization() async throws -> Bool
    func writeMindfulSession(start: Date, end: Date) async throws
    func writeFlexibilityWorkout(start: Date, end: Date, activeSeconds: Int) async throws
}

public enum HealthWriteError: Error, LocalizedError, Sendable {
    case unavailable
    case invalidDuration

    public var errorDescription: String? {
        switch self {
        case .unavailable: return L10n.string("Apple Health is not available on this device.")
        case .invalidDuration: return L10n.string("Session duration is invalid.")
        }
    }
}

// MARK: - Live HealthKit Writer

#if canImport(HealthKit)
public final class LiveHealthKitWriter: HealthKitWriting, @unchecked Sendable {
    public static let shared = LiveHealthKitWriter()

    private let healthStore: HKHealthStore?

    public init() {
        if HKHealthStore.isHealthDataAvailable() {
            self.healthStore = HKHealthStore()
        } else {
            self.healthStore = nil
        }
    }

    public func requestAuthorization() async throws -> Bool {
        guard let store = healthStore else {
            throw HealthWriteError.unavailable
        }
        guard let mindfulType = HKObjectType.categoryType(forIdentifier: .mindfulSession) else {
            throw HealthWriteError.unavailable
        }
        let workoutType = HKObjectType.workoutType()
        let toShare: Set<HKSampleType> = [mindfulType, workoutType]

        return try await withCheckedThrowingContinuation { continuation in
            store.requestAuthorization(toShare: toShare, read: []) { success, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: success)
                }
            }
        }
    }

    public func writeMindfulSession(start: Date, end: Date) async throws {
        guard let store = healthStore else {
            throw HealthWriteError.unavailable
        }
        guard end > start else {
            throw HealthWriteError.invalidDuration
        }
        guard let mindfulType = HKObjectType.categoryType(forIdentifier: .mindfulSession) else {
            throw HealthWriteError.unavailable
        }

        let sample = HKCategorySample(
            type: mindfulType,
            value: HKCategoryValue.notApplicable.rawValue,
            start: start,
            end: end
        )
        try await store.save(sample)
    }

    public func writeFlexibilityWorkout(start: Date, end: Date, activeSeconds: Int) async throws {
        guard let store = healthStore else {
            throw HealthWriteError.unavailable
        }
        guard activeSeconds > 0, end > start else {
            throw HealthWriteError.invalidDuration
        }

        let config = HKWorkoutConfiguration()
        config.activityType = .flexibility
        config.locationType = .indoor

        let builder = HKWorkoutBuilder(healthStore: store, configuration: config, device: .local())
        try await builder.beginCollection(at: start)
        let activeEnd = start.addingTimeInterval(TimeInterval(activeSeconds))
        let resolvedEnd = min(end, activeEnd) > start ? activeEnd : end
        try await builder.endCollection(at: resolvedEnd)
        _ = try await builder.finishWorkout()
    }
}
#else
public final class LiveHealthKitWriter: HealthKitWriting, @unchecked Sendable {
    public static let shared = LiveHealthKitWriter()
    public init() {}
    public func requestAuthorization() async throws -> Bool { false }
    public func writeMindfulSession(start: Date, end: Date) async throws {}
    public func writeFlexibilityWorkout(start: Date, end: Date, activeSeconds: Int) async throws {}
}
#endif

// MARK: - Exactly-Once Health Export Coordinator

public actor HealthExportCoordinator {
    private let modelContainer: ModelContainer
    private let writer: any HealthKitWriting

    public init(modelContainer: ModelContainer, writer: any HealthKitWriting = LiveHealthKitWriter.shared) {
        self.modelContainer = modelContainer
        self.writer = writer
    }

    /// Writes a flexibility workout for `sessionId` at most once (guarded by `healthWritten`).
    @discardableResult
    public func exportStretchIfNeeded(sessionId: UUID, enabled: Bool) async -> Bool {
        guard enabled else { return false }
        let context = ModelContext(modelContainer)
        guard let record = try? context.fetch(FetchDescriptor<StretchSessionRecord>(
            predicate: #Predicate { $0.id == sessionId }
        )).first else {
            return false
        }
        guard !record.healthWritten, record.deletedAt == nil, record.activeSeconds >= 30 else {
            return false
        }

        do {
            try await writer.writeFlexibilityWorkout(
                start: record.startedAt,
                end: record.endedAt,
                activeSeconds: record.activeSeconds
            )
            record.healthWritten = true
            try? context.save()
            return true
        } catch {
            return false
        }
    }

    /// Marks a stretch session as already written to HealthKit (used when Watch HKLiveWorkoutBuilder saved it).
    public func markStretchWritten(sessionId: UUID) {
        let context = ModelContext(modelContainer)
        if let record = try? context.fetch(FetchDescriptor<StretchSessionRecord>(
            predicate: #Predicate { $0.id == sessionId }
        )).first {
            record.healthWritten = true
            try? context.save()
        }
    }

    /// Writes a mindful session for `sessionId` at most once (guarded by `healthWritten`).
    @discardableResult
    public func exportMeditationIfNeeded(sessionId: UUID, enabled: Bool) async -> Bool {
        guard enabled else { return false }
        let context = ModelContext(modelContainer)
        guard let record = try? context.fetch(FetchDescriptor<MeditationSessionRecord>(
            predicate: #Predicate { $0.id == sessionId }
        )).first else {
            return false
        }
        guard !record.healthWritten, record.deletedAt == nil, record.seconds > 0 else {
            return false
        }

        do {
            try await writer.writeMindfulSession(
                start: record.startedAt,
                end: record.endedAt
            )
            record.healthWritten = true
            try? context.save()
            return true
        } catch {
            return false
        }
    }
}
