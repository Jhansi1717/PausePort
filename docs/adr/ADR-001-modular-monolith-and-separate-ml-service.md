# ADR-001: Node.js Modular Monolith & Independent Python ML Service

**Status:** Accepted (Stage B Architecture Baseline)  
**Date:** 2026-12-06

## Context
PausePort requires transactional booking/inventory integrity, geospatial PostGIS queries, Firebase auth verification, Gemini NL search orchestration, and Python-based ML training/inference (`Scikit-learn`, `XGBoost`, `SHAP`, `MLflow`). Furthermore, the Google AI Studio Node.js runtime cannot execute Python ML dependencies (`pip3`/`docker` absent).

## Decision
1. Implement all core domain logic, RBAC, PostgreSQL transactions, Gemini orchestration, and REST APIs inside a single **Node.js + TypeScript + Express modular monolith** (`Discovery`, `Supply`, `Pass/QR`, `Admin`, `NLAdapter`, `MLClient` modules).
2. Isolate ML data prep, training, evaluation, SHAP explainability, MLflow tracking, and inference inside a **separate containerized Python FastAPI service** (`ml/`), invoked by Node.js over authenticated HTTP.
3. Enforce a graceful fallback contract: if the Python service is unreachable, lacks an approved model, or lacks validated real data, Node.js returns explicit `ml_prediction_status = UNAVAILABLE_*`.

## Trade-offs & Consequences
- **Pros:** Zero distributed transaction complexity across business modules; strict single-DB ACID transactions; clear runtime isolation between Node.js web/API and Python scientific libraries.
- **Cons:** Requires an external Python/Docker or Cloud Run deployment for live ML inference and adds an internal HTTP hop with a bounded timeout.
