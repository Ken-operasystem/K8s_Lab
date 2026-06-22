// Tests for secure-lab-app
// Compatible with Node 12+ (no node:test, no node:assert/strict module URIs)
// Uses a minimal async test runner — zero external dependencies.
// On Node ≥18, the same file is also valid with the built-in runner.
'use strict';

const assert = require('assert');
const http   = require('http');

// ── Set env vars BEFORE requiring the app ─────────────────────────────────
process.env.APP_ENV    = 'test';
process.env.APP_SECRET = 'test-secret-value';
process.env.PORT       = '3000';

const { server } = require('../src/index.js');

// ── Minimal test runner ────────────────────────────────────────────────────
const tests  = [];
let   passed = 0;
let   failed = 0;

function test(name, fn) { tests.push({ name, fn }); }

async function runAll() {
  for (const { name, fn } of tests) {
    try {
      await fn();
      console.log(`  ✓ ${name}`);
      passed++;
    } catch (err) {
      console.error(`  ✗ ${name}`);
      console.error(`    ${err.message}`);
      failed++;
    }
  }
  server.close();
  console.log(`\n${passed + failed} tests: ${passed} passed, ${failed} failed`);
  if (failed > 0) process.exit(1);
}

// ── HTTP helper ─────────────────────────────────────────────────────────────
function get(path) {
  return new Promise((resolve, reject) => {
    const req = http.get({ hostname: '127.0.0.1', port: 3000, path }, (res) => {
      let body = '';
      res.on('data', (chunk) => (body += chunk));
      res.on('end', () => {
        try { resolve({ status: res.statusCode, body: JSON.parse(body) }); }
        catch { resolve({ status: res.statusCode, body }); }
      });
    });
    req.on('error', reject);
  });
}

// ── Test cases ──────────────────────────────────────────────────────────────
test('GET / returns service metadata', async () => {
  const { status, body } = await get('/');
  assert.strictEqual(status, 200);
  assert.strictEqual(body.service, 'secure-lab-app');
  assert.strictEqual(body.environment, 'test');
  assert.strictEqual(body.secret_loaded, true);
  assert.ok(typeof body.version === 'string');
  assert.ok(typeof body.timestamp === 'string');
});

test('GET /healthz returns ok', async () => {
  const { status, body } = await get('/healthz');
  assert.strictEqual(status, 200);
  assert.strictEqual(body.status, 'ok');
  assert.ok(typeof body.uptime === 'number');
});

test('GET /api/info returns info when secret is set', async () => {
  const { status, body } = await get('/api/info');
  assert.strictEqual(status, 200);
  assert.strictEqual(body.service, 'secure-lab-app');
  assert.ok(body.secret_preview.endsWith('****'));
});

test('GET /api/secure returns secret preview when secret is set', async () => {
  const { status, body } = await get('/api/secure');
  assert.strictEqual(status, 200);
  assert.ok(body.secret_preview.endsWith('****'));
});

runAll();

