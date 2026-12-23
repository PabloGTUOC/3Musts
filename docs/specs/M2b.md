# M2b spec — How-to everywhere and guided meditation

Owner feedback on M2a: "Looking great". Gaps: (1) the daily Move exercises have no explanation, (2) some stretches have no indication of how to do them, (3) the owner wants **guided** meditation. README §3.4 (updated) and `docs/specs/M2-design.md` are binding. Keep M2a's look; the new screens must match it.

## 1. Richer exercise data (importer + API + client)
- RepDB records also have `description_{en,de,es}`, `tips_{en,de,es}`, `primary_muscles`, `secondary_muscles`, `difficulty`, and `images.flat.{start,peak}`. free-exercise-db has `primaryMuscles`, `secondaryMuscles`, `level` and `instructions`. Extend the importer to store `description` (JSONB per language), `tips` (JSONB per language → string[]), `muscles {primary[], secondary[]}`, `difficulty`, and images as **ordered, labelled** `[{role:"start"|"peak"|"other", path}]` (a migration adds the columns). Still ignore `met`. Re-run the importer against the dev stack.
- Custom exercises (`exhale-reset`, `wall-angel`): give them a description, steps (split the README text into steps) and 2–3 tips of our own (original text), plus `muscles`. They have no images, which is fine.
- Update `openapi.yaml` (catalogue Exercise schema), the API catalogue route, and **regenerate the Swift client** with `apps/ios/scripts/generate-client.sh`. Keep the API tests green (adjust the catalogue test).
- Humanise muscle ids for display (`gluteus_maximus` → "Glutes", `erector_spinae` → "Lower back" …) with a small mapping table in ThreeMustsCore, falling back to title case.

## 2. Exercise detail sheet (Move)
- Tapping the exercise image or name on a Move tile (a long-press, or a small `info.circle` on the tile) opens a `.sheet` with `.presentationDetents([.medium, .large])`:
  - A **Start ↔ Peak** image pair, side by side with labels; tapping toggles a gentle crossfade loop between them to suggest the movement. Images load from the local App Group cache.
  - Name, then difficulty, block and load chips ("Beginner · Legs · High load"), plus "Standing" when applicable.
  - The description paragraph.
  - **How to do it:** numbered steps, with large numbers in the block tint.
  - **Tips:** a list with `lightbulb` icons.
  - **Muscles:** primary as filled chips, secondary as outlined chips.
  - For unilateral exercises, a callout: "Both sides count together: 100 = 50 left + 50 right."
  - A "Swap exercise" button placeholder (disabled, with the label "Coming soon"). Swap ships in M2c.
- Follow the M2-design tokens; this is not a List.

## 3. Stretch player how-to
- Under the countdown, show a **"How to" panel**: the current step's instructions as 2–5 short numbered lines (scrollable if long) and the tips collapsed behind a "Tips" disclosure. The cue "ribs down, long exhale" stays prominent when present.
- During each **5 s transition**, show the **next** step's name, image (or symbol) and its first 2 instruction lines, so the user knows what to get into.
- An `info` button opens the same detail sheet as Move, and **pauses the timer while it is open** (paused time is excluded from active seconds).
- Custom steps show their own steps and tips (from §1) plus a large SF Symbol (`lungs.fill` for exhale-reset, `figure.arms.open` for wall-angel).
- Fix: leaving the player with **< 30 s** active does **not** log a session (that's noise). ≥ 30 s logs as before.

## 4. Guided meditation (voice + text)
### Content (`content/meditations.json`, original text; no copied MBSR or other published scripts)
- Practices: `breath_observation`, `body_scan`, `breath_counting`, **`loving_kindness`**, **`focus_reset`**. Each has a name, a one-line description, an icon, and a **guidance script** in EN (required), plus ES and DE (best effort, natural not literal).
- Script model per practice: `intro` cues (spoken at the start of the main practice), `body` cues (the core guidance, in order), `return` cues (short re-anchoring lines used to fill long sessions, e.g. "If you've drifted, that's fine. Come back to the breath."), and `closing` cues. Body scan instead uses one cue group per area (feet, legs, hips, belly, chest, hands and arms, shoulders, face), so the area changes drive the cues. Loving-kindness uses groups per recipient (yourself, someone close, someone neutral, everyone), with phrases like "May you be safe. May you be at ease."
- Also scripts for the **settle** segment (2–3 cues), the **openers** (spoken counts: "In… two… three… four", "Hold…", "Out…"; the no-holds variant skips holds), and the **close** segment (2–3 cues, ending with "When you're ready, open your eyes."). The dizziness note is shown and spoken once at the opener start.
- Migration: let `meditation_sessions.practice` accept the 2 new ids (check constraint) and update the OpenAPI enum. Re-import so the catalogue serves the new practices.

### Scheduler (ThreeMustsCore, pure + unit-tested)
- `GuidanceSchedule.build(practice:, totalSeconds:, opener:, breathHolds:, language:) -> [Cue(at: TimeInterval, text: String, kind)]`.
- Timeline = settle 30 s → opener (64 s box, 76 s 4-7-8, no-holds variant) → main → close 30 s. Total = the target exactly.
- **Main practice density:** intro at the start, body cues spread evenly, then `return` cues to fill. **At least 20 s and at most 75 s of silence between cues; silence is part of the practice.** Longer sessions (10–15 min) get more silence and do not repeat body cues back to back. Body scan: the time is divided evenly across the 8 areas (README), with each area's cues at its start.
- No cue may start within 8 s of the session end (except the closing line), and spoken cues must not overlap (estimate ~2.6 words/s; the next cue waits).
- **Tests:** for 5/7/10/15 min × all 5 practices: the total timeline equals the target; there are no overlaps; the silence gaps are within bounds; body scan hits all 8 areas in order.

### Playback (iPhone)
- `AVSpeechSynthesizer` with the best installed voice for the app language (prefer `.premium`, then `.enhanced`, then default), a slow calm rate (≈0.42 of default) and slightly lower pitch. Audio session `.playback` / mode `.spokenAudio`, mixing politely (duck others). Bells continue as before.
- The cue text also appears on screen under the breathing circle, fading in and out (the same text as spoken, or the text alone when the voice is off).
- **Setup sheet additions:** the 5 practices as cards (icon, name, line), a "Voice guidance" toggle (default on, remembered locally), and the opener picker (as now). If no enhanced voice is installed, show a hint: "For a more natural voice: Settings → Accessibility → Spoken Content → Voices."
- Pause pauses the speech and the timeline; End stops the speech immediately.
- Fix: during **Settle** show the settle text and "Breathe naturally". Show no "Breathe in · n" counter until the opener starts.
- Still logs `meditation_session` with the real elapsed seconds and the practice id.

## 5. Verification (by you, before finishing)
- `npm test` (services/api, throwaway Postgres on 55499) green, and `swift test` for ThreeMustsKit green.
- iOS and watchOS simulator builds succeed.
- Re-import the catalogue on the dev stack, then install and launch on simulator `8AD748DC-0881-455D-8350-73C469F1A928` (signed in as the dev user; the catalogue must refresh because its ETag changed).
- Screenshots to `/tmp/3musts-shots/m2b/`: the Move detail sheet (medium and large), the stretch player with the how-to panel, the stretch transition showing the next step, the meditation setup with 5 practices and the voice toggle, a meditation session showing a guidance line, and the detail sheet in dark mode. Review them against M2-design.md and fix anything that looks default or broken.
- Leave the app running on that simulator.

## Rules
No git commits. Don't change the daily rules or the sync model. End with a summary, the screenshot paths, any deviations, and a line containing only: M2B_DONE
