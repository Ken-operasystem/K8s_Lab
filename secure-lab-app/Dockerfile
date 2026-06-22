# ── Build stage ────────────────────────────────────────────────────────────
FROM node:20-alpine

LABEL maintainer="secure-lab-team"
LABEL version="1.0.0"
LABEL description="Secure Lab Demo Application for Kubernetes GitOps Pipeline"

# Accept build-time version tag injected by Jenkins (e.g. build-42-abc1234)
ARG APP_VERSION=1.0.0
ENV APP_VERSION=${APP_VERSION}

# Create a non-root user to match securityContext in deployment.yaml:
#   runAsNonRoot: true
#   runAsUser:    1001
RUN addgroup -S appgroup && adduser -S appuser -G appgroup -u 1001

WORKDIR /app

# Install production dependencies first — maximises layer-cache reuse.
# Never copy .env or node_modules from the build context (see .dockerignore).
COPY package.json package-lock.json* ./
RUN npm ci --omit=dev && npm cache clean --force

# Copy application source only — tests and dev files are excluded by .dockerignore.
COPY src/ ./src/

# Switch to non-root user before starting the process.
USER appuser

# Port must match containerPort in deployment.yaml (3000).
EXPOSE 3000

# Built-in health check mirrors the Kubernetes readinessProbe / livenessProbe
# that hit /healthz every 10–15 seconds.
HEALTHCHECK --interval=30s --timeout=5s --start-period=5s --retries=3 \
  CMD wget --no-verbose --spider http://localhost:3000/healthz || exit 1

CMD ["node", "src/index.js"]
