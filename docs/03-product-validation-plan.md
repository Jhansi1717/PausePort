# PausePort — Real-World Validation Plan (M0 Stage A)

**Purpose:** Define how PausePort validates product assumptions in the real world while maintaining strict honesty between **confirmed requirements**, **unproven hypotheses**, **engineering demonstrations**, **pilot readiness**, and **commercial scale**.

---

## 1. Epistemic Classification

### 1.1 Confirmed Requirements (Non-Negotiable Baseline)
- PausePort must separate **Discover** (public + partner discovery) from **Pass** (partner-authorized 15/30/60-min reservations).
- Restrooms may only be listed as available when explicitly authorized and verified.
- Initial payment model is strictly `FREE` or `PAY_AT_VENUE` (no platform-collected funds).
- Transactional inventory in PostgreSQL is authoritative; neither Gemini nor ML predictions may override capacity.
- Unavailable/insufficient ML prediction data must surface explicitly as `UNAVAILABLE` or `UNKNOWN`.

### 1.2 Product Hypotheses (Unproven — Must Be Tested)
- **H1 (Consumer Pain):** Students, commuters, and mobile professionals in a compact urban cluster actively struggle to find trustworthy short-duration stops with verified seating, charging, water, Wi-Fi, or restrooms.
- **H2 (Reservation Value):** Consumers value reserving a guaranteed 15/30/60-minute spot enough to complete a lightweight booking and QR check-in, especially at peak times.
- **H3 (Partner Incentives):** Cafes, study spaces, and independent venues are willing to offer `FREE` or `PAY_AT_VENUE` micro-stop passes if capacity limits and short durations prevent crowding and require zero payment-integration overhead.
- **H4 (Freshness & Observation Compliance):** Venue staff will reliably log quick occupancy/availability updates and verify QR codes if the staff workflow takes `< 15 seconds`.
- **H5 (NL Search Utility):** Natural-language search meaningfully reduces filter friction compared to manual checkboxes for multi-constraint stops.

---

## 2. Validation Phases & Environments

### 2.1 Engineering Demonstration Environment (Strictly Non-Operational)
If live partners or field pilots are not yet active during software milestones (M1–M7):
- **Purpose:** Verify end-to-end software correctness, concurrency safety, PostGIS queries, Gemini structured extraction, FastAPI ML pipeline execution, and UX flows.
- **Strict Rules:**
  - Uses clearly labeled **development fixtures** (e.g., synthetic coordinates/venues marked `is_demo_fixture = true` or isolated in a `dev/seed` script).
  - Synthetic data may validate Python ML pipeline execution (schema checks, chronological splits, SHAP, MLflow logging), **but never to claim real-world predictive accuracy or display live predictions as real**.
  - Must never be presented as real partner traction, real facility availability, or validated user demand.

### 2.2 Real-World Validation & Pilot Plan (Pre-M8 / M8)

#### Target Cluster Scope
- **1 compact college- or office-adjacent urban cluster** (e.g., ~1–2 km² walkable density).
- *Note:* Specific city/neighborhood is intentionally **unselected** pending `DEC-01` approval.

#### Provisional Validation Targets (Planning Goals, Not Confirmed Commitments)
1. **Consumer Discovery Interviews (Target: 20–30 interviews):**
   - *Who:* Students, commuters, remote/hybrid professionals in the target cluster.
   - *What to test:* Current workarounds for short stops, top amenity priorities, tolerance for `PAY_AT_VENUE` pricing vs. `FREE`, willingness to book 15/30/60-minute slots, and trust impact of verification timestamps.
   - *Falsification Signal:* If `< 40%` report recurring friction finding short-stop amenities or none would use a QR pass for guaranteed seating/charging, pivot offer positioning before scaling build effort.
2. **Partner Interviews (Target: 5–10 interviews):**
   - *Who:* Cafe owners, study space operators, independent retail/workspace managers.
   - *What to test:* Off-peak seat capacity, acceptable `PAY_AT_VENUE` terms (e.g., minimum purchase vs. flat small fee vs. free goodwill), restroom authorization willingness, and staff tolerance for QR scanning + observation logging.
   - *Falsification Signal:* If operators refuse QR check-in or refuse micro-stop capacity allocation without prepaid platform billing, revisit Pass workflow before commercial launch.
3. **Pilot Venue Onboarding & Physical Audit (Target: 10–15 venues across >= 5 operators):**
   - Perform in-person or documented verification of seating count, power outlet access, Wi-Fi presence, drinking water, step-free access, operating hours, and explicit signed/recorded restroom authorization where applicable.
   - Separate public discovery points (e.g., public benches/water fountains, non-reservable) from verified partner pass venues.
4. **Live Workflow & Edge-Case Testing:**
   - Execute supervised test bookings across 15/30/60-min durations.
   - Test staff QR check-in speed, expiry handling, and replay rejection.
   - Test **availability observation logging** during peak/off-peak transitions.
   - Simulate and execute **failed-access resolution** (e.g., venue temporarily full or closed) to measure consumer alternative-routing clarity and staff/admin turnaround.
5. **Feedback Collection:**
   - Post-access 1-click outcome verification ("Did you successfully access the facility?") + short qualitative feedback on friction points.

---

## 3. Readiness Gates

### 3.1 Pilot Readiness Requirements (Must All Pass Before Inviting Real Users)
- [ ] Launch cluster selected and bounded (`DEC-01`).
- [ ] All transactional invariants verified via automated tests (atomic capacity, no double-booking, hashed single-use QR, venue-scoped staff RBAC).
- [ ] Admin verification workflow active; `0` unverified venues marked reservable; `0` unauthorized restrooms displayed.
- [ ] Consumer failed-access reporting and Admin moderation queue functional.
- [ ] Privacy notice, consent-based geolocation (no background tracking), and data retention controls (`DEC-14`) active.
- [ ] ML prediction UI verified to display `UNAVAILABLE` / `UNKNOWN` cleanly until real pilot data meets minimum sample & calibration gates (`DEC-15`).
- [ ] Incident rollback and manual venue suspension switch operational.

### 3.2 Commercial Deployment Requirements (Beyond Initial Pilot — Not MVP Scope)
- Proven unit economics / partner retention over multi-week pilot cohorts.
- Formal legal/merchant terms if ever expanding beyond `FREE` / `PAY_AT_VENUE`.
- Multi-cluster operational support, automated staleness re-verification loops, and CI/CD SLO alerting.
- Real-data ML evaluation demonstrating statistically meaningful improvement over rule-based and last-reported baselines (`PR-AUC`, `ROC-AUC`, `Brier score`, calibrated reliability curves).

---

## 4. Validation Indicators & Measurement Plan

| Indicator | Definition & Denominator | Collection Mechanism |
| :--- | :--- | :--- |
| **QR Check-In Rate** | `checked_in_count / (total_confirmed_non_cancelled_passes_past_grace_window)` | Server-side QR verification timestamps (`checked_in_at`) in PostgreSQL. |
| **Confirmed Successful Access Rate** | `SUCCESSFUL_ACCESS / (SUCCESSFUL_ACCESS + FAILED_ACCESS)` (reported alongside `UNKNOWN` outcome rate `UNKNOWN / checked_in_count` and `NO_SHOW` rate; never treats `UNKNOWN` as positive or negative). | Separate `access_outcome_events` table (consumer/staff confirmation + failure logs). |
| **Arrival Fulfillment Rate (incl. No-Shows)** | `SUCCESSFUL_ACCESS / (SUCCESSFUL_ACCESS + FAILED_ACCESS + NO_SHOW)` (excludes `CANCELLED_*` and `UNKNOWN`, with `UNKNOWN` count reported explicitly). | Server-side reservation + outcome events. |
| **Failed-Access Rate & Root Cause** | `FAILED_ACCESS / (total_confirmed_non_cancelled_passes_past_window)` grouped by reason (`FULL`, `CLOSED`, `STAFF_DENIED`, `AMENITY_BROKEN`, `OTHER`) | Consumer & staff failed-access reports. |
| **Information Accuracy Rate** | `% of visited facilities without confirmed inaccuracy reports` | Consumer inaccuracy reports + Admin audit resolutions. |
| **Search Success Rate** | `% of discovery/NL searches returning >= 1 eligible result and leading to detail view or pass attempt` | Server-side anonymized search telemetry (with NL eval benchmarks). |
| **Booking Completion Rate** | `% of booking flows initiated on detail page that result in confirmed pass` | Application event logs + reservation records. |
| **Repeat Usage (Consumer & Partner)** | Consumers with `>= 2` passes in 14 days; partners maintaining active offers + observations across `>= 2` weeks | Cohort queries on operational PostgreSQL data. |
| **Prediction Calibration (Post-Data)** | Brier score & ECE on chronological holdout once real observations + non-unknown outcomes reach threshold | Python MLflow evaluation runs on real operational exports. |
