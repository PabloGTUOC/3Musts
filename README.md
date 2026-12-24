# 3Musts

Three things, every day, no negotiation:

1. **Stretch**: one 10-minute active stretch set for hips, hamstrings, shoulders and chest.
2. **Meditate**: one session that grows through 2027, from 5 to 15 minutes.
3. **Move**: 3 exercises × 100 reps (legs/butt, core/back, upper/shoulders/arms), logged in small chunks during the working day.

3Musts is a native iPhone app with an Apple Watch companion, plus a web app for logging without the phone and for dashboards. **The backend and the native apps are built first, and the web app follows.** All app data is stored on a home NAS.

> **Status:** nothing is built yet. This README is the starting specification. Work through the [milestones](#11-milestones) in order.

---

## 1. Rules for the coding agent

- Build one milestone at a time. Do not start the next until its acceptance checks pass.
- Items marked **[default]** were chosen by the spec author, not the owner. Follow them, but keep them easy to change.
- Ask before you change the daily rules (section 2), the sync model (section 6) or the data licences (section 5).
- Never commit secrets, database dumps or downloaded exercise images.
- The display name is `3Musts`. Swift identifiers cannot start with a digit, so use `ThreeMusts` in code.

## 2. Daily rules

A day is **complete** when all three musts are done. All seven days count and there are no rest days.

| Must | Done when |
|---|---|
| Stretch | At least 9 of the 10 minutes were active (pauses excluded) |
| Meditate | The timer reached that day's target |
| Move | Each of the 3 blocks has at least 100 reps |

### Meditation targets

| Period | Minutes per day |
|---|---|
| Until 31 Mar 2027 (Q1) | 5 |
| 1 Apr to 30 Jun 2027 (Q2) | 7 |
| 1 Jul to 30 Sep 2027 (Q3) | 10 |
| From 1 Oct 2027 (Q4) | 15 |

Store this as per-user schedule rows, not constants, so family members can have their own ramp.

### Reps

- Each block has **one exercise per day**, so a full day is 300 reps.
- Reps are logged in chunks. Quick buttons: **+5, +10, +20, +25**, plus a custom number and undo.
- Unilateral exercises count both sides together: 100 means 50 left and 50 right. Show this in the UI.
- After a mid-day swap, reps already logged still count towards that block's 100.
- Reps above 100 are saved and shown, but do not carry over to another block or day.

### Days and streaks

- The device sets `local_date` and `timezone` when something is logged. The server never recalculates them.
- A day can only be completed or corrected on that same calendar day. It locks at midnight local time (owner decision, 2026-12-23).
- Today never breaks a streak while it is still in progress.
- Track the overall streak and one streak for each must.
- Each day stores its own targets, so changing a goal never rewrites history.

## 3. Content

### 3.1 Stretch sets

Two sets alternate by day: A, B, A, B. Each has 540 seconds of work plus 12 transitions of 5 seconds, which makes exactly 10 minutes. A transition happens between steps and between sides.

`U` means the time is per side. IDs come from RepDB unless marked *custom*.

**Set A**

| # | ID | Focus | Seconds |
|---|---|---|---|
| 1 | `exhale-reset` *custom* | Ribs | 45 |
| 2 | `cat-cow` | Spine | 45 |
| 3 | `half-kneeling-hip-flexor-rock` | Hips | 45 U |
| 4 | `low-lunge-to-half-split` | Hamstrings, hips | 45 U |
| 5 | `90-90-switch` | Hips | 60 |
| 6 | `leg-swing-front-to-back` | Hamstrings, hips | 30 U |
| 7 | `thread-the-needle-flow` | Shoulders, upper back | 30 U |
| 8 | `wall-angel` *custom* | Shoulders, ribs | 45 |
| 9 | `doorway-chest-stretch` | Chest | 45 |

**Set B**

| # | ID | Focus | Seconds |
|---|---|---|---|
| 1 | `exhale-reset` *custom* | Ribs | 45 |
| 2 | `downward-dog-pedal` | Hamstrings, calves | 45 |
| 3 | `worlds-greatest-stretch` | Hips, hamstrings | 45 U |
| 4 | `standing-forward-fold-to-half-lift` | Hamstrings | 60 |
| 5 | `half-kneeling-hip-flexor-rock` | Hips | 45 U |
| 6 | `lateral-leg-swing` | Hips, adductors | 30 U |
| 7 | `thread-the-needle-flow` | Shoulders, upper back | 30 U |
| 8 | `wall-angel` *custom* | Shoulders, ribs | 45 |
| 9 | `doorway-chest-stretch` | Chest | 45 |

**Custom content to add**

- `exhale-reset`: Lie on your back with hips and knees at 90 degrees and feet on a wall or chair. Breathe in quietly through the nose. Breathe out slowly and fully, letting the lower ribs drop. Keep the lower back heavy.
- `wall-angel`: Stand with your back against a wall and arms in a goalpost shape. Slide the arms up only as far as the lower ribs stay down, then slide back.

Show the cue **"ribs down, long exhale"** on every shoulder and chest step.

### 3.2 Exercise pools

All exercises are bodyweight. `Load` is this project's own rating, used only for rotation: H = high, M = medium, L = low. `Standing` means no floor work, which suits the working day.

**Legs / butt**

| ID | Load | Standing | Unilateral |
|---|---|---|---|
| `bodyweight-squat` | M | yes | |
| `squat-pulse` | M | yes | |
| `bodyweight-reverse-lunge` | H | yes | yes |
| `side-lunge` | H | yes | yes |
| `split-squat` | H | yes | yes |
| `single-leg-glute-bridge` | H | | yes |
| `glute-bridge` | L | | |
| `standing-hip-abduction` | L | yes | yes |
| `fire-hydrant` | L | | yes |
| `glute-kickback` | L | | yes |

**Core / back**

| ID | Load | Standing | Emphasis |
|---|---|---|---|
| `dead-bug` | M | | core |
| `bicycle-crunch` | M | | core |
| `heel-touches` | L | | core |
| `torso-twists` | L | yes | core |
| `reverse-crunches` | H | | core |
| `plank-knee-tuck` | H | | core |
| `bird-dog` | L | | back |
| `superman` | M | | back |
| `bodyweight-good-morning` | L | yes | back |

**Upper / shoulders / arms**

| ID | Load | Standing | Source |
|---|---|---|---|
| `push-up` | H | | RepDB |
| `wide-grip-push-ups` | H | | RepDB |
| `close-grip-push-ups` | H | | RepDB |
| `knee-push-ups` | M | | RepDB |
| `incline-push-ups` | M | yes | RepDB |
| `crab-dips` | M | | RepDB |
| `wall-push-ups` | L | yes | RepDB |
| `bodyweight-lateral-raise` | L | yes | RepDB |
| `bodyweight-overhead-press` | L | yes | RepDB |
| `Arm_Circles` | L | yes | free-exercise-db |

> **Known gap:** without a bar or bands there is no real pulling exercise, so the upper pool is mostly pushing. Keep equipment as a per-user setting, so band rows can be added later without code changes.

### 3.3 Rotation

The server generates plans for the next 14 days, and clients cache them. The algorithm lives only on the server.

For each block, pick the least recently used exercise that passes these rules, with random tie-breaks:

1. Not used in that block during the last 3 days.
2. Never high load two days in a row in the same block.
3. Core/back alternates daily between core and back emphasis.
4. At most two high-load exercises on the same day.
5. At least one standing exercise per day.

If no combination fits, drop rules in the order 5, 4, 1. Never drop rule 2 or 3. With only three back exercises, rule 1 still holds because each is needed every sixth day.

**Swap:** one tap offers three alternatives from the same block, with a "standing only" filter. After a swap, regenerate the following unstarted days so rule 2 still holds. A swap by the user may break any rule.

### 3.4 Meditation

Each session has four segments. The main practice fills the remaining time.

| Segment | Length |
|---|---|
| Settle | 30 s |
| Breathing opener | 4 cycles (64 s box, or 76 s 4-7-8) |
| Main practice | Remaining time |
| Close | 30 s |

**Openers**

- **Box breathing, 4-4-4-4:** in 4, hold 4, out 4, hold 4.
- **4-7-8:** in through the nose for 4, hold 7, out through the mouth for 8.

Keep openers at 4 cycles. Always show: "Return to normal breathing if you feel dizzy." Users can turn breath holds off.

**Main practices**

- **Breath observation** (Vipassana style): choose one anchor, the nostrils or the belly. Notice each breath without changing it. When the mind wanders, label it "thinking" and return.
- **Body scan** (MBSR style): move attention from the feet to the head. Notice sensation in each area without fixing it. Divide the available time evenly between feet, legs, hips, belly, chest, hands and arms, shoulders, and face.
- **Breath counting:** count each out-breath from 1 to 10, then restart. If you lose count, go back to 1.

v1 guides every session with a timed script shown on screen and, optionally, spoken by the device's built-in voice (AVSpeechSynthesizer: offline, EN/ES/DE, no audio files), plus bells and haptics. Voice can be turned off per session. Write all guidance as original text and do not copy published MBSR scripts (owner decision, 2026-12-23).

- **Loving-kindness:** warm phrases offered to yourself, then someone close, someone neutral, and finally everyone.
- **Focus reset:** a work-break practice: land, label what is on your mind, set it down, then return with one clear intention.

## 4. Architecture

```
 Apple Watch  <-- WatchConnectivity -->  iPhone (SwiftUI + SwiftData)
      |                                     |
      +-------------- HTTPS ----------------+          Browser (Vue 3 PWA)
                        |                                   |
                        v                                   v
              Cloudflare Tunnel  ->  Nginx Proxy Manager
                                          |
                         3musts-web (static) + 3musts-api
                                          |
                                    3musts-db (PostgreSQL)
                                          |
                               nightly dump -> backup NAS
```

| Part | Choice |
|---|---|
| iPhone and Watch | Swift, SwiftUI, SwiftData, HealthKit, WidgetKit, App Intents |
| Minimum OS | **[default]** iOS 18 and watchOS 11. Confirm against the family's devices |
| Web | Vue 3, Vite, Pinia, TypeScript, installable PWA |
| API | Node.js LTS, Express, TypeScript, request validation from the OpenAPI schema |
| Database | PostgreSQL 16 |
| Contract | `openapi.yaml` is the source of truth. Generate the Swift and TypeScript clients from it |
| Hosting | Docker Compose on the NAS (OpenMediaVault, x86-64) |

### Repository layout

```
3musts/
├── README.md
├── openapi.yaml
├── apps/
│   ├── ios/            # Xcode project: iPhone, Watch, widgets, shared Swift package
│   └── web/            # Vue 3 PWA
├── services/
│   └── api/            # Express API, migrations, plan generator
├── content/
│   ├── pools.json      # section 3.2
│   ├── stretches.json  # section 3.1
│   └── meditations.json
├── tools/
│   └── import-exercises/
└── deploy/
    ├── docker-compose.yml
    ├── .env.example
    └── backup.sh
```

## 5. Exercise data and licences

| Source | Role | Licence |
|---|---|---|
| [RepDB/exercise-dataset](https://github.com/RepDB/exercise-dataset) | Main source: matching illustrations, text in EN/DE/ES, unilateral flag | RepDB Free Tier: free in apps, with conditions |
| [yuhonas/free-exercise-db](https://github.com/yuhonas/free-exercise-db) | Fills gaps | Unlicense (public domain) |

Pin these commits in the importer:

- RepDB: `240f80216db18050f19d9cd8402ca126476d2b96` (708 exercises)
- free-exercise-db: `a304abf2afcf2d2e89db658431f2a1ae52b5ebf1` (897 exercises, use `dist/exercises.json`)

**RepDB conditions to respect**

- Show "Exercise data by RepDB (repdb.co)" as a visible link on the About screen in both the iPhone and web apps.
- Do not republish the data as a dataset or public API. Keep this repository private, do not commit the data, and serve the catalogue only to signed-in users.
- Do not use the images as input or reference for generative AI.
- Do not use anything from `premium-samples/`.

**Importer requirements**

- Import only IDs listed in `content/`, and fail loudly if an ID is missing.
- Copy images to the API's media volume. Never hotlink GitHub.
- Prefix IDs with their source (`repdb:push-up`, `fedb:Arm_Circles`).
- Ignore RepDB's `met` field. It gives static stretches and holds the same 5.0 as dead bugs, so it is not good enough for calorie estimates. v1 shows no calories.

## 6. Data and sync

Logging must work instantly and offline on the iPhone, Watch and web. The server is where everything is merged.

### Model

- Logs are **append-only events** with a UUID created on the device. Corrections are a delete marker plus a new event.
- Totals are always calculated from events. Never sync a counter: +10 on the Watch and +20 on the web must give 30.
- Sending the same event twice has no effect.
- Swaps and settings use last write wins, by server arrival time.

### Tables

| Table | Main columns |
|---|---|
| `users` | id, name, email, password_hash, role, timezone |
| `refresh_tokens` | id, user_id, device_name, token_hash, expires_at, revoked_at |
| `user_settings` | user_id, work_hours, nudge_interval, equipment, breath_holds, language |
| `goal_schedule` | user_id, must, valid_from, target |
| `exercises` | id, source, names, instructions, images, is_unilateral |
| `pool_items` | exercise_id, block, load, standing, emphasis, equipment |
| `daily_plans` | user_id, local_date, stretch_set, 3 exercise IDs, all targets for the day |
| `rep_entries` | id, user_id, local_date, timezone, block, exercise_id, reps, occurred_at, device, deleted_at, seq |
| `stretch_sessions` | id, user_id, local_date, timezone, set, active_seconds, started_at, ended_at, device, deleted_at, seq |
| `meditation_sessions` | id, user_id, local_date, timezone, practice, seconds, started_at, ended_at, device, deleted_at, seq |

Day completion and streaks are calculated on the server from these tables. Clients also calculate today's status locally so they work offline.

### API

| Method and path | Purpose |
|---|---|
| `POST /v1/auth/login`, `/refresh`, `/logout` | Sessions |
| `POST /v1/invites`, `/v1/invites/{code}/accept` | Admin invites a family member |
| `POST /v1/auth/device-token` | The signed-in iPhone requests a separate, revocable session for the Watch |
| `GET`, `PATCH /v1/me/settings` | User settings |
| `GET`, `PUT /v1/me/goals` | Goal schedule |
| `GET /v1/media/{path}` | Exercise images, signed-in users only, long cache lifetime |
| `POST /v1/sync` | Send local events and receive everything after a cursor |
| `GET /v1/plans?from=&to=` | Daily plans |
| `POST /v1/plans/{date}/swap` | Swap an exercise |
| `GET /v1/catalogue` | Exercises, stretch sets and meditations, with ETag |
| `GET /v1/stats/...` | Dashboard data |
| `GET /v1/export` | All of the user's own data, as JSON or CSV |
| `GET /healthz` | Health check including the database |

**Sync request and response**

```json
{
  "cursor": 1841,
  "changes": [
    {
      "type": "rep_entry",
      "id": "7b0c6f0e-3c1e-4a53-9a43-0f6f3b0f7a11",
      "local_date": "2027-01-04",
      "timezone": "Europe/Berlin",
      "block": "legs",
      "exercise_id": "repdb:bodyweight-squat",
      "reps": 20,
      "occurred_at": "2027-01-04T10:32:00Z",
      "device": "watch"
    },
    { "type": "delete", "target_type": "rep_entry", "id": "c2f7a3de-58a1-4c0b-8a0e-6d1a9be0c4f2", "occurred_at": "2027-01-04T10:33:00Z" }
  ]
}
```

```json
{ "cursor": 1857, "changes": [], "has_more": false, "rejected": [{ "id": "...", "reason": "day_locked" }] }
```

- Types are `rep_entry`, `stretch_session`, `meditation_session` and `delete`. Blocks are `legs`, `core` and `upper`.
- Clients keep an event in their outbox until the server accepts or rejects it, and show rejected events to the user.
- The midnight cut-off is checked against `occurred_at` for new logs: a log is accepted only if `occurred_at` falls on its own `local_date` in its `timezone`. A log made on time but synced days later is still accepted. For a correction, it is checked against the time of the correction, sent as `occurred_at` on the event.

`seq` is the sync cursor. Assign it inside a transaction that holds a per-user lock, so a slow write cannot be skipped by a client that already moved past it.

Swaps made offline are queued and sent on reconnect. If a client is offline for longer than its cached plans, it repeats the cached plans from the start.

## 7. iPhone app

### Xcode project

| Target | Bundle ID |
|---|---|
| iPhone app | `es.opinasdeque.threemusts` |
| Watch app | `es.opinasdeque.threemusts.watchkitapp` |
| iPhone widgets | `es.opinasdeque.threemusts.widgets` |
| Watch complications | `es.opinasdeque.threemusts.watchkitapp.widgets` |

- **Shared package `ThreeMustsKit`:** models, generated API client, sync engine, day-completion rules and timers. Both apps use it, so the rules are written once in Swift.
- **App Group:** `group.es.opinasdeque.threemusts`. Keep the SwiftData store there, so widgets and notification actions can log reps. The iPhone and Watch have separate stores and sync through events.
- **Capabilities:** HealthKit, App Groups, Keychain Sharing, and the Watch background modes listed in section 8.
- **First sign-in needs a connection.** It downloads 14 days of plans, the catalogue and the images. After that, everything works offline.
- **Sync triggers:** app launch, return to foreground, after each log, and background refresh when iOS allows it. Do not rely on background refresh.
- **API address:** set per build configuration, so Debug can use a local server and Release uses the public URL.
- **Languages:** English, Spanish and German in v1 (owner decision, 2026-12-24). All UI text lives in String Catalogs; the Profile picker switches the app, widgets, notifications and the Watch.

### Features

- **Today:** three cards (Stretch, Meditate, Move) and the streak. Move shows three progress rings with quick-add buttons. Logging a chunk takes one tap from launch.
- **Stretch player:** illustration, countdown, side changes, next step, haptics, pause and skip.
- **Meditation:** practice picker, breathing animation, bells, screen kept awake.
- **Exercise detail:** images, instructions, cue and swap.
- **History:** calendar, day detail and corrections within the allowed window.
- **Widgets:** Home Screen, Lock Screen and Control Center, with a quick-add button.
- **Nudges [default]:** local notifications every 90 minutes, Monday to Friday 09:00 to 18:00, only while reps remain. The notification has a "+10" action. One evening reminder at 20:30 on any day that is still incomplete.
- **Apple Health (optional):** write meditation as mindful minutes and the stretch set as a flexibility workout. The device that ran the session writes it, once. Rep chunks are not written. No Health data is sent to the NAS.
- **Distribution:** TestFlight for the family. TestFlight builds expire after 90 days, so plan a regular rebuild.

## 8. Watch app

- Three rings, quick add using buttons or the Digital Crown, stretch player and meditation timer.
- Complication showing reps left today.
- Works without the iPhone: logs are stored on the Watch, then sent through the iPhone or directly over Wi-Fi or cellular.
- The iPhone passes the Watch its own revocable session token, so nobody types a password on the Watch.
- **Meditation:** use `WKExtendedRuntimeSession` with the *mindfulness* session type. An app can have only one extended session type.
- **Stretch:** use `HKWorkoutSession` with the flexibility type, which keeps the app running with the wrist down. It needs the Workout processing and Audio background modes.
- Calculate timers from start and end dates, never by counting ticks. Test wrist-down behaviour on a real Watch, because the simulator is not reliable for this.

Apple references: [extended runtime sessions](https://developer.apple.com/documentation/watchkit/using-extended-runtime-sessions), [workout sessions](https://developer.apple.com/documentation/healthkit/running-workout-sessions).

## 9. Web app

**Light mode** is the default screen on small displays. It has today's three cards, quick add, a stretch player and a meditation timer. It is installable and queues logs while offline.

**Dashboards**

| View | Shows |
|---|---|
| Overview | Current and best streaks, today, this week against last week |
| Year heatmap | One cell per day, coloured by 0 to 3 musts done |
| Consistency | Completion rate per must, by week, month and weekday |
| Reps | Weekly reps per block, top exercises, chunk sizes, time of day |
| Meditation | Minutes per day against the quarterly target line, practice mix |
| Stretch | Minutes and set history |
| Mobility check | Monthly self-test trend (below) |
| Records | Longest streak, biggest day, total reps and minutes |

**Mobility check [default]:** an optional monthly self-test, because hips and hamstrings are the main goal and streaks alone do not show whether they improve. Record three values: fingertip-to-floor distance in cm, hip tightness from 1 to 10, and shoulder/chest tightness from 1 to 10. Add a `mobility_checks` table in M5 and sync it like the other logs.

Family members see only their own data in v1. Dashboards need accessible colours, dark mode and useful empty states, because the first weeks will have little data.

## 10. Deployment and security

**Target:** `https://3musts.opinasdeque.es`, on the primary NAS, on the existing Docker network `proxy-network`.

1. Build images on the Mac with `--platform linux/amd64`. The NAS is x86 and the Mac is ARM.
2. Create the Cloudflare Tunnel public hostname **before** requesting the certificate in Nginx Proxy Manager.
3. Route `/v1` and `/healthz` to `3musts-api`. From M4, also route `/` to `3musts-web`. Until then, `/` returns 404 and `3musts-web` is not part of the Compose file.
4. Deploy with `docker compose pull && docker compose up -d`. `docker restart` does not load a new image.
5. Add `/healthz` to Uptime Kuma.

**Security**

- Invite-only accounts. There is no public registration. A command-line script creates the first admin from `ADMIN_EMAIL` and asks for the password interactively.
- Passwords use Argon2id. Access tokens last 15 minutes, and refresh tokens rotate and can be revoked per device.
- iPhone and Watch tokens go in the Keychain. The web app uses `HttpOnly`, `Secure`, `SameSite=Strict` cookies, with CSRF protection.
- Rate-limit login, refresh and invites.
- PostgreSQL has no published port and is reachable only by the API, on a private Docker network.
- Do not put Cloudflare Access in front of `/v1`. Its login page would block the iPhone and Watch apps.
- Every query is scoped to the signed-in user, and tests must prove one user cannot read another's data.

**Backups**

- Run `pg_dump` nightly to the backup NAS mount (`/srv/remotemount/MyCloudNAS`). Keep 14 daily and 12 monthly copies.
- The script must check that the mount is present first, so it never fills the system disk.
- Test a restore before going live. A backup that has never been restored does not count.

**Environment variables:** `DATABASE_URL`, `POSTGRES_PASSWORD`, `JWT_SECRET`, `PUBLIC_URL`, `ADMIN_EMAIL`, `MEDIA_DIR`, `BACKUP_DIR`, `TZ`. Document each one in `.env.example`.

## 11. Milestones

| # | Scope | Accepted when |
|---|---|---|
| **M0** | Repository, `openapi.yaml`, Compose, CI, importer, Xcode project with all targets | `docker compose up` gives a healthy API, every ID in section 3 imports with images, and empty iPhone and Watch apps build |
| **M1** | Backend: auth, settings, plans, sync, stats, deployed to the NAS | The API answers over the public URL. A 365-day plan simulation never breaks rotation rules 2 and 3. Duplicate and out-of-order events give correct totals. A backup has been restored |
| **M2** | iPhone app: Today, quick add, stretch player, meditation, swap, history, nudges | A full day can be logged on a real iPhone. A day logged in airplane mode syncs afterwards with no duplicates |
| **M3** | Watch app, widgets, Apple Health | Reps logged on the Watch without the iPhone reach the server. A 15-minute meditation finishes on time with the wrist down on a real Watch |
| **M4** | Web light mode | A full day can be logged from a browser and appears on the iPhone |
| **M5** | Web dashboards and mobility check | All views work with 0, 7 and 365 days of data |
| **M6** | Family invites and TestFlight | A second user completes a day with separate data |

Do not start any web work before M3 is accepted. Until M6, install on the owner's own devices directly from Xcode.

### Tests that must exist

- Meditation target on 31 March, 1 April, 30 June, 1 July, 30 September and 1 October 2027.
- Streaks across midnight, daylight-saving changes and travel between time zones.
- Simultaneous logging on two devices.
- Swap after some reps are already logged.
- Correction before and after the midnight cut-off.
- Both stretch sets add up to exactly 600 seconds, including transitions.

### Needed from the owner

| Before | What |
|---|---|
| M0 | iPhone and Watch models, to confirm the minimum OS versions. Apple Developer Team ID |
| M1 | Cloudflare Tunnel hostname and Nginx Proxy Manager entry for `3musts.opinasdeque.es`. Secrets in `.env` on the NAS |
| M2 | A real iPhone for testing |
| M3 | A real Apple Watch for testing |
| M6 | Family members' email addresses |

## 12. Out of scope for v1

Android, social features, leaderboards, calorie estimates, automatic rep counting, recorded human-voice meditations and public App Store release.

## 13. Safety

3Musts is a personal habit tracker, not medical advice. Show this in the About screen, and tell users to stop if they feel pain. The rib cues are general movement cues and not a treatment for rib flare.

## 14. Credits

- Exercise data by [RepDB](https://repdb.co)
- Additional exercises from [free-exercise-db](https://github.com/yuhonas/free-exercise-db)

## Development

Start PostgreSQL and the API in development mode:

```bash
cd deploy
docker compose -f docker-compose.yml -f docker-compose.dev.yml up -d --build
curl http://localhost:8088/healthz
```

To test on a physical iPhone over your local Wi-Fi:

1. Start the dev stack bound to the LAN (`API_DEV_HOST=0.0.0.0`, default is `127.0.0.1`):

```bash
cd deploy
API_DEV_HOST=0.0.0.0 docker compose -f docker-compose.yml -f docker-compose.dev.yml up -d
```

2. Find your Mac's LAN IP:

```bash
ipconfig getifaddr en0
```

3. Generate and open the Xcode project (if not already generated), select your iPhone in Xcode (`ThreeMusts` scheme, Debug configuration), and **Run**:

```bash
cd apps/ios
xcodegen
open ThreeMusts.xcodeproj
```

4. In the app, tap the **Version** label 5× in **Profile → About** (or tap the 3-circles logo 5× on the **Sign in** screen) to open **Server (Debug)**, enter `http://<mac-lan-ip>:8088`, and tap **Save & Sync**.

Import the exercise catalogue, stretch sets, meditations, and images into the database and media volume:

```bash
cd deploy
docker compose -f docker-compose.yml -f docker-compose.dev.yml run --rm 3musts-api import-exercises
```

Seed the local development account (`dev@3musts.local` / `devpassword123`, refuses in production):

```bash
cd deploy
docker compose -f docker-compose.yml -f docker-compose.dev.yml run --rm -e ALLOW_DEV_SEED=1 3musts-api seed-dev
```

Generate the Xcode project (`apps/ios/ThreeMusts.xcodeproj` is gitignored):

```bash
cd apps/ios
xcodegen
```
