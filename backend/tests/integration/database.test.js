const { test, describe, before, after } = require('node:test');
const assert = require('node:assert');
const mongoose = require('mongoose');

require('dotenv').config({ path: '.env', quiet: true });

const app = require('../../src/app');
const connectDB = require('../../src/config/database');
const {
  assertSafeLiveDatabaseEnvironment,
} = require('./liveDbPreflight');

describe('[Integration - Live Database] MongoDB Connectivity & Health Tests', () => {
  let server;
  let baseUrl;
  const liveTestsEnabled = process.env.RUN_LIVE_DB_TESTS === 'true';

  before(async () => {
    if (!liveTestsEnabled) return;
    assertSafeLiveDatabaseEnvironment();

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

  test('connects to live MongoDB database and GET /api/v1/health returns 200', async (t) => {
    if (!liveTestsEnabled) {
      t.skip(
        'Skipped: live database tests are disabled (set RUN_LIVE_DB_TESTS=true with the isolated test environment)'
      );
      return;
    }

    await connectDB({
      exitOnFailure: false,
      autoIndex: false,
      autoCreate: false,
      serverSelectionTimeoutMS: 5000,
    });

    const pingResult = await mongoose.connection.db.command({ ping: 1 });
    assert.strictEqual(pingResult.ok, 1);

    const res = await fetch(`${baseUrl}/api/v1/health`);
    assert.strictEqual(res.status, 200);

    const body = await res.json();
    assert.strictEqual(body.success, true);
    assert.strictEqual(body.status, 'ok');
    assert.strictEqual(body.database.status, 'connected');
  });
});
