# TestFlight Release Checklist (Owner)

3Musts is distributed exclusively via TestFlight to invited friends and family (no public App Store release in v1).

## 1. One-time App Store Connect & Apple Developer setup

1. **Bundle ID & Capabilities** (`developer.apple.com` → Certificates, Identifiers & Profiles):
   - Confirm App ID `es.opinasdeque.threemusts` has **Associated Domains**, **App Groups** (`group.es.opinasdeque.threemusts`), and **HealthKit** enabled.
   - Confirm companion App IDs exist for `es.opinasdeque.threemusts.widgets`, `es.opinasdeque.threemusts.watchkitapp`, and `es.opinasdeque.threemusts.watchkitapp.widgets`.
   - Confirm Universal Links resolve cleanly from the NAS:
     ```bash
     curl -fsS https://3musts.opinasdeque.es/.well-known/apple-app-site-association
     ```

2. **Create the App in App Store Connect**:
   - **Platforms:** iOS (watchOS companion is embedded).
   - **Name:** `3Musts`
   - **Primary Language:** English (U.S.) — EN/ES/DE are bundled in String Catalogs.
   - **Bundle ID:** `es.opinasdeque.threemusts`
   - **SKU:** `es.opinasdeque.threemusts`
   - **Team ID:** `63CZCUTA77`

3. **App Privacy & Metadata**:
   - **Privacy Policy URL:** `https://3musts.opinasdeque.es/privacy`
   - **App Privacy questionnaire** (matches `PrivacyInfo.xcprivacy`):
     - No tracking (`NSPrivacyTracking = NO`).
     - Collected & linked to user, used only for **App Functionality**:
       - Email Address
       - Name
       - Fitness (reps, stretch sessions, meditation sessions)
   - **Export Compliance:** `ITSAppUsesNonExemptEncryption = NO` is already set in all targets' `Info.plist`s (only standard HTTPS/TLS).

4. **TestFlight Test Information**:
   - **Beta App Description:** Daily habit tracker for invited family and friends — 10-minute active stretch, guided meditation, and 3×100 bodyweight reps every day, with Apple Watch companion and widgets.
   - **Feedback Email / Contact Info:** your admin contact email.

## 2. Upload a build

From the repository root on your Mac (signed into Xcode with Team `63CZCUTA77`):

```bash
# Dry run (builds archive + IPA locally without uploading):
./apps/ios/scripts/archive-testflight.sh --no-upload

# Archive and upload to App Store Connect:
./apps/ios/scripts/archive-testflight.sh
```

Each run stamps `CURRENT_PROJECT_VERSION` with `YYYYMMDDHHMM` (`MARKETING_VERSION` stays `0.1.0`) and includes the iPhone app, widgets, Watch app, and Watch complications.

## 3. External group ("Friends") & Beta App Review

1. In App Store Connect → **TestFlight → External Groups**, create a group named **Friends**.
2. Add the uploaded build to **Friends** and enable the **Public Link** (`https://testflight.apple.com/join/...`).
3. Put that public link into `TESTFLIGHT_URL` in `deploy/.env` on the NAS and restart the API container (`docker compose up -d`) so `/invite/:code` and the app's share sheet include step 1 automatically.
4. **Beta App Review Notes** (required the first time you submit a version for external testing):
   - Explain that 3Musts is invite-only for family and friends.
   - Create a dedicated invite for the Apple reviewer on your server (`POST /v1/invites` or Profile → Friends in the app), accept it to activate a demo account (or share the invite code + instructions), and include the demo email & password in **Sign-in information** for Beta App Review.

## 4. 90-day expiry & rebuild cadence

- TestFlight builds expire **90 days** after upload.
- Set a recurring reminder every **~75–80 days** to run `./apps/ios/scripts/archive-testflight.sh`, assign the new build to the **Friends** group, and keep everyone's TestFlight installs active without interruption.
