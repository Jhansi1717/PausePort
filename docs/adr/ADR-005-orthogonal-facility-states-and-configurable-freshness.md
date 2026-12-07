# ADR-005: Six Orthogonal Facility States & Configurable Freshness Policies

**Status:** Accepted (Stage B Architecture Baseline)  
**Date:** 2026-12-06

## Context
Early prototypes often collapse "verified by admin", "recently observed", "currently open", "walk-in seats available", "accepts reservations", and "ML predicted availability" into one status badge, misleading users and corrupting ML features. Hardcoded staleness cutoffs also fail across diverse facility types.

## Decision
1. Separate facility state into six independent dimensions in APIs and domain logic: `verification_status`, `information_freshness`, `operating_status`, `walk_in_availability`, `reservation_eligibility`, and `ml_prediction_status`.
2. Store freshness and dispute SLA parameters in a **`freshness_policies`** PostgreSQL table referenced by venues/facilities rather than hardcoding universal thresholds.
3. Independently distinguish **`checked_in_at`** (QR scan) from **`access_outcome`** (`SUCCESSFUL_ACCESS`, `FAILED_ACCESS`, `NO_SHOW`, `CANCELLED`, `UNKNOWN`), preserving `UNKNOWN` rather than imputing unconfirmed check-ins as positive or negative.

## Trade-offs & Consequences
- **Pros:** Eliminates false confidence, protects restroom authorization rules, enables tunable per-category SLAs, and guarantees clean KPI denominators and ML labels.
- **Cons:** Requires richer UI badge design and policy administration endpoints.
