# PausePort — Reservation Correctness, QR Security & KPI Specification (M0 Stage B)

**Purpose:** Formal specification of PausePort's transactional inventory, concurrency control, idempotency, reservation & access-outcome state machines, QR credential lifecycle, and KPI denominator definitions.

---

## 1. Shared Capacity Pools & Atomic 15-Minute Inventory Accounting

### 1.1 Why Shared Capacity Pools Are Mandatory
A single physical facility (e.g., 4 quiet study seats) may publish three concurrent `access_offers`: a **15-minute** pass, a **30-minute** pass, and a **60-minute** pass. Tracking inventory independently per offer would allow simultaneous bookings across durations to exceed the 4 physical seats.

Therefore:
- Every `access_offer` binds to a **`capacity_pool_id`**.
- Time is partitioned into aligned **15-minute UTC inventory buckets** (`:00`, `:15`, `:30`, `:45`), stored in `capacity_buckets(capacity_pool_id, bucket_start_utc)`.
- Reservation bucket span:
  - **15-minute pass:** `bucket_count = 1` $\rightarrow$ `[T, T + 15m)`
  - **30-minute pass:** `bucket_count = 2` $\rightarrow$ `[T, T + 15m), [T + 15m, T + 30m)`
  - **60-minute pass:** `bucket_count = 4` $\rightarrow$ `[T, T + 15m), ..., [T + 45m, T + 60m)`
- Example: If Pool P has `effective_capacity = 2`:
  - User A books a 60-min pass at `14:00` $\rightarrow$ buckets `14:00, 14:15, 14:30, 14:45` each increment `reserved_count` from `0` to `1`.
  - User B books a 30-min pass at `14:15` $\rightarrow$ buckets `14:15, 14:30` increment from `1` to `2`.
  - User C attempts a 15-min pass at `14:30` $\rightarrow$ bucket `14:30` has `reserved_count = 2 == effective_capacity` $\rightarrow$ **Rejected atomically with `409 Conflict`**.
  - User D books a 15-min pass at `14:45` $\rightarrow$ bucket `14:45` has `reserved_count = 1 < 2` $\rightarrow$ **Succeeds**.

### 1.2 Deadlock-Free Transaction & Lock Hierarchy
Every booking, cancellation, and expiry transaction follows a **strict global lock acquisition order**:

1. **Idempotency Pre-Check (`idempotency_keys`):**
   - `INSERT INTO idempotency_keys (...) ON CONFLICT DO NOTHING` or `SELECT ... FOR UPDATE`.
   - If key already exists with a completed response:
     - If `request_payload_hash` matches $\rightarrow$ immediately return stored HTTP status + JSON body (no double reservation).
     - If `request_payload_hash` differs $\rightarrow$ abort with `409 Conflict (IDEMPOTENCY_KEY_CONFLICT)`.
2. **User Row Lock (`users`):**
   - `SELECT id, is_active FROM users WHERE id = $user_id FOR UPDATE;`
   - Serializes concurrent booking attempts by the *same* user and checks for overlapping `CONFIRMED` or `CHECKED_IN` reservations in `[start_at, end_at)`. Overlap returns `409 Conflict (OVERLAPPING_USER_RESERVATION)`.
3. **Offer, Facility & Pool Validation (`FOR SHARE`):**
   - Verify `venue.verification_status = 'VERIFIED'`, `venue.ownership_type = 'PARTNER'`, `venue.is_temporarily_closed = FALSE`, `facility.verification_status = 'VERIFIED'`, `facility.is_active = TRUE`, `access_offer.is_active = TRUE`, `capacity_pool.is_active = TRUE`, and `[start_at, end_at)` fits inside `facility_operating_hours` (respecting `venue_hour_overrides`) in `venue.timezone`.
4. **Bucket Materialization & Sorted Row Locking (`capacity_buckets`):**
   - Compute ordered array `buckets[] = [start_at, start_at + 15m, ..., end_at - 15m]`.
   - Upsert missing bucket rows using `capacity_pool.default_capacity` (`INSERT INTO capacity_buckets ... ON CONFLICT DO NOTHING`).
   - Lock all target buckets in strictly ascending order:
     ```sql
     SELECT capacity_pool_id, bucket_start_utc, effective_capacity, reserved_count
     FROM capacity_buckets
     WHERE capacity_pool_id = $1 AND bucket_start_utc = ANY($2::timestamptz[])
     ORDER BY bucket_start_utc ASC
     FOR UPDATE;
     ```
   - Verify every returned bucket has `reserved_count + 1 <= effective_capacity`. If any fails, rollback and return `409 Conflict (INSUFFICIENT_CAPACITY)`.
   - Update `reserved_count = reserved_count + 1` (enforced additionally by table `CHECK (reserved_count <= effective_capacity)`).
5. **Reservation, QR Token, & Events Write:**
   - Insert `reservations` (`status = 'CONFIRMED'`, `access_outcome = 'UNKNOWN'`).
   - Generate 256-bit random QR secret, hash with `HMAC-SHA256(QR_HMAC_SECRET, raw_token)`, insert into `reservation_qr_tokens` (`status = 'ACTIVE'`).
   - Append `RESERVATION_CREATED` and `QR_ISSUED` to `reservation_events`.
   - Save final response into `idempotency_keys` and `COMMIT`.

---

## 2. State Machines

### 2.1 Reservation Lifecycle (`reservations.status`)

```mermaid
stateDiagram-v2
    [*] --> CONFIRMED: Atomic booking succeeds
    CONFIRMED --> CHECKED_IN: Authorized staff QR verification
    CONFIRMED --> CANCELLED_BY_USER: Consumer cancels before grace expiry
    CONFIRMED --> CANCELLED_BY_PARTNER: Partner/Admin cancels
    CONFIRMED --> EXPIRED: Arrival grace window elapsed without check-in
    CONFIRMED --> NO_SHOW: Staff marks no-show after grace window
```

| From | To | Trigger | Capacity Bucket Action | QR Token Action |
| :--- | :--- | :--- | :--- | :--- |
| `(new)` | `CONFIRMED` | Booking API | Increment `reserved_count` on `bucket_count` buckets | Issue `ACTIVE` token #1 |
| `CONFIRMED` | `CHECKED_IN` | Staff QR verify | Keep buckets reserved (stay in progress) | Mark `ACTIVE` token `CONSUMED` |
| `CONFIRMED` | `CANCELLED_BY_USER` | Consumer cancel (`NOW() < grace_expires_at`) | Decrement `reserved_count` on unstarted/remaining buckets (`bucket_start_utc + 15m > NOW()`) | Mark `ACTIVE` token `REVOKED` |
| `CONFIRMED` | `CANCELLED_BY_PARTNER` | Partner/Admin cancel | Decrement `reserved_count` on remaining buckets | Mark `ACTIVE` token `REVOKED` |
| `CONFIRMED` | `EXPIRED` / `NO_SHOW` | Grace expiry sweep / Staff mark after `grace_expires_at` | Decrement `reserved_count` on future buckets (`bucket_start_utc >= next_15m_boundary(NOW())`) | Mark `ACTIVE` token `EXPIRED` |

### 2.2 Facility Access Outcome (`reservations.access_outcome` — Strictly Separate from Check-In)

| `access_outcome` | Allowed When `status` Is | Meaning & Transition Guard |
| :--- | :--- | :--- |
| `UNKNOWN` | `CONFIRMED`, `CHECKED_IN`, `EXPIRED` | Default state at creation and **preserved after QR check-in** until explicit confirmation or failure. Never coerced to positive or negative. |
| `SUCCESSFUL_ACCESS` | `CHECKED_IN` | Explicit consumer confirmation ("I accessed the facility") or partner completion confirmation without failure report. |
| `FAILED_ACCESS` | `CONFIRMED`, `CHECKED_IN`, `EXPIRED` | Consumer or staff reports denied/unusable access (`FULL`, `CLOSED`, `STAFF_DENIED`, `AMENITY_BROKEN`, `OTHER`). Releases future buckets if not checked in; triggers alternative discovery + moderation visibility. |
| `NO_SHOW` | `NO_SHOW` | Consumer never arrived by `grace_expires_at`. |
| `CANCELLED` | `CANCELLED_BY_USER`, `CANCELLED_BY_PARTNER` | Pass cancelled prior to arrival. |

---

## 3. Secure QR Credential Issuance, Rotation, Expiration & Verification

### 3.1 Token Generation & Storage
- **Format:** `pp_qr_v1.<32-byte base64url random secret>` (256 bits of CSPRNG entropy).
- **Storage:** Server computes `token_hash = HMAC-SHA256(QR_HMAC_SECRET, raw_token)` (64-char lowercase hex). Only `token_hash` is persisted in `reservation_qr_tokens`. Raw secret is returned **once** to the authenticated pass owner on issuance/rotation and never stored or logged.
- **Validity Window (`DEC-06` configurable defaults):**
  - `valid_from = start_at - offer.early_checkin_minutes`
  - `expires_at = LEAST(start_at + offer.arrival_grace_minutes, end_at)`

### 3.2 Credential Rotation (`POST /api/v1/reservations/:id/rotate-qr`)
- Allowed only for the owning consumer while `reservation.status = 'CONFIRMED'` and `NOW() < grace_expires_at` (subject to configurable rotation cap, e.g., max 3 rotations).
- Executed inside a single PostgreSQL transaction:
  1. Lock reservation row `FOR UPDATE`.
  2. `UPDATE reservation_qr_tokens SET status = 'REVOKED', revoked_at = NOW() WHERE reservation_id = $1 AND status = 'ACTIVE'`.
  3. Generate new CSPRNG token, insert `status = 'ACTIVE'` with `rotation_seq = prev + 1` (enforced by unique partial index `idx_qr_single_active_per_reservation`).
  4. Append `QR_ROTATED` to `reservation_events`.

### 3.3 Atomic Single-Use Staff Verification (`POST /api/v1/partner/venues/:venueId/check-in`)
1. Authenticate staff user via Firebase ID token; authorize against PostgreSQL (`venue_staff_assignments` active for `:venueId` OR active `partner_memberships` for venue's `partner_org_id`).
2. Hash submitted `qr_token` via `HMAC-SHA256`.
3. Inside a transaction, execute atomic single-use claim:
   ```sql
   UPDATE reservation_qr_tokens
   SET status = 'CONSUMED',
       consumed_at = NOW(),
       consumed_by_user_id = $staff_user_id
   WHERE token_hash = $token_hash
     AND venue_id = $venue_id
     AND status = 'ACTIVE'
     AND valid_from <= NOW()
     AND expires_at >= NOW()
   RETURNING reservation_id;
   ```
4. If 1 row updated: transition `reservations.status` from `'CONFIRMED'` $\rightarrow$ `'CHECKED_IN'` (`WHERE id = $res_id AND status = 'CONFIRMED'`), set `checked_in_at = NOW()`, `checked_in_by_user_id = $staff_user_id` (keep `access_outcome = 'UNKNOWN'`), append `QR_CHECKED_IN` + `audit_logs`, and `COMMIT`.
5. If 0 rows updated: inspect `reservation_qr_tokens` by `token_hash` (read-only) to distinguish `TOKEN_NOT_FOUND`, `WRONG_VENUE`, `TOKEN_REVOKED`, `TOKEN_ALREADY_USED`, `TOKEN_NOT_YET_VALID`, or `TOKEN_EXPIRED`; log `QR_SCAN_REJECTED` audit event and return `409` or `403`.

---

## 4. Accurate KPI Denominators & Preservation of `UNKNOWN`

All operational analytics and ML label builders must use these exact denominators (excluding `is_synthetic_fixture = TRUE`):

1. **QR Check-In Rate:**
   $$\text{QR Check-In Rate} = \frac{\text{COUNT}(\text{checked\_in\_at IS NOT NULL})}{\text{COUNT}(\text{status} \notin \{\text{'CANCELLED\_BY\_USER'}, \text{'CANCELLED\_BY\_PARTNER'}\} \land \text{grace\_expires\_at} < \text{NOW()})}$$
2. **Confirmed Successful Access Rate (Primary Access Quality KPI):**
   $$\text{Confirmed Successful Access Rate} = \frac{\text{COUNT}(\text{access\_outcome} = \text{'SUCCESSFUL\_ACCESS'})}{\text{COUNT}(\text{access\_outcome} \in \{\text{'SUCCESSFUL\_ACCESS'}, \text{'FAILED\_ACCESS'}\})}$$
   - Must always be accompanied by **`UNKNOWN` Outcome Rate** $= \frac{\text{COUNT}(\text{status} = \text{'CHECKED\_IN'} \land \text{access\_outcome} = \text{'UNKNOWN'})}{\text{COUNT}(\text{status} = \text{'CHECKED\_IN'})}$ so unconfirmed visits are transparently visible.
3. **Arrival Fulfillment Rate (Including No-Shows):**
   $$\text{Arrival Fulfillment Rate} = \frac{\text{COUNT}(\text{access\_outcome} = \text{'SUCCESSFUL\_ACCESS'})}{\text{COUNT}(\text{access\_outcome} \in \{\text{'SUCCESSFUL\_ACCESS'}, \text{'FAILED\_ACCESS'}, \text{'NO\_SHOW'}\})}$$
4. **ML Training Label Integrity Rule:**
   - Reservations with `access_outcome = 'UNKNOWN'` or `'CANCELLED'` are **excluded** from supervised binary access-outcome ground-truth labels (never coerced to `0` or `1`).
