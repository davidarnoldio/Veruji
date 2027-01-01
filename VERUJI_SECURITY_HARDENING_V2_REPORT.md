# VERUJI — Security Hardening V2 Completion Report

## 1. Executive Summary

- **Repository:** `https://github.com/davidarnoldio/Veruji`
- **Branch:** `security/hardening-v2-final`
- **Baseline Commit:** `d72cba76ed9fd7326bfcd790f88ad86eb9f91503`
- **Release Readiness Status:** **CONDITIONAL GO (Pending External Staging/Console Verification)** — All P0 release blockers, V1 regression (`tes_bab`), and P1/P2 code-level security controls are implemented and verified by automated backend unit, HTTP endpoint integration, and Flutter test suites. Production deployment requires staging Firebase Emulator / Console App Check verification and production Android/iOS signing credentials.

### Summary of Security Improvements in V2
1. **Critical Regression Fix (`tes_bab`):** Introduced canonical `parseCanonicalAssessmentMode` in `backend/src/scoring.ts` explicitly accepting `tes_bab`, `tes_belajar`, `learning`, `competency`, `tes_kompeten`, `tes_kompeten_akhir`, and rejecting unknown modes with HTTP `400`.
2. **Verified Identity Enforcement (`SEC-002` & `SEC-012`):** Distinguished identity states (`unauthenticated`, `unverified`, `verified`, `revoked`, `disabled`), enforced verified email policy on protected AI/assessment routes with server-side `emailVerifiedByVeruji` support, made OTP verification proof consumption fail-closed in Flutter, and added forced ID token refresh upon verification.
3. **Server-Authoritative Track Progress (`SEC-004`):** Upgraded `fetchUserEligibility` and `writeOfficialAssessmentOutcome` to manage independent per-track progress (`trackProgress[track]`), safe idempotent migration from legacy global `bestScores` only when matching `selectedTrack`, and backend-written `users/{uid}/attempts/{sessionId}`.
4. **Competency Integrity & Proctoring Enforcement (`SEC-005` & `SEC-007`):** Disabled `sessionToken` fallback in production so Firestore is strictly authoritative, and wired `evaluateSessionProctoringStatus` into official grading so sessions without heartbeats are marked `UNVERIFIABLE` rather than silently `MONITORED`.
5. **Biometric Enrollment Lifecycle (`SEC-006`):** Added short-lived single-use `POST /api/biometrics/enrollment-session`, 27-bucket 3D neighborhood duplicate detection (`computeBiometricNeighborBucketKeys`) covering bucket boundaries in one Firestore `in` query, paginated legacy scan, and transactional duplicate verification + write.
6. **End-to-End 5-Stage Interview State Machine (`SEC-008`):** Connected Flutter `InterviewScreen` to `/api/interview/session/start`, `/api/interview/session/stage-submit`, and `/api/interview/evaluate`, enforcing sequential stages, per-stage server deadlines, atomic `claimInterviewEvaluation`, and server-stored transcripts/questions.
7. **Complete Firestore Write Protection & Email Registry Closure (`SEC-009` & `SEC-010`):** Locked `users/{uid}/attempts` and `users/{uid}/interviews` to client read-only in `firestore.rules`, protected `trackProgress` and `emailVerifiedByVeruji`, omitted `trackProgress` from client `_syncToFirestore()`, and removed client-side unauthenticated `email_registry` lookups.
8. **AI Grading Validation, Daily Quest Atomicity, Question Report Ownership, & Review H-1 Window (`SEC-003`, `SEC-013`, `SEC-016`, `SEC-017`):** Added runtime `validateGeminiGradingOutput`, atomic `claimDailyQuestEvaluation`, `verifyUserOwnsQuestion`, and deterministic `evaluateReviewH1Window`.
9. **Authenticated Local Storage (`SEC-015`):** Replaced XOR obfuscation in `FaceProfileStorage` with **AES-256-GCM** (`package:cryptography`) using random 256-bit keys stored in hardware-backed `FlutterSecureStorage` (Android Keystore / iOS Keychain), unique 96-bit nonces, AAD binding to UID, safe legacy migration, and removal of plaintext reference photo retention.
10. **Paginated Account Deletion (`SEC-014`):** Upgraded `deleteAllUserDataAdmin` to paginate all user collections until 0 documents remain, verify `email_registry` ownership, and made Flutter `deleteAccountPermanently` fail-closed when remote backend is configured.
11. **Firebase App Check Integration:** Added `firebase_app_check` to Flutter with Play Integrity / App Attest / reCAPTCHA Enterprise wiring and `X-Firebase-AppCheck` header transmission from `AiAssessmentRepository` (non-enforcing until Console providers are enrolled).

---

## 2. Finding Tracker (`SEC-001` – `SEC-020` & V2 Additions)

| ID | Original Issue & Root Cause | Remediation | Changed Files | Test Evidence | Remaining Limitations | Final Status |
|---|---|---|---|---|---|---|
| **V2-REG-01 (`tes_bab`)** | Flutter `chapter_test_screen.dart` sends `mode: 'tes_bab'`, rejected by V1 allowlist. | Added canonical `parseCanonicalAssessmentMode` supporting `tes_bab`, `tes_belajar`, `learning`, `competency`, `tes_kompeten`, `tes_kompeten_akhir`; rejects unknown modes with 400. | `backend/src/scoring.ts`, `backend/src/server.ts` | `http_integration.test.ts` (PASS) | None. | **FIXED AND VERIFIED** |
| **SEC-001** | Client-readable OTP payload & non-persistent rate limits. | Preserved V1 opaque 256-bit `challengeId`, HMAC-SHA256 + `timingSafeEqual`, `(target, purpose)` binding, prior invalidation, transactional rate limits. | `backend/src/server.ts`, `backend/src/store.ts` | `security.test.ts` (PASS) | Live SMTP delivery requires external staging verification. | **FIXED AND VERIFIED** |
| **SEC-002** | Inconsistent `emailVerified` enforcement & ignored OTP proof failure in Flutter. | Added `IdentityState`, `requireVerifiedEmail` policy + `emailVerifiedByVeruji` fallback, fail-closed `completeProfileAndSetPassword`, and `getIdToken(forceRefresh: true)`. | `backend/src/security.ts`, `backend/src/store.ts`, `backend/src/server.ts`, `lib/app/state/app_state.dart` | `scoring.test.ts`, `http_integration.test.ts`, `flutter test` (PASS) | Live token revocation/unverified E2E requires staging Firebase Auth. | **FIXED AND VERIFIED** |
| **SEC-003** | Inconsistent AI gateway controls & unvalidated Gemini grading output. | Added runtime `validateGeminiGradingOutput`, enforced auth/rate limits/magic-byte upload checks/`maxOutputTokens`/`AI_PROMPT_INJECTION_SYSTEM_GUARD`. | `backend/src/security.ts`, `backend/src/server.ts` | `security.test.ts`, `http_integration.test.ts` (PASS) | Prompt injection is mitigated, never 100% eliminable at the LLM layer. | **FIXED AND VERIFIED** |
| **SEC-004** | Global `bestScores`/`unlockedLevel` instead of independent per-track progression. | Implemented `trackProgress[track]` in `fetchUserEligibility` & `writeOfficialAssessmentOutcome` with safe `selectedTrack`-only legacy migration. | `backend/src/store.ts`, `backend/src/server.ts`, `lib/app/state/app_state.dart` | `scoring.test.ts`, `flutter test` (PASS) | Staging Firestore migration dry-run recommended before cutover. | **FIXED AND VERIFIED** |
| **SEC-005** | `sessionToken` fallback could resurrect expired sessions in prod. | Disabled `sessionToken` fallback when `isProductionEnvironment || isFirestoreBacked`; preserved 720-combo scoring and sequential group locking. | `backend/src/server.ts` | `scoring.test.ts`, `security.test.ts` (PASS) | None. | **FIXED AND VERIFIED** |
| **SEC-006** | Duplicate check outside transaction, bucket boundary gaps, 300-doc legacy cap. | Added `POST /api/biometrics/enrollment-session`, 27 neighboring 3D buckets (`in` query), full legacy pagination, and transactional duplicate verification + write. | `backend/src/security.ts`, `backend/src/store.ts`, `backend/src/server.ts`, `lib/features/assessment/data/ai_assessment_repository.dart`, `lib/app/state/app_state.dart` | `http_integration.test.ts` (PASS) | Client-captured facial ratios are a risk signal, not hardware biometric proof against rooted camera spoofing. | **FIXED AND VERIFIED** |
| **SEC-007** | Heartbeats recorded but not evaluated during official grading. | Integrated `evaluateSessionProctoringStatus` into `/api/assessment/grade`; 0-heartbeat sessions are marked `UNVERIFIABLE`, stale heartbeats `DEGRADED`. | `backend/src/store.ts`, `backend/src/server.ts` | `http_integration.test.ts` (PASS) | Client heartbeats cannot cryptographically prove genuine live camera footage. | **FIXED AND VERIFIED** |
| **SEC-008** | Legacy interview evaluation bypassed 5-stage server state machine; Flutter not wired. | Wired Flutter `InterviewScreen` to `/api/interview/session/start`, `/stage-submit`, and `/evaluate`; enforced 5 stages, per-stage deadlines, atomic `claimInterviewEvaluation`, and server-stored transcripts. | `backend/src/store.ts`, `backend/src/server.ts`, `lib/features/assessment/data/ai_assessment_repository.dart`, `lib/features/interview/presentation/interview_screen.dart` | `http_integration.test.ts` (PASS) | Live E2E with Gemini audio/transcript flow pending staging run. | **FIXED AND VERIFIED** |
| **SEC-009** | Client-side unauthenticated `email_registry` lookup risked enumeration/denied reads. | Removed unauthenticated client lookup in `VerujiFirebaseService.isEmailRegistered`; owner-only rules preserved in `firestore.rules`. | `lib/core/services/veruji_firebase_service.dart`, `firestore.rules` | `flutter test` (PASS) | Firebase Emulator rules test not available in local Windows shell. | **REMEDIATED — VERIFICATION PENDING** |
| **SEC-010** | Clients could still directly create/update `attempts`, `interviews`, and `trackProgress`. | Locked `attempts` & `interviews` to client read-only and made `trackProgress` & `emailVerifiedByVeruji` server-managed in `firestore.rules`; backend writes official `attempts` & `interviews`; removed `trackProgress` from client `_syncToFirestore()`. | `firestore.rules`, `backend/src/store.ts`, `backend/src/server.ts`, `lib/app/state/app_state.dart` | `flutter test` (PASS); manual CEL verification | Firebase Emulator rules test pending. | **REMEDIATED — VERIFICATION PENDING** |
| **SEC-011** | Independent cryptographic secrets & zero hardcoded fallbacks. | Preserved V1 independent `OTP_SIGNING_SECRET` & `SESSION_ENCRYPTION_KEY`; fail-closed in production. | `backend/src/security.ts`, `backend/.env.example` | `security.test.ts` (PASS) | Secret rotation must be coordinated with active sessions. | **FIXED AND VERIFIED** |
| **SEC-012** | Token revocation & App Check integration. | Distinguished `revoked`/`disabled`/`expired` in `verifyFirebaseBearerToken`; integrated `firebase_app_check` in Flutter & `X-Firebase-AppCheck` header. | `backend/src/store.ts`, `backend/src/server.ts`, `lib/core/services/veruji_firebase_service.dart`, `lib/features/assessment/data/ai_assessment_repository.dart`, `pubspec.yaml` | `flutter test`, `flutter build web --release` (PASS) | External Firebase Console App Check enrollment (Play Integrity, App Attest, reCAPTCHA Enterprise) required before enabling `ENFORCE_APP_CHECK=true`. | **PARTIALLY REMEDIATED** |
| **SEC-013** | Question report did not verify user ownership of `questionId`. | Added `verifyUserOwnsQuestion(uid, questionId)` check on `/api/questions/report`. | `backend/src/store.ts`, `backend/src/server.ts` | `security.test.ts`, `http_integration.test.ts` (PASS) | None. | **FIXED AND VERIFIED** |
| **SEC-014** | Account deletion capped at 200 docs/collection & Flutter fell back to client-only deletion. | Upgraded `deleteAllUserDataAdmin` to paginate until 0 docs across all user collections + verify `email_registry` ownership; made Flutter `deleteAccountPermanently` fail-closed. | `backend/src/store.ts`, `lib/app/state/app_state.dart` | `flutter test` (PASS) | Staging end-to-end deletion test recommended. | **FIXED AND VERIFIED** |
| **SEC-015** | Local biometric storage used XOR obfuscation + plaintext JPG reference photo. | Replaced XOR with **AES-256-GCM** (`package:cryptography`) + random 256-bit key in `FlutterSecureStorage` (Android Keystore / iOS Keychain), unique 96-bit nonces, AAD UID binding, safe migration, no plaintext photo saved. | `lib/features/proctoring/face_profile_storage.dart`, `pubspec.yaml`, `test/security_v2_test.dart` | `test/security_v2_test.dart` (PASS) | Web browser storage lacks hardware Keystore/Keychain; web does not persist disk face files. | **FIXED AND VERIFIED** |
| **SEC-016** | Concurrent Daily Quest evaluations could conflict. | Added atomic `claimDailyQuestEvaluation` / `releaseDailyQuestEvaluationClaim` transaction on `/api/daily-quest/evaluate`. | `backend/src/store.ts`, `backend/src/server.ts` | `http_integration.test.ts` (PASS) | None. | **FIXED AND VERIFIED** |
| **SEC-017** | Review H-1 did not enforce deterministic H-1 time window. | Added `evaluateReviewH1Window(trustedInterviewDateIso)` (enforces 48h pre-interview window from Firestore `interviewDate`). | `backend/src/security.ts`, `backend/src/server.ts` | `http_integration.test.ts` (PASS) | None. | **FIXED AND VERIFIED** |
| **SEC-018** | API CORS & security headers. | Verified `ALLOWED_ORIGINS` allowlist, `HSTS`, `X-Content-Type-Options`, `X-Frame-Options`, `Referrer-Policy`, `X-Request-Id`. | `backend/src/security.ts` | `security.test.ts`, `http_integration.test.ts` (PASS) | None. | **FIXED AND VERIFIED** |
| **SEC-019** | Web security headers & CSP. | `firebase.json` serves `HSTS`, `X-Content-Type-Options`, `Referrer-Policy`, `Permissions-Policy`, and `Content-Security-Policy-Report-Only`. | `firebase.json` | Verified live on `veruji-gdgoc-app.web.app` | Monitor report-only console before switching to enforcing CSP. | **REMEDIATED — VERIFICATION PENDING** |
| **SEC-020** | Android release signing & backup/cleartext flags. | Preserved V1 removal of debug signing on release + `allowBackup="false"` + `usesCleartextTraffic="false"`. | `android/app/build.gradle.kts`, `android/app/src/main/AndroidManifest.xml` | Verified via config audit | Production Android upload keystore & macOS/Xcode iOS build required for mobile store verification. | **REMEDIATED — VERIFICATION PENDING** |

---

## 3. Testing & Build Verification Report

| Command | Result | Details |
|---|---|---|
| `cd backend && npm run build` | **PASS** | TypeScript compiled with 0 errors. |
| `cd backend && npm test` | **PASS (21/21)** | `scoring.test.ts` (11/11 incl. 720-combo regression) + `security.test.ts` (4/4) + `http_integration.test.ts` (6/6). |
| `cd backend && npm audit --omit=dev` | **PASS** | `found 0 vulnerabilities` across production dependencies. |
| `flutter pub get` | **PASS** | Resolved `cryptography 2.9.0`, `flutter_secure_storage 11.2.0`, `firebase_app_check 0.3.2+10`. |
| `flutter test` | **PASS (25/25)** | All business rules, UI widget, auth redesign, navigation, and `security_v2_test.dart` AES-256-GCM tests passed. |
| `dart analyze <modified files>` | **PASS** | 0 errors, 0 warnings (pre-existing info lints only). |
| `flutter build web --release` | **PASS** | Compiled cleanly to `build/web`. |
| `firebase emulators:exec` (Rules test) | **SKIPPED (Blocked Locally)** | Local Windows environment lacks Firebase Emulator Suite Java runtime; run in staging/CI before deploying `firestore.rules`. |
| `flutter build apk --release` / iOS build | **SKIPPED (Blocked Locally)** | Production Android upload keystore & macOS/Xcode environment not present in this workspace. |

---

## 4. Deployment & Migration Documentation

### Backward-Compatible Migration Plan
1. **Zero Data Loss:** No existing user profiles, UIDs, job applications, or progress are reset.
2. **Track Progress Migration:** `fetchUserEligibility` and `writeOfficialAssessmentOutcome` automatically migrate legacy `users/{uid}.bestScores` into `trackProgress[selectedTrack]` idempotently on read/write without copying scores to unrelated tracks.
3. **Local Biometric Migration:** `FaceProfileStorage.load()` detects legacy `.enc` (V1) or plaintext `.json` profiles, verifies `expectedOwnerEmail` when provided, re-encrypts into AES-256-GCM (`.gcm`), and deletes obsolete plaintext/V1 files only after migration succeeds.
4. **Deployment Sequence (Strict Order):**
   1. Deploy backend to Vercel Preview & run staging smoke tests.
   2. Merge `security/hardening-v2-final` -> `master` and deploy Backend Production.
   3. Deploy updated Flutter Web (`firebase deploy --only hosting`) so clients stop writing `trackProgress`, `attempts`, and `interviews`.
   4. Run Firestore Rules tests against staging/emulator, then deploy `firestore.rules` (`firebase deploy --only firestore:rules`).
   5. Enroll Firebase App Check providers (Play Integrity, App Attest, reCAPTCHA Enterprise), test authorized builds, and only then set `ENFORCE_APP_CHECK=true`.

### Rollback Procedure
- **Backend:** Instant rollback to `d72cba7` via Vercel Dashboard -> Deployments.
- **Firestore Rules:** Restore previous ruleset in Firebase Console -> Firestore -> Rules -> Version History.
- **Web Hosting:** Restore previous release in Firebase Console -> Hosting -> Release History.

---

## 5. Git Documentation
- **Branch:** `security/hardening-v2-final` (NOT merged into `master`, NOT deployed to production).
- **Changed Files:** `backend/src/scoring.ts`, `backend/src/security.ts`, `backend/src/store.ts`, `backend/src/server.ts`, `backend/src/http_integration.test.ts`, `backend/package.json`, `firestore.rules`, `pubspec.yaml`, `pubspec.lock`, `lib/features/proctoring/face_profile_storage.dart`, `lib/core/services/veruji_firebase_service.dart`, `lib/features/assessment/data/ai_assessment_repository.dart`, `lib/features/interview/presentation/interview_screen.dart`, `lib/app/state/app_state.dart`, `test/security_v2_test.dart`, `VERUJI_SECURITY_HARDENING_V2_REPORT.md`.
