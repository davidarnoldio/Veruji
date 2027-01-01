# VERUJI — Production Release Checklist (V3)

> **IMPORTANT:** Do NOT execute production commands below without explicit owner approval and completed staging verification.

## 1. Pre-Release Staging & Emulator Gates (Executable Locally / CI)
1. **Backend Build & Test:**
   ```bash
   cd backend && npm ci && npm run build && npm test && npm audit --omit=dev
   ```
2. **Flutter Analysis, Tests, & Web Release Build:**
   ```bash
   flutter pub get && flutter analyze && flutter test && flutter build web --release
   ```
3. **Firestore Security Rules Dry-Run & Emulator Tests (Requires Java + Firebase CLI):**
   ```bash
   firebase emulators:exec --only auth,firestore "npm --prefix backend test"
   ```
   Verify positive & negative tests for owner, non-owner, unauthenticated, unverified, `selectedTrack` write denial, `attempts`/`interviews` write denial, and `email_registry` write denial.
4. **Firestore-Backed Concurrency Verification (Staging / Emulator):**
   - Run parallel duplicate biometric enrollment (`POST /api/biometrics/enroll`) against Firestore to confirm `face_bucket_locks` serializes and permits at most 1 winner.
   - Run parallel competency session generation (`POST /api/assessment/generate`) to confirm `activeCompetencyLocks` permits at most 1 active session.

## 2. Environment Variables Required (Vercel — Names Only, Never Commit Values)
- `GEMINI_API_KEY`
- `GEMINI_MODEL`
- `FIREBASE_SERVICE_ACCOUNT_JSON`
- `OTP_SIGNING_SECRET` (32+ random bytes, independent)
- `SESSION_ENCRYPTION_KEY` (32+ random bytes, independent)
- `GMAIL_USER`
- `GMAIL_APP_PASSWORD`
- `ALLOWED_ORIGINS` (`https://veruji-gdgoc-app.web.app,https://veruji-gdgoc-app.firebaseapp.com`)
- `ENFORCE_APP_CHECK` (`false` during rollout; `true` ONLY after Firebase Console App Check providers are enrolled and verified on all clients)

## 3. Compatibility & Strict Production Deployment Order (Owner-Approved Only)
Because V3 locks `selectedTrack`, `isTrackLocked`, `email_registry`, `attempts`, and `interviews` in `firestore.rules` and requires `enrollmentSessionId` and `interviewSessionId` on the backend:

1. **Backup Firestore** (GCP Console -> Firestore -> Export to Cloud Storage bucket).
2. **Deploy Backend First (Staging -> Production):**
   - Merge `security/hardening-v3-final-release` into `master` (triggers Vercel Production deploy) — *Production-modifying; requires owner approval*.
   - Verify `GET https://backend-nine-flame-69.vercel.app/health` returns `mode: "firestore"`, `durableReady: true`.
3. **Deploy Updated Flutter Web Client:**
   - `firebase deploy --only hosting --project veruji-gdgoc-app` — *Production-modifying; requires owner approval*.
   - Verify new clients send `enrollmentSessionId`, `interviewSessionId`, and call `POST /api/tracks/select`.
4. **Deploy Updated Firestore Security Rules:**
   - `firebase deploy --only firestore:rules --project veruji-gdgoc-app` — *Production-modifying; requires owner approval*.
   - Note: Older installed Android/iOS builds predating V3 should be prompted to update before enforcing `selectedTrack` immutability if users switch tracks from mobile.
5. **Release Mobile Builds (Android & iOS):**
   - Android: Sign with production upload keystore (`android/key.properties` or `VERUJI_KEYSTORE_*` CI secrets) and verify Play Integrity.
   - iOS: Build & archive on macOS/Xcode with App Attest entitlement and release via TestFlight.
6. **App Check Enforcement Rollout:**
   - Enroll Play Integrity (Android), App Attest (iOS), and reCAPTCHA Enterprise (Web) in Firebase Console.
   - Monitor metrics for 48–72 hours; once authorized traffic is 100% verified, set `ENFORCE_APP_CHECK=true` in Vercel.

## 4. Smoke Tests & Monitoring
- Verify `/health` returns `200 OK` with `HSTS`, `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`, `X-Request-Id`.
- Verify unauthenticated AI call returns `401`.
- Verify `POST /api/biometrics/enroll` without `enrollmentSessionId` returns `400`.
- Verify `POST /api/interview/evaluate` without `interviewSessionId` returns `400`.
- Monitor Vercel logs for unexpected `401`/`403`/`409` spikes and Firebase Hosting browser console for `Content-Security-Policy-Report-Only` violations.

## 5. Rollback Triggers & Procedure
- **Triggers:** Spike in `403 PERMISSION_DENIED` on legitimate user profile updates, `409` errors on legitimate track selection, or elevated `5xx` errors on `/api/assessment/*`.
- **Backend Rollback:** Promote previous healthy deployment (`795ea33`) in Vercel Dashboard -> Deployments.
- **Firestore Rules Rollback:** Restore previous ruleset version in Firebase Console -> Firestore -> Rules -> Version History.
- **Web Hosting Rollback:** Restore previous release in Firebase Console -> Hosting -> Release History.
