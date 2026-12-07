# ADR-003: Shared Capacity Pools & Atomic 15-Minute Inventory Buckets

**Status:** Accepted (Stage B Architecture Baseline)  
**Date:** 2026-12-06

## Context
A facility can simultaneously offer 15-, 30-, and 60-minute passes sharing the same physical seating/micro-stop capacity. Independent counters per offer would permit overbooking across overlapping intervals, while unbounded range scans under high concurrency risk race conditions or deadlocks.

## Decision
1. Model physical inventory in **`capacity_pools`** per facility/zone and bind multiple `access_offers` (15/30/60 min) to a shared `capacity_pool_id`.
2. Partition inventory into aligned 15-minute UTC **`capacity_buckets`** (`bucket_count` = 1, 2, or 4 consecutive buckets), guarded by `CHECK (reserved_count >= 0 AND reserved_count <= effective_capacity)`.
3. Enforce a global deterministic lock order in transactions: `idempotency_keys` $\rightarrow$ `users FOR UPDATE` (per-user overlap check) $\rightarrow$ `capacity_buckets ORDER BY bucket_start_utc ASC FOR UPDATE`.

## Trade-offs & Consequences
- **Pros:** Eliminates cross-duration overbooking, enforces database-level invariants, prevents deadlocks via ascending lock order, and cleanly supports partial bucket release on early cancellation/expiry.
- **Cons:** Requires atomic bucket upsert (`ON CONFLICT DO NOTHING`) prior to locking and aligns pass start times to 15-minute boundaries (or explicit slot grid).
