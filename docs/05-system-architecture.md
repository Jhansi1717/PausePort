# PausePort — System Architecture (M0 Stage B)

**Status:** M0 Stage B Architectural Baseline (Design Only — Not Implemented)  
**Primary Architectural Style:** Modular Monolith (React SPA + Node.js/Express REST API) + PostgreSQL/PostGIS Single Source of Truth + Independent Python FastAPI ML Service.

---

## 1. Architectural Overview & System Boundaries

PausePort strictly separates application business logic, transactional storage, identity vs. authorization, generative AI intent parsing, and trained ML prediction:

1. **Client Layer (`React 19 + TypeScript + Tailwind CSS + React Router + MapLibre GL JS`):**
   - Single responsive web SPA housing Consumer, Partner (`PARTNER_OWNER` / `VENUE_STAFF`), and Admin (`ADMIN`) portals under route-guarded views.
   - Communicates exclusively with the Node.js backend via `/api/v1/*` HTTPS JSON endpoints.
   - Uses Firebase Web SDK purely for user authentication and retrieving Firebase ID tokens.
   - MapLibre GL JS renders interactive facility markers while keeping tile styles (`VITE_MAPLIBRE_STYLE_URL`) and geocoding behind configurable adapters.
2. **Application Backend (`Node.js + Express + TypeScript + Zod + pg`):**
   - Owns all domain business rules, RBAC and resource-level authorization, Zod schema validation, PostGIS spatial queries, deterministic ranking, transactional reservations, QR credential lifecycle, audit logging, and orchestration of Gemini and FastAPI.
   - Never trusts client-supplied roles, user IDs, capacities, or AI outputs.
3. **Identity vs. Authorization (`Firebase Auth` + `PostgreSQL`):**
   - **Firebase Authentication** is the identity provider (ID tokens verified server-side via `firebase-admin`).
   - **PostgreSQL** (`users`, `partner_memberships`, `venue_staff_assignments`) is the authoritative source of roles and venue/organization scopes, enforced on every protected backend operation.
4. **Transactional & Spatial Source of Truth (`PostgreSQL 15/16 + PostGIS`):**
   - Single source of truth for venues, facilities, configurable freshness policies, shared capacity pools, 15-minute atomic inventory buckets, reservations, hashed QR credentials, and immutable operational/audit events.
   - Firestore is explicitly excluded from product data storage.
5. **Generative AI (`Google Gemini API`, Server-Side Only):**
   - Converts natural-language search strings into structured search parameters conforming to a strict JSON schema, re-validated via Zod and clamped to safe parameter bounds before deterministic PostGIS execution.
   - Never generates SQL, inspects live capacity, overrides constraints, or fabricates facility attributes.
6. **Trained ML Service (`Independent Python FastAPI Service`):**
   - Runs as a separate containerized service (local Python/Docker or Cloud Run) communicating with Node.js over authenticated internal HTTP (Cloud Run service-to-service OIDC / shared internal bearer in local dev).
   - Evaluates arrival-time usability for eligible non-reserved facilities. If insufficient real operational data or no approved model exists, or if the service is unreachable, Node.js surfaces an explicit unavailable state (`UNAVAILABLE_*`) without blocking discovery or bookings.

---

## 2. System Context & Container Diagram

```mermaid
flowchart LR
    Consumer["Consumer Browser\n(React + MapLibre + Firebase SDK)"]
    Partner["Partner / Staff Browser\n(Portal + QR Scanner)"]
    Admin["Admin Browser\n(Verification & Moderation)"]

    Firebase["Firebase Authentication\n(Identity Provider Only)"]
    Tiles["Configurable Map Tile Provider\n(Pending DEC-12)"]

    subgraph NodeMonolith["Node.js Modular Monolith (Express + TypeScript + Zod + pg)"]
        AuthMW["AuthN/AuthZ Middleware\n(Firebase Admin + PG RBAC)"]
        DiscoveryMod["Discovery & Ranking Module"]
        SupplyMod["Partner, Venue & Policy Module"]
        PassMod["Reservation & QR Engine"]
        AdminMod["Verification, Moderation & Audit"]
        NLAdapter["Gemini NL Search Adapter"]
        MLClient["ML Inference Client"]
    end

    PG[("PostgreSQL + PostGIS\n(Cloud SQL Target)\nAuthoritative OLTP + Event Logs")]
    Gemini["Google Gemini API\n(Structured JSON Intent)"]

    subgraph PythonService["Independent Python ML Service (Docker / Cloud Run)"]
        FastAPI["FastAPI + Pydantic"]
        Models["Scikit-Learn / XGBoost / SHAP"]
        MLflow["MLflow Tracking + GCS Artifacts"]
    end

    Consumer -->|HTTPS + Bearer ID Token| AuthMW
    Partner -->|HTTPS + Bearer ID Token| AuthMW
    Admin -->|HTTPS + Bearer ID Token| AuthMW
    Consumer -->|Sign-In / Refresh Token| Firebase
    Partner -->|Sign-In / Refresh Token| Firebase
    Admin -->|Sign-In / Refresh Token| Firebase
    Consumer -->|Vector/Raster Tiles| Tiles

    AuthMW --> DiscoveryMod & SupplyMod & PassMod & AdminMod
    DiscoveryMod --> NLAdapter
    DiscoveryMod --> MLClient
    NLAdapter -->|Server-Side SDK + Zod| Gemini
    MLClient -->|Authenticated Internal HTTP| FastAPI
    FastAPI --> Models --> MLflow

    AuthMW & DiscoveryMod & SupplyMod & PassMod & AdminMod -->|Parameterized SQL + Tx Locks| PG
```

---

## 3. Orthogonal Facility State Dimensions (Mandatory Separation)

PausePort **never** collapses verification, freshness, operating hours, walk-in capacity, reservation eligibility, and ML prediction status into one ambiguous `status` field. Every facility returned by Discovery or Detail APIs independently computes and exposes six orthogonal dimensions:

| Dimension | Enum Values | Authoritative Source | Derivation / Governance Rule |
| :--- | :--- | :--- | :--- |
| **`verification_status`** | `UNVERIFIED`, `PENDING_VERIFICATION`, `VERIFIED`, `REJECTED`, `SUSPENDED` | `facilities.verification_status` + `venues.verification_status` | Admin-controlled only. Separate `restroom_authorized` + `restroom_verified` boolean gates govern restroom visibility regardless of overall facility verification. |
| **`information_freshness`** | `FRESH`, `AGING`, `STALE`, `DISPUTED`, `UNAVAILABLE` | Evaluated dynamically against `freshness_policies` | Compares `last_static_verified_at` and `last_observation_at` against configurable policy thresholds (`static_*`, `live_*`, `dispute_report_threshold`), plus open corroborated reports. Never hardcoded globally. |
| **`operating_status`** | `OPEN`, `CLOSED`, `TEMPORARILY_CLOSED`, `UNKNOWN` | `facility_operating_hours` + `venue_hour_overrides` | Computed in the venue's IANA timezone at query/arrival time; `TEMPORARILY_CLOSED` overrides weekly schedule; `UNKNOWN` if no hours are recorded. |
| **`walk_in_availability`** | `AVAILABLE`, `LIMITED`, `FULL`, `CLOSED`, `UNKNOWN` | Latest `facility_observations` row within live policy TTL | Reflects latest human/partner walk-in observation. Decays to `UNKNOWN` when no observation exists or observation age exceeds `live_stale_ttl_minutes`. Never overwritten by reservation bucket math. |
| **`reservation_eligibility`** | `ELIGIBLE`, `PUBLIC_DISCOVERY_ONLY`, `NO_ACTIVE_OFFER`, `UNVERIFIED_BLOCKED`, `SUSPENDED_BLOCKED`, `AT_CAPACITY` | `facilities.ownership_type`, `verification_status`, `access_offers`, `capacity_buckets` | Public/discovery-only facilities always return `PUBLIC_DISCOVERY_ONLY`. Requires `VERIFIED` venue & facility + active `access_offer` + available pool bucket capacity to return `ELIGIBLE`. |
| **`ml_prediction_status`** | `AVAILABLE`, `UNAVAILABLE_INSUFFICIENT_DATA`, `UNAVAILABLE_NO_APPROVED_MODEL`, `UNAVAILABLE_SERVICE_DOWN`, `NOT_APPLICABLE` | Python FastAPI ML Service / Node.js ML Client | Returns `AVAILABLE` (with calibrated probability + SHAP summary) only when an approved real-data model serves valid output; otherwise returns explicit `UNAVAILABLE_*` state. |

### Key Orthogonality Invariants
- A **public drinking fountain** can be `verification_status = VERIFIED`, `information_freshness = FRESH`, `operating_status = OPEN`, `walk_in_availability = UNKNOWN`, `reservation_eligibility = PUBLIC_DISCOVERY_ONLY`, `ml_prediction_status = UNAVAILABLE_INSUFFICIENT_DATA`.
- A **verified partner cafe** with expired live observations can be `verification_status = VERIFIED`, `information_freshness = STALE`, `operating_status = OPEN`, `walk_in_availability = UNKNOWN`, `reservation_eligibility = ELIGIBLE` (if its pass capacity pool still has slots!).
- A **suspended partner** immediately becomes `verification_status = SUSPENDED` and `reservation_eligibility = SUSPENDED_BLOCKED`, blocking new reservations while preserving historical audit/reservation records.

---

## 4. Request & Communication Flows

### 4.1 Discovery, Gemini NL Search, & ML Prediction Flow

```mermaid
sequenceDiagram
    autonumber
    actor C as Consumer (React)
    participant N as Node.js Backend
    participant G as Google Gemini API
    participant P as PostgreSQL + PostGIS
    participant M as Python FastAPI ML

    C->>N: POST /api/v1/discover/nl-search { query, lat, lng }
    N->>G: Structured JSON Schema Request (timeout 4s)
    alt Gemini Valid Response
        G-->>N: Raw JSON intent
        N->>N: Zod validation & parameter clamping
    else Timeout / Invalid JSON / Error
        G-->>N: Error / malformed output
        N-->>C: Explicit degraded fallback / prompt to use filters
    end
    N->>P: Parameterized PostGIS ST_DWithin + amenity + restroom gate + freshness policy SQL
    P-->>N: Eligible facilities + 6 orthogonal states (except ML)
    N->>M: POST /internal/v1/predict/availability (authenticated HTTP, short timeout)
    alt ML Healthy & Approved Model
        M-->>N: Calibrated probabilities + explanation metadata
    else Insufficient Real Data / No Model / Unreachable
        M-->>N: Status UNAVAILABLE_* (or timeout caught by Node)
        N->>N: Set ml_prediction_status = UNAVAILABLE_* (never fake scores)
    end
    N->>N: Deterministic weighted ranking (eligibility already enforced)
    N-->>C: 200 OK { parsed_intent, results[], ranking_breakdown }
```

### 4.2 Atomic Reservation, QR Rotation, & Single-Use Check-In Flow

```mermaid
sequenceDiagram
    autonumber
    actor C as Consumer
    actor S as Venue Staff
    participant N as Node.js Backend
    participant P as PostgreSQL

    Note over C,P: 1. Idempotent Atomic Reservation on Shared Capacity Pool
    C->>N: POST /api/v1/reservations (Idempotency-Key, offer_id, start_at)
    N->>N: Verify Firebase ID token & resolve PG user
    N->>P: BEGIN TRANSACTION
    N->>P: Check idempotency_keys (replay if matching payload)
    N->>P: Lock user row (FOR UPDATE) -> check overlapping active passes
    N->>P: Lock access_offer & capacity_pool -> validate hours & VERIFIED/ELIGIBLE
    N->>P: Upsert & lock 15-min capacity_buckets ORDER BY bucket_start_utc ASC FOR UPDATE
    N->>P: Increment reserved_count (1/2/4 buckets) + CHECK (reserved_count <= effective_capacity)
    N->>P: Insert reservation (CONFIRMED, access_outcome=UNKNOWN) + HMAC-SHA256 QR token (ACTIVE) + events
    N->>P: COMMIT
    N-->>C: 201 Created { reservation, raw_qr_token_once }

    Note over S,P: 2. Atomic Single-Use QR Verification by Venue Staff
    S->>N: POST /api/v1/partner/venues/:venueId/check-in { qr_token }
    N->>N: Verify Firebase ID token + PG venue_staff_assignments / owner scope
    N->>N: Compute token_hash = HMAC-SHA256(QR_HMAC_SECRET, qr_token)
    N->>P: BEGIN TRANSACTION
    N->>P: UPDATE reservation_qr_tokens SET status='CONSUMED', consumed_at=NOW() WHERE token_hash=$1 AND status='ACTIVE' AND valid_from<=NOW() AND expires_at>=NOW()
    N->>P: Verify venue_id matches :venueId & reservation status='CONFIRMED' -> set CHECKED_IN
    N->>P: Append reservation_events (QR_CHECKED_IN) + audit_logs
    N->>P: COMMIT
    N-->>S: 200 OK { reservation_id, status: CHECKED_IN, access_outcome: UNKNOWN }
```

---

## 5. Authentication & Authorization Architecture

1. **Identity Verification (`AuthN`):**
   - `Authorization: Bearer <firebase_id_token>` parsed on protected routes.
   - Node.js validates signature, audience, issuer, and expiration via `firebase-admin` (`auth.verifyIdToken(token)`).
   - User row is resolved or auto-provisioned as `platform_role = 'CONSUMER'` by `firebase_uid` on first authenticated API call (`/api/v1/auth/sync` or middleware upsert for consumer accounts). **Admin and Partner elevations never happen automatically from client input.**
2. **Authoritative Role & Resource Scoping (`AuthZ`):**
   - `users.platform_role`: `'CONSUMER' | 'PARTNER_OWNER' | 'ADMIN'`.
   - `partner_memberships`: maps `user_id` $\leftrightarrow$ `partner_org_id` (`OWNER`, `MANAGER`).
   - `venue_staff_assignments`: maps `user_id` $\leftrightarrow$ `venue_id` with `is_active` and `revoked_at`.
   - Middleware + service-layer guards enforce resource ownership on every mutating or tenant-scoped read endpoint:
     - `CONSUMER`: only own `reservations` (`reservation.user_id === req.user.id`), own `facility_reports`.
     - `VENUE_STAFF`: only assigned active `venue_id`s for observation logging, reservation queue, QR check-in, and access outcomes.
     - `PARTNER_OWNER`: only `partner_org_id`s where user holds active membership.
     - `ADMIN`: moderation, verification, policy management, audit inspection.

---

## 6. Operational Event Collection & Anti-Leakage Architecture

To satisfy future ML training (`AI-02`) without temporal leakage:
- **OLTP vs. Event Separation:** Mutable operational state (`facilities`, `reservations`, `capacity_buckets`) is separated from append-only event tables (`facility_observations`, `facility_verification_events`, `reservation_events`, `access_outcome_events`, `availability_prediction_logs`).
- **Dual Timestamps:** Every observation and outcome records both `occurred_at` / `observed_at` (when the real-world state occurred) and `recorded_at` (server ingestion timestamp in UTC).
- **Point-in-Time Feature Joins:** Training dataset builders in M5 will join features strictly using `feature.recorded_at <= prediction_cutoff_at` AND `feature.observed_at <= prediction_cutoff_at`, ensuring post-arrival check-in/outcome events never leak into arrival-time features.
- **Preservation of `UNKNOWN` Outcomes:** Check-in sets `reservations.status = 'CHECKED_IN'`, while `reservations.access_outcome` remains `'UNKNOWN'` until explicitly confirmed (`'SUCCESSFUL_ACCESS'` or `'FAILED_ACCESS'`) via post-arrival confirmation or staff failure report.

---

## 7. Provisional Performance Targets & Pending Infrastructure Decisions

| Target | Provisional Metric | Status |
| :--- | :--- | :--- |
| Standard PostGIS Discovery API | `< 300 ms` p95 (DB + ranking) | **Provisional** — requires M3/M8 benchmark harness |
| Gemini NL Search (End-to-End) | `< 2.5 s` p95 (4 s hard timeout) | **Provisional** — depends on external Gemini API latency |
| Atomic QR Check-In | `< 100 ms` p95 | **Provisional** — requires M4 DB benchmark |
| Concurrent Reservation Race Safety | `0` overbookings under parallel load | **Mandatory Invariant** (verified via M4 integration tests) |

**Explicitly Pending Decisions (See `docs/04-decision-register.md`):**
- `DEC-01` Launch cluster geography; `DEC-03` default policy threshold values; `DEC-05`/`DEC-06` cancellation/grace numeric defaults; `DEC-10` GCP region & quotas; `DEC-11` Cloud SQL instance sizing & PostGIS verification; `DEC-12`/`DEC-13` Map tile & geocoding providers; `DEC-14` PII retention windows.
