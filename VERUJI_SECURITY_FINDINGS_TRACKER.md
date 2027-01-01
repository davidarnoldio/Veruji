# VERUJI — Security Findings Tracker (V3.1 Targeted Closure)

Allowed Statuses: `FIXED AND VERIFIED` | `FIXED — VERIFICATION PENDING` | `MITIGATED — RESIDUAL RISK` | `NOT REPRODUCIBLE — EVIDENCE PROVIDED` | `OPEN` | `BLOCKED`

## V3.1 Priority Findings

| Finding | Title | Proof References | Status | Remaining Actions |
|---|---|---|---|---|
| **P0-01 / SEC-006** | Biometric V2 legacy compatibility, mandatory session, & atomic 27-bucket lock | `store.ts` (V2 `face_registry` + `face_bucket_locks` merge & delete cleanup), `v3_security.test.ts` (PASS), `firestore_emulator.test.ts` | **MITIGATED — RESIDUAL RISK** | Confirm CI GitHub Actions `security-emulator-gate.yml` passes on JDK 25; geometric ratios remain a risk signal, not hardware liveness proof. |
| **P0-02 / SEC-004** | Server-authoritative track switching, non-destructive legacy migration, & no client profile delete | `firestore.rules` (`allow delete: if false`), `store.ts`, `server.ts`, `app_state.dart` (rollback on reject), `v3_security.test.ts` (PASS), `firestore_emulator.test.ts` | **FIXED — VERIFICATION PENDING** | Confirm CI GitHub Actions `security-emulator-gate.yml` passes on JDK 25. |
| **P0-03 / SEC-007** | Proctoring integrity (`MONITORED`-only eligibility, pre-first-heartbeat gap, 90s unified grace) | `store.ts`, `server.ts`, `v3_security.test.ts` (PASS) | **MITIGATED — RESIDUAL RISK** | Client heartbeats cannot cryptographically prove genuine camera footage. |
| **P0-04 / SEC-008** | Server-authoritative 5-stage interview questions, Stage 5 persistence, & committed claim check | `security.ts` (`normalizeCanonicalTrack`), `store.ts`, `server.ts`, `v3_security.test.ts` (PASS) | **FIXED AND VERIFIED** | Run staging E2E with live Gemini audio/transcript flow. |
| **P1-01 / SEC-002** | Idempotent OTP completion & Firestore authorization consistency | `server.ts`, `firestore.rules`, `firestore_emulator.test.ts` | **FIXED — VERIFICATION PENDING** | Confirm CI GitHub Actions `security-emulator-gate.yml` passes on JDK 25. |
| **P1-02 / SEC-005** | Atomic competency session lock & stale claim guard | `store.ts`, `server.ts`, `v3_security.test.ts` (PASS), `firestore_emulator.test.ts` | **FIXED — VERIFICATION PENDING** | Confirm CI GitHub Actions `security-emulator-gate.yml` passes on JDK 25. |
| **P1-03 / SEC-003** | AI context isolation (`wrapUntrustedInput` + `AI_PROMPT_INJECTION_SYSTEM_GUARD` on all paths) | `server.ts` (incl. `/api/interview/followup`), `security.ts` | **MITIGATED — RESIDUAL RISK** | LLM prompt injection is mitigated at boundaries, never 100% eliminable. |
| **P1-04 / SEC-003** | Complete durable AI abuse protection | `server.ts` (incl. `/api/interview/followup` 20/hr + `/api/interview/evaluate` 12/hr) | **FIXED AND VERIFIED** | Monitor rate-limit metrics in staging/production. |
| **P1-05 / SEC-009** | Server-only `email_registry`, canonical unpadded Base64URL key, & client write removal | `security.ts` (`canonicalEmailRegistryKeys`), `store.ts`, `veruji_firebase_service.dart`, `app_state.dart`, `firestore.rules` | **FIXED — VERIFICATION PENDING** | Confirm CI GitHub Actions `security-emulator-gate.yml` passes on JDK 25. |
| **P2-01 / SEC-015** | Encrypted `pending_sync_storage.dart` wired to authenticated `currentUserId` | `pending_sync_storage.dart`, `assessment_screen.dart` (passes `uid: widget.appState.currentUserId`), `test/security_v2_test.dart` (PASS) | **FIXED AND VERIFIED** | Native Keystore/Keychain verified on device during QA. |
| **P2-02 / SEC-017** | Consistent calendar-day WIB H-1 rule & trusted `interviewDateIso` cache | `security.ts`, `server.ts`, `utc_daily_quest_engine.dart`, `v3_security.test.ts` (PASS) | **FIXED AND VERIFIED** | None. |
| **P2-03** | Consistent Firebase App Check enforcement (staging + prod) | `security.ts`, `veruji_firebase_service.dart`, `ai_assessment_repository.dart`, `v3_security.test.ts` (PASS) | **FIXED — VERIFICATION PENDING** | Enroll Play Integrity / App Attest / reCAPTCHA Enterprise in Firebase Console before setting `ENFORCE_APP_CHECK=true`. |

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
