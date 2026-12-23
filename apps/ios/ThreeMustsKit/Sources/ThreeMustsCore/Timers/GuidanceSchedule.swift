import Foundation

/// Pure scheduler that builds a timed spoken + on-screen cue schedule for any meditation session.
public enum GuidanceSchedule {
    public struct Cue: Identifiable, Sendable, Equatable {
        public enum Kind: String, Sendable, Equatable {
            case settle
            case warning
            case opener
            case mainIntro
            case mainBody
            case mainReturn
            case mainClosing
            case close
        }

        public let id: Int
        public let at: TimeInterval
        public let text: String
        public let kind: Kind
        public let area: String?
        public let estimatedDuration: TimeInterval

        public var estimatedEnd: TimeInterval {
            at + estimatedDuration
        }

        public init(
            id: Int,
            at: TimeInterval,
            text: String,
            kind: Kind,
            area: String? = nil,
            estimatedDuration: TimeInterval? = nil
        ) {
            self.id = id
            self.at = at
            self.text = text
            self.kind = kind
            self.area = area
            self.estimatedDuration = estimatedDuration ?? GuidanceSchedule.estimateDuration(for: text)
        }
    }

    public static let wordsPerSecond: Double = 2.6

    public static func estimateDuration(for text: String) -> TimeInterval {
        let words = text.split { $0.isWhitespace || $0.isNewline }.count
        return max(0.8, Double(words) / wordsPerSecond)
    }

    /// Builds a complete, non-overlapping cue schedule whose timeline equals `totalSeconds` exactly.
    public static func build(
        practice: MeditationPracticeKind,
        totalSeconds: Int,
        opener: MeditationOpenerKind,
        breathHolds: Bool,
        language: String = "en",
        catalogue: CatalogueMeditations? = nil
    ) -> [Cue] {
        let lang = normalizedLanguage(language)
        let timeline = MeditationTimeline(
            targetSeconds: totalSeconds,
            practice: practice,
            opener: opener,
            breathHolds: breathHolds,
            catalogue: catalogue,
            language: lang
        )

        var cues: [Cue] = []
        var nextId = 0
        var cursorEnd: TimeInterval = 0
        let total = TimeInterval(totalSeconds)

        func appendCue(
            desiredAt: TimeInterval,
            text: String,
            kind: Cue.Kind,
            area: String? = nil,
            allowNearEnd: Bool = false
        ) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }

            let est = estimateDuration(for: trimmed)
            let actualAt = max(desiredAt, cursorEnd)
            if !allowNearEnd && actualAt >= total - 8.0 {
                return
            }
            if actualAt + 0.4 > total {
                return
            }

            cues.append(Cue(
                id: nextId,
                at: actualAt,
                text: trimmed,
                kind: kind,
                area: area,
                estimatedDuration: est
            ))
            nextId += 1
            cursorEnd = actualAt + est + 0.15
        }

        // 1. Settle cues
        if let settleSeg = timeline.segments.first(where: {
            if case .settle = $0.kind { return true }
            return false
        }) {
            let settleLines = resolveSettleCues(catalogue: catalogue, language: lang)
            if let first = settleLines.first {
                appendCue(desiredAt: settleSeg.startOffset + 1.0, text: first, kind: .settle)
            }
            if settleLines.count > 1 {
                appendCue(desiredAt: settleSeg.startOffset + 14.0, text: settleLines[1], kind: .settle)
            }
            if settleLines.count > 2 {
                appendCue(desiredAt: settleSeg.startOffset + 22.0, text: settleLines[2], kind: .settle)
            }
        }

        // 2. Opener cues (dizziness warning spoken once at start, then breathing counts)
        let openerSegments = timeline.segments.filter {
            if case .opener = $0.kind { return true }
            return false
        }
        if let firstOpener = openerSegments.first {
            appendCue(
                desiredAt: firstOpener.startOffset,
                text: timeline.dizzinessWarning,
                kind: .warning
            )
        }

        let openerCueTexts = resolveOpenerCues(opener: opener, catalogue: catalogue, language: lang)
        for seg in openerSegments {
            guard case .opener(let cycle, _, let phases) = seg.kind else { continue }
            let t0 = seg.startOffset
            let inhale = TimeInterval(phases.inhale)
            let holdIn = TimeInterval(phases.holdIn)
            let exhale = TimeInterval(phases.exhale)

            // Cycle 1 skips inhale cue because the dizziness warning plays across the first inhale
            if cycle > 1 {
                appendCue(desiredAt: t0, text: openerCueTexts.inhale, kind: .opener)
            }
            if breathHolds && phases.holdIn > 0 && !openerCueTexts.holdIn.isEmpty {
                appendCue(desiredAt: t0 + inhale, text: openerCueTexts.holdIn, kind: .opener)
            }
            appendCue(desiredAt: t0 + inhale + holdIn, text: openerCueTexts.exhale, kind: .opener)
            if breathHolds && phases.holdOut > 0 && !openerCueTexts.holdOut.isEmpty {
                appendCue(desiredAt: t0 + inhale + holdIn + exhale, text: openerCueTexts.holdOut, kind: .opener)
            }
        }

        // 3. Main practice cues
        let mainSegments = timeline.segments.filter {
            if case .main = $0.kind { return true }
            return false
        }

        if let firstMain = mainSegments.first, let lastMain = mainSegments.last {
            let mainStart = firstMain.startOffset
            let mainEnd = lastMain.endOffset

            if practice == .bodyScan {
                let areaScripts = resolveBodyScanAreas(catalogue: catalogue, language: lang)
                let fallbackReturn = resolveReturnCues(practice: .bodyScan, catalogue: catalogue, language: lang)
                for (index, seg) in mainSegments.enumerated() {
                    guard case .main(_, let areaName) = seg.kind else { continue }
                    let scriptArea = index < areaScripts.count ? areaScripts[index] : nil
                    let primaryCue = scriptArea?.cues.first ?? "Bring attention to your \(areaName ?? "body")."
                    appendCue(
                        desiredAt: max(seg.startOffset, mainStart),
                        text: primaryCue,
                        kind: .mainBody,
                        area: areaName
                    )

                    // For long sessions (e.g. 15 min where each area slice > 70 s), insert a mid-slice cue
                    if seg.duration > 70.0 {
                        let secondaryCue: String
                        if let cues = scriptArea?.cues, cues.count > 1 {
                            secondaryCue = cues[1]
                        } else {
                            secondaryCue = fallbackReturn[index % max(1, fallbackReturn.count)]
                        }
                        appendCue(
                            desiredAt: seg.startOffset + seg.duration * 0.5,
                            text: secondaryCue,
                            kind: .mainReturn,
                            area: areaName
                        )
                    }
                }
            } else {
                let script = resolvePracticeScript(practice: practice, catalogue: catalogue, language: lang)
                let mainCues = buildStandardMainCues(
                    mainStart: mainStart,
                    mainEnd: mainEnd,
                    intro: script.intro,
                    body: script.body,
                    returns: script.returns,
                    closing: script.closing
                )
                for item in mainCues {
                    appendCue(desiredAt: item.at, text: item.text, kind: item.kind)
                }
            }
        }

        // 4. Close cues
        if let closeSeg = timeline.segments.first(where: {
            if case .close = $0.kind { return true }
            return false
        }) {
            let closeLines = resolveCloseCues(catalogue: catalogue, language: lang)
            if closeLines.count >= 3 {
                appendCue(desiredAt: closeSeg.startOffset + 2.0, text: closeLines[0], kind: .close)
                appendCue(desiredAt: closeSeg.startOffset + 13.0, text: closeLines[1], kind: .close)
                appendCue(
                    desiredAt: max(closeSeg.startOffset + 22.0, total - 5.5),
                    text: closeLines.last!,
                    kind: .close,
                    allowNearEnd: true
                )
            } else if closeLines.count == 2 {
                appendCue(desiredAt: closeSeg.startOffset + 3.0, text: closeLines[0], kind: .close)
                appendCue(
                    desiredAt: max(closeSeg.startOffset + 18.0, total - 5.5),
                    text: closeLines[1],
                    kind: .close,
                    allowNearEnd: true
                )
            } else if let only = closeLines.first {
                appendCue(
                    desiredAt: max(closeSeg.startOffset + 18.0, total - 5.5),
                    text: only,
                    kind: .close,
                    allowNearEnd: true
                )
            }
        }

        return cues
    }

    // MARK: - Main Practice Spacing

    private struct PlannedMainCue {
        let at: TimeInterval
        let text: String
        let kind: Cue.Kind
    }

    private static func buildStandardMainCues(
        mainStart: TimeInterval,
        mainEnd: TimeInterval,
        intro: [String],
        body: [String],
        returns: [String],
        closing: [String]
    ) -> [PlannedMainCue] {
        let mainDuration = max(0, mainEnd - mainStart)
        guard mainDuration > 25 else { return [] }

        let introLine = intro.first
        let closingLine = closing.first

        // Target silence scales gently with session duration so 10–15 min sessions feel spacious
        let targetSilence: TimeInterval
        switch mainDuration {
        case ..<220: targetSilence = 24.0
        case ..<350: targetSilence = 36.0
        case ..<530: targetSilence = 48.0
        default: targetSilence = 58.0
        }

        // Leave ~22s quiet breathing tail after the final main cue before the Close segment begins
        let closingAnchor = max(mainStart + 25.0, mainEnd - 22.0)

        var ordered: [(text: String, kind: Cue.Kind)] = []
        if let introLine {
            ordered.append((introLine, .mainIntro))
        }
        for b in body {
            ordered.append((b, .mainBody))
        }
        if let closingLine {
            ordered.append((closingLine, .mainClosing))
        }

        func totalSpeechDuration(of items: [(text: String, kind: Cue.Kind)]) -> TimeInterval {
            items.reduce(0) { $0 + estimateDuration(for: $1.text) }
        }

        // Calculate how many return cues fit cleanly with targetSilence between cues
        let span = max(10.0, closingAnchor - mainStart - (closingLine.map { estimateDuration(for: $0) } ?? 0))
        let baseSpeech = totalSpeechDuration(of: ordered)
        let baseGaps = max(1, ordered.count - 1)
        let initialGap = (span - (baseSpeech - (closingLine.map { estimateDuration(for: $0) } ?? 0))) / Double(baseGaps)

        if initialGap > targetSilence && !returns.isEmpty {
            // Add return cues after the body cues (spread body cues evenly, then fill with return cues)
            let estCueUnit = targetSilence + 4.5
            let desiredTotalGaps = max(baseGaps, Int(round(span / estCueUnit)))
            let extraReturnsNeeded = max(0, desiredTotalGaps - baseGaps)

            if extraReturnsNeeded > 0 {
                // Build middle section: spread body cues evenly and interleave/append distinct return cues
                var middle: [(text: String, kind: Cue.Kind)] = []
                let totalMiddle = body.count + extraReturnsNeeded
                var bodyPositions = Set<Int>()
                if body.count == 1 {
                    bodyPositions.insert(0)
                } else if body.count > 1 {
                    for i in 0..<body.count {
                        let pos = Int(round(Double(i) * Double(totalMiddle - 1) / Double(body.count - 1)))
                        bodyPositions.insert(pos)
                    }
                    // Ensure all body.count positions are distinct
                    var candidate = 0
                    while bodyPositions.count < body.count && candidate < totalMiddle {
                        bodyPositions.insert(candidate)
                        candidate += 1
                    }
                }

                var bodyIdx = 0
                var retIdx = 0
                for pos in 0..<totalMiddle {
                    if bodyPositions.contains(pos) && bodyIdx < body.count {
                        middle.append((body[bodyIdx], .mainBody))
                        bodyIdx += 1
                    } else {
                        middle.append((returns[retIdx % returns.count], .mainReturn))
                        retIdx += 1
                    }
                }

                ordered = []
                if let introLine { ordered.append((introLine, .mainIntro)) }
                ordered.append(contentsOf: middle)
                if let closingLine { ordered.append((closingLine, .mainClosing)) }
            }
        }

        // Enforce silence bounds [20s, 75s] between consecutive main cues
        func computeEvenGap(for items: [(text: String, kind: Cue.Kind)]) -> TimeInterval {
            guard items.count > 1 else { return 0 }
            let lastDur = estimateDuration(for: items.last!.text)
            let availableSpan = max(10.0, closingAnchor - mainStart - lastDur)
            let precedingSpeech = items.dropLast().reduce(0.0) { $0 + estimateDuration(for: $1.text) }
            return (availableSpan - precedingSpeech) / Double(items.count - 1)
        }

        while ordered.count > 2 && computeEvenGap(for: ordered) < 21.0 {
            if let removeIdx = ordered.lastIndex(where: { $0.kind == .mainReturn }) {
                ordered.remove(at: removeIdx)
            } else if ordered.contains(where: { $0.kind == .mainClosing }) {
                ordered.removeAll { $0.kind == .mainClosing }
            } else {
                break
            }
        }

        while !returns.isEmpty && computeEvenGap(for: ordered) > 70.0 {
            let insertAt = ordered.last?.kind == .mainClosing ? ordered.count - 1 : ordered.count
            let nextReturn = returns[ordered.count % returns.count]
            ordered.insert((nextReturn, .mainReturn), at: insertAt)
        }

        let gap = max(20.0, min(72.0, computeEvenGap(for: ordered)))
        var result: [PlannedMainCue] = []
        var t = mainStart
        for (idx, item) in ordered.enumerated() {
            if idx == 0 {
                result.append(PlannedMainCue(at: mainStart, text: item.text, kind: item.kind))
                t = mainStart + estimateDuration(for: item.text)
            } else {
                let nextAt = t + gap
                result.append(PlannedMainCue(at: nextAt, text: item.text, kind: item.kind))
                t = nextAt + estimateDuration(for: item.text)
            }
        }
        return result
    }

    // MARK: - Content Resolution (Catalogue + Built-in Fallback)

    private static func normalizedLanguage(_ language: String) -> String {
        let lower = language.lowercased()
        if lower.hasPrefix("es") { return "es" }
        if lower.hasPrefix("de") { return "de" }
        return "en"
    }

    private static func resolveSettleCues(catalogue: CatalogueMeditations?, language: String) -> [String] {
        if let cues = catalogue?.segments?.settle?.cues?[language] ?? catalogue?.segments?.settle?.cues?["en"],
           !cues.isEmpty {
            return cues
        }
        switch language {
        case "es":
            return [
                "Acomódate en una postura estable y deja caer los hombros.",
                "Relaja la mandíbula, suelta las manos y siente el peso de tu cuerpo."
            ]
        case "de":
            return [
                "Finde eine bequeme Haltung und lass die Schultern sinken.",
                "Löse den Kiefer, entspanne die Hände und spüre das Gewicht deines Körpers."
            ]
        default:
            return [
                "Settle into a comfortable posture and let your shoulders drop.",
                "Soften your jaw, unclench your hands, and let the body feel heavy."
            ]
        }
    }

    private static func resolveCloseCues(catalogue: CatalogueMeditations?, language: String) -> [String] {
        if let cues = catalogue?.segments?.close?.cues?[language] ?? catalogue?.segments?.close?.cues?["en"],
           !cues.isEmpty {
            return cues
        }
        switch language {
        case "es":
            return [
                "Deja ir la técnica y descansa en una atención tranquila y abierta.",
                "Percibe los sonidos a tu alrededor y mueve suavemente los dedos.",
                "Cuando estés listo, abre los ojos."
            ]
        case "de":
            return [
                "Lass die Übung los und ruhe in ganz normaler, offener Wachheit.",
                "Nimm die Geräusche um dich wahr und bewege sanft die Finger.",
                "Wenn du bereit bist, öffne die Augen."
            ]
        default:
            return [
                "Let the practice fade and rest in ordinary, open awareness.",
                "Notice the sounds around you and bring gentle movement to your fingers.",
                "When you're ready, open your eyes."
            ]
        }
    }

    private static func resolveOpenerCues(
        opener: MeditationOpenerKind,
        catalogue: CatalogueMeditations?,
        language: String
    ) -> CatalogueMeditationOpenerCues {
        if let catCues = catalogue?.openers?.first(where: { $0.id == opener.rawValue })?.cues {
            if let localized = catCues[language] ?? catCues["en"] {
                return localized
            }
        }
        switch (opener, language) {
        case (.box, "es"):
            return .init(inhale: "Inhala… dos… tres… cuatro", holdIn: "Mantén…", exhale: "Exhala…", holdOut: "Mantén…")
        case (.box, "de"):
            return .init(inhale: "Ein… zwei… drei… vier", holdIn: "Halten…", exhale: "Aus…", holdOut: "Halten…")
        case (.box, _):
            return .init(inhale: "In… two… three… four", holdIn: "Hold…", exhale: "Out…", holdOut: "Hold…")
        case (.fourSevenEight, "es"):
            return .init(inhale: "Inhala… dos… tres… cuatro", holdIn: "Mantén…", exhale: "Exhala… despacio", holdOut: "")
        case (.fourSevenEight, "de"):
            return .init(inhale: "Ein… zwei… drei… vier", holdIn: "Halten…", exhale: "Aus… langsam", holdOut: "")
        case (.fourSevenEight, _):
            return .init(inhale: "In… two… three… four", holdIn: "Hold…", exhale: "Out… slowly", holdOut: "")
        }
    }

    private static func resolveBodyScanAreas(
        catalogue: CatalogueMeditations?,
        language: String
    ) -> [CatalogueMeditationAreaScript] {
        if let script = catalogue?.practices?.first(where: { $0.id == "body_scan" })?.script,
           let areas = (script[language] ?? script["en"])?.areas,
           !areas.isEmpty {
            return areas
        }
        switch language {
        case "es":
            return [
                .init(id: "feet", label: "Pies", cues: ["Lleva tu atención hacia los pies.", "Percibe el contacto de los talones y los dedos tal como está."]),
                .init(id: "legs", label: "Piernas", cues: ["Sube la atención por pantorrillas y muslos.", "Siente el peso de tus piernas apoyadas sin intentar cambiar nada."]),
                .init(id: "hips", label: "Caderas", cues: ["Apoya tu atención en las caderas y la pelvis.", "Nota el sostén firme del asiento o del suelo bajo ti."]),
                .init(id: "belly", label: "Abdomen", cues: ["Lleva la atención al abdomen y la zona lumbar.", "Siente el movimiento suave de la respiración en esta zona."]),
                .init(id: "chest", label: "Pecho", cues: ["Pasa ahora al pecho y las costillas.", "Observa cómo se expanden y descansan con cada ciclo."]),
                .init(id: "hands and arms", label: "Manos y brazos", cues: ["Siente tus manos, dedos y brazos.", "Nota cualquier calor, hormigueo o quietud desde las yemas hacia arriba."]),
                .init(id: "shoulders", label: "Hombros", cues: ["Lleva la atención a los hombros y la parte alta de la espalda.", "Observa cualquier sensación presente sin necesidad de corregirla."]),
                .init(id: "face", label: "Rostro", cues: ["Termina llevando la atención a la mandíbula, los ojos y la frente.", "Deja que el rostro descanse suelto y en calma."]),
            ]
        case "de":
            return [
                .init(id: "feet", label: "Füße", cues: ["Richte die Aufmerksamkeit hinunter zu deinen Füßen.", "Spüre die Auflage von Fersen und Zehen, genau so wie es ist."]),
                .init(id: "legs", label: "Beine", cues: ["Wandere mit der Wahrnehmung durch Waden und Oberschenkel.", "Spüre das ruhige Gewicht deiner Beine ohne etwas zu verändern."]),
                .init(id: "hips", label: "Hüften", cues: ["Lass die Aufmerksamkeit im Bereich von Hüften und Becken ruhen.", "Nimm wahr, wie dich Sitzfläche oder Boden sicher tragen."]),
                .init(id: "belly", label: "Bauch", cues: ["Richte die Wahrnehmung auf Bauch und unteren Rücken.", "Spüre die sanfte Bewegung jedes Atemzugs."]),
                .init(id: "chest", label: "Brust", cues: ["Bringe die Aufmerksamkeit in Brustkorb und Rippen.", "Nimm das ruhige Weiten und Sinken mit dem Atem wahr."]),
                .init(id: "hands and arms", label: "Hände und Arme", cues: ["Spüre deine Hände, Finger und Arme.", "Nimm Wärme, Kribbeln oder Ruhe von den Fingerspitzen aufwärts wahr."]),
                .init(id: "shoulders", label: "Schultern", cues: ["Wandere zu deinen Schultern und dem oberen Rücken.", "Nimm vorhandene Empfindungen einfach wahr, ohne sie lösen zu müssen."]),
                .init(id: "face", label: "Gesicht", cues: ["Bringe die Aufmerksamkeit zum Kiefer, den Augen und der Stirn.", "Lass die Gesichtszüge ruhig und weich ausklingen."]),
            ]
        default:
            return [
                .init(id: "feet", label: "Feet", cues: ["Bring attention down to your feet.", "Notice the contact of your heels and toes, warm or cool, just as it is."]),
                .init(id: "legs", label: "Legs", cues: ["Move awareness through your calves and thighs.", "Feel the weight of your legs resting without needing to tighten or adjust."]),
                .init(id: "hips", label: "Hips", cues: ["Rest attention in your hips and pelvis.", "Notice where the body meets the seat or floor, steady and supported."]),
                .init(id: "belly", label: "Belly", cues: ["Shift awareness to your belly and lower back.", "Sense the quiet motion of each breath without forcing it."]),
                .init(id: "chest", label: "Chest", cues: ["Bring attention to your chest and ribs.", "Notice the subtle expansion and softening with every breath."]),
                .init(id: "hands and arms", label: "Hands and arms", cues: ["Sense your hands, fingers, and arms.", "Notice any tingling, warmth, or stillness from your fingertips to your elbows."]),
                .init(id: "shoulders", label: "Shoulders", cues: ["Move awareness up to your shoulders.", "Let whatever tightness is here simply be noticed, without needing to fix it."]),
                .init(id: "face", label: "Face", cues: ["Soften into your jaw, eyes, and forehead.", "Allow the brow and eyelids to rest lightly as the scan completes."]),
            ]
        }
    }

    private static func resolveReturnCues(
        practice: MeditationPracticeKind,
        catalogue: CatalogueMeditations?,
        language: String
    ) -> [String] {
        resolvePracticeScript(practice: practice, catalogue: catalogue, language: language).returns
    }

    private static func resolvePracticeScript(
        practice: MeditationPracticeKind,
        catalogue: CatalogueMeditations?,
        language: String
    ) -> (intro: [String], body: [String], returns: [String], closing: [String]) {
        if let scriptMap = catalogue?.practices?.first(where: { $0.id == practice.rawValue })?.script,
           let localized = scriptMap[language] ?? scriptMap["en"],
           let body = localized.body, !body.isEmpty {
            return (
                intro: localized.intro ?? [],
                body: body,
                returns: localized.return ?? [],
                closing: localized.closing ?? []
            )
        }

        switch (practice, language) {
        case (.breathObservation, _):
            return (
                intro: ["Choose one anchor for your attention: the cool air at your nostrils, or the gentle rise and fall of your belly."],
                body: [
                    "Follow each inhale from start to finish, and feel the quiet pause before the exhale begins.",
                    "Let your breathing find its own rhythm, with nothing to fix or improve.",
                    "Whenever a thought pulls you away, quietly name it thinking, and come right back to this breath."
                ],
                returns: [
                    "If you've drifted, that's fine. Come back to the breath.",
                    "Notice one full breath arriving and leaving right now.",
                    "Soften any effort in the shoulders and return to the anchor.",
                    "Label the distraction thinking, and begin again on the next inhale."
                ],
                closing: ["Stay with these last few natural breaths just as they are."]
            )
        case (.breathCounting, _):
            return (
                intro: ["Breathe naturally and silently place a number at the end of each exhale, counting from 1 up to 10."],
                body: [
                    "Let the breath stay effortless—just ride the exhale and note one, then two, up to ten.",
                    "Keep the count light in the background, while your attention feels the breath itself.",
                    "When you reach ten, or whenever you lose track of the number, begin smoothly again at one."
                ],
                returns: [
                    "Lost count? No problem—start fresh at one on the next exhale.",
                    "Let the breath lead, and place the number gently at the end.",
                    "If you drifted past ten, smile inwardly and restart at one.",
                    "Stay with one exhale at a time, counting quietly from one to ten."
                ],
                closing: ["You can let the counting go now, and simply feel the last few breaths."]
            )
        case (.lovingKindness, _):
            return (
                intro: ["Rest your attention near the centre of your chest and let the breath settle into an easy rhythm."],
                body: [
                    "Begin with yourself. Silently offer these words: May I be safe. May I be well. May I be at ease.",
                    "Now picture someone close to you. Offer them: May you be safe. May you be healthy. May you be at ease.",
                    "Bring to mind someone neutral you see in everyday life. Offer them: May you be safe. May you be at ease.",
                    "Widen this wish outward to everyone, near and far: May all beings be safe. May all beings be at ease."
                ],
                returns: [
                    "If your mind wanders, gently return to the phrases: May you be safe. May you be at ease.",
                    "There is no need to force a feeling—simply offer the wish with patience.",
                    "Let each phrase land slowly with the rhythm of your breathing.",
                    "Hold that quiet goodwill for a moment longer."
                ],
                closing: ["Let the phrases rest now, and feel the quiet warmth you've practiced."]
            )
        case (.focusReset, _):
            return (
                intro: ["Step back from whatever you were doing and land right here, feeling your posture and your breath."],
                body: [
                    "Notice what is still echoing in your mind—messages, tasks, worries—and quietly name what is there.",
                    "You do not have to solve any of it during these minutes. Mentally set each item down beside you.",
                    "Let your attention widen to the breath, clearing space so one clear intention can stand out."
                ],
                returns: [
                    "If an urgent task pulls at you, remind yourself it can wait until the bell.",
                    "Feel a steady inhale, and drop any extra tension on the exhale.",
                    "Let the mental noise settle like dust in still water.",
                    "Keep things simple: one clear thing next, one breath right now."
                ],
                closing: ["Bring to mind the single thing that matters most when you return, and hold it lightly."]
            )
        case (.bodyScan, _):
            return (
                intro: [],
                body: [],
                returns: ["Notice sensations here just as they are."],
                closing: []
            )
        }
    }
}
