# ADR-002: Firebase Identity with PostgreSQL-Authoritative RBAC & Resource Authorization

**Status:** Accepted (Stage B Architecture Baseline)  
**Date:** 2026-12-06

## Context
PausePort supports Consumers, Partner Owners, Venue Staff (scoped to specific `venue_id`s), and Admins. Firebase ID tokens carry custom claims cached up to 1 hour, whereas staff revocations, venue ownership transfers, and user suspensions must take effect immediately alongside transactional foreign keys.

## Decision
1. Use **Firebase Authentication** strictly for **identity verification** (server-side `firebase-admin` `verifyIdToken()`).
2. Store authoritative roles and scopes in **PostgreSQL** (`users.platform_role`, `partner_memberships`, `venue_staff_assignments`).
3. Enforce role and resource-level ownership checks in Node.js on every protected endpoint directly against PostgreSQL.

## Trade-offs & Consequences
- **Pros:** Immediate revocation of staff/partner access; referential integrity between actors, venues, and audit logs; zero Firestore dependency.
- **Cons:** Adds a fast indexed PostgreSQL lookup per authenticated request.
