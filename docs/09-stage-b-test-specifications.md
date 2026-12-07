# PausePort — Stage B Test Specifications (For M1–M5 Implementation)

**Status:** Design Specification Only (No executable tests written or run in Stage B).  
**Target Frameworks:** Vitest + Supertest (Node.js/PostgreSQL integration), Pytest (Python ML service), Playwright (E2E).

---

## 1. Concurrency, Shared Capacity Pool & Reservation Correctness Tests (`M4`)

| Test ID | Scenario | Expected Outcome |
| :--- | :--- | :--- |
| `SPEC-RES-01` | **Concurrent Same-Bucket Race:** 20 parallel `POST /reservations` calls with distinct users and distinct `Idempotency-Key`s for a shared pool with `default_capacity = 1`. | Exactly `1` returns `201 Created`; `19` return `409 Conflict (INSUFFICIENT_CAPACITY)`; `capacity_buckets.reserved_count === 1`. |
| `SPEC-RES-02` | **Overlapping 15/30/60-Min Offers on Shared Pool:** Pool capacity = `2`. Book 60-min (`14:00–15:00`) + 30-min (`14:15–14:45`), then attempt 15-min (`14:30–14:45`) and 15-min (`14:45–15:00`). | `14:30–14:45` rejected (`409`); `14:45–15:00` succeeds (`201`) because bucket `14:45` only had `1` unit consumed. |
| `SPEC-RES-03` | **Idempotent Retry vs. Payload Mismatch:** Repeat `POST /reservations` with same `Idempotency-Key` and identical body; repeat again with same key and different `start_at`. | Identical retry returns original `201` reservation without extra bucket increment; mismatched payload returns `409 (IDEMPOTENCY_KEY_CONFLICT)`. |
| `SPEC-RES-04` | **Per-User Overlapping Reservation Guard:** Same user sends parallel or sequential bookings for overlapping windows across two different venues. | First succeeds (`201`); second rejected (`409 OVERLAPPING_USER_RESERVATION`). |
| `SPEC-RES-05` | **Cancellation Capacity Release:** Cancel a `CONFIRMED` 60-min reservation prior to `grace_expires_at`. | Status transitions to `CANCELLED_BY_USER`, `access_outcome = 'CANCELLED'`, active QR marked `REVOKED`, remaining `capacity_buckets` decremented by `1`. |
| `SPEC-RES-06` | **Operating Hours & Public Venue Guard:** Attempt to book a `PUBLIC` facility or outside `facility_operating_hours` / during `venue_hour_overrides = CLOSED`. | Rejected (`409`/`403`) with explicit `PUBLIC_DISCOVERY_ONLY` or `OUTSIDE_OPERATING_HOURS` code. |

---

## 2. QR Credential Security & Access Outcome Tests (`M4`)

| Test ID | Scenario | Expected Outcome |
| :--- | :--- | :--- |
| `SPEC-QR-01` | **Single-Use & Concurrent Replay Defense:** Issue QR, then fire 5 parallel `POST /partner/venues/:venueId/check-in` requests with the same `qr_token`. | Exactly `1` succeeds (`200`, `status = CHECKED_IN`, `access_outcome = UNKNOWN`); `4` return `409 (TOKEN_ALREADY_USED)` and log `QR_SCAN_REJECTED`. |
| `SPEC-QR-02` | **QR Rotation Invalidation:** Consumer calls `POST /reservations/:id/rotate-qr`; staff scans the old QR token, then scans the new QR token. | Old token rejected (`409 TOKEN_REVOKED`); new token succeeds (`200`); `reservation_qr_tokens` has `0` active tokens post-check-in. |
| `SPEC-QR-03` | **Cross-Venue & Expired Scan:** Staff assigned to Venue B scans QR bound to Venue A; staff scans token after `expires_at`. | Rejected (`409 TOKEN_INVALID_VENUE` / `TOKEN_EXPIRED`) and recorded in `audit_logs`. |
| `SPEC-QR-04` | **No Plaintext Secret Leakage:** Inspect DB rows and structured application logs after booking, rotation, and check-in. | `reservation_qr_tokens.token_hash` is 64-char hex HMAC; raw `pp_qr_v1.*` token never appears in DB or log output. |
| `SPEC-KPI-01` | **Check-In vs. Access Outcome Separation & `UNKNOWN` Preservation:** Create 4 passes: 1 checked-in + confirmed `SUCCESSFUL_ACCESS`, 1 checked-in + `FAILED_ACCESS`, 1 checked-in with no feedback (`UNKNOWN`), 1 `NO_SHOW`. | QR Check-In Rate = `3/4 (75%)`; Confirmed Successful Access Rate = `1/2 (50%)`; `UNKNOWN` rate = `1/3 (33.3%)` of check-ins; Arrival Fulfillment Rate = `1/3 (33.3%)`. |

---

## 3. RBAC, Resource Authorization & Orthogonal State Tests (`M1`–`M3`)

| Test ID | Scenario | Expected Outcome |
| :--- | :--- | :--- |
| `SPEC-AUTH-01` | **Firebase Identity + PG AuthZ Isolation:** Consumer token calls `/admin/*` or `/partner/*`; Staff assigned to Venue A calls Venue B check-in/queue/observations. | All unauthorized cross-role / cross-venue requests return `403 Forbidden`. |
| `SPEC-AUTH-02` | **Role Revocation Immediacy:** Partner revokes Staff assignment in PG; staff retries check-in with still-valid Firebase ID token. | Immediately rejected (`403`) on next request without waiting for Firebase token expiry. |
| `SPEC-STATE-01` | **Restroom Authorization Gate:** Facility is `VERIFIED` and has `RESTROOM` in `facility_amenities`, but `restroom_authorized = false` or `restroom_verified = false`. | Discovery API omits `RESTROOM` from available amenities and marks `restroom_disclosure.listed = false`. |
| `SPEC-STATE-02` | **Configurable Freshness Policy Evaluation:** Update `freshness_policies.live_fresh_ttl_minutes` in DB from `120` to `30` for a category and query a 45-min-old observation. | `information_freshness` shifts from `FRESH` to `AGING` dynamically with zero code deployment, while `verification_status` remains `VERIFIED`. |

---

## 4. AI/ML Integration & Anti-Leakage Tests (`M5`)

| Test ID | Scenario | Expected Outcome |
| :--- | :--- | :--- |
| `SPEC-AI-01` | **Gemini Adversarial & Malformed Output:** Submit SQL-injection-like NL query (`"DROP TABLE venues; quiet wifi"`) and mock malformed Gemini JSON in unit test. | Zod rejects malformed JSON cleanly; SQL injection strings never reach query syntax; valid extracted filters run parameterized PostGIS SQL. |
| `SPEC-AI-02` | **ML Cold-Start & Outage Fallback:** Stop FastAPI or configure `UNAVAILABLE_INSUFFICIENT_DATA` response and call `/discover/facilities`. | Discovery returns `200 OK` with `ml_prediction_status = UNAVAILABLE_*` and `probability = null`; never invents numbers. |
| `SPEC-DATA-01` | **Temporal Leakage Guard:** Verify ML training extractor query against observations/outcomes recorded *after* `target_arrival_at`. | Feature builder strictly filters `observed_at <= prediction_cutoff_at AND recorded_at <= prediction_cutoff_at` and excludes `is_synthetic_fixture = TRUE` and `access_outcome = 'UNKNOWN'`. |
