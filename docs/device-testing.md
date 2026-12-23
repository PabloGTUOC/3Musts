# Real-Device Testing Checklist (M3 Acceptance)

Simulators cannot reliably test Watch wrist-down execution, Watch-to-LAN/cellular connectivity without the iPhone nearby, or real HealthKit permissions. Run this checklist on your paired **iPhone** and **Apple Watch** before accepting M3.

## Prerequisites
- Install both **3Musts** (iPhone) and **3Musts** (Apple Watch) from Xcode (`Debug` configuration for LAN dev server, or `Release` for `https://3musts.opinasdeque.es`).
- If testing against the local NAS/Mac dev server on LAN:
  - Start the API with `API_DEV_HOST=0.0.0.0` and find your Mac's LAN IP with `ipconfig getifaddr en0`.
  - In iPhone **Profile → About**, tap the **Version** label 5 times (or tap the 3-circles logo 5 times on **Sign in**) to reveal **Server (Debug)** and enter `http://<mac-lan-ip>:8088`, then tap **Save & Sync**.

---

## 1. Watch Auth Handoff (Zero Password on Watch)
1. Sign in on the iPhone app.
2. Open the Watch app.
3. **Expected:** Within a few seconds, the Watch transitions from `"Open 3Musts on your iPhone to connect."` to the **Rings** screen (`x of 3`, streak, today's plan).
4. On the iPhone **Profile → Devices**, pull to refresh and confirm an **"Apple Watch"** session appears.

## 2. Watch-Only Logging Without the iPhone
1. On the iPhone, turn **Bluetooth off** (Control Center → Settings → Bluetooth off, or put the iPhone in Airplane Mode / leave it in another room) while the Watch stays on Wi-Fi or cellular.
2. On the Watch **Move** page:
   - Log **+10** using the quick button.
   - Rotate the **Digital Crown** to select a custom amount (e.g. `+7`) and tap **Add**.
3. Wait ~5 seconds, then check the server (`GET /v1/export` or iPhone **History → Today** after reconnecting):
   - **Expected:** Both chunks appear on the server with `device: "watch"`, and the Watch complication updates its `"reps left"` count.
4. **Offline Watch → Phone fallback:** Put the Watch in Airplane Mode (no Wi-Fi/cellular), keep iPhone Bluetooth ON (with iPhone online), log `+5` on the Watch, then disable Watch Airplane Mode or wait for WatchConnectivity delivery.
   - **Expected:** The iPhone ingests the event with the same UUID and syncs it to the server with no duplicates.

## 3. 15-Minute Meditation Wrist-Down (Extended Runtime Session)
1. If today's target is < 15 min, temporarily set a 15-minute test target (or test with today's current target and verify `WKExtendedRuntimeSession` behaviour).
2. On the Watch **Meditate** page:
   - Confirm **Voice** defaults to **off**.
   - Pick a practice (e.g. *Body scan* or *Breath counting*) and tap **Begin**.
3. Lower your wrist so the Watch screen dims / enters Always-On / wrist-down mode.
4. Wait until the full duration (15:00) elapses without raising your wrist.
5. **Expected:**
   - The Watch delivers a completion haptic right on time at 15:00 (session does not freeze or drift while wrist-down).
   - Raising your wrist shows `"15:00 · Meditate done ✓"`.
   - The `meditation_session` (`device: "watch"`) syncs to the server.

## 4. Stretch Player Wrist-Down (`HKWorkoutSession`)
1. On the Watch **Stretch** page, tap **Start**.
2. Lower your wrist through a step transition and a side change.
3. **Expected:** Haptics fire on step/side transitions while wrist-down, active time excludes paused intervals, and completing (or ending ≥ 30 s) logs `stretch_session`.

## 5. Apple Health (Optional Write-Only, Exactly Once)
1. On the iPhone **Profile**, turn **Apple Health** **ON**.
2. **Expected:** iOS prompts only for **Write** access to *Mindful Minutes* and *Workouts* (no read permissions requested).
3. Complete one meditation on iPhone and one stretch on Watch (or vice versa):
   - **Expected:** Apple Health → Browse → Mindfulness shows **one** mindful session from the device that ran it; Fitness / Workouts shows **one** Flexibility workout with duration = active seconds.
   - Re-syncing or repeating background syncs never creates duplicate Health samples.
   - Rep chunks are never written to Apple Health.

## 6. Widgets, Control Center & Siri
1. Add the **Small** and **Medium** 3Musts Home Screen widgets on iPhone and tap **+10** on a block in the Medium widget.
   - **Expected:** The count increments immediately in the widget and syncs to the server without opening the app.
2. Add the **+10 Reps** Control Center button (default = Next Incomplete, or configured to a specific block) and tap it.
3. Add a **Watch Complication** (Circular / Rectangular / Inline) to a Watch face and confirm `"reps left"` matches the Watch Move screen and updates right after logging.
4. Test Siri: *"Hey Siri, add Legs reps in 3Musts"*.
