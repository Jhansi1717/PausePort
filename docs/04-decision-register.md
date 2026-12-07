# PausePort — Decision Register (M0 Stage A)

**Purpose:** Capture all material product, operational, security, and infrastructure decisions identified in Stage A. Reversible recommendations are proposed to unblock Stage B design, while material business, security, cost, and cloud decisions explicitly await user confirmation.

---

## Decision Summary Matrix

| ID | Topic | Recommended Option | Approval Required? | Verification Status |
| :--- | :--- | :--- | :--- | :--- |
| `DEC-01` | Initial launch geography | Single compact 1.5–2.0 km² campus/office-adjacent cluster (TBD by user) | **Yes (Business/Pilot)** | Pending User Selection |
| `DEC-02` | Facility verification standards | Tiered evidence check; strict written/admin gate for restrooms | **Yes (Trust/Policy)** | Pending Approval |
| `DEC-03` | Freshness thresholds | Configurable `freshness_policies` table per category/venue (provisional defaults pending) | Pending Policy Value Approval | Pending Approval |
| `DEC-04` | Reservation capacity representation | Shared `capacity_pools` with atomic 15-min inventory buckets (`capacity_buckets`) | Stage B Architecture Default | Pending M4 Verification |
| `DEC-05` | Cancellation & expiry policies | Free cancel up to 5 min before start; auto-expire pass after grace window | Recommend Default (Confirm) | Pending Approval |
| `DEC-06` | Arrival grace periods | 10-minute check-in grace window from reservation start | Recommend Default (Confirm) | Pending Approval |
| `DEC-07` | Failed-access resolution | Structured report + nearby verified alternatives + admin flag (no refunds/guarantees) | **Yes (Policy/Legal)** | Pending Approval |
| `DEC-08` | RBAC role storage | PostgreSQL authoritative `users` & `venue_staff` tables; optional claim hint | Recommend Default (Confirm) | Pending Approval |
| `DEC-09` | Secure admin bootstrap | CLI/env-gated one-time bootstrap or SQL-verified initial admin UID; no open signup | **Yes (Security)** | Pending Approval |
| `DEC-10` | Cloud region & quotas | Confirm `asia-east1` (matches preview) vs. pilot user region + check GCP quotas | **Yes (Cost/Infra)** | Unverified |
| `DEC-11` | Cloud SQL & PostGIS availability | Provision Cloud SQL PostgreSQL 15/16 + verify `postgis` extension in M1 | **Yes (Infra)** | Unverified |
| `DEC-12` | Map tile provider | Configurable MapLibre style URL (OSM/MapTiler/Protomaps with proper attribution) | **Yes (Cost/Licensing)** | Pending Approval |
| `DEC-13` | Geocoding provider | Configurable geocoder (Nominatim self-rate-limited or Google Maps Geocoding) | **Yes (Cost/API)** | Pending Approval |
| `DEC-14` | Data collection & retention | Minimal PII; 90d location query log purge; indefinite anonymized/operational ML events | **Yes (Privacy)** | Pending Approval |
| `DEC-15` | Real ML training data availability | Cold-start operational logging first; return explicit `UNAVAILABLE`/`UNKNOWN` until threshold | Confirmed by Baseline | Verified Gap (No Real Data Yet) |

---

## Detailed Decision Records

### `DEC-01`: Initial Launch Geography
- **Available Options:**
  1. Compact university campus + adjacent commercial/transit corridor (~1.5–2.0 km²).
  2. Dense central business/office district with commuter transit hub (~1.5–2.0 km²).
  3. Multi-neighborhood city-wide launch.
- **Recommended Option:** Option 1 or Option 2 (one compact ~1.5–2.0 km² cluster selected by the project owner prior to M2/Pilot). Reject Option 3 per product baseline.
- **Reasoning:** Dense walkable clusters maximize supply density, simplify physical facility audits, and ensure nearby alternative routing works when access fails.
- **Risks:** Choosing a cluster with low venue density or rigid chain-only storefronts makes partner onboarding slow.
- **Dependencies:** M2 seed/pilot venue boundaries, M3 default map viewport, Pilot interviews.
- **Explicit Approval Necessary:** **Yes** — requires explicit selection of target neighborhood/city before pilot outreach.
- **Verification Status:** Unselected / Pending User Input.

### `DEC-02`: Facility Verification Standards
- **Available Options:**
  1. Self-serve instant listing for all facilities and restrooms.
  2. Two-tier verification: (a) Public facilities require source citation + admin review before `VERIFIED`; (b) Partner venues require admin identity/address/hours check before `reservable = true`; `RESTROOM` requires separate explicit `restroom_authorized` + `restroom_verified` flags.
- **Recommended Option:** Option 2.
- **Reasoning:** Directly satisfies product rules (public != reservable; restrooms only when explicitly authorized and verified) and prevents consumer safety/trust incidents.
- **Risks:** Slower partner onboarding throughput; mitigated by fast Admin moderation UI.
- **Dependencies:** M2 schema & Partner/Admin portals, M3 discovery filters, M4 reservation eligibility.
- **Explicit Approval Necessary:** **Yes** (operational trust policy).
- **Verification Status:** Pending Approval.

### `DEC-03`: Freshness & Staleness Thresholds (Configurable Policies)
- **Available Options:**
  1. Hardcoded universal constants (`60d` static, `2h`/`12h` live) in backend SQL/code.
  2. **Configurable `freshness_policies` table** keyed by policy scope (e.g., `PUBLIC_DISCOVERY_DEFAULT`, `PARTNER_CAFE_DEFAULT`, `STUDY_SPACE_DEFAULT`, or facility-level override) defining `static_aging_after_hours`, `static_stale_after_hours`, `live_fresh_ttl_minutes`, `live_aging_ttl_minutes`, `live_stale_ttl_minutes`, and `dispute_report_threshold`.
- **Recommended Option:** Option 2 (configurable policy rows in PostgreSQL; provisional example defaults such as `1440h` [60d] static stale and `120m`/`720m` live TTLs remain **pending policy approval** and can be tuned per category without code changes).
- **Reasoning:** Public amenities, high-turnover cafes, and study halls decay at different rates; configurable policies separate business parameters from application logic.
- **Risks:** Requires Admin UI/API to inspect and manage policies cleanly.
- **Dependencies:** M2 schema & Admin policy controls, M3 freshness evaluation, M5 ML freshness features.
- **Explicit Approval Necessary:** **Yes** — approve initial default values per category before M2/Pilot.
- **Verification Status:** Pending Policy Value Approval.

### `DEC-04`: Reservation Capacity Representation (Shared Capacity Pools)
- **Available Options:**
  1. Per-offer independent counters (`access_offers.max_slots`) without shared pool accounting.
  2. **Shared `capacity_pools` + atomic 15-minute `capacity_buckets`:** Multiple `access_offers` (15-, 30-, and 60-minute passes) at a facility/zone reference a shared `capacity_pool_id`. Each reservation locks and increments consecutive 15-minute UTC buckets (`1`, `2`, or `4` buckets respectively) inside a PostgreSQL transaction.
- **Recommended Option:** Option 2 (documented in `docs/07-reservation-correctness-spec.md` and `ADR-003`).
- **Reasoning:** Prevents overbooking when overlapping 15-, 30-, and 60-minute passes compete for the same physical seats/micro-stop capacity, while keeping deadlock-free sorted row locking (`ORDER BY bucket_start_utc ASC FOR UPDATE`) and SQL `CHECK (reserved_count <= effective_capacity)`.
- **Risks:** Bucket rows must be materialized/upserted atomically before locking; handled via deterministic `INSERT ... ON CONFLICT DO NOTHING` inside the booking transaction.
- **Dependencies:** Stage B ER diagram, M4 booking engine & concurrency tests.
- **Explicit Approval Necessary:** Stage B architecture default; confirm in Stage B review.
- **Verification Status:** Specified in Stage B (Pending M4 Execution/Tests).

### `DEC-05`: Cancellation & Expiry Policies
- **Available Options:**
  1. Allow cancellation at any time before check-in; never auto-expire.
  2. Allow consumer cancellation up to **start_time + grace_window** (strictly prior to `CHECKED_IN`) with immediate release of unconsumed future/active buckets; auto-transition unredeemed passes to `EXPIRED` / `NO_SHOW` after arrival grace window ends.
- **Recommended Option:** Option 2 (free cancellation prior to `CHECKED_IN` and `grace_expires_at`; policy cutoff configurable per offer/policy).
- **Reasoning:** Because MVP is `FREE` or `PAY_AT_VENUE` (no monetary penalties), letting consumers cancel freely encourages releasing unused capacity instead of silently no-showing.
- **Risks:** Last-minute cancellations reduce partner predictability; track cancellation rate per user to flag repeat abuse.
- **Dependencies:** M4 state machine, expiry reconciliation.
- **Explicit Approval Necessary:** **Yes** — confirm cutoff policy values before M4.
- **Verification Status:** Pending Approval.

### `DEC-06`: Arrival Grace Periods & QR Rotation
- **Available Options:**
  1. Fixed 5-minute arrival grace window, non-rotatable QR.
  2. Configurable offer/policy arrival grace window (provisional recommendation: QR `valid_from = start_at - 5m`, `expires_at = LEAST(start_at + grace_minutes, end_at)` with `grace_minutes = 10` default) **plus** consumer-initiated QR rotation (atomically revoking the prior token hash and issuing a new single-use hash).
- **Recommended Option:** Option 2.
- **Reasoning:** Balances urban transit delays against holding short-duration inventory idle, while rotation recovers cleanly from suspected QR exposure prior to arrival.
- **Risks:** Rapid repeated QR rotation could cause front-desk confusion; enforce a simple per-reservation rotation rate limit (e.g., max 3 rotations).
- **Dependencies:** M4 QR issuance/rotation/verification transactions.
- **Explicit Approval Necessary:** **Yes** — confirm default grace window and rotation cap before M4.
- **Verification Status:** Pending Approval.

### `DEC-07`: Failed-Access Resolution Policy
- **Available Options:**
  1. Promise monetary credit or guaranteed replacement pass.
  2. Honest resolution: record `access_outcome = FAILED_ACCESS` (distinct from QR check-in) with structured reason, release any remaining future bucket capacity if unentered, query nearby verified eligible alternatives in the cluster, and escalate repeated venue failures to Admin moderation—with **zero** promise of refunds, compensation, or guaranteed access.
- **Recommended Option:** Option 2 (mandatory per product scope).
- **Reasoning:** MVP has no platform-held funds or guaranteed inventory across independent venues; overpromising violates product policy.
- **Risks:** Consumer dissatisfaction if alternatives are also busy; mitigated by high verification standards and fast admin suspension of unreliable venues.
- **Dependencies:** M4 failed-access endpoint & UI, M7 Admin moderation SLA.
- **Explicit Approval Necessary:** **Yes** (user-facing resolution copy and escalation thresholds).
- **Verification Status:** Pending Approval.

### `DEC-08`: RBAC Role Storage & Resource-Level Authorization
- **Available Options:**
  1. Store roles exclusively in Firebase Auth Custom Claims.
  2. Use **Firebase Auth strictly for identity** (verifying ID tokens via Firebase Admin SDK) and store authoritative roles (`users.platform_role`, `partner_memberships`, `venue_staff_assignments`) in **PostgreSQL**, enforced by Node.js resource-level authorization guards on every protected endpoint.
- **Recommended Option:** Option 2 (documented in `ADR-002`).
- **Reasoning:** Venue-level staff assignments and immediate role revocations belong in PostgreSQL alongside transactional venue/reservation foreign keys, avoiding stale 1-hour Firebase ID token claim propagation delays.
- **Risks:** One indexed lookup per protected request (low overhead).
- **Dependencies:** M1 Auth middleware, Stage B schema.
- **Explicit Approval Necessary:** Stage B architecture default; confirm in Stage B review.
- **Verification Status:** Specified in Stage B (Pending M1 Implementation).

### `DEC-09`: Secure Admin Bootstrap
- **Available Options:**
  1. Allow first user or email-domain match to auto-become Admin in UI.
  2. Explicit CLI/migration-seeded or server-env-gated bootstrap (`BOOTSTRAP_ADMIN_EMAIL` / UID promoted via one-time protected script verified against Firebase Auth), with no public admin signup endpoint.
- **Recommended Option:** Option 2.
- **Reasoning:** Auto-promotion in public APIs is a privilege-escalation vulnerability. Server-side CLI promotion using verified Firebase UID is auditable and safe.
- **Risks:** Requires operator access to run initial admin assignment once per environment.
- **Dependencies:** M1 auth & database setup.
- **Explicit Approval Necessary:** **Yes** (security control).
- **Verification Status:** Pending Approval.

### `DEC-10`: Cloud Region & Quotas
- **Available Options:**
  1. Co-locate Cloud Run (Node.js + Python), Cloud SQL, and GCS in `asia-east1` (matching current AI Studio preview URLs) if target pilot/demo latency fits.
  2. Select region closest to chosen pilot geography (`DEC-01`), e.g., `us-central1`, `europe-west1`, or `asia-south1`, subject to GCP tier quotas.
- **Recommended Option:** Align Cloud Run, Cloud SQL, and GCS in **one single region** matching `DEC-01` after verifying GCP project quotas (`gcloud` / Cloud Console). Do **not** provision resources yet.
- **Reasoning:** Cross-region Cloud SQL/Cloud Run adds latency and egress charges; region cannot be finalized until pilot geography (`DEC-01`) and GCP tier limits are confirmed.
- **Risks:** AI Studio preview tier may restrict Cloud SQL region options; must verify via AI Studio/GCP console before M1 provisioning.
- **Dependencies:** `DEC-01`, M1 Cloud SQL setup, M8 deployment.
- **Explicit Approval Necessary:** **Yes** (cost, latency, and quota impact).
- **Verification Status:** Unverified (`gcloud` not installed in container).

### `DEC-11`: Cloud SQL for PostgreSQL & PostGIS Availability
- **Available Options:**
  1. Managed Cloud SQL for PostgreSQL (15 or 16) with `postgis` extension enabled.
  2. Local/Docker PostgreSQL + PostGIS for development only while awaiting Cloud SQL provisioning.
- **Recommended Option:** Option 1 as production/integrated target (per frozen stack), using Option 2 only as an interim local dev database if Cloud SQL provisioning is deferred—never substituting SQLite/Firestore.
- **Reasoning:** PostGIS (`GEOGRAPHY(Point, 4326)` + `GiST` index) is mandatory in the frozen stack; must verify `CREATE EXTENSION postgis;` permissions on the chosen Cloud SQL edition.
- **Risks:** AI Studio's Cloud SQL tool uses Drizzle by default in some templates, whereas PausePort's frozen stack specifies `node-postgres` (`pg`) + raw SQL migrations. We must use Cloud SQL provisioning for the PostgreSQL instance + Firebase Auth while preserving `pg` + SQL migrations in code.
- **Dependencies:** M1 foundation, M3 geospatial queries.
- **Explicit Approval Necessary:** **Yes** (before running Cloud SQL provisioning in M1).
- **Verification Status:** Unverified (no DB provisioned yet).

### `DEC-12`: Map Tile Provider (for MapLibre GL JS)
- **Available Options:**
  1. MapTiler Cloud vector tiles (API key required; generous free dev tier, attribution required).
  2. OpenFreeMap / Protomaps self-hosted PMTiles on GCS (zero external per-request key, requires tile build/hosting for cluster).
  3. OpenStreetMap raster tiles (strict usage policy; not suitable for commercial traffic without own tile server).
- **Recommended Option:** Abstract tile style URL via environment config (`VITE_MAPLIBRE_STYLE_URL`); use MapTiler (free tier) or Protomaps cluster PMTiles once licensing/quotas are confirmed.
- **Reasoning:** Keeps MapLibre decoupled from any single tile vendor as mandated by the frozen stack.
- **Risks:** Tile API key leakage or rate limits if misconfigured; Protomaps requires static PMTiles extract for the pilot cluster.
- **Dependencies:** M3 map UI.
- **Explicit Approval Necessary:** **Yes** (provider & licensing approval before M3).
- **Verification Status:** Pending Approval.

### `DEC-13`: Geocoding Provider
- **Available Options:**
  1. Server-side proxy to Google Maps Geocoding API (requires billing/key, high address accuracy).
  2. Server-side proxy to Nominatim / OpenStreetMap (free, strict `1 req/s` rate limit, no SLA for production burst).
  3. Manual map pin + address text entry by Partners/Admins in MVP, deferring automated geocoding until M3/M7.
- **Recommended Option:** Partner map-pin + address confirmation in M2, paired with a configurable server-side geocoding adapter (Google Maps Geocoding or rate-limited Nominatim for search-by-place-name in M3).
- **Reasoning:** Manual pin verification prevents geocoder errors from placing a real venue on the wrong block, while an abstracted server-side adapter supports address search cleanly.
- **Risks:** Incorrect manual pin placement if partner doesn't confirm map location; mitigated by Admin audit review.
- **Dependencies:** M2 venue onboarding, M3 place search.
- **Explicit Approval Necessary:** **Yes** (if enabling paid Google Maps Geocoding API).
- **Verification Status:** Pending Approval.

### `DEC-14`: Operational Data Collection & Retention Policy
- **Available Options:**
  1. Retain all raw user coordinates and logs indefinitely.
  2. **Data Minimization Policy:** Store coordinates on venues/facilities; do not store user search coordinates linked to `user_id` beyond transient request processing (or anonymized grid/cluster aggregates after 30 days); retain booking, observation, and access-outcome records for operational auditing and de-identified ML training with explicit retention/deletion hooks for user PII.
- **Recommended Option:** Option 2.
- **Reasoning:** Balances ML operational feature collection (observations, timestamps, check-ins, failures) with strict consumer location privacy.
- **Risks:** Cannot build user-level trajectory personalization in MVP—which is intentionally out of scope.
- **Dependencies:** Stage C data engineering & privacy architecture, M2/M4 logging.
- **Explicit Approval Necessary:** **Yes** (privacy & compliance policy).
- **Verification Status:** Pending Approval.

### `DEC-15`: Availability of Real ML Training Data (Cold-Start Strategy)
- **Available Options:**
  1. Train XGBoost on synthetic data and display predicted probabilities in the UI immediately.
  2. **Honest Cold-Start Protocol:** Build and test the full Python FastAPI/MLflow/SHAP pipeline in M5 using synthetic fixture data strictly inside automated tests/offline validation; in the live product, return an explicit `UNAVAILABLE` / `UNKNOWN` prediction state until real operational data meets minimum sample size, facility coverage, and calibration thresholds.
- **Recommended Option:** Option 2 (mandatory per frozen AI/ML engineering rules).
- **Reasoning:** Synthetic data cannot establish real-world accuracy, and displaying fake probabilities destroys user trust.
- **Risks:** Flagship ML badge will show "Prediction unavailable — collecting verified observations" during early demo/pilot ramp-up; this is an explicit product integrity requirement.
- **Dependencies:** M2 observations, M4 access outcomes, M5 ML pipeline, M6 ranking weights.
- **Explicit Approval Necessary:** Confirm exact minimum real-data threshold (e.g., `>= 500` labeled arrival outcomes across `>= 10` facilities and `>= 14` days) in Stage C / M5.
- **Verification Status:** Verified Gap (0 real operational records exist at M0).
