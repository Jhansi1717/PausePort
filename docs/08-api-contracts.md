# PausePort — REST API Contracts & Authorization Matrix (M0 Stage B)

**Base Path:** `/api/v1`  
**Machine-Readable Specification:** `docs/openapi/pauseport-v1.openapi.json` (OpenAPI 3.1.0)  
**Validation Library:** Zod (Node.js API boundaries), Pydantic (Python ML service boundaries)

---

## 1. Global API Conventions

### 1.1 Standard Headers
- `Authorization: Bearer <firebase_id_token>` — Required on all protected endpoints; verified via Firebase Admin SDK before PostgreSQL role/scope lookup.
- `Idempotency-Key: <uuid-or-client-key>` — Required on `POST /api/v1/reservations` (max 128 chars).
- `X-Request-Id: <uuid>` — Accepted or generated per request, echoed in response headers and structured logs.
- `Content-Type: application/json` — Max request body size `100 KB`.

### 1.2 Standard Response & Error Envelopes
All endpoints return JSON envelopes with deterministic shapes:

**Success Envelope:**
```json
{
  "request_id": "req_01J...",
  "data": { ... },
  "meta": { "limit": 20, "offset": 0, "total": 42 }
}
```

**Error Envelope:**
```json
{
  "request_id": "req_01J...",
  "error": {
    "code": "INSUFFICIENT_CAPACITY",
    "message": "No remaining slots in the requested 15-minute buckets.",
    "details": { "pool_id": "...", "conflicting_bucket": "2026-12-07T14:15:00Z" }
  }
}
```

### 1.3 Rate Limiting & Abuse Controls
- Public discovery & NL search: per-IP / per-user sliding window rate limits (stricter limit on Gemini NL search `/discover/nl-search` to control external API cost/quota).
- QR check-in verification: per-staff / per-venue rate limit + audit logging of rejected scans.
- QR rotation: max 3 rotations per reservation (`429 Too Many Requests` / `409` beyond cap).

---

## 2. Endpoint Inventory & Resource-Level Authorization Matrix

| Endpoint | Method | AuthN Required | Authoritative PG Role / Resource Scope | Purpose |
| :--- | :--- | :--- | :--- | :--- |
| `/health` | `GET` | No | Public | Liveness probe (no secrets) |
| `/ready` | `GET` | No | Public | Readiness probe (`SELECT 1` DB check) |
| `/auth/me` | `GET` | Yes | Any authenticated `users` row | Sync/return canonical PG profile, `platform_role`, partner orgs, assigned venues |
| `/discover/facilities` | `GET` | Optional | Public (`VERIFIED`/`ACTIVE` non-synthetic; sensitive restrooms gated) | PostGIS spatial discovery + filters + deterministic weighted ranking |
| `/discover/nl-search` | `POST` | Optional | Public | Gemini structured intent extraction -> Zod validation -> PostGIS query + ranking |
| `/facilities/{facilityId}` | `GET` | Optional | Public (if `VERIFIED` & active) or Owner/Staff/Admin | Full facility detail, 6 orthogonal states, hours, offers, freshness metadata |
| `/facilities/{facilityId}/reports` | `POST` | Yes | Any active user (`CONSUMER`+) | Submit facility inaccuracy report |
| `/reservations` | `POST` | Yes | Authenticated `users` (`Idempotency-Key` required) | Atomic shared-pool reservation + single-use QR issuance |
| `/reservations/me` | `GET` | Yes | `reservation.user_id === req.user.id` | List consumer's own passes |
| `/reservations/{reservationId}` | `GET` | Yes | `reservation.user_id === req.user.id` OR authorized venue staff/owner OR Admin | Get reservation detail + current QR status (never returns raw secret after initial issue/rotation) |
| `/reservations/{reservationId}/rotate-qr` | `POST` | Yes | `reservation.user_id === req.user.id` | Revoke active QR and issue rotated single-use QR secret |
| `/reservations/{reservationId}/cancel` | `POST` | Yes | `reservation.user_id === req.user.id` | Cancel pass prior to check-in/cutoff and release buckets |
| `/reservations/{reservationId}/access-outcome` | `POST` | Yes | Consumer owner OR assigned `VENUE_STAFF` OR `PARTNER_OWNER` | Record `SUCCESSFUL_ACCESS` or `FAILED_ACCESS` (with reason + nearby alternatives on failure) |
| `/partner/organizations` | `POST` | Yes | Any active user (creates org + `OWNER` membership, sets `PARTNER_OWNER` or pending review) | Onboard partner organization |
| `/partner/venues` | `POST` | Yes | Active `partner_memberships` (`OWNER`/`MANAGER`) for `partner_org_id` | Create venue (`PENDING_VERIFICATION`) |
| `/partner/venues/{venueId}/facilities` | `POST` | Yes | Active `partner_memberships` owning `:venueId` | Create facility, amenities, hours |
| `/partner/facilities/{facilityId}/capacity-pools` | `POST` | Yes | Active `partner_memberships` owning facility's venue | Create/update shared capacity pool |
| `/partner/facilities/{facilityId}/offers` | `POST` | Yes | Active `partner_memberships` owning facility's venue | Create 15/30/60-min `FREE`/`PAY_AT_VENUE` offer bound to shared pool |
| `/partner/venues/{venueId}/staff` | `POST` | Yes | Active `partner_memberships` owning `:venueId` | Assign/revoke `VENUE_STAFF` for `:venueId` |
| `/partner/facilities/{facilityId}/observations` | `POST` | Yes | Active `venue_staff_assignments` for facility's venue OR owning `partner_memberships` OR `ADMIN` | Log walk-in availability/occupancy observation |
| `/partner/venues/{venueId}/reservations` | `GET` | Yes | Active `venue_staff_assignments` for `:venueId` OR owning `partner_memberships` | View venue reservation queue (masked consumer PII) |
| `/partner/venues/{venueId}/check-in` | `POST` | Yes | Active `venue_staff_assignments` for `:venueId` OR owning `partner_memberships` | Atomic single-use QR verification (`CONFIRMED` -> `CHECKED_IN`) |
| `/admin/facilities/{facilityId}/verify` | `POST` | Yes | `platform_role === 'ADMIN'` | Verify/reject/suspend facility and independently toggle `restroom_authorized` / `restroom_verified` |
| `/admin/reports` | `GET` | Yes | `platform_role === 'ADMIN'` | Moderation queue for reports & failed access |
| `/admin/reports/{reportId}/resolve` | `POST` | Yes | `platform_role === 'ADMIN'` | Resolve/dismiss report with audit notes |
| `/admin/freshness-policies` | `GET`, `PUT` | Yes | `platform_role === 'ADMIN'` | Inspect and configure freshness policy thresholds |
| `/admin/audit-logs` | `GET` | Yes | `platform_role === 'ADMIN'` | Query immutable audit trail |

---

## 3. Internal Python ML Service Contract (Node.js $\leftrightarrow$ FastAPI)

- **Endpoint:** `POST /internal/v1/predict/availability`
- **Auth:** Cloud Run OIDC ID token (`Authorization: Bearer <oidc_token>`) in Cloud Run; explicit `X-Internal-Service-Token` in local external testing.
- **Request Payload (Pydantic validated):** `facility_id`, `target_arrival_at`, `duration_minutes`, `capacity_pool_snapshot`, `latest_observation`, `recent_reservation_counts`, `operating_status`.
- **Response Payload:**
  - `ml_prediction_status`: `'AVAILABLE' | 'UNAVAILABLE_INSUFFICIENT_DATA' | 'UNAVAILABLE_NO_APPROVED_MODEL'`
  - `predicted_usability_probability`: `number | null` (`null` whenever status != `AVAILABLE`)
  - `model_version`: `string | null`
  - `top_shap_factors`: `Array<{ feature: string, contribution: number }> | null`
- **Resilience:** Node.js enforces a strict timeout (e.g., `800 ms`). On timeout or 5xx, Node.js assigns `ml_prediction_status = 'UNAVAILABLE_SERVICE_DOWN'`, logs to `availability_prediction_logs`, and returns discovery results normally.

---

## 4. Facility Discovery Item Response Contract (6 Orthogonal States)

Every facility item in `/discover/facilities`, `/discover/nl-search`, and `/facilities/{id}` returns:
```json
{
  "id": "uuid",
  "venue_id": "uuid",
  "name": "Quiet Study Mezzanine",
  "ownership_type": "PARTNER",
  "distance_meters": 240,
  "states": {
    "verification_status": "VERIFIED",
    "information_freshness": "FRESH",
    "operating_status": "OPEN",
    "walk_in_availability": "LIMITED",
    "reservation_eligibility": "ELIGIBLE",
    "ml_prediction_status": "UNAVAILABLE_INSUFFICIENT_DATA"
  },
  "freshness_meta": {
    "policy_key": "PARTNER_STUDY_SPACE",
    "last_static_verified_at": "2026-12-01T10:00:00Z",
    "last_observation_at": "2026-12-06T17:45:00Z",
    "verification_source": "ADMIN_AUDIT"
  },
  "amenities": ["SEATING", "CHARGING", "WIFI"],
  "restroom_disclosure": {
    "listed": false,
    "reason": "NOT_AUTHORIZED_OR_UNVERIFIED"
  },
  "ml_prediction": {
    "probability": null,
    "model_version": null
  },
  "offers": [
    {
      "id": "uuid",
      "capacity_pool_id": "uuid",
      "duration_minutes": 30,
      "pricing_model": "PAY_AT_VENUE",
      "price_minor_units": 300,
      "currency_code": "USD"
    }
  ]
}
```
