-- ============================================================================
-- PausePort — Proposed PostgreSQL 15/16 + PostGIS Schema Blueprint (M0 Stage B)
-- STATUS: PROPOSED ARCHITECTURE BLUEPRINT — NOT EXECUTED
-- Target Migration Splits:
--   M1: Extensions, users, partner_organizations, launch_clusters, freshness_policies, audit_logs
--   M2: venues, venue_staff_assignments, facilities, amenities, hours, capacity_pools, offers, observations, verification_events
--   M4: capacity_buckets, idempotency_keys, reservations, reservation_qr_tokens, reservation_events, access_outcome_events, facility_reports
--   M5: availability_prediction_logs
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto;
CREATE EXTENSION IF NOT EXISTS postgis;

-- ----------------------------------------------------------------------------
-- 1. IDENTITY, TENANCY & AUTHORITATIVE RBAC (PostgreSQL Authoritative)
-- ----------------------------------------------------------------------------

CREATE TABLE users (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    firebase_uid        TEXT NOT NULL UNIQUE,
    email               TEXT,
    display_name        TEXT,
    platform_role       TEXT NOT NULL DEFAULT 'CONSUMER'
                        CHECK (platform_role IN ('CONSUMER', 'PARTNER_OWNER', 'ADMIN')),
    is_active           BOOLEAN NOT NULL DEFAULT TRUE,
    created_at          TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at          TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE partner_organizations (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name                TEXT NOT NULL,
    legal_name          TEXT,
    contact_email       TEXT NOT NULL,
    verification_status TEXT NOT NULL DEFAULT 'PENDING_VERIFICATION'
                        CHECK (verification_status IN ('PENDING_VERIFICATION', 'VERIFIED', 'REJECTED', 'SUSPENDED')),
    created_by_user_id  UUID NOT NULL REFERENCES users(id),
    created_at          TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at          TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE partner_memberships (
    partner_org_id      UUID NOT NULL REFERENCES partner_organizations(id) ON DELETE CASCADE,
    user_id             UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    org_role            TEXT NOT NULL CHECK (org_role IN ('OWNER', 'MANAGER')),
    is_active           BOOLEAN NOT NULL DEFAULT TRUE,
    created_at          TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (partner_org_id, user_id)
);

-- ----------------------------------------------------------------------------
-- 2. GEOGRAPHY & CONFIGURABLE FRESHNESS POLICIES
-- ----------------------------------------------------------------------------

CREATE TABLE launch_clusters (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    slug                TEXT NOT NULL UNIQUE,
    name                TEXT NOT NULL,
    boundary            GEOGRAPHY(Polygon, 4326) NOT NULL,
    center_point        GEOGRAPHY(Point, 4326) NOT NULL,
    default_radius_m    INTEGER NOT NULL DEFAULT 1000 CHECK (default_radius_m BETWEEN 100 AND 10000),
    is_active           BOOLEAN NOT NULL DEFAULT FALSE,
    created_at          TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_launch_clusters_boundary_gist ON launch_clusters USING GIST (boundary);

CREATE TABLE freshness_policies (
    id                          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    policy_key                  TEXT NOT NULL UNIQUE,
    description                 TEXT NOT NULL,
    static_aging_after_hours    INTEGER NOT NULL CHECK (static_aging_after_hours > 0),
    static_stale_after_hours    INTEGER NOT NULL CHECK (static_stale_after_hours > static_aging_after_hours),
    live_fresh_ttl_minutes      INTEGER NOT NULL CHECK (live_fresh_ttl_minutes > 0),
    live_aging_ttl_minutes      INTEGER NOT NULL CHECK (live_aging_ttl_minutes > live_fresh_ttl_minutes),
    live_stale_ttl_minutes      INTEGER NOT NULL CHECK (live_stale_ttl_minutes >= live_aging_ttl_minutes),
    dispute_report_threshold    INTEGER NOT NULL DEFAULT 2 CHECK (dispute_report_threshold >= 1),
    is_default_public           BOOLEAN NOT NULL DEFAULT FALSE,
    is_default_partner          BOOLEAN NOT NULL DEFAULT FALSE,
    updated_by_user_id          UUID REFERENCES users(id),
    created_at                  TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at                  TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ----------------------------------------------------------------------------
-- 3. VENUES, STAFF ASSIGNMENTS, FACILITIES & HOURS
-- ----------------------------------------------------------------------------

CREATE TABLE venues (
    id                      UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    partner_org_id          UUID REFERENCES partner_organizations(id),
    launch_cluster_id       UUID REFERENCES launch_clusters(id),
    freshness_policy_id     UUID NOT NULL REFERENCES freshness_policies(id),
    ownership_type          TEXT NOT NULL CHECK (ownership_type IN ('PUBLIC', 'PARTNER')),
    name                    TEXT NOT NULL,
    address_line            TEXT NOT NULL,
    city                    TEXT NOT NULL,
    postal_code             TEXT,
    timezone                TEXT NOT NULL, -- IANA tz e.g. 'America/Los_Angeles'
    location                GEOGRAPHY(Point, 4326) NOT NULL,
    verification_status     TEXT NOT NULL DEFAULT 'PENDING_VERIFICATION'
                            CHECK (verification_status IN ('UNVERIFIED', 'PENDING_VERIFICATION', 'VERIFIED', 'REJECTED', 'SUSPENDED')),
    is_temporarily_closed   BOOLEAN NOT NULL DEFAULT FALSE,
    is_synthetic_fixture    BOOLEAN NOT NULL DEFAULT FALSE,
    created_at              TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at              TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK (
        (ownership_type = 'PUBLIC' AND partner_org_id IS NULL) OR
        (ownership_type = 'PARTNER' AND partner_org_id IS NOT NULL)
    )
);

CREATE INDEX idx_venues_location_gist ON venues USING GIST (location);
CREATE INDEX idx_venues_verification_ownership ON venues (verification_status, ownership_type) WHERE is_synthetic_fixture = FALSE;

CREATE TABLE venue_staff_assignments (
    venue_id            UUID NOT NULL REFERENCES venues(id) ON DELETE CASCADE,
    user_id             UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    assigned_by_user_id UUID NOT NULL REFERENCES users(id),
    is_active           BOOLEAN NOT NULL DEFAULT TRUE,
    assigned_at         TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    revoked_at          TIMESTAMPTZ,
    PRIMARY KEY (venue_id, user_id)
);

CREATE INDEX idx_venue_staff_active_user ON venue_staff_assignments (user_id) WHERE is_active = TRUE;

CREATE TABLE facilities (
    id                          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    venue_id                    UUID NOT NULL REFERENCES venues(id) ON DELETE CASCADE,
    freshness_policy_id         UUID REFERENCES freshness_policies(id), -- optional override
    name                        TEXT NOT NULL,
    facility_type               TEXT NOT NULL CHECK (facility_type IN ('SEATING_ZONE', 'STUDY_POD', 'CAFE_TABLE', 'WATER_STATION', 'PUBLIC_RESTROOM', 'MULTI_AMENITY')),
    access_rules_summary        TEXT NOT NULL,
    is_quiet_zone               BOOLEAN NOT NULL DEFAULT FALSE,
    is_step_free                BOOLEAN NOT NULL DEFAULT FALSE,
    -- Restroom visibility strictly gated by BOTH explicit authorization & verification
    restroom_authorized         BOOLEAN NOT NULL DEFAULT FALSE,
    restroom_verified           BOOLEAN NOT NULL DEFAULT FALSE,
    verification_status         TEXT NOT NULL DEFAULT 'PENDING_VERIFICATION'
                                CHECK (verification_status IN ('UNVERIFIED', 'PENDING_VERIFICATION', 'VERIFIED', 'REJECTED', 'SUSPENDED')),
    verification_source         TEXT NOT NULL DEFAULT 'SYSTEM'
                                CHECK (verification_source IN ('ADMIN_AUDIT', 'PARTNER_SUBMISSION', 'PUBLIC_RECORD', 'SYSTEM')),
    last_static_verified_at     TIMESTAMPTZ,
    last_observation_at         TIMESTAMPTZ,
    latest_walk_in_status       TEXT NOT NULL DEFAULT 'UNKNOWN'
                                CHECK (latest_walk_in_status IN ('AVAILABLE', 'LIMITED', 'FULL', 'CLOSED', 'UNKNOWN')),
    quality_score_baseline      NUMERIC(4,3) CHECK (quality_score_baseline BETWEEN 0 AND 1),
    is_active                   BOOLEAN NOT NULL DEFAULT TRUE,
    is_synthetic_fixture        BOOLEAN NOT NULL DEFAULT FALSE,
    created_at                  TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at                  TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK ((restroom_verified = FALSE) OR (restroom_authorized = TRUE))
);

CREATE INDEX idx_facilities_venue ON facilities (venue_id, verification_status) WHERE is_active = TRUE;

CREATE TABLE facility_amenities (
    facility_id         UUID NOT NULL REFERENCES facilities(id) ON DELETE CASCADE,
    amenity_code        TEXT NOT NULL CHECK (amenity_code IN ('SEATING', 'CHARGING', 'DRINKING_WATER', 'WIFI', 'RESTROOM')),
    details             TEXT,
    verified_at         TIMESTAMPTZ,
    PRIMARY KEY (facility_id, amenity_code)
);

CREATE TABLE facility_operating_hours (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    facility_id         UUID NOT NULL REFERENCES facilities(id) ON DELETE CASCADE,
    day_of_week         SMALLINT NOT NULL CHECK (day_of_week BETWEEN 0 AND 6), -- 0 = Sunday
    open_time           TIME NOT NULL,
    close_time          TIME NOT NULL,
    CHECK (close_time > open_time),
    UNIQUE (facility_id, day_of_week, open_time)
);

CREATE TABLE venue_hour_overrides (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    venue_id            UUID NOT NULL REFERENCES venues(id) ON DELETE CASCADE,
    starts_at           TIMESTAMPTZ NOT NULL,
    ends_at             TIMESTAMPTZ NOT NULL,
    override_status     TEXT NOT NULL CHECK (override_status IN ('OPEN', 'CLOSED', 'TEMPORARILY_CLOSED')),
    reason              TEXT,
    created_by_user_id  UUID NOT NULL REFERENCES users(id),
    created_at          TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK (ends_at > starts_at)
);

-- ----------------------------------------------------------------------------
-- 4. SHARED CAPACITY POOLS, OFFERS & ATOMIC 15-MIN BUCKETS
-- ----------------------------------------------------------------------------

CREATE TABLE capacity_pools (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    facility_id         UUID NOT NULL REFERENCES facilities(id) ON DELETE CASCADE,
    name                TEXT NOT NULL,
    default_capacity    INTEGER NOT NULL CHECK (default_capacity >= 0 AND default_capacity <= 500),
    is_active           BOOLEAN NOT NULL DEFAULT TRUE,
    created_at          TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at          TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_capacity_pools_facility ON capacity_pools (facility_id) WHERE is_active = TRUE;

CREATE TABLE access_offers (
    id                      UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    facility_id             UUID NOT NULL REFERENCES facilities(id) ON DELETE CASCADE,
    capacity_pool_id        UUID NOT NULL REFERENCES capacity_pools(id),
    title                   TEXT NOT NULL,
    duration_minutes        SMALLINT NOT NULL CHECK (duration_minutes IN (15, 30, 60)),
    bucket_count            SMALLINT GENERATED ALWAYS AS (duration_minutes / 15) STORED,
    pricing_model           TEXT NOT NULL CHECK (pricing_model IN ('FREE', 'PAY_AT_VENUE')),
    price_minor_units       INTEGER NOT NULL DEFAULT 0 CHECK (price_minor_units >= 0),
    currency_code           CHAR(3) NOT NULL DEFAULT 'USD',
    inclusions_text         TEXT NOT NULL,
    restrictions_text       TEXT NOT NULL,
    early_checkin_minutes   SMALLINT NOT NULL DEFAULT 5 CHECK (early_checkin_minutes BETWEEN 0 AND 15),
    arrival_grace_minutes   SMALLINT NOT NULL DEFAULT 10 CHECK (arrival_grace_minutes BETWEEN 1 AND 30),
    is_active               BOOLEAN NOT NULL DEFAULT TRUE,
    created_at              TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at              TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK (
        (pricing_model = 'FREE' AND price_minor_units = 0) OR
        (pricing_model = 'PAY_AT_VENUE' AND price_minor_units >= 0)
    )
);

CREATE INDEX idx_access_offers_facility_active ON access_offers (facility_id, duration_minutes) WHERE is_active = TRUE;

CREATE TABLE capacity_buckets (
    capacity_pool_id    UUID NOT NULL REFERENCES capacity_pools(id) ON DELETE CASCADE,
    bucket_start_utc    TIMESTAMPTZ NOT NULL,
    effective_capacity  INTEGER NOT NULL CHECK (effective_capacity >= 0),
    reserved_count      INTEGER NOT NULL DEFAULT 0,
    updated_at          TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (capacity_pool_id, bucket_start_utc),
    CHECK (reserved_count >= 0 AND reserved_count <= effective_capacity),
    -- Enforce exact 15-minute alignment in UTC (:00, :15, :30, :45, 00s)
    CHECK (
        EXTRACT(SECOND FROM bucket_start_utc AT TIME ZONE 'UTC') = 0 AND
        MOD(EXTRACT(MINUTE FROM bucket_start_utc AT TIME ZONE 'UTC')::INTEGER, 15) = 0
    )
);

-- ----------------------------------------------------------------------------
-- 5. RESERVATIONS, IDEMPOTENCY, HASHED QR TOKENS & OUTCOMES
-- ----------------------------------------------------------------------------

CREATE TABLE idempotency_keys (
    user_id             UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    endpoint            TEXT NOT NULL,
    idempotency_key     TEXT NOT NULL,
    request_payload_hash CHAR(64) NOT NULL,
    response_status     SMALLINT,
    response_body       JSONB,
    created_at          TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    expires_at          TIMESTAMPTZ NOT NULL,
    PRIMARY KEY (user_id, endpoint, idempotency_key)
);

CREATE TABLE reservations (
    id                      UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id                 UUID NOT NULL REFERENCES users(id),
    venue_id                UUID NOT NULL REFERENCES venues(id),
    facility_id             UUID NOT NULL REFERENCES facilities(id),
    access_offer_id         UUID NOT NULL REFERENCES access_offers(id),
    capacity_pool_id        UUID NOT NULL REFERENCES capacity_pools(id),
    start_at                TIMESTAMPTZ NOT NULL,
    end_at                  TIMESTAMPTZ NOT NULL,
    bucket_count            SMALLINT NOT NULL CHECK (bucket_count IN (1, 2, 4)),
    grace_expires_at        TIMESTAMPTZ NOT NULL,
    pricing_model_snapshot  TEXT NOT NULL CHECK (pricing_model_snapshot IN ('FREE', 'PAY_AT_VENUE')),
    price_minor_snapshot    INTEGER NOT NULL CHECK (price_minor_snapshot >= 0),
    currency_snapshot       CHAR(3) NOT NULL,
    status                  TEXT NOT NULL DEFAULT 'CONFIRMED'
                            CHECK (status IN ('CONFIRMED', 'CHECKED_IN', 'CANCELLED_BY_USER', 'CANCELLED_BY_PARTNER', 'EXPIRED', 'NO_SHOW')),
    access_outcome          TEXT NOT NULL DEFAULT 'UNKNOWN'
                            CHECK (access_outcome IN ('UNKNOWN', 'SUCCESSFUL_ACCESS', 'FAILED_ACCESS', 'NO_SHOW', 'CANCELLED')),
    checked_in_at           TIMESTAMPTZ,
    checked_in_by_user_id   UUID REFERENCES users(id),
    cancelled_at            TIMESTAMPTZ,
    is_synthetic_fixture    BOOLEAN NOT NULL DEFAULT FALSE,
    created_at              TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at              TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK (end_at = start_at + (bucket_count * INTERVAL '15 minutes')),
    CHECK (grace_expires_at <= end_at AND grace_expires_at > start_at)
);

CREATE INDEX idx_reservations_user_active ON reservations (user_id, start_at, end_at)
    WHERE status IN ('CONFIRMED', 'CHECKED_IN');
CREATE INDEX idx_reservations_venue_queue ON reservations (venue_id, start_at, status);

CREATE TABLE reservation_qr_tokens (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    reservation_id      UUID NOT NULL REFERENCES reservations(id) ON DELETE CASCADE,
    venue_id            UUID NOT NULL REFERENCES venues(id),
    token_hash          CHAR(64) NOT NULL UNIQUE, -- HMAC-SHA256 hex digest; raw token never stored
    rotation_seq        INTEGER NOT NULL DEFAULT 1 CHECK (rotation_seq >= 1),
    status              TEXT NOT NULL DEFAULT 'ACTIVE'
                        CHECK (status IN ('ACTIVE', 'REVOKED', 'CONSUMED', 'EXPIRED')),
    valid_from          TIMESTAMPTZ NOT NULL,
    expires_at          TIMESTAMPTZ NOT NULL,
    consumed_at         TIMESTAMPTZ,
    consumed_by_user_id UUID REFERENCES users(id),
    revoked_at          TIMESTAMPTZ,
    created_at          TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK (expires_at > valid_from)
);

-- Guarantees at most ONE active QR credential per reservation at any time
CREATE UNIQUE INDEX idx_qr_single_active_per_reservation
    ON reservation_qr_tokens (reservation_id) WHERE status = 'ACTIVE';

-- ----------------------------------------------------------------------------
-- 6. IMMUTABLE OPERATIONAL EVENTS, OBSERVATIONS, MODERATION & AUDIT LOGS
-- ----------------------------------------------------------------------------

CREATE TABLE reservation_events (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    reservation_id      UUID NOT NULL REFERENCES reservations(id) ON DELETE CASCADE,
    event_type          TEXT NOT NULL CHECK (event_type IN (
                            'RESERVATION_CREATED', 'QR_ISSUED', 'QR_ROTATED',
                            'QR_SCAN_REJECTED', 'QR_CHECKED_IN',
                            'CANCELLED_BY_USER', 'CANCELLED_BY_PARTNER',
                            'EXPIRED', 'MARKED_NO_SHOW', 'FAILED_ACCESS_REPORTED', 'ACCESS_CONFIRMED'
                        )),
    actor_user_id       UUID REFERENCES users(id),
    metadata            JSONB NOT NULL DEFAULT '{}'::jsonb,
    occurred_at         TIMESTAMPTZ NOT NULL,
    recorded_at         TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_reservation_events_res_time ON reservation_events (reservation_id, occurred_at);

CREATE TABLE access_outcome_events (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    reservation_id      UUID NOT NULL REFERENCES reservations(id) ON DELETE CASCADE,
    facility_id         UUID NOT NULL REFERENCES facilities(id),
    outcome             TEXT NOT NULL CHECK (outcome IN ('SUCCESSFUL_ACCESS', 'FAILED_ACCESS', 'NO_SHOW', 'UNKNOWN')),
    failure_reason      TEXT CHECK (failure_reason IN ('FULL', 'CLOSED', 'STAFF_DENIED', 'AMENITY_BROKEN', 'OTHER')),
    reported_by_role    TEXT NOT NULL CHECK (reported_by_role IN ('CONSUMER', 'VENUE_STAFF', 'PARTNER_OWNER', 'ADMIN', 'SYSTEM')),
    actor_user_id       UUID REFERENCES users(id),
    notes               TEXT,
    occurred_at         TIMESTAMPTZ NOT NULL,
    recorded_at         TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    is_synthetic_fixture BOOLEAN NOT NULL DEFAULT FALSE
);

CREATE INDEX idx_access_outcomes_facility_time ON access_outcome_events (facility_id, occurred_at);

CREATE TABLE facility_observations (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    facility_id         UUID NOT NULL REFERENCES facilities(id) ON DELETE CASCADE,
    walk_in_status      TEXT NOT NULL CHECK (walk_in_status IN ('AVAILABLE', 'LIMITED', 'FULL', 'CLOSED')),
    occupied_count      INTEGER CHECK (occupied_count >= 0),
    total_count         INTEGER CHECK (total_count > 0),
    source_type         TEXT NOT NULL CHECK (source_type IN ('PARTNER_STAFF', 'PARTNER_OWNER', 'ADMIN_FIELD_CHECK')),
    observer_user_id    UUID NOT NULL REFERENCES users(id),
    notes               TEXT,
    observed_at         TIMESTAMPTZ NOT NULL,
    recorded_at         TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    is_synthetic_fixture BOOLEAN NOT NULL DEFAULT FALSE,
    CHECK (occupied_count IS NULL OR total_count IS NULL OR occupied_count <= total_count)
);

CREATE INDEX idx_facility_observations_pit ON facility_observations (facility_id, observed_at DESC, recorded_at DESC);

CREATE TABLE facility_verification_events (
    id                      UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    facility_id             UUID NOT NULL REFERENCES facilities(id) ON DELETE CASCADE,
    event_type              TEXT NOT NULL CHECK (event_type IN ('STATIC_VERIFICATION', 'RESTROOM_AUTH_CHANGE', 'STATUS_SUSPENDED', 'STATUS_REACTIVATED')),
    previous_status         TEXT,
    new_status              TEXT NOT NULL,
    restroom_authorized     BOOLEAN,
    restroom_verified       BOOLEAN,
    actor_user_id           UUID NOT NULL REFERENCES users(id),
    verification_notes      TEXT NOT NULL,
    effective_at            TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    recorded_at             TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE facility_reports (
    id                      UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    facility_id             UUID NOT NULL REFERENCES facilities(id) ON DELETE CASCADE,
    reporter_user_id        UUID NOT NULL REFERENCES users(id),
    report_type             TEXT NOT NULL CHECK (report_type IN ('WRONG_HOURS', 'AMENITY_MISSING', 'CLOSED_UNEXPECTEDLY', 'RESTROOM_UNAUTHORIZED_OR_CLOSED', 'INACCURATE_RULES', 'OTHER')),
    description             TEXT NOT NULL,
    moderation_status       TEXT NOT NULL DEFAULT 'OPEN' CHECK (moderation_status IN ('OPEN', 'CORROBORATED', 'RESOLVED', 'DISMISSED')),
    resolved_by_user_id     UUID REFERENCES users(id),
    resolution_notes        TEXT,
    created_at              TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    resolved_at             TIMESTAMPTZ
);

CREATE INDEX idx_facility_reports_queue ON facility_reports (moderation_status, created_at);

CREATE TABLE audit_logs (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    actor_user_id       UUID REFERENCES users(id),
    actor_role          TEXT NOT NULL,
    action              TEXT NOT NULL,
    target_type         TEXT NOT NULL,
    target_id           UUID,
    request_id          TEXT,
    metadata            JSONB NOT NULL DEFAULT '{}'::jsonb,
    created_at          TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_audit_logs_target_time ON audit_logs (target_type, target_id, created_at DESC);

-- ----------------------------------------------------------------------------
-- 7. ML PREDICTION LOGGING (Anti-Leakage Snapshot)
-- ----------------------------------------------------------------------------

CREATE TABLE availability_prediction_logs (
    id                      UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    facility_id             UUID NOT NULL REFERENCES facilities(id),
    request_id              TEXT NOT NULL,
    prediction_status       TEXT NOT NULL CHECK (prediction_status IN (
                                'AVAILABLE', 'UNAVAILABLE_INSUFFICIENT_DATA',
                                'UNAVAILABLE_NO_APPROVED_MODEL', 'UNAVAILABLE_SERVICE_DOWN', 'NOT_APPLICABLE'
                            )),
    predicted_probability   NUMERIC(5,4) CHECK (predicted_probability BETWEEN 0 AND 1),
    model_version           TEXT,
    feature_snapshot        JSONB,
    target_arrival_at       TIMESTAMPTZ NOT NULL,
    predicted_at            TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
