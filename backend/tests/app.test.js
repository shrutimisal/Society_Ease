const { test, describe, before, after } = require('node:test');
const assert = require('node:assert');
const mongoose = require('mongoose');

const app = require('../src/app');

describe('[Unit] Backend Foundation Phase 1 Tests', () => {
  let server;
  let baseUrl;

  before(async () => {
    await new Promise((resolve) => {
      server = app.listen(0, () => {
        const port = server.address().port;
        baseUrl = `http://127.0.0.1:${port}`;
        resolve();
      });
    });
  });

  after(async () => {
    if (server) {
      await new Promise((resolve) => server.close(resolve));
    }
    if (mongoose.connection.readyState !== 0) {
      await mongoose.disconnect();
    }
  });

  test('GET / returns 200 with the exact preserved root message', async () => {
    const res = await fetch(`${baseUrl}/`);
    assert.strictEqual(res.status, 200);

    const body = await res.json();
    assert.deepStrictEqual(body, {
      success: true,
      message: 'Society Management API is running!',
    });
  });

  test('Helmet security headers are configured', async () => {
    const res = await fetch(`${baseUrl}/`);
    assert.strictEqual(res.headers.get('x-content-type-options'), 'nosniff');
  });

  test('CORS allows requests without Origin header (native mobile clients)', async () => {
    const res = await fetch(`${baseUrl}/api/v1/health`);
    assert.notStrictEqual(res.status, 403);
  });

  test('society financial API routes require authentication', async () => {
    const res = await fetch(
      `${baseUrl}/api/v1/societies/507f1f77bcf86cd799439011/flats`
    );
    assert.strictEqual(res.status, 401);
    const body = await res.json();
    assert.strictEqual(body.success, false);
    assert.match(body.message, /Authentication token is required/);
  });

  test('CORS handles allowed origin with credentials header', async () => {
    const res = await fetch(`${baseUrl}/api/v1/health`, {
      headers: {
        Origin: 'http://localhost:3000',
      },
    });
    assert.strictEqual(
      res.headers.get('access-control-allow-origin'),
      'http://localhost:3000'
    );
    assert.strictEqual(
      res.headers.get('access-control-allow-credentials'),
      'true'
    );
  });

  test('CORS rejects disallowed origins in production mode', async () => {
    const originalEnv = process.env.NODE_ENV;
    process.env.NODE_ENV = 'production';

    try {
      const res = await fetch(`${baseUrl}/api/v1/health`, {
        headers: {
          Origin: 'http://malicious-website.com',
        },
      });
      assert.strictEqual(res.status, 403);
      const data = await res.json();
      assert.strictEqual(data.success, false);
      assert.match(data.message, /not allowed by CORS/);
    } finally {
      process.env.NODE_ENV = originalEnv;
    }
  });

  test('JSON parsing parses valid payload', async () => {
    const res = await fetch(`${baseUrl}/api/v1/test-json`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ name: 'Society Ease' }),
    });
    assert.strictEqual(res.status, 404);
  });

  test('Centralized error handler catches malformed JSON with 400 status', async () => {
    const res = await fetch(`${baseUrl}/api/v1/test-json`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: '{ invalid_json: ',
    });
    assert.strictEqual(res.status, 400);

    const body = await res.json();
    assert.strictEqual(body.success, false);
    assert.strictEqual(body.message, 'Invalid JSON payload received');
  });

  test('JSON 404 handler returns proper JSON for unknown routes', async () => {
    const res = await fetch(`${baseUrl}/api/v1/unknown-endpoint`);
    assert.strictEqual(res.status, 404);

    const body = await res.json();
    assert.strictEqual(body.success, false);
    assert.strictEqual(
      body.message,
      'Route not found: GET /api/v1/unknown-endpoint'
    );
  });

  test('GET /api/v1/health returns 503 when MongoDB is disconnected', async () => {
    if (mongoose.connection.readyState !== 0) {
      await mongoose.disconnect();
    }

    const res = await fetch(`${baseUrl}/api/v1/health`);
    assert.strictEqual(res.status, 503);

    const body = await res.json();
    assert.strictEqual(body.success, false);
    assert.strictEqual(body.status, 'degraded');
    assert.strictEqual(body.database.status, 'disconnected');
    assert.ok(body.timestamp);
    assert.ok(typeof body.uptime === 'number');
  });

  test('GET /api/v1/health returns 200 when Mongoose connection state is connected (simulated unit check)', async () => {
    const originalReadyState = mongoose.connection.readyState;
    Object.defineProperty(mongoose.connection, 'readyState', {
      value: 1,
      configurable: true,
    });

    try {
      const res = await fetch(`${baseUrl}/api/v1/health`);
      assert.strictEqual(res.status, 200);

      const body = await res.json();
      assert.strictEqual(body.success, true);
      assert.strictEqual(body.status, 'ok');
      assert.strictEqual(body.database.status, 'connected');
      assert.ok(body.timestamp);
      assert.ok(typeof body.uptime === 'number');
    } finally {
      delete mongoose.connection.readyState;
      assert.strictEqual(mongoose.connection.readyState, originalReadyState);
    }
  });
});
