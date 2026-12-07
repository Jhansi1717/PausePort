# PausePort — Project Overview

**Tagline:** Find a better place to pause.  
**Category:** AI-Powered Urban Micro-Stop Discovery, Reservation, and Intelligent Access Platform  
**Status:** M0 Stage B (Stage A Conditionally Approved — Refinements Applied)

---

## 1. Mission and Core Product Principle

PausePort makes everyday physical facilities easier to discover, verify, and access through one trusted network. Rather than acting as a generic amenity directory, map wrapper, chatbot, or speculative reservation demo, PausePort answers three practical questions for short-duration urban stops:

1. **Where can I find a suitable facility?** (PausePort Discover)
2. **Can I realistically access it when I arrive?** (Freshness verification + data-backed availability intelligence)
3. **Can I reserve and use it without unnecessary inconvenience?** (PausePort Pass)

---

## 2. Product Pillars

### PausePort Discover
- Discover public and partner-provided facilities within a compact geographic area.
- Filter by required and optional amenities (seating, charging, drinking water, Wi-Fi, and explicitly authorized restrooms), distance, duration, price, and accessibility attributes.
- Surface access conditions, operating hours, information provenance, and last-verified timestamps.
- Explicitly distinguish **verified**, **stale**, **unverified**, and **unavailable** data states.
- Allow users to report inaccurate or unsuitable facility information.
- **Boundary:** Public or discovery-only facilities are never automatically reservable.

### PausePort Pass
- Reserve partner-authorized short-duration passes (**15**, **30**, or **60** minutes).
- Display transparent pricing, inclusions, and restrictions prior to booking (`FREE` or `PAY_AT_VENUE` only in MVP).
- Issue cryptographically secure, expiring, single-use QR credentials validated by authorized venue staff.
- Support policy-governed cancellations, failed-access reporting, and structured alternative suggestions without promising unauthorized refunds or guaranteed replacements.
- **Boundary:** No platform-collected payments, wallets, escrow, or merchant settlements in the initial release.

### Operational Portals (Unified React Web Application)
- **Consumer Experience:** Discovery, natural-language search, map/list view, pass booking, QR pass display, cancellation, and issue/failed-access reporting.
- **Partner Portal:** Organization and venue management, facility/amenity/rule configuration, operating hours, offer and capacity management, real-time availability/occupancy observation logging, reservation queue, QR check-in verification, access outcome recording, and real-data-backed operational analytics.
- **Admin Portal:** Partner and venue verification, facility moderation, issue queue resolution, audit log inspection, access-policy enforcement, and data quality monitoring.

---

## 3. Target Users and Actors

| Actor | Description | Primary Capabilities |
| :--- | :--- | :--- |
| **Consumer** | Students, commuters, professionals, and travellers seeking verified short stops. | Discover facilities, run NL/structured searches, inspect freshness, book 15/30/60-min passes, present QR codes, cancel passes, report failed access or bad data. |
| **Partner Organization Owner** | Cafe, independent business, study space, or facility operator owning one or more venues. | Register/manage organization and venues, invite/manage venue staff, define facilities, amenities, hours, capacity, and offers, view partner analytics. |
| **Authorized Venue Staff** | On-site staff scoped to specific assigned venues. | Log occupancy/availability observations, verify consumer QR passes at check-in, record successful or failed access outcomes, view venue reservation queue. |
| **Platform Administrator** | PausePort trust, safety, and operations administrator. | Verify/suspend partners and venues, moderate facility details and restroom authorizations, manage issue reports, enforce policies, inspect audit logs and data quality. |

---

## 4. Frozen Technology Baseline

The following technology stack and architectural boundaries are frozen and must not be silently replaced:

- **Frontend:** React, TypeScript, Tailwind CSS, React Router, MapLibre GL JS (tile and routing providers kept behind configurable integrations).
- **Main Application Backend:** Node.js, TypeScript, Express.js, Zod, `node-postgres` (`pg`), SQL migrations (modular monolith owning all business logic, RBAC, transactions, and orchestration).
- **Authentication:** Firebase Authentication + Firebase Admin SDK for server-side ID token verification; authorization enforced independently by Node.js.
- **Primary Database:** PostgreSQL + PostGIS (targeting Cloud SQL for PostgreSQL) as the single transactional and spatial source of truth. Firestore is not used as the primary database.
- **Generative AI:** Google Gemini API (`@google/genai`), server-side only, structured JSON output validated by Zod, paired exclusively with deterministic PostgreSQL/PostGIS queries.
- **Python AI/ML Service:** Separate Python FastAPI service using Pydantic, Pandas, NumPy, Scikit-learn, XGBoost, SHAP, MLflow, Docker, and Google Cloud Storage for model artifacts. Communicates with Node.js via authenticated internal HTTP.
- **Testing:** Vitest (frontend and Node.js), Pytest (Python ML service), Playwright (E2E browser tests).
- **Deployment Target:** GitHub (source of truth), Google Cloud Run (Node.js app + Python ML service), Cloud SQL for PostgreSQL, Google Cloud Storage.

### 4.1 Development Platform & Execution Boundaries
- **Primary Development Environment:** Google AI Studio Build Mode implements the React frontend, Node.js/Express backend, authentication integration, PostgreSQL/PostGIS logic, reservations, partner/admin workflows, and Gemini integration wherever runtime capabilities permit.
- **Independent Python ML Service:** Maintained as a separate component (`ml/` with FastAPI, Pandas, NumPy, Scikit-learn, XGBoost, SHAP, MLflow, Pytest, and Docker packaging) designed for execution and deployment in an external local or Cloud Run Python environment. Trained ML is never replaced by Gemini-generated predictions, and the Node.js app surfaces an explicit `UNAVAILABLE` / `UNKNOWN` prediction state until a validated inference service is operational.
- **Source of Truth & Paid Infrastructure:** GitHub serves as the version-controlled source of truth for the complete project. No paid cloud services are provisioned without explicit user approval.
- **Evidence Classification Standard:** All milestone reports must explicitly distinguish between:
  1. **Generated code** (written to repository)
  2. **Executed code** (actually run in runtime)
  3. **Tested functionality** (verified by passing automated tests)
  4. **Configured integrations** (real credentials/services wired)
  5. **Deployed services** (live on target cloud environment)
  6. **Validated real-world functionality** (verified with real users/partners/data)

---

## 5. Development Roadmap

| Milestone | Scope Summary | Current Status |
| :--- | :--- | :--- |
| **M0** | Product validation, requirements, architecture, DB/ER, API contracts, AI/ML/data design, security, backlog, risk register | **In Progress (Stage B)** |
| **M1** | React + Node.js foundation, Firebase Auth, PostgreSQL + PostGIS connection, SQL migrations, initial tests, vertical slice | Planned |
| **M2** | Supply-side infrastructure (partners, venues, facilities, amenities, hours, offers, availability observations) | Planned |
| **M3** | Geospatial discovery (PostGIS queries, filters, MapLibre integration, freshness indicators, facility details) | Planned |
| **M4** | Reservations and access (transactional capacity locking, cancellation, hashed single-use QR, staff check-in, failed-access flow) | Planned |
| **M5** | Generative AI & ML (Gemini NL intent extraction + evals, ML data pipeline, EDA, baselines, XGBoost, calibration, SHAP, MLflow, FastAPI) | Planned |
| **M6** | Recommendation engine (deterministic weighted ranking + offline/online evaluation) | Planned |
| **M7** | Integrated consumer, partner, and admin workflows (polish and cross-role integration) | Planned |
| **M8** | Pilot readiness, security hardening, performance testing, CI/CD, monitoring, deployment, pilot evaluation | Planned |
| **M9** | Native Android application (Kotlin/Jetpack Compose), contingent on stable web/API foundation | Deferred / Future |

---

## 6. M0 Documentation Index

### Stage A — Product & Validation Baseline (Conditionally Approved & Refined)
- `docs/00-project-overview.md` — Project identity, pillars, actors, frozen stack, platform boundaries, and roadmap (this document).
- `docs/01-environment-audit.md` — Verified workspace, runtime, tooling, and infrastructure audit.
- `docs/02-product-requirements.md` — Stage A PRD with uniquely identified requirements and acceptance criteria.
- `docs/03-product-validation-plan.md` — Real-world validation plan separating hypotheses, demo criteria, pilot readiness, and commercial gates.
- `docs/04-decision-register.md` — Architectural, operational, and product decision register with options, recommendations, and approval states.

### Stage B — Core System Architecture, Database Engineering, Reservation Correctness & API Contracts
- `docs/05-system-architecture.md` — Modular monolith architecture, 6 orthogonal facility state dimensions, authN/authZ flow, ML fallback, and Mermaid diagrams.
- `docs/06-database-design-and-er.md` — Mermaid ER diagram, PostgreSQL + PostGIS table dictionary, indexes, and anti-leakage operational event tables.
- `docs/schema/001_pauseport_proposed_schema.sql` — Proposed PostgreSQL 15/16 + PostGIS SQL schema blueprint (unexecuted).
- `docs/07-reservation-correctness-spec.md` — Shared capacity pools, 15-min atomic bucket locking, idempotency, state machines, QR rotation/verification, and KPI denominators.
- `docs/08-api-contracts.md` — REST conventions, error envelope, RBAC matrix, and endpoint specifications.
- `docs/openapi/pauseport-v1.openapi.json` — Machine-readable OpenAPI 3.1.0 contract.
- `docs/adr/ADR-001..005` — Core Architecture Decision Records.
- `docs/09-stage-b-test-specifications.md` — Stage B verification test specifications for M1–M5.

---

## 7. Stage A Revision & Correction Log (Applied at Stage B)

1. **Separated 6 Orthogonal Facility States:** Replaced conflated verification/freshness wording in `FR-DISC-05` with independent `verification_status`, `information_freshness`, `operating_status`, `walk_in_availability`, `reservation_eligibility`, and `ml_prediction_status`.
2. **Distinguished QR Check-In from Facility Access & Preserved `UNKNOWN` Outcomes:** Updated `FR-PART-05`, `02-product-requirements.md` Section 9, and `03-product-validation-plan.md` Section 4 to separate `checked_in_at` from `access_outcome` (`SUCCESSFUL_ACCESS`, `FAILED_ACCESS`, `NO_SHOW`, `UNKNOWN`) and define exact KPI denominators.
3. **Configurable Freshness Policies:** Updated `DEC-03` and `FR-DISC-05` to reference database-backed `freshness_policies` rather than hardcoded thresholds.
4. **Shared Capacity Pools:** Updated `DEC-04`, `FR-PASS-02`, and `FR-PART-02` to model shared `capacity_pools` with atomic 15-minute buckets across overlapping 15/30/60-min offers.
5. **QR Credential Rotation:** Expanded `FR-PASS-04` and `DEC-06` to specify single-active-token rotation in addition to issuance, expiration, and single-use verification.
6. **Provisional Performance Targets:** Marked latency targets in `NFR-PERF-01`, `NFR-PERF-02`, and `NFR-SEC-02` as provisional until verified by reproducible benchmarks.
