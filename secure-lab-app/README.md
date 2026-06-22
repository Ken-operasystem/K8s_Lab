# secure-lab-app

JSON REST API demo application for the **Secure GitOps Kubernetes Lab**.  
Deployed to the `secure-lab` namespace on k3d via Argo CD, exposed through APISIX Gateway.

> **Scope:** API JSON demo only — no HTML frontend (by design, Phase 1).

---

## Endpoints

| Method | Path | Description |
|--------|------|-------------|
| `GET` | `/` | Service metadata (name, version, env, secret_loaded, timestamp) |
| `GET` | `/healthz` | Kubernetes liveness + readiness probe — always returns `200 { status: "ok" }` |
| `GET` | `/api/info` | Extended info including secret preview — requires `APP_SECRET` |
| `GET` | `/api/secure` | Backwards-compatible alias for `/api/info` |

---

## Run Locally

### Prerequisites
- Node.js ≥ 20

```bash
# 1. Install dependencies
npm install

# 2. Create a local env file (never commit this)
cat > .env << 'EOF'
APP_ENV=development
APP_SECRET=my-local-dev-secret
APP_VERSION=dev
PORT=3000
EOF

# 3. Start in dev mode (auto-restarts on file change)
npm run dev

# 4. Test the endpoints
curl http://localhost:3000/
curl http://localhost:3000/healthz
curl http://localhost:3000/api/info
```

### Run Tests

```bash
npm test
```

Expected output: 4 passing tests (/, /healthz, /api/info, /api/secure).

---

## Run with Docker

```bash
# Build
docker build \
  --build-arg APP_VERSION=local-dev \
  -t secure-lab-app:local-dev \
  .

# Run (pass env vars directly; never bake secrets into the image)
docker run --rm -p 3000:3000 \
  -e APP_ENV=development \
  -e APP_SECRET=my-local-dev-secret \
  -e APP_VERSION=local-dev \
  secure-lab-app:local-dev

# Verify
curl http://localhost:3000/healthz
```

---

## Environment Variables

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `PORT` | No | `3000` | TCP port the server listens on |
| `APP_ENV` | No | `development` | Runtime environment label |
| `APP_SECRET` | Yes (for `/api/info`) | `""` | Injected from Kubernetes Secret `app-secret` |
| `APP_VERSION` | No | `1.0.0` | Injected from pod label via `fieldRef` |

In Kubernetes, `APP_SECRET` is provided by the `app-secret` Secret in the `secure-lab` namespace  
(created from `secure-lab-gitops/apps/demo-app/secret-temp.yaml` for lab use; Infisical operator in future phases).

---

## Project Layout

```
secure-lab-app/
├── src/
│   └── index.js          # Express app — all routes and lifecycle
├── tests/
│   └── app.test.js       # Node.js built-in test runner (no extra deps)
├── Dockerfile            # node:20-alpine, non-root UID 1001
├── Jenkinsfile           # CI/CD pipeline: test → build → push → GitOps update
├── package.json
├── .dockerignore
└── .gitignore
```

---

## CI/CD Flow

```
GitLab (push)
  └─► Jenkins (Jenkinsfile)
        ├─ npm install + npm test
        ├─ docker build  (tag: build-<N>-<sha>)
        ├─ docker push → Harbor (harbor.local:8080/secure-lab/secure-lab-app)
        └─ Update image tag in secure-lab-gitops/apps/demo-app/deployment.yaml
              └─► Argo CD auto-sync → k3d cluster → APISIX Gateway
```

---

## Security Notes

- **No secrets in source code** — all sensitive values come from Kubernetes Secrets or env vars.
- **Non-root container** — image runs as UID 1001 (`appuser`), matching `securityContext.runAsUser: 1001` in `deployment.yaml`.
- **No `.env` in Git** — `.gitignore` and `.dockerignore` both exclude `.env*` files.
- See [`docs/SECURITY-NOTES.md`](../docs/SECURITY-NOTES.md) for lab-vs-production security guidance.
