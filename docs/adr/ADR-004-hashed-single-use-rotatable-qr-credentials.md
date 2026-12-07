# ADR-004: Hashed, Rotatable, Expiring, Single-Use QR Credentials

**Status:** Accepted (Stage B Architecture Baseline)  
**Date:** 2026-12-06

## Context
QR codes are presented at physical venues and could be screenshotted, forwarded, scanned twice concurrently, or scanned at the wrong venue. Storing raw reusable tokens in the database creates an exposure risk.

## Decision
1. Issue 256-bit CSPRNG opaque tokens (`pp_qr_v1.<secret>`), returning the raw secret **once** on creation or rotation.
2. Persist only `HMAC-SHA256(QR_HMAC_SECRET, raw_token)` in `reservation_qr_tokens.token_hash` (enabling O(1) indexed lookup without plaintext storage).
3. Enforce at most one active credential per reservation via partial unique index `UNIQUE (reservation_id) WHERE status = 'ACTIVE'`. Rotation atomically revokes the prior active token and issues a replacement.
4. Claim tokens atomically in PostgreSQL (`UPDATE ... WHERE token_hash = $1 AND venue_id = $2 AND status = 'ACTIVE' AND valid_from <= NOW() AND expires_at >= NOW()`) and log rejected attempts.

## Trade-offs & Consequences
- **Pros:** Strong replay protection, immediate rotation revocation, zero plaintext QR secret persistence, and venue-bound validation.
- **Cons:** Consumer client must retain/render the returned QR secret in session/secure view (or trigger `/rotate-qr` if cleared/re-opened on another device).
