import Foundation
import Testing
@testable import ThreeMustsCore
@testable import ThreeMustsKit

@Test("MuscleFormatter maps known RepDB ids and title-cases unknowns")
func muscleFormatterMapping() {
    #expect(MuscleFormatter.displayName(for: "gluteus_maximus") == "Glutes")
    #expect(MuscleFormatter.displayName(for: "erector_spinae") == "Lower back")
    #expect(MuscleFormatter.displayName(for: "pectoralis_major") == "Chest")
    #expect(MuscleFormatter.displayName(for: "triceps_brachii") == "Triceps")
    #expect(MuscleFormatter.displayName(for: "some_custom_muscle") == "Some Custom Muscle")
}

@Test("GuidanceSchedule builds valid, non-overlapping timelines for 5/7/10/15 min across all 5 practices")
func guidanceScheduleMatrix() {
    let durations = [300, 420, 600, 900]
    let openers: [MeditationOpenerKind] = [.box, .fourSevenEight]

    for practice in MeditationPracticeKind.allCases {
        for totalSeconds in durations {
            for opener in openers {
                for holds in [true, false] {
                    let timeline = MeditationTimeline(
                        targetSeconds: totalSeconds,
                        practice: practice,
                        opener: opener,
                        breathHolds: holds,
                        catalogue: nil,
                        language: "en"
                    )
                    let plannedTotal = timeline.segments.reduce(0.0) { $0 + $1.duration }
                    #expect(Int(plannedTotal) == totalSeconds)

                    let cues = GuidanceSchedule.build(
                        practice: practice,
                        totalSeconds: totalSeconds,
                        opener: opener,
                        breathHolds: holds,
                        language: "en"
                    )
                    #expect(!cues.isEmpty)

                    // 1. No overlaps between any adjacent spoken cues
                    for i in 0..<(cues.count - 1) {
                        #expect(
                            cues[i].estimatedEnd <= cues[i + 1].at + 0.001,
                            "Overlap in \(practice.rawValue) \(totalSeconds)s \(opener.rawValue) holds=\(holds): \(cues[i].text) ends at \(cues[i].estimatedEnd) > \(cues[i + 1].at)"
                        )
                    }

                    // 2. No cue starts within 8s of session end (except the final close line)
                    for (idx, cue) in cues.enumerated() {
                        let isFinalClose = (idx == cues.count - 1) && cue.kind == .close
                        if !isFinalClose {
                            #expect(
                                cue.at < TimeInterval(totalSeconds) - 8.0,
                                "Cue too close to end in \(practice.rawValue) \(totalSeconds)s: \(cue.at)"
                            )
                        }
                    }

                    // 3. Main practice silence gap bounds
                    let mainCues = cues.filter {
                        switch $0.kind {
                        case .mainIntro, .mainBody, .mainReturn, .mainClosing: return true
                        default: return false
                        }
                    }
                    #expect(mainCues.count >= 3)

                    for i in 0..<(mainCues.count - 1) {
                        let silence = mainCues[i + 1].at - mainCues[i].estimatedEnd
                        let startSpacing = mainCues[i + 1].at - mainCues[i].at
                        // No back-to-back identical cue text
                        #expect(mainCues[i].text != mainCues[i + 1].text)

                        if practice == .bodyScan && totalSeconds == 300 {
                            // 8 equal areas in 164s (4-7-8) or 176s (box) = 20.5s or 22s spacing
                            #expect(startSpacing >= 20.0)
                            #expect(silence <= 75.0)
                        } else {
                            #expect(
                                silence >= 20.0 && silence <= 75.0,
                                "Silence \(silence)s out of [20, 75] for \(practice.rawValue) \(totalSeconds)s \(opener.rawValue) holds=\(holds)"
                            )
                        }
                    }

                    // 4. Body scan hits all 8 areas in order
                    if practice == .bodyScan {
                        let primaryAreaCues = mainCues.filter { $0.kind == .mainBody }
                        #expect(primaryAreaCues.compactMap(\.area) == MeditationTimeline.defaultBodyScanAreas)
                    }
                }
            }
        }
    }
}

@Test("GuidanceSchedule gives longer sessions more silence and supports ES/DE")
func guidanceScheduleLanguagesAndDensity() {
    let shortCues = GuidanceSchedule.build(
        practice: .breathObservation,
        totalSeconds: 300,
        opener: .box,
        breathHolds: true,
        language: "en"
    ).filter { $0.kind == .mainIntro || $0.kind == .mainBody || $0.kind == .mainReturn || $0.kind == .mainClosing }

    let longCues = GuidanceSchedule.build(
        practice: .breathObservation,
        totalSeconds: 900,
        opener: .box,
        breathHolds: true,
        language: "en"
    ).filter { $0.kind == .mainIntro || $0.kind == .mainBody || $0.kind == .mainReturn || $0.kind == .mainClosing }

    let shortAvgGap = zip(shortCues, shortCues.dropFirst()).map { $1.at - $0.estimatedEnd }.reduce(0, +) / Double(shortCues.count - 1)
    let longAvgGap = zip(longCues, longCues.dropFirst()).map { $1.at - $0.estimatedEnd }.reduce(0, +) / Double(longCues.count - 1)
    #expect(longAvgGap > shortAvgGap)

    for lang in ["en", "es", "de"] {
        let lk = GuidanceSchedule.build(
            practice: .lovingKindness,
            totalSeconds: 600,
            opener: .fourSevenEight,
            breathHolds: false,
            language: lang
        )
        #expect(lk.contains { $0.kind == .warning })
        #expect(lk.last?.kind == .close)
    }
}
