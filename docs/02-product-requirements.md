# PausePort — Product Requirements Document (PRD) — M0 Stage A

**Version:** 0.1.0 (M0 Stage A)  
**Product:** PausePort ("Find a better place to pause.")  
**Scope:** Compact initial urban cluster (college- or office-adjacent), web-first responsive SPA + Node.js/PostgreSQL modular monolith + Gemini NL intent extraction + separate Python ML service.

---

## 1. Problem Statement

Urban students, commuters, professionals, and travellers frequently need clean, predictable physical facilities for short pauses (15–60 minutes) to sit, charge devices, drink water, use Wi-Fi, or access an authorized restroom. Existing maps and directories fail this use case in four ways:

1. **Stale or unverified facility data:** Listed hours, seating, power outlets, or restroom access are frequently outdated or wrong.
2. **Ambiguous access rules:** Consumers cannot tell whether an amenity is public, customer-only, time-limited, or currently closed.
3. **No arrival-time certainty:** Even open venues may be at full occupancy when a user arrives.
4. **Friction for short-stay access:** Independent venues lack lightweight, accountable mechanisms to monetize or regulate short-duration micro-stops without full table service or complex booking overhead.

PausePort solves this by combining **verified facility discovery (PausePort Discover)** with **capacity-enforced, QR-verified micro-reservations (PausePort Pass)** and **honest, data-backed availability signals**.

---

## 2. Target Users and Actors

### 2.1 Primary Consumer Segments
- **Students:** Need quiet or semi-quiet seating, outlets, water, and Wi-Fi between classes or study blocks.
- **Commuters:** Need predictable 15–30 minute stops near transit corridors for charging, water, or verified restroom access.
- **Mobile Professionals:** Need reliable, verified spots for short focused work or calls between meetings.
- **Travellers:** Need trustworthy short-stay amenities in unfamiliar clusters without guessing venue rules.

### 2.2 Primary Supply-Side Participants
- **Cafes & Independent Businesses:** Can convert off-peak or underutilized seats/amenities into structured short-stay passes (`FREE` or `PAY_AT_VENUE`) with strict capacity limits.
- **Study Spaces & Authorized Facility Operators:** Can publish clear access rules, hours, and verified amenities.

### 2.3 System Actors & Permission Boundaries

| Actor ID | Role | Resource-Level Permission Boundaries |
| :--- | :--- | :--- |
| `CONSUMER` | Authenticated or anonymous browser (anonymous limited to public discovery; auth required for Pass booking, reporting, and saved preferences) | Read public/active facilities; read own reservations, QR passes, and reports; create/cancel own reservations; submit issue/failed-access reports. Cannot view other users' PII or partner internal metrics. |
| `PARTNER_OWNER` | Organization owner | Manage owned `partner_organization`, venues, facilities, amenities, hours, offers, capacity, and staff assignments; view reservations and access outcomes for owned venues only; log observations and verify QR check-ins at owned venues. |
| `VENUE_STAFF` | Authorized venue staff | Scoped strictly to explicitly assigned `venue_id`s. Can log availability/occupancy observations, view upcoming/active reservations for assigned venues, validate QR tokens, and record access outcomes (`CHECKED_IN` / `FAILED_ACCESS` / `NO_SHOW`). Cannot modify organization billing/ownership or delete venues. |
| `ADMIN` | Platform administrator | Full moderation and verification controls: approve/suspend partners and venues, verify/revoke sensitive amenities (especially restrooms), triage issue/failed-access reports, inspect audit logs and data quality metrics. Must not alter historical audit entries. |

---

## 3. Core User Journeys

1. **Journey 1 — Structured & Natural-Language Discovery (Consumer):**
   - User grants consent-based location (or picks a location on the map/cluster).
   - User enters a natural-language query (e.g., *"Find a quiet place with seating, charging, and Wi-Fi within 1 km for 30 minutes"*) or applies UI filters.
   - Backend parses NL query via Gemini (validated by Zod) or accepts structured filters, executes PostGIS + eligibility queries, ranks results deterministically, and displays verified status, freshness timestamp, distance, access rules, and explicit ML availability state (`unavailable`/`unknown` until validated data exists).
2. **Journey 2 — Pass Reservation & QR Check-In (Consumer + Venue Staff):**
   - Consumer selects a partner-authorized reservable facility and chooses a 15-, 30-, or 60-minute pass, reviewing price (`FREE` or `PAY_AT_VENUE`), inclusions, and rules.
   - Backend runs an atomic PostgreSQL transaction locking capacity, issues a reservation and short-lived single-use QR token (hashed at rest).
   - On arrival, consumer presents the QR code (and settles pay-at-venue directly with the venue if applicable).
   - Authorized venue staff scans/submits the QR code; backend validates scope, expiry, binding, and single-use transition atomically, logging a `CHECKED_IN` outcome.
3. **Journey 3 — Failed Access & Resolution (Consumer + Staff + Admin):**
   - If the consumer cannot access the facility on arrival (e.g., venue unexpectedly closed, capacity mismatch, staff refusal), consumer or staff records a failed-access event with reason code.
   - System displays nearby alternative eligible facilities and clear resolution instructions without promising unauthorized refunds or guaranteed replacements.
   - Admin and partner visibility flags the venue for moderation/freshness downgrade.
4. **Journey 4 — Partner Onboarding, Verification & Observation Logging (Partner + Admin):**
   - Partner owner registers organization and venue details, amenities, hours, capacity, and offers.
   - Admin reviews documentation/evidence and marks the venue `VERIFIED` (with explicit separate authorization required for `RESTROOM` visibility).
   - Staff/owners log timestamped occupancy/availability observations that update freshness indicators and build the operational ML dataset.
5. **Journey 5 — Inaccurate Data Reporting & Moderation (Consumer + Admin):**
   - Consumer flags incorrect hours, missing outlets, or closed restrooms on any discovery or partner facility.
   - System logs the report, potentially marks freshness as `DISPUTED`/`STALE` under policy thresholds, and routes it to the Admin moderation queue.

---

## 4. Partner Value Proposition

- **Controlled Foot Traffic:** Strict capacity caps and 15/30/60-minute durations prevent overstaying or crowding peak hours.
- **Zero Platform Payment Friction in MVP:** Partners retain 100% control of `FREE` or `PAY_AT_VENUE` settlement without waiting on platform payouts or escrow.
- **Operational Visibility:** Reservation queue, check-in verification, and structured access-outcome tracking reduce front-desk ambiguity.
- **Trust Differentiation:** Verified badges and freshness timestamps reward accurate, reliable operators with higher ranking and repeat consumer visits.

---

## 5. Product Scope & Non-Goals

### 5.1 In-Scope for MVP (M1–M8)
- Responsive web application (Consumer, Partner, Admin views unified in React SPA).
- One compact initial urban cluster (exact boundary pending `DEC-01`).
- PausePort Discover: public + partner facilities, PostGIS spatial search, amenity/hour/price/duration/accessibility filtering, MapLibre map, freshness/provenance display, issue reporting.
- PausePort Pass: 15/30/60-minute reservations on verified partner-authorized facilities, `FREE` or `PAY_AT_VENUE`, atomic capacity enforcement, cancellation, hashed expiring single-use QR codes, staff check-in, failed-access reporting.
- Initial amenities: `SEATING`, `CHARGING`, `DRINKING_WATER`, `WIFI`, and explicitly verified `RESTROOM` (plus clearly defined optional accessibility/environment tags such as `QUIET`, `STEP_FREE_ACCESS`).
- Gemini NL search intent extraction (Zod-validated, deterministic DB retrieval).
- Independent Python FastAPI ML pipeline + MLflow + SHAP + calibrated arrival-time availability inference (showing explicit `unavailable`/`unknown` state until validated real data exists).
- Deterministic weighted recommendation ranking + evaluation metrics.

### 5.2 Explicitly Out-of-Scope (Non-Goals)
- Platform-collected payments, Stripe/card processing, wallets, escrow, refunds, or merchant payouts.
- City-wide or multi-city coverage at launch.
- Automatically making public/unverified venues reservable.
- Continuous background GPS tracking.
- Native mobile apps in MVP (Android/Kotlin M9 is deferred until web/API stability).
- Social reviews/ratings feeds, user-to-user chat, or LLM chatbots/agents.
- Premature ML/infra: demand forecasting, learned-to-rank before data sufficiency, vector DBs, Redis/Kafka/Celery, LangChain/multi-agent frameworks.

---

## 6. Functional Requirements

### 6.1 PausePort Discover (`FR-DISC`)

| ID | Priority | Requirement | Acceptance Criteria |
| :--- | :--- | :--- | :--- |
| `FR-DISC-01` | P0 | **Geospatial Facility Search** | Given coordinates `(lat, lng)` and radius (default 1 km, max configurable bound), backend returns active facilities sorted/filtered via PostGIS `ST_DWithin` with accurate distance in meters. |
| `FR-DISC-02` | P0 | **Amenity & Attribute Filtering** | Users can filter by required/optional amenities (`SEATING`, `CHARGING`, `DRINKING_WATER`, `WIFI`, `RESTROOM`), environment (`QUIET`), accessibility (`STEP_FREE_ACCESS`), price model (`FREE`, `PAY_AT_VENUE`), and pass duration (`15`, `30`, `60`). |
| `FR-DISC-03` | P0 | **Public vs. Partner Separation** | Public/discovery-only facilities display `reservable = false` and never expose booking actions or create reservations. |
| `FR-DISC-04` | P0 | **Strict Restroom Authorization Gate** | `RESTROOM` amenity is only returned/displayed as available if `restroom_verified = true` and `restroom_authorized = true` by an Admin; otherwise hidden or marked explicitly unverified/unauthorized per policy. |
| `FR-DISC-05` | P0 | **Orthogonal State, Freshness & Provenance Display** | Every facility response and card independently exposes: `verification_status`, `information_freshness` (evaluated against configurable `freshness_policies`, not hardcoded thresholds), `operating_status`, `walk_in_availability`, `reservation_eligibility`, and `ml_prediction_status`, alongside `last_static_verified_at`, `last_observation_at`, and provenance source. |
| `FR-DISC-06` | P0 | **Operating Hours & Access Rules** | Facilities display structured weekly hours (timezone-aware), exception overrides, computed `operating_status` (`OPEN`/`CLOSED`/`TEMPORARILY_CLOSED`/`UNKNOWN`), entry requirements, and restrictions. |
| `FR-DISC-07` | P1 | **Interactive MapLibre View** | Consumer discovery renders facilities as interactive markers on MapLibre GL JS synchronized with the filtered result list, supporting viewport/center search and configurable tile URLs. |
| `FR-DISC-08` | P1 | **Facility Inaccuracy Reporting** | Authenticated consumers can submit structured inaccuracy reports (wrong hours, missing amenity, closed, restroom issue) linked to `facility_id` and timestamp. |

### 6.2 PausePort Pass & QR Access (`FR-PASS`)

| ID | Priority | Requirement | Acceptance Criteria |
| :--- | :--- | :--- | :--- |
| `FR-PASS-01` | P0 | **Partner-Authorized Pass Offers** | Only facilities with `verification_status = VERIFIED` and `reservation_eligibility = ELIGIBLE` accept bookings for supported durations (`15`, `30`, `60` minutes) showing `FREE` or `PAY_AT_VENUE` price and rules before confirmation. |
| `FR-PASS-02` | P0 | **Shared Capacity Pools & Atomic Reservation** | Overlapping 15-, 30-, and 60-minute offers draw from a shared `capacity_pool` partitioned into atomic 15-minute inventory buckets; concurrent booking requests for the final remaining bucket capacity succeed for at most one request and return `409 Conflict` for others via PostgreSQL transactions and sorted row locks. |
| `FR-PASS-03` | P0 | **Idempotent Booking Creation** | Repeated requests with the same `Idempotency-Key` and user return the original reservation without decrementing capacity twice, and reject mismatched payloads with `409`/`422`. |
| `FR-PASS-04` | P0 | **Hashed, Rotatable, Expiring, Single-Use QR Token** | Booking generates a high-entropy random token stored only as a keyed cryptographic hash bound to `reservation_id`, `venue_id`, and expiration window. Rotation atomically revokes the prior active token and issues a new one; at most one `ACTIVE` token exists per reservation. |
| `FR-PASS-05` | P0 | **Authorized Staff QR Verification** | Only authenticated `VENUE_STAFF` (assigned to that venue) or `PARTNER_OWNER` (owning that venue) can verify QR tokens; verification atomically marks the token `CONSUMED`, sets `checked_in_at` / `CHECKED_IN`, and rejects/audits replayed, revoked, expired, cancelled, or wrong-venue tokens. |
| `FR-PASS-06` | P0 | **Consumer Cancellation** | Consumers can cancel active reservations prior to check-in/cutoff according to policy (`DEC-05`), releasing remaining capacity buckets atomically and revoking the active QR token. |
| `FR-PASS-07` | P0 | **Failed-Access Reporting & Alternatives** | Consumers or staff can record `access_outcome = FAILED_ACCESS` (distinct from QR check-in) with a structured reason; UI shows deterministic nearby eligible alternatives and resolution instructions without promising unauthorized refunds/guarantees. |
| `FR-PASS-08` | P1 | **Per-User Overlap & Abuse Guard** | Prevent a single consumer from holding overlapping active reservations across conflicting time windows (`DEC-04`/`DEC-05`). |

### 6.3 Partner Portal (`FR-PART`)

| ID | Priority | Requirement | Acceptance Criteria |
| :--- | :--- | :--- | :--- |
| `FR-PART-01` | P0 | **Partner & Venue Onboarding** | Partner owners can create an organization, submit venues (coordinates, address, hours, access rules), and manage facilities/amenities. New venues start `PENDING_VERIFICATION`. |
| `FR-PART-02` | P0 | **Shared Capacity Pool & Offer Management** | Partner owners configure shared `capacity_pools` (max reservable units per facility/zone) and pass offers (`15`/`30`/`60` min, `FREE`/`PAY_AT_VENUE`) referencing those pools, and can pause/resume offers immediately. |
| `FR-PART-03` | P0 | **Staff Assignment** | Partner owners can assign/revoke `VENUE_STAFF` accounts scoped strictly to specific `venue_id`s. |
| `FR-PART-04` | P0 | **Walk-In Availability & Occupancy Observation Logging** | Authorized staff/owners can submit timestamped `walk_in_availability` / occupancy observations (`AVAILABLE`, `LIMITED`, `FULL`, `CLOSED`, optional occupied/total counts) with `observed_at` and `recorded_at`, updating freshness and appending immutable ML training records. |
| `FR-PART-05` | P0 | **Reservation Queue & Access Outcome Recording** | Staff/owners can view venue reservations, perform QR check-in (`CHECKED_IN`), and separately record `access_outcome` (`SUCCESSFUL_ACCESS`, `FAILED_ACCESS`, `NO_SHOW`, preserving `UNKNOWN` when unconfirmed). |
| `FR-PART-06` | P2 | **Partner Operational Analytics** | Display factual aggregates (QR check-in rate, confirmed access rate, failed-access rate, `UNKNOWN` rate, cancellations) derived strictly from recorded venue transactions—never fabricated metrics. |

### 6.4 Admin Portal (`FR-ADMN`)

| ID | Priority | Requirement | Acceptance Criteria |
| :--- | :--- | :--- | :--- |
| `FR-ADMN-01` | P0 | **Venue & Restroom Verification Workflow** | Admins can verify, reject, or suspend venues, assign `freshness_policies`, and independently toggle `restroom_authorized` / `restroom_verified` with mandatory verification notes. |
| `FR-ADMN-02` | P0 | **Issue & Failed-Access Moderation Queue** | Admins can inspect consumer reports and failed-access events, update verification/dispute flags, and resolve/close tickets with audit notes. |
| `FR-ADMN-03` | P0 | **Immutable Audit Log Viewer** | Admins can filter audit events by actor, entity, action, and date range for bookings, QR verifications, role changes, and verifications. |
| `FR-ADMN-04` | P1 | **Data Quality Monitoring** | Admins can view counts of stale facilities, unverified listings, missing observation timestamps, `UNKNOWN` access outcomes, and unresolved reports. |

### 6.5 AI, ML & Recommendation (`FR-AI`)

| ID | Priority | Requirement | Acceptance Criteria |
| :--- | :--- | :--- | :--- |
| `FR-AI-01` | P0 | **Gemini Natural-Language Search Intent Extraction** | Node.js sends user NL query to Gemini with strict JSON schema; response is validated with Zod, bounded to safe parameter ranges, and executed via parameterized PostGIS SQL. |
| `FR-AI-02` | P0 | **Graceful AI Fallback** | If Gemini fails, times out, or produces invalid JSON, backend returns an explicit degraded-search message or deterministic keyword/filter fallback without fabricating results or throwing unhandled 500s. |
| `FR-AI-03` | P1 | **Arrival-Time Availability Prediction & Honest Fallback** | Node.js queries Python FastAPI for eligible non-reserved facilities' arrival usability probability. When insufficient validated real data or no approved model artifact exists, API/UI explicitly returns `ml_prediction_status` (`UNAVAILABLE_INSUFFICIENT_DATA`, `UNAVAILABLE_NO_APPROVED_MODEL`, or `UNAVAILABLE_SERVICE_DOWN`)—never fake scores. |
| `FR-AI-04` | P1 | **Deterministic Weighted Ranking** | Eligible facilities are ranked using an explicit weighted function (amenity match, distance, price, quality, reliability/freshness, user preferences, and valid arrival confidence when available), returning explainable factor breakdown without calling it ML. |

### 6.6 Operational Data Capture (`FR-DATA`)

| ID | Priority | Requirement | Acceptance Criteria |
| :--- | :--- | :--- | :--- |
| `FR-DATA-01` | P0 | **Anti-Leakage Operational Event Capture from M2/M4** | Facility observations, verification changes, reservations, QR scans, and access outcomes persist append-only immutable UTC `occurred_at` / `observed_at` and `recorded_at` timestamps with provenance metadata so chronological ML splits enforce strict point-in-time joins (`occurred_at <= prediction_cutoff_at`). |
| `FR-DATA-02` | P1 | **Synthetic/Demo Data Isolation** | Any development fixtures or synthetic data used for testing are tagged (`is_synthetic_fixture = true`) and excluded from operational metrics and real-world ML claims. |

---

## 7. Non-Functional Requirements

| ID | Category | Requirement | Acceptance Criteria |
| :--- | :--- | :--- | :--- |
| `NFR-PERF-01` | Performance | **Discovery Query Latency (Provisional Target)** | Standard PostGIS discovery API targets `< 300 ms` p95 (excluding external Gemini/ML latency) under pilot load using GiST spatial and composite indexes — **provisional until verified via reproducible benchmark suite**. |
| `NFR-PERF-02` | Performance | **NL Search Latency (Provisional Target)** | End-to-end NL search (Gemini + DB) targets `< 2.5 s` p95 with an enforced external API timeout (`4 s`) — **provisional until verified via benchmark suite**. |
| `NFR-REL-01` | Reliability | **Zero Double-Booking** | Under 20+ concurrent reservation requests for 1 remaining bucket unit on a shared capacity pool, automated integration tests confirm exactly 1 success and 19+ `409 Conflict` rejections. |
| `NFR-SEC-01` | Security | **AuthN / AuthZ Separation** | Every protected endpoint verifies Firebase ID token via Admin SDK AND enforces PostgreSQL-authoritative role + resource/venue-ownership checks in Node.js; unauthorized cross-tenant access returns `403`. |
| `NFR-SEC-02` | Security | **QR Token Confidentiality & Replay Defense** | Raw QR tokens are never logged or stored in plaintext in DB; verification rejects reused/revoked/expired tokens atomically (provisional latency target `< 100 ms` p95 pending benchmark). |
| `NFR-SEC-03` | Security | **API Hygiene** | All inputs/outputs validated with Zod (Node) / Pydantic (Python); parameterized SQL everywhere; rate limiting and request body size limits (`<= 100 KB` JSON) active. |
| `NFR-PRIV-01` | Privacy | **Location Minimization** | No background location tracking; coordinates used solely for active search requests unless user explicitly saves a named area; consumer PII masked from unrelated partners. |
| `NFR-ACC-01` | Accessibility | **Responsive & Accessible Web UI** | Works cleanly on mobile (`360px`+) and desktop viewports; keyboard navigable controls, clear contrast, and non-color-only state/freshness badges. |
| `NFR-OBS-01` | Observability | **Structured Logging & Health Checks** | JSON structured logs with request correlation IDs (redacting tokens/secrets); `/health` and `/ready` endpoints verify DB connectivity without leaking secrets. |

---

## 8. Key Failure Scenarios & Required System Behavior

1. **Concurrent Booking Race:** Two consumers book overlapping 15/30/60-min passes on the same shared capacity pool simultaneously $\rightarrow$ PostgreSQL transaction locks sorted `capacity_buckets` rows; first commits, second receives `409 Conflict` with updated capacity and alternative slots.
2. **QR Replay, Rotation, or Cross-Venue Scan:** Consumer rotates QR (revoking old hash) or staff at Venue B scans Venue A's QR $\rightarrow$ Server detects `venue_id` mismatch, revoked hash, or already-consumed token hash $\rightarrow$ rejects with specific status (`TOKEN_INVALID_VENUE` / `TOKEN_REVOKED` / `TOKEN_ALREADY_USED`), logs security/audit event.
3. **Facility Closed or Unusable After QR Check-In:** Consumer checks in via QR (or arrives) and encounters unusable facility $\rightarrow$ `access_outcome = FAILED_ACCESS` recorded separately from `checked_in_at` $\rightarrow$ Consumer gets immediate list of nearby verified eligible alternatives; venue flagged for Admin review.
4. **Gemini Timeout / Prompt Injection / Schema Drift:** User enters adversarial text or Gemini returns malformed JSON $\rightarrow$ Zod rejects invalid structure; system safely ignores SQL-like text, falls back to clean error/filter prompt, and never executes untrusted input.
5. **Python ML Service Down or Cold Start (Insufficient Real Data):** FastAPI unreachable or lacks calibrated real-data model $\rightarrow$ Node.js catches timeout/status and returns explicit `ml_prediction_status` (`UNAVAILABLE_SERVICE_DOWN` / `UNAVAILABLE_INSUFFICIENT_DATA` / `UNAVAILABLE_NO_APPROVED_MODEL`). Discovery and reservations continue uninterrupted.
6. **Location Permission Denied:** User denies browser geolocation $\rightarrow$ UI prompts user to click map center or enter a search area within the pilot cluster without blocking discovery.

---

## 9. Measurable Product Success Criteria

> **Note:** Metrics below distinguish **Engineering Verification Criteria** (proven via tests) from **Pilot Operational KPIs** (measurable only with real pilot usage; never fabricated). `UNKNOWN` outcomes are preserved and reported separately rather than coerced into successes or failures.

| Metric | Type | Target / Denominator Definition |
| :--- | :--- | :--- |
| **QR Check-In Rate** | Operational KPI | `checked_in_count / total_confirmed_non_cancelled_passes_past_grace_window` |
| **Confirmed Successful Access Rate** | Primary Product KPI | `SUCCESSFUL_ACCESS / (SUCCESSFUL_ACCESS + FAILED_ACCESS)` (Pilot target: `>= 85%`; Failed Access `< 5%` of arrived/elapsed passes; `UNKNOWN` outcome rate reported alongside explicitly). |
| **Arrival Fulfillment Rate (incl. No-Shows)** | Operational KPI | `SUCCESSFUL_ACCESS / (SUCCESSFUL_ACCESS + FAILED_ACCESS + NO_SHOW)` (excludes `CANCELLED_*` and `UNKNOWN`). |
| **Concurrent Booking Correctness** | Engineering Gate | `0` overbookings across concurrent Vitest/PostgreSQL stress suite on shared capacity pools. |
| **Search-to-Action Conversion** | Product KPI | `% of discovery searches leading to facility detail view or pass booking`. |
| **Information Freshness Compliance** | Data Quality KPI | `% of active verified facilities within configured freshness policy SLA` and `< 10%` confirmed inaccuracy reports. |
| **NL Search Extraction Accuracy** | AI-01 Metric | Field-level F1, schema validity (`100%` Zod-enforced), and constraint satisfaction on labeled evaluation set. |
| **Availability Model Calibration & Discrimination** | AI-02 Metric | PR-AUC, ROC-AUC, Brier score, and calibration curve vs. baselines on chronological holdout (reported only when real non-unknown data threshold is met). |
| **Ranking Relevance** | AI-03 Metric | Precision@K, Recall@K, NDCG@K, and access-outcome correlation. |

---

## 10. Major Risks Summary

1. **Supply Cold-Start / Trust Risk:** Insufficient verified venues or stale partner updates causing consumer failed access. *(Mitigated by compact cluster focus, explicit freshness badges, and Admin verification gates.)*
2. **ML Data Sparsity & Leakage:** Insufficient real access outcomes to train calibrated ML models, or accidental training on synthetic fixtures. *(Mitigated by early operational logging in M2/M4, strict `UNAVAILABLE` UI states, and chronological splits.)*
3. **Security / Tenant Isolation Defects:** Staff of Venue A reading or checking in Venue B reservations, or raw QR leakage. *(Mitigated by server-side RBAC + venue-scope tests and hashed single-use tokens.)*
4. **Infrastructure Provisioning Uncertainty:** Unconfirmed GCP region, PostGIS availability on Cloud SQL, and separate Python Cloud Run hosting. *(Tracked explicitly in `docs/04-decision-register.md`.)*
