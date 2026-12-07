# PausePort — Workspace & Environment Audit (M0 Stage A)

**Audit Date:** 2026-12-06  
**Audit Scope:** Read-only inspection of repository files, runtime binaries, dependencies, environment variable keys, and platform constraints. No packages were installed, no services were provisioned, and no application code was modified.

---

## 1. Repository Structure

Verified top-level files and directories at `/app/applet`:

```text
/
├── .env.example
├── .gitignore
├── bun.lock
├── index.html
├── metadata.json
├── node_modules/        (present)
├── package.json
├── src/
│   ├── App.tsx          (placeholder returning empty <div>)
│   ├── index.css        (only `@import "tailwindcss";`)
│   └── main.tsx         (mounts React root)
├── tsconfig.json
└── vite.config.ts
```

**Observed Absences:**
- No `.git/` directory (`git status` reports `git: not initialized`, no git remotes configured).
- No backend entrypoint (`server.ts` does not exist yet).
- No `migrations/`, `tests/`, `ml/` (Python service), or prior `docs/` directories.
- No Firebase configuration (`firebase-applet-config.json` or `.firebaserc`) or Cloud SQL configuration exists.

---

## 2. Configuration and Package Inspection

### `package.json`
- **Name / Type:** `"name": "react-example"`, `"private": true`, `"type": "module"`.
- **Scripts:**
  - `"dev": "vite --port=3000 --host=0.0.0.0"`
  - `"build": "vite build"`
  - `"preview": "vite preview"`
  - `"clean": "rm -rf dist server.js"`
  - `"lint": "tsc --noEmit"`
- **Installed Runtime Dependencies (declared in `package.json`):**
  - `@google/genai`: `^2.4.0`
  - `@tailwindcss/vite`: `^4.3.3`
  - `@vitejs/plugin-react`: `^6.1.1`
  - `dotenv`: `^17.2.3`
  - `express`: `^4.21.2`
  - `lucide-react`: `^0.546.0`
  - `motion`: `^12.23.24`
  - `react`: `^19.0.1`
  - `react-dom`: `^19.0.1`
  - `vite`: `^8.3.0`
- **Installed Dev Dependencies (declared in `package.json`):**
  - `@types/express`: `^4.17.21`
  - `@types/node`: `^22.14.0`
  - `@types/react`: `^19.3.0`
  - `@types/react-dom`: `^19.3.0`
  - `autoprefixer`: `^10.4.21`
  - `esbuild`: `^0.25.0`
  - `tailwindcss`: `^4.3.3`
  - `tsx`: `^4.21.0`
  - `typescript`: `^7.0.2`
- **Lockfile:** `bun.lock` is present (`package-lock.json` is not present).

### `tsconfig.json`
- Target `ES2022`, `module: "ESNext"`, `moduleResolution: "bundler"`, `jsx: "react-jsx"`, `noEmit: true`, `allowImportingTsExtensions: true`, `types: ["vite/client"]`, path alias `@/* -> ./*`.
- Note: When adding a Node.js backend (`server.ts`) and Vitest tests in M1, TypeScript configuration will need clean separation or `@types/node` verification so browser and server type-checking both pass under `tsc --noEmit` (especially given `typescript ^7.0.2`).

### `vite.config.ts`
- Uses `@vitejs/plugin-react` and `@tailwindcss/vite`.
- Includes a `copy-unbundled-src-assets` build hook copying `src/assets` into `dist/src/assets`.
- Configures `server.hmr` and `server.watch` to disable HMR/watching when `DISABLE_HMR === 'true'`.

### `metadata.json` & `index.html`
- `metadata.json` has empty `"name": ""` and `"description": ""`, `"requestFramePermissions": []`, and `"majorCapabilities": ["MAJOR_CAPABILITY_SERVER_SIDE_GEMINI_API"]`.
- `index.html` contains default placeholder title/meta tags (`"My Google AI Studio App"`).

### `.env.example` & `.gitignore`
- `.env.example` defines `GEMINI_API_KEY` and `APP_URL`.
- `.gitignore` excludes `node_modules/`, `build/`, `dist/`, `coverage/`, `.DS_Store`, `*.log`, `.env*` (except `!.env.example`).

---

## 3. Runtime & CLI Environment Check

| Tool / Binary | Verified Status | Notes |
| :--- | :--- | :--- |
| **Node.js** | `v22.23.5` | Present and executable. |
| **npm** | `10.9.9` | Present and executable. |
| **Bun** | `1.4.5` | Present (`bun.lock` in repo). |
| **Python 3** | `Python 3.11.2` | Binary present, **but `pip3` is not installed** (`pip3: not found`). |
| **PostgreSQL client (`psql`)** | Not installed | Cannot run direct `psql` CLI checks from this container without Node.js `pg` or installing client tools. |
| **Google Cloud CLI (`gcloud`)** | Not installed | Infrastructure provisioning cannot run via `gcloud` inside this container. |
| **Docker** | Not installed | Python FastAPI Docker image cannot be built/run inside this AI Studio container. |
| **Git** | Not initialized | No `.git` directory or remote detected. |

### Observed Runtime Environment Variable Keys (Values Not Inspected)
- **Present:** `APP_URL`, `CLOUD_RUN_TIMEOUT_SECONDS`, `GOOGLE_RUNTIME`, `NODE_ENV`, `PORT` (`8080` in container shell; preview platform routes dev server on port `3000`), `DISABLE_HMR` (currently `unset` in inspected shell).
- **Absent / Unconfigured:** `GEMINI_API_KEY` (`false` in current shell), all `FIREBASE_*` variables, all `PG*` / `DATABASE_URL` / `CLOUDSQL_*` variables, and ML service URL/auth variables.

---

## 4. Gap Analysis Against the Frozen Stack

1. **Missing Node.js / Frontend Packages (Deferred to M1+):**
   - `react-router` (routing)
   - `maplibre-gl` (interactive maps; deferred to M3)
   - `zod` (API & Gemini output validation)
   - `pg` and `@types/pg` (PostgreSQL connectivity)
   - `firebase` (client auth) and `firebase-admin` (server ID-token verification)
   - `vitest` (and testing utilities such as `supertest` / `@testing-library/react`)
   - `@playwright/test` (E2E tests; note browser binaries may require separate environment verification)
   - **Compatibility Check Required Before M1:** Verify `react-router` (v7), `firebase`, `firebase-admin`, `pg`, `zod`, and `vitest` compatibility with React `19.0.1`, Vite `8.3.0`, and TypeScript `7.0.2`.
2. **Backend Entry Point:**
   - Currently `npm run dev` runs standalone `vite --port=3000 --host=0.0.0.0`. For M1, an Express server (`server.ts`) must mount `vite.middlewares` in development on port `3000` and serve built static assets + API routes in production.
3. **Python ML Service Execution Boundary:**
   - Although `Python 3.11.2` exists in the container, `pip3` and `docker` are absent, and AI Studio's preview runtime expects a single web server on port `3000`.
   - Therefore, AI Studio cannot install Python ML libraries, run `pytest`, build Docker images, or host the FastAPI service inside this container.
   - In alignment with the frozen architecture, M5 will deliver **complete source code, pinned dependencies (`requirements.txt` / `pyproject.toml`), configuration, `pytest` suites, Docker packaging, and reproducible local/Cloud Run execution commands** in `ml/`, while Node.js integrates via authenticated REST APIs and enforces an explicit `UNAVAILABLE` / `UNKNOWN` prediction state until a validated inference service is operational.
4. **Database & Auth Provisioning Status:**
   - Neither Cloud SQL (PostgreSQL + PostGIS) nor Firebase Authentication has been provisioned yet. Paid cloud services must not be provisioned without explicit approval.

---

## 5. Google AI Studio & Platform Constraints

- **Port & iFrame:** Preview requires the application server to listen on port `3000`. Browser dialogs like `window.alert`/`window.open` are restricted inside the AI Studio preview iframe.
- **HMR:** `DISABLE_HMR` may be injected by the platform; `vite.config.ts` already respects it.
- **Secrets:** API keys and service credentials must never be exposed in client bundles or UI; server-side secrets are injected via environment variables / AI Studio Secrets.
- **Provisioning Tools:** AI Studio exposes interactive provisioning workflows (`set_up_firebase`, Cloud SQL provisioning tools) that require explicit user confirmation before creating cloud resources.

---

## 6. Unverified Information & Manual Verification Instructions

Because Stage A prohibits provisioning resources or altering runtime configuration, the following items remain **unverified** and must be checked before M1/M5/M8 execution:

1. **GCP Project, Region, & Quotas:**
   - *How to verify:* Confirm in Google Cloud Console (or via AI Studio project settings) the target GCP Project ID, approved region (note preview URLs indicate `asia-east1`), and quotas for Cloud SQL, Cloud Run, and GCS.
2. **Cloud SQL PostgreSQL + PostGIS Extension Support:**
   - *How to verify:* When provisioning Cloud SQL in M1 (or on a local PostgreSQL test instance), run `SELECT version();` and `CREATE EXTENSION IF NOT EXISTS postgis; SELECT PostGIS_Full_Version();` to verify PostGIS availability and permissions.
3. **Firebase Authentication Without Firestore:**
   - *How to verify:* Verify in Firebase Console / AI Studio provisioning that Firebase Auth (Email/Password and/or Google Sign-In) can be enabled and verified via `firebase-admin` without writing application data to Firestore.
4. **Gemini API Key Availability & Quota:**
   - *How to verify:* Configure `GEMINI_API_KEY` in AI Studio Secrets / `.env` (gitignored) and run a minimal server-side health/structured-output smoke test in M5 (or M1 if validating early).
5. **Python / Docker External Environment:**
   - *How to verify:* On the developer workstation or CI runner intended for the Python ML service, run `python3 --version`, `pip3 --version`, `docker --version`, and verify ability to install `fastapi`, `pydantic`, `pandas`, `numpy`, `scikit-learn`, `xgboost`, `shap`, `mlflow`, and `pytest`.
6. **GitHub Repository & Branch Protection:**
   - *How to verify:* Initialize git locally or connect the target GitHub repository (`git init`, `git remote add origin <repo-url>`) once ready to track milestones in version control.
