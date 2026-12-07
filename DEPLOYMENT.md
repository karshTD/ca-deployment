# Deployment & Scaling Plan — Contract Analyzer (7-layer + Multi-RAG)

Target: one-command cloud deploy, horizontal scaling, versioned releases on
https://github.com/karshTD/Contract-Analyzer.git. Status: PLAN (execution
starts after the local 7-layer audit + browser verification completes).

## 0. Version-control groundwork (first, before any rewrite)
- [ ] Root `.gitignore`: `venv/`, `__pycache__/`, `*.pyc`, `.next/`, `node_modules/`,
      `*.log`, `pipeline/logs/`, `pipeline/queue.db*`, `uploads/*`, `!uploads/.gitkeep`.
      (Today `venv/` fibers are tracked in git — that must stop; images/bandwidth.)
- [ ] Resolve nested-git layout: `contract_Analyzer/` contains its own `.git`
      (shows as modified submodule). Decide: single-repo (recommended —
      `git rm --cached`, fold history or fresh squash) vs real submodule.
- [ ] Add remote `contract-analyzer` → `https://github.com/karshTD/Contract-Analyzer.git`,
      keep `origin` (ca-deployment) untouched until owner confirms cutover.
- [ ] Branch `cloud-ready` from a green tree; tag `v1.0-local-docker` as the
      last pre-rewrite checkpoint. Every later milestone gets a tag
      (`v1.1-config`, `v1.2-compose-prod`, `v1.3-k8s`, …).

## 1. Repo/type hygiene for cloud builds
- [ ] Per-service `.dockerignore` (flask_app, celery_worker, mcp_server):
      `__pycache__/`, `*.pkl`, `*.db`, `faiss_data/`, `uploads/`, `.git/`,
      `logs/`, `queue.db*`. Goal: lean build contexts, no 8 GB accidents
      (root `data/complaints.csv` stays a mounted volume, never COPY'd).
- [ ] `requirements*.txt` pinned + hashed (`pip freeze` per image) so cloud
      rebuilds are reproducible. CPU-only torch everywhere (no CUDA wheels).
- [ ] `train_model.py` idempotent + importable (`run()`), retrain only when
      `loans.csv` hash changes; bake `stress_model.pkl` into the MCP image
      OR regenerate on boot (documented tradeoff; default: bake).

## 2. Twelve-factor config (env, no hardcoded localhost)
| Var | Used by | Default (local) |
|---|---|---|
| `CELERY_BROKER_URL` / `CELERY_RESULT_BACKEND` | flask, celery | `redis://redis:6379/0` |
| `MCP_SERVER_URL` | celery | `http://mcp_server:6000` |
| `CORS_ORIGINS` | flask | `http://localhost:3000` |
| `JWT_SECRET_KEY` | flask | dev-only fallback, REQUIRED in cloud |
| `GROQ_API_KEY` / `GROQ_MODEL` | celery | model default `llama-3.3-70b-versatile` |
| `NEXT_PUBLIC_API_URL` | frontend (build-arg) | `http://localhost:5000` |
| `RAG_TOP_K`, `RAG_MAX_CLAUSES` | celery→MCP | `5`, `20` |
- [ ] Frontend reads API base from `NEXT_PUBLIC_API_URL` only (already true —
      Agent A verifying); cloud frontend gets rebuilt per environment.
- [ ] Example env: `.env.example` committed; real `.env` never committed.

## 3. Images → registry (GHCR)
- [ ] GitHub Actions workflow `.github/workflows/images.yml`: on tag `v*`,
      build flask/celery/mcp (+ frontend-standalone) with Buildx cache and
      push to `ghcr.io/karshTD/contract-analyzer-<svc>:<tag>`.
- [ ] Frontend: `next build` → `next start` standalone image (or Vercel —
      decision below). Backend images versioned with the same git tag.

## 4. Run targets (pick one to start; graduate as load grows)
**A. Single VM + `compose.prod.yml` (RECOMMENDED start).** Any VM (Azure,
AWS, GCP, Hetzner): Docker + compose, Caddy/Nginx for TLS, named volumes
for `faiss_data/uploads/redis`, `restart: unless-stopped`, per-service
`deploy.resources.limits`. Scale celery: `docker compose up -d --scale
celery_worker=3`. Cost: one small VM. Operational load: minimal.
**B. PaaS (Render / Fly.io / Azure Container Apps).** Push images, attach
managed Redis, persistent disk for FAISS. Zero node management; per-service
autoscale sliders. Cost: higher per unit; fastest to production.
**C. Kubernetes (when you outgrow A/B).** `k8s/` manifests: Deployments
(flask×2, mcp×2, celery-worker HPA on queue length/CPU), ClusterIP
Services, Ingress + cert-manager, PVCs (faiss RWO, uploads RWX/object
storage), ExternalSecrets (GROQ/JWT), PodDisruptionBudgets, HPA.
Values differ per cloud only in ingress/storage classes.

## 5. Scaling knobs per layer (what actually scales)
1. Frontend: static/CDN or `next start` replicas behind LB (stateless). ✅ trivial
2. Flask: stateless (JWT, no sessions) → N replicas. In-memory `_users`
   dict MUST move to Postgres/Redis before >1 replica (register it as a
   known limiter; file ` backend-auth-store` issue).
3. Celery: `--concurrency` + `--scale celery_worker=N`; Redis managed with
   persistence; Flower (optional) for queue visibility.
4. Document pipeline: CPU-bound (parse/embed) → more workers; GPU node
   pool optional later for embeddings.
5. RAG: read-only FAISS+SQLite → bake indexes into image layer or shared
   volume; replicas scale linearly; rebuild pipeline (`coordinator →
   workers → build_indexes → benchmark`) runs as a K8s Job/CI step.
6. MCP: stateless Flask + RF model in image → N replicas; `/multrag_health`
   as readiness probe.
7. Groq: external rate limits → retries/backoff + per-tenant queuing in
   celery (already try/except-guarded).

## 6. CI/CD gates (`.github/workflows/ci.yml`)
`py_compile` → `pytest`/benchmark (determinism gate: repeat-query order +
audit equality must pass) → `tsc --noEmit` + `next lint` → build images →
push GHCR on tag → GitHub Release with changelog + `benchmark_report.json`
attached. `main` protected; PRs required.

## 7. Operate: health, logs, data
- Readiness/liveness: Flask `/loan_stats`, MCP `/multrag_health`,
  frontend `/`, Redis `ping`; Celery queue depth via `coordinator --stats`
  (alert if PENDING grows).
- Logs: `docker logs` → cloud log driver; keep `pipeline/logs/` local-only.
- Backups: `faiss_data/`, `data/multi_rag/`, `leads` snapshots before
  re-index runs; `queue.db` is ephemeral (re-seedable).
- Secrets: cloud secret manager → env injection; rotate `JWT_SECRET_KEY`
  on first prod deploy (invalidates dev tokens, intended).

## Milestone order (execution starts post-audit)
M1 hygiene+branch+tag → M2 env/config + dockerignores → M3 GHCR Actions +
compose.prod → M4 PaaS-or-VM first deploy + browser E2E → M5 k8s manifests
(optional) → M6 load test + HPA tuning. Each milestone = commit(s) + tag +
push to Contract-Analyzer.git.
