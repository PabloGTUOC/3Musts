# M2a spec — iPhone app, first usable build (simulator first)

Goal: the owner can open the app in the iOS Simulator against the local dev API (`http://localhost:8088`), sign in, and log a full day: Move reps, a stretch set and a meditation. M2b adds swap, history and corrections, nudges and exercise detail. README §2, §3, §6 and §7 are binding. **Visual design is binding: follow `docs/specs/M2-design.md` exactly** (tokens, screen layouts, quality bar). No third-party UI libraries.

## 0. Dev account (API side, small)
- Add `services/api/src/cli/seed-dev.ts` → binary `seed-dev` in the image. It refuses unless `NODE_ENV !== 'production'` and `ALLOW_DEV_SEED=1`. It idempotently creates `dev@3musts.local` / `devpassword123` (admin, Europe/Madrid) with the default settings and goals. Document it in the README Development section: `docker compose … run --rm -e ALLOW_DEV_SEED=1 3musts-api seed-dev`.
- Rebuild the dev stack and run it, so the account exists.

## 1. Generated API client (README: "generate the Swift client from openapi.yaml")
- Use `swift-openapi-generator` **ahead of time**, not as a build plugin (avoids plugin-trust prompts in xcodebuild and CI): `apps/ios/scripts/generate-client.sh` runs the generator (via `swift run` from a tiny tools package, or mint) on `../../openapi.yaml` → `ThreeMustsKit/Sources/ThreeMustsAPI/Generated/{Types,Client}.swift`. Commit the generated files. Add runtime deps `swift-openapi-runtime` + `swift-openapi-urlsession` to ThreeMustsKit.
- `ThreeMustsKit` targets: `ThreeMustsAPI` (generated), `ThreeMustsCore` (models, rules, sync, timers). Keep `ThreeMustsKit` as an umbrella product if handy.

## 2. ThreeMustsCore
- **SwiftData models** (store in the App Group container `group.es.opinasdeque.threemusts`): `RepEntry`, `StretchSession`, `MeditationSession` (same fields as the server events + `syncState: pending|synced|rejected`, `rejectReason`), `CachedPlan` (date, stretch set, 3 exercise ids, targets), `CatalogueCache` (JSON blob + ETag), `SyncCursor`.
- **Day rules (pure, unit-tested, mirrors the server):** move done = each block's sum ≥ target (any exercise, so reps logged before a swap count); stretch done = a single session with `active_seconds ≥ target`; meditate done = a single session with `seconds ≥ target*60`. Cut-off: a log is allowed only when `occurred_at` falls on its own `local_date` in its timezone (owner decision: same calendar day).
- **Local date and timezone** are set by the device at log time (`TimeZone.current`). Never recompute them later.
- **Sync engine (actor):** outbox = pending events. `sync()` posts pending changes plus the cursor, marks accepted ones synced and rejected ones with a reason, applies pulled changes (upsert by id, honour `deleted_at`), and loops while `has_more`. It refetches plans and catalogue when `plans_updated_at` changes. Triggers: app launch, return to foreground, after each log (debounced 2 s). Network failure → stay pending, no error spam.
- **Auth:** tokens in the Keychain (access group shared with the Watch later). Auto refresh on 401 once, then sign out.
- **Timers** use start/end `Date`s, never tick counting. Paused time is excluded from active seconds.
- **Unit tests (keep few):** the day-rule cases incl. over-100 reps and a post-swap block, the cut-off check, and the outbox idempotency (logging then syncing twice sends each id once). They run with `swift test`.

## 3. iPhone app screens
- **Sign in:** email and password. On success, the first sync downloads plans (`GET /v1/plans` today…+13 with `today=` the local date), the catalogue and the images (download every image to the App Group cache; show progress).
- **Today** (the root, one tap to log): streak at the top (from `GET /v1/stats/summary?today=` when online, local fallback). Three cards:
  - **Move:** three progress rings (legs, core, upper) with the exercise name and image thumbnail, reps/target (over-100 shown as e.g. 115/100). Quick-add **+5 +10 +20 +25**, custom (number pad sheet), and **Undo** (deletes the last own entry of that block today via a delete event). For unilateral exercises show "both sides count: 50 left + 50 right".
  - **Stretch:** today's set (A/B) and done/not done → opens the player.
  - **Meditate:** today's target minutes and done/not done → opens the meditation flow.
- **Stretch player** (README §3.1, data from the catalogue): full-screen, step illustration, big countdown, side label (Left/Right for `perSide`), next-step preview, 5 s transitions, the cue "ribs down, long exhale" on shoulder/chest steps, haptics at step and side changes, pause/resume (pauses excluded from active time), skip. On finish or exit it logs a `stretch_session` with the real active seconds. Keep the screen awake.
- **Meditation:** picker for the practice (breath observation, body scan, breath counting) and opener (box / 4-7-8, or the no-holds variant if `breath_holds` is off). Session = settle 30 s → opener 4 cycles with an animated breathing circle → main practice (body scan divides the time evenly across the 8 areas and shows the current area) → close 30 s. The total equals the day's target. Show "Return to normal breathing if you feel dizzy." Soft bell (system sound or a short bundled original tone) and a haptic at segment changes. Keep the screen awake. Logs a `meditation_session` with the real elapsed seconds.
- **About** (keep the existing one): RepDB link, free-exercise-db credit, safety text.
- Show a small banner on Today for rejected events, with the reason.

## 4. Build and run
- `API_BASE_URL` Debug = `http://localhost:8088`. Add an ATS exception for localhost (Debug only, `NSAllowsLocalNetworking`).
- Must build for the iOS Simulator with no warnings-as-errors failures. Keep the Watch and widget targets building (they can stay placeholders, but they must compile against the changed kit).
- **Self-check before finishing:** build, install and launch on the booted simulator `8AD748DC-0881-455D-8350-73C469F1A928` (iPhone 18 Pro, iOS 27.2) with `xcrun simctl install/launch`. Sign in as the dev user and log +20 legs. Confirm via `curl` against the API (login, then `/v1/stats/days?from=…&to=…`) that the reps arrived. Take screenshots with `xcrun simctl io <id> screenshot` into `/tmp/3musts-shots/` (sign-in, Today empty, Today after logging, stretch player, meditation session — Today also in dark mode via `xcrun simctl ui <id> appearance dark`), review them yourself against the quality bar in M2-design.md and fix anything that looks default or broken and leave the app running on that simulator.

## Rules
No git commits. Don't change the daily rules, sync model or licences. Don't touch the backend beyond §0. End with a short summary, the screenshot paths, any deviations, and the line: M2A_DONE
