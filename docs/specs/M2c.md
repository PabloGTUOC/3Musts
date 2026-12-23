# M2c spec — Swap, history, nudges, offline hardening

Completes M2 (README §7 features). README §2, §3.3, §6 and §7, plus `docs/specs/M2-design.md`, are binding. Owner decision: a day can only be logged or corrected **on its own calendar day** (it locks at local midnight).

## 1. Swap (README §3.3)
- On the exercise detail sheet, enable "Swap exercise". It opens a swap sheet with **3 alternatives** from `GET /v1/plans/{date}/alternatives?block=&standing_only=`. Each is a card with an image, name, load and standing chips, and "Why: least recently used / standing / lower load" style hints where easy. A "Standing only" toggle refetches.
- Choosing one: optimistically update the cached plan and Today, then `POST /v1/plans/{date}/swap`. **Offline:** queue the swap in a small persisted `PendingSwap` outbox and send it on reconnect (last write wins on the server). After success, refetch plans (the following unstarted days may be regenerated).
- Reps already logged today on that block keep counting (the block total is by block, not exercise). The tile shows the new exercise with the same block total, and the detail sheet of the new exercise notes "12 reps logged earlier today on Squat pulse".
- Allowed only for today and future cached days.

## 2. History
- Add a bottom **tab bar**: Today, History, Profile. Profile = settings (below) + About. Use custom-styled tab items in the theme colours.
- **History:** a month calendar (custom grid, not a List). Each day cell shows 3 small dots or a mini triple-ring in the must colours (filled = done), and today is outlined. Above it: current and best streaks (overall + per must, from `GET /v1/stats/summary`, with a local fallback offline). Swipe between months. Data comes from `GET /v1/stats/days?from=&to=` (cached locally for offline), merged with local pending events for today.
- **Day detail** (tap a day): the 3 musts with their status, reps per block with the exercise names (from the plan), the chunk list with times, stretch sessions (set, active time) and meditation sessions (practice, minutes), plus the targets of that day.
- **Corrections:** only **today** is editable. Swipe to delete a rep chunk (sends a delete event), and add a chunk via a stepper. Past days are read-only, with a lock icon and the line "Days lock at midnight."

## 3. Profile / settings
- Work hours (start, end, weekdays), the nudge interval (60/90/120 min), breath holds on/off, voice guidance default, and language (display only for now). Backed by `GET/PATCH /v1/me/settings`, cached and editable offline (sent when online, last write wins).
- Sessions: list my devices (`GET /v1/auth/sessions`) with a revoke action. Sign out.
- About (the existing card).

## 4. Nudges (README §7 [default])
- Local notifications only. Category `REPS` with a **"+10"** action, which logs +10 to the **first block still under target** for today **without opening the app**. The notification action handler writes into the App Group SwiftData store as a pending event and triggers a sync when possible.
- Schedule: every `nudge_interval` minutes within the work hours on the work days, **only while reps remain**. Reschedule after every log, on app foreground and on settings change. Cancel today's remaining nudges when Move is done. Body copy: "Legs 40 left · Core 100 left · Upper 65 left".
- Evening reminder at **20:30** on any day still incomplete, listing what's missing.
- Ask for notification permission after the first successful sign-in, with a short explainer card first (not on first launch).
- Unit-test the schedule builder (pure function: settings + now + remaining reps → [fire dates]), including "no nudges on weekends", "none once reps are done", "20:30 only if incomplete", and DST day.

## 5. Offline hardening (M2 acceptance: "a day logged in airplane mode syncs afterwards with no duplicates")
- Use `NWPathMonitor`. When the path becomes satisfied → sync. Show a small header status ("Offline · 4 to sync" / "Synced").
- Ensure that every log path (quick add, custom, undo, notification action, stretch, meditation) writes to the local store first and never blocks on the network.
- Today's plan comes from the cache; if the cache ran out (offline > 14 days), repeat the cached plans from the start (README §6).
- **Test (unit/integration in ThreeMustsKit with a mock transport):** log 6 events offline; the first sync attempt fails mid-request (the response is lost after the server applied it); the retry sends the same ids; the server mock dedupes. Final local state = 6 events, all synced, no duplicates, and the cursor advanced.
- **Simulator end-to-end check (you):** stop the API container (`docker compose … stop 3musts-api`), log +25 legs, +25 core and a custom 13 upper in the simulator, then start the API and bring the app to the foreground. Verify via the API that exactly those 3 chunks exist for today (no duplicates). Restart the stack afterwards.

## 6. Real device prep (for the owner's morning)
- Debug builds on a **physical device** can't reach `localhost`. Add a Debug-only "Server" field in Profile (hidden behind 5 taps on the version label) that overrides `API_BASE_URL` (e.g. `http://<mac-lan-ip>:8088`), stored locally. Add `NSLocalNetworkUsageDescription`. Also document in the README Development section how to bind the dev API to the LAN for device testing (an env var for the dev port binding host, default `127.0.0.1`).

## Verification
- `swift test` and `npm test` (with Postgres on 55499) are green. iOS and watchOS builds succeed.
- Screenshots to `/tmp/3musts-shots/m2c/`: the swap sheet, History month, Day detail (today with chunks), Profile, the notification with the +10 action (if capturable), and the offline header state. Light + one dark. Review them against M2-design.md.
- Leave the app running on simulator `8AD748DC-0881-455D-8350-73C469F1A928`.

## Rules
No git commits. Don't change the daily rules or the sync model. End with a summary, the screenshot paths, any deviations, and a final line containing only: M2C_DONE

## Addendum (from the M2b review)
- `fedb:Arm_Circles` has no tips (free-exercise-db has none). Add an optional `overrides` map in `content/pools.json` (e.g. `{ "fedb:Arm_Circles": { "tips": { "en": [...], "es": [...], "de": [...] } } }`) that the importer merges in. Write 3 original tips. Re-import.
