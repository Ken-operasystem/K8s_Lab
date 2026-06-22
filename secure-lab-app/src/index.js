'use strict';

const express = require('express');

const app = express();
const PORT = parseInt(process.env.PORT || '3000', 10);

// ── Runtime configuration ──────────────────────────────────────────────────
// Values are injected by Kubernetes via envFrom (app-secret) and env fields.
// Locally, set them in a .env file (excluded from git via .gitignore).
const APP_ENV     = process.env.APP_ENV     || 'development';
const APP_SECRET  = process.env.APP_SECRET  || '';
const APP_VERSION = process.env.APP_VERSION || '1.0.0';

// ── Middleware ─────────────────────────────────────────────────────────────
app.use(express.json());

// ── Routes ─────────────────────────────────────────────────────────────────

/**
 * GET /
 * Root endpoint — basic service metadata.
 */
app.get('/', (_req, res) => {
  res.json({
    service:       'secure-lab-app',
    version:       APP_VERSION,
    environment:   APP_ENV,
    secret_loaded: APP_SECRET.length > 0,
    timestamp:     new Date().toISOString(),
  });
});

/**
 * GET /healthz
 * Kubernetes liveness + readiness probe target.
 * Must return 200 for the pod to receive traffic.
 */
app.get('/healthz', (_req, res) => {
  res.json({
    status: 'ok',
    uptime: process.uptime(),
  });
});

/**
 * GET /api/info
 * Returns richer application info. Requires APP_SECRET to be set.
 */
app.get('/api/info', (_req, res) => {
  if (!APP_SECRET) {
    return res.status(403).json({
      error: 'APP_SECRET not configured',
      hint:  'Ensure the Kubernetes Secret "app-secret" exists in namespace "secure-lab"',
    });
  }

  res.json({
    service:        'secure-lab-app',
    version:        APP_VERSION,
    environment:    APP_ENV,
    secret_preview: `${APP_SECRET.substring(0, 4)}****`,
    message:        'Secret is configured and loaded correctly.',
  });
});

/**
 * GET /api/secure
 * Alias kept for backwards compatibility with existing Argo CD manifests /
 * any prior test scripts that referenced this path.
 */
app.get('/api/secure', (_req, res) => {
  if (!APP_SECRET) {
    return res.status(403).json({ error: 'APP_SECRET not configured' });
  }
  res.json({
    message:        'Secret is configured',
    secret_preview: `${APP_SECRET.substring(0, 4)}****`,
  });
});

// ── Server lifecycle ────────────────────────────────────────────────────────
const server = app.listen(PORT, () => {
  console.log(`[secure-lab-app] Server started on port ${PORT}`);
  console.log(`[secure-lab-app] Environment  : ${APP_ENV}`);
  console.log(`[secure-lab-app] Version      : ${APP_VERSION}`);
  console.log(`[secure-lab-app] Secret loaded: ${APP_SECRET.length > 0}`);
});

// Graceful shutdown — required for zero-downtime Kubernetes rolling updates.
// The Deployment's terminationGracePeriodSeconds gives us time to drain
// in-flight requests before the process exits.
process.on('SIGTERM', () => {
  console.log('[secure-lab-app] SIGTERM received – shutting down gracefully');
  server.close(() => {
    console.log('[secure-lab-app] Server closed');
    process.exit(0);
  });
});

module.exports = { app, server };
