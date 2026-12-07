# PausePort — Database Design & Entity-Relationship Specification (M0 Stage B)

**Database Engine:** PostgreSQL 15/16 + PostGIS (`Cloud SQL for PostgreSQL` target)  
**Driver & Migration Strategy:** `node-postgres` (`pg`) with parameterized SQL and versioned `.sql` migrations.  
**DDL Blueprint:** `docs/schema/001_pauseport_proposed_schema.sql` *(PROPOSED ONLY — NOT EXECUTED IN STAGE B)*.

---

## 1. Entity-Relationship Diagram

```mermaid
erDiagram
    users ||--o{ partner_memberships : "belongs to org"
    partner_organizations ||--o{ partner_memberships : "has members"
    partner_organizations ||--o{ venues : "owns"
    launch_clusters ||--o{ venues : "contains"
    freshness_policies ||--o{ venues : "default policy"
    freshness_policies ||--o{ facilities : "override policy"

    venues ||--o{ venue_staff_assignments : "assigns staff"
    users ||--o{ venue_staff_assignments : "assigned as staff"
    venues ||--o{ facilities : "hosts"
    venues ||--o{ venue_hour_overrides : "has closures/overrides"

    facilities ||--o{ facility_amenities : "offers"
    facilities ||--o{ facility_operating_hours : "weekly schedule"
    facilities ||--o{ capacity_pools : "shared capacity"
    facilities ||--o{ facility_observations : "walk-in logs"
    facilities ||--o{ facility_verification_events : "audit history"
    facilities ||--o{ facility_reports : "user reports"

    capacity_pools ||--o{ access_offers : "funds offers"
    capacity_pools ||--o{ capacity_buckets : "15-min slots"

    access_offers ||--o{ reservations : "booked via"
    capacity_pools ||--o{ reservations : "consumes pool"
    users ||--o{ reservations : "books"
    users ||--o{ idempotency_keys : "deduplicates"

    reservations ||--o{ reservation_qr_tokens : "issues/rotates QR"
    reservations ||--o{ reservation_events : "lifecycle log"
    reservations ||--o{ access_outcome_events : "outcome log"
    facilities ||--o{ availability_prediction_logs : "ML snapshots"
```

---

## 2. Core Design Decisions in the Schema

1. **Spatial Representation (`GEOGRAPHY(Point, 4326)` + `GiST`):**
   - `venues.location` uses PostGIS `GEOGRAPHY(Point, 4326)` so `ST_DWithin` and `ST_Distance` compute exact geodesic meters without manual projection math, indexed via `USING GIST (location)`.
2. **Orthogonal State Storage vs. Dynamic Evaluation:**
   - `facilities.verification_status` (`UNVERIFIED`, `PENDING_VERIFICATION`, `VERIFIED`, `REJECTED`, `SUSPENDED`) and `restroom_authorized` / `restroom_verified` are persisted explicitly and mutated only through audited Admin actions.
   - `information_freshness` is computed dynamically by joining `freshness_policies` against `last_static_verified_at`, `last_observation_at`, and active disputed report counts.
   - `operating_status` is computed from `facility_operating_hours` (using `venues.timezone`) and `venue_hour_overrides`.
   - `walk_in_availability` comes strictly from the latest valid `facility_observations` entry within policy TTL.
   - `reservation_eligibility` is derived from `ownership_type`, `verification_status`, active `access_offers`, and `capacity_buckets`.
3. **Shared Capacity Pools (`capacity_pools` + `capacity_buckets`):**
   - A facility can define one or more `capacity_pools` (e.g., `"Quiet Desk Seats"`, `default_capacity = 6`).
   - Multiple `access_offers` (15-min, 30-min, 60-min) reference the same `capacity_pool_id`.
   - `capacity_buckets` stores atomic 15-minute UTC intervals (`bucket_start_utc` constrained to `:00/:15/:30/:45` via `CHECK`) with `CHECK (reserved_count >= 0 AND reserved_count <= effective_capacity)`.
4. **QR Token Security (`reservation_qr_tokens`):**
   - Only `token_hash` (64-char hex HMAC-SHA256) is stored.
   - Partial unique index `UNIQUE (reservation_id) WHERE status = 'ACTIVE'` enforces at most one active QR credential per reservation at any instant, guaranteeing atomic rotation.
5. **Immutable Operational & Audit Event Tables:**
   - `facility_observations`, `facility_verification_events`, `reservation_events`, `access_outcome_events`, `audit_logs`, and `availability_prediction_logs` are append-only (no `UPDATE`/`DELETE` in application roles), carrying UTC `occurred_at`/`observed_at` and `recorded_at` timestamps plus `is_synthetic_fixture` to protect real ML training pipelines.

---

## 3. Table Dictionary

### 3.1 Identity, Tenancy & Authorization
| Table | Purpose | Key Constraints & Indexes |
| :--- | :--- | :--- |
| `users` | Canonical user record linked to Firebase UID | `UNIQUE(firebase_uid)`, `platform_role IN ('CONSUMER','PARTNER_OWNER','ADMIN')` |
| `partner_organizations` | Legal/business entity operating partner venues | `verification_status`, `created_by_user_id` FK |
| `partner_memberships` | Maps owners/managers to partner orgs | `PRIMARY KEY (partner_org_id, user_id)`, `org_role IN ('OWNER','MANAGER')` |
| `venue_staff_assignments` | Venue-scoped staff authorization | `UNIQUE(venue_id, user_id)`, `is_active`, `revoked_at` |

### 3.2 Geography, Policies, Venues & Facilities
| Table | Purpose | Key Constraints & Indexes |
| :--- | :--- | :--- |
| `launch_clusters` | Bounded initial pilot geographic polygons/circles | `boundary GEOGRAPHY(Polygon, 4326)`, `is_active` |
| `freshness_policies` | Configurable freshness & dispute SLA thresholds | `UNIQUE(policy_key)`, positive integer checks for TTLs |
| `venues` | Physical venue location, timezone, ownership type | `location GEOGRAPHY(Point, 4326)` + `GIST`, `timezone` IANA string, `ownership_type IN ('PUBLIC','PARTNER')` |
| `facilities` | Specific micro-stop offering at a venue | `restroom_authorized` & `restroom_verified`, `verification_status`, `last_static_verified_at`, `last_observation_at`, `is_synthetic_fixture` |
| `facility_amenities` | Normalized amenities & access attributes per facility | `PRIMARY KEY (facility_id, amenity_code)` |
| `facility_operating_hours` | Weekly schedule (`day_of_week` 0–6, local open/close times) | `UNIQUE(facility_id, day_of_week, open_time)` |
| `venue_hour_overrides` | Holiday / ad-hoc closures or special hours | `override_date` or `starts_at`/`ends_at` range |

### 3.3 Shared Capacity & Pass Offers
| Table | Purpose | Key Constraints & Indexes |
| :--- | :--- | :--- |
| `capacity_pools` | Shared physical capacity pool per facility/zone | `default_capacity >= 0`, `is_active` |
| `access_offers` | 15/30/60-min pass product referencing a shared pool | `duration_minutes IN (15,30,60)`, `pricing_model IN ('FREE','PAY_AT_VENUE')`, `price_minor_units >= 0`, `bucket_count = duration_minutes / 15` |
| `capacity_buckets` | Atomic 15-minute inventory slots per pool | `PRIMARY KEY (capacity_pool_id, bucket_start_utc)`, 15-min alignment check, `CHECK (reserved_count >= 0 AND reserved_count <= effective_capacity)` |

### 3.4 Reservations, QR Credentials & Outcomes
| Table | Purpose | Key Constraints & Indexes |
| :--- | :--- | :--- |
| `idempotency_keys` | Request deduplication for `POST /reservations` | `PRIMARY KEY (user_id, endpoint, idempotency_key)`, `request_payload_hash`, `expires_at` |
| `reservations` | Authoritative pass booking record | `status` state enum, `access_outcome` separate enum (`UNKNOWN` preserved), `bucket_count`, `start_at`, `end_at`, `grace_expires_at`, `checked_in_at` |
| `reservation_qr_tokens` | Hashed single-use rotatable QR credentials | `UNIQUE(token_hash)`, `UNIQUE(reservation_id) WHERE status = 'ACTIVE'` |
| `reservation_events` | Immutable reservation lifecycle log | `occurred_at`, `recorded_at`, `event_type`, `actor_user_id` |
| `access_outcome_events` | Immutable post-arrival / check-in outcome log | `outcome IN ('SUCCESSFUL_ACCESS','FAILED_ACCESS','NO_SHOW','UNKNOWN')`, `failure_reason`, `occurred_at`, `recorded_at` |

### 3.5 Observations, Moderation, Audit & ML Logging
| Table | Purpose | Key Constraints & Indexes |
| :--- | :--- | :--- |
| `facility_observations` | Append-only walk-in occupancy/status observations | `walk_in_status`, `observed_at`, `recorded_at`, `source_type`, `occupied_count <= total_count` |
| `facility_verification_events` | Immutable history of verification & restroom auth changes | `event_type`, `previous_status`, `new_status`, `actor_user_id`, `recorded_at` |
| `facility_reports` | Consumer inaccuracy & issue moderation queue | `report_type`, `moderation_status`, `resolved_by_user_id` |
| `audit_logs` | Security & admin audit trail | `actor_user_id`, `action`, `target_type`, `target_id`, `request_id`, `created_at` |
| `availability_prediction_logs` | Point-in-time ML inference/fallback records | `prediction_status`, `predicted_probability`, `model_version`, `predicted_at`, `target_arrival_at` |

---

## 4. Verification Status of Proposed SQL Schema

- **SQL Dialect:** Written for PostgreSQL 15/16 with PostGIS (`CREATE EXTENSION postgis`).
- **Execution Status:** **UNEXECUTED** (PostgreSQL/`psql` and Cloud SQL are not installed/provisioned in Stage B). Exact execution against live PostgreSQL + PostGIS is scheduled for **M1** (and reservation/QR tables in **M4**).
