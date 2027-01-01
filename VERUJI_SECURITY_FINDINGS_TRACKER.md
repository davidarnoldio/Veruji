# VERUJI — Security Findings Tracker (V3 Final Release Closure)

Allowed Statuses: `FIXED AND VERIFIED` | `FIXED — VERIFICATION PENDING` | `MITIGATED — RESIDUAL RISK` | `NOT REPRODUCIBLE — EVIDENCE PROVIDED` | `OPEN` | `BLOCKED`

## V3 Priority Findings

| Finding | Title | Proof References | Status | Remaining Actions |
|---|---|---|---|---|
| **P0-01 / SEC-006** | Mandatory biometric enrollment sessions & atomic 27-bucket deduplication | `backend/src/server.ts`, `backend/src/store.ts`, `backend/src/security.ts`, `v3_security.test.ts` (PASS) | **MITIGATED — RESIDUAL RISK** | Run Firestore-backed concurrency test in Emulator/staging; client geometric vectors remain a risk signal rather than hardware liveness proof. |
| **P0-02 / SEC-004** | Server-authoritative career progression & 0%/100% track switching | `POST /api/tracks/select`, `store.ts`, `firestore.rules`, `app_state.dart`, `v3_security.test.ts` (PASS) | **FIXED — VERIFICATION PENDING** | Verify `firestore.rules` denial of direct `selectedTrack` writes in Firebase Emulator. |
| **P0-03 / SEC-007** | Official proctoring integrity & competency eligibility separation | `store.ts` (`monitoringGapDetected`, `evaluateSessionProctoringStatus`), `server.ts`, `v3_security.test.ts` (PASS) | **MITIGATED — RESIDUAL RISK** | Client heartbeats cannot cryptographically prove live camera footage; document operational review policy for `DEGRADED`/`UNVERIFIABLE` sessions. |
| **P0-04 / SEC-008** | Mandatory 5-stage official interview state machine | `POST /api/interview/evaluate` (requires `interviewSessionId`), `store.ts`, `interview_screen.dart`, `v3_security.test.ts` (PASS) | **FIXED AND VERIFIED** | Run staging E2E with live Gemini audio/transcript flow. |
| **P1-01 / SEC-002** | Unified verified identity across backend & Firestore | `server.ts` (`IdentityState`, `requireVerifiedEmail`), `app_state.dart`, `firestore.rules` | **FIXED — VERIFICATION PENDING** | Run Firebase Emulator rules tests for unverified/unauthenticated/non-owner contexts. |
| **P1-02 / SEC-005** | Atomic competency session reservation & stale claim guard | `store.ts` (`reserveCompetencySessionSlot`, `releaseCompetencySessionSlot`), `server.ts`, `v3_security.test.ts` (PASS) | **FIXED — VERIFICATION PENDING** | Verify Firestore transaction contention under Firebase Emulator/staging. |
| **P1-03 / SEC-003** | AI context isolation & shared question bank integrity | `server.ts` (`wrapUntrustedInput`, `hasAnyCallerContext` guard on `saveToQuestionBank`), `security.ts` | **MITIGATED — RESIDUAL RISK** | Prompt injection is mitigated at input/output boundaries, never 100% eliminable at the LLM layer. |
| **P1-04 / SEC-003** | Complete durable AI abuse protection | `server.ts` (durable per-user rate limits across AI endpoints without charging idempotent retries) | **FIXED AND VERIFIED** | Monitor rate-limit thresholds in staging/production telemetry. |
| **P1-05 / SEC-009** | Email registry integrity (server-only writes, no enumeration) | `firestore.rules` (`allow create, update, delete: if false;`), `store.ts` (`upsertEmailRegistryAdmin`), `veruji_firebase_service.dart` | **FIXED — VERIFICATION PENDING** | Verify `email_registry` rules in Firebase Emulator. |
| **P2-01 / SEC-015** | Encrypted pending assessment storage (`pending_sync_storage.dart`) | `pending_sync_storage.dart` (AES-256-GCM + Keystore/Keychain), `test/security_v2_test.dart` (PASS) | **FIXED AND VERIFIED** | Web does not persist disk files; native hardware Keystore/Keychain verified on device during QA. |
| **P2-02 / SEC-017** | Consistent calendar-day Review H-1 rule (WIB UTC+7) | `security.ts` (`evaluateReviewH1Window`), `utc_daily_quest_engine.dart`, `v3_security.test.ts` (PASS) | **FIXED AND VERIFIED** | None. |
| **P2-03** | Consistent Firebase App Check enforcement (staging + prod) | `security.ts` (`verifyAppCheckIfEnforced`), `veruji_firebase_service.dart`, `ai_assessment_repository.dart`, `v3_security.test.ts` (PASS) | **FIXED — VERIFICATION PENDING** | Enroll Play Integrity / App Attest / reCAPTCHA Enterprise in Firebase Console before enabling `ENFORCE_APP_CHECK=true`. |

## Regression Audit (`SEC-001` – `SEC-020`)

| ID | Control | V3 Regression Status | Notes |
|---|---|---|---|
| **SEC-001** | Opaque HMAC OTP challenges & rate limits | **FIXED AND VERIFIED** | `security.test.ts` PASS |
| **SEC-002** | Verified identity & OTP proof consumption | **FIXED — VERIFICATION PENDING** | Emulator rules test pending |
| **SEC-003** | AI gateway, magic-byte uploads, grading validator | **MITIGATED — RESIDUAL RISK** | `security.test.ts` & `http_integration.test.ts` PASS |
| **SEC-004** | Per-track progression & 0%/100% switch | **FIXED — VERIFICATION PENDING** | `v3_security.test.ts` PASS; Emulator rules test pending |
| **SEC-005** | Competency timer, 720-combo scoring, atomic slot lock | **FIXED — VERIFICATION PENDING** | `scoring.test.ts` & `v3_security.test.ts` PASS; Firestore tx test pending |
| **SEC-006** | Biometric enrollment session & 27-bucket lock | **MITIGATED — RESIDUAL RISK** | `v3_security.test.ts` PASS; Firestore tx test pending |
| **SEC-007** | Proctoring heartbeat, gap retention, eligibility gate | **MITIGATED — RESIDUAL RISK** | `v3_security.test.ts` PASS |
| **SEC-008** | Mandatory 5-stage interview state machine | **FIXED AND VERIFIED** | `http_integration.test.ts` & `v3_security.test.ts` PASS |
| **SEC-009** | Email registry closure & server-only writes | **FIXED — VERIFICATION PENDING** | Emulator rules test pending |
| **SEC-010** | Read-only official attempts, interviews, progress | **FIXED — VERIFICATION PENDING** | Zero compiler warnings after V3 cleanup; Emulator test pending |
| **SEC-011** | Independent cryptographic secrets | **FIXED AND VERIFIED** | No hardcoded prod secrets |
| **SEC-012** | Token revocation & App Check hook | **FIXED — VERIFICATION PENDING** | Console App Check setup pending |
| **SEC-013** | Question report ownership & rate limit | **FIXED AND VERIFIED** | `security.test.ts` & `http_integration.test.ts` PASS |
| **SEC-014** | Paginated account deletion & fail-closed Flutter | **FIXED AND VERIFIED** | Staging E2E deletion recommended |
| **SEC-015** | AES-256-GCM local face & pending sync storage | **FIXED AND VERIFIED** | `test/security_v2_test.dart` PASS |
| **SEC-016** | Atomic Daily Quest claim & evaluation | **FIXED AND VERIFIED** | `scoring.test.ts` & `http_integration.test.ts` PASS |
| **SEC-017** | Exact calendar-day Review H-1 eligibility | **FIXED AND VERIFIED** | `v3_security.test.ts` PASS |
| **SEC-018** | Explicit CORS allowlist & API security headers | **FIXED AND VERIFIED** | `http_integration.test.ts` PASS |
| **SEC-019** | Firebase Hosting security headers & CSP-Report-Only | **FIXED — VERIFICATION PENDING** | Monitor CSP reports before enforcing |
| **SEC-020** | Android release signing & backup/cleartext flags | **FIXED — VERIFICATION PENDING** | Production keystore & macOS/Xcode build pending |
