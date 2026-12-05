const { test, describe } = require('node:test');
const assert = require('node:assert/strict');
const connectDB = require('../src/config/database');
const {
  assertSafeLiveDatabaseEnvironment,
} = require('./integration/liveDbPreflight');

describe('[Unit] Database safety configuration', () => {
  test('uses the explicit automatic-index setting without changing NODE_ENV', () => {
    assert.strictEqual(
      connectDB.resolveAutoIndex({
        NODE_ENV: 'development',
        MONGODB_AUTO_INDEX: 'false',
      }),
      false
    );
    assert.strictEqual(
      connectDB.resolveAutoIndex({
        NODE_ENV: 'development',
        MONGODB_AUTO_INDEX: 'true',
      }),
      true
    );
  });

  test('disables automatic index creation by default in every environment', () => {
    assert.strictEqual(
      connectDB.resolveAutoIndex({ NODE_ENV: 'production' }),
      false
    );
    assert.strictEqual(
      connectDB.resolveAutoIndex({ NODE_ENV: 'development' }),
      false
    );
  });

  test('does not permit automatic index creation in production', () => {
    assert.throws(
      () =>
        connectDB.resolveAutoIndex({
          NODE_ENV: 'production',
          MONGODB_AUTO_INDEX: 'true',
        }),
      /reviewed index migration/
    );
  });

  test('rejects invalid automatic-index values', () => {
    assert.throws(
      () =>
        connectDB.resolveAutoIndex({
          NODE_ENV: 'development',
          MONGODB_AUTO_INDEX: 'no',
        }),
      /MONGODB_AUTO_INDEX/
    );
  });

  test('accepts only a fully configured isolated test environment', () => {
    assert.strictEqual(
      assertSafeLiveDatabaseEnvironment({
        RUN_LIVE_DB_TESTS: 'true',
        NODE_ENV: 'test',
        MONGODB_TARGET_ENV: 'development',
        MONGODB_AUTO_INDEX: 'false',
        MONGODB_DB_NAME: 'test',
        JWT_SECRET: 't'.repeat(32),
        MONGODB_URI:
          'mongodb+srv://test-user:test-password@cluster.example/?retryWrites=true',
      }),
      true
    );
  });

  test('rejects production, development and unidentified databases before connecting', () => {
    const baseEnvironment = {
      RUN_LIVE_DB_TESTS: 'true',
      NODE_ENV: 'test',
      MONGODB_TARGET_ENV: 'development',
      MONGODB_AUTO_INDEX: 'false',
      MONGODB_DB_NAME: 'test',
      JWT_SECRET: 't'.repeat(32),
      MONGODB_URI:
        'mongodb+srv://test-user:test-password@cluster.example/?retryWrites=true',
    };
    for (const environment of [
      { ...baseEnvironment, NODE_ENV: 'production' },
      { ...baseEnvironment, MONGODB_TARGET_ENV: 'production' },
      { ...baseEnvironment, MONGODB_TARGET_ENV: 'unknown' },
      { ...baseEnvironment, MONGODB_DB_NAME: 'production' },
      {
        ...baseEnvironment,
        MONGODB_URI:
          'mongodb+srv://test-user:test-password@cluster.example/society_ease',
      },
    ]) {
      assert.throws(
        () => assertSafeLiveDatabaseEnvironment(environment),
        /NODE_ENV=test|development|MONGODB_DB_NAME=test|database path/
      );
    }
  });

  test('requires disabled indexes and a sufficiently long JWT secret', () => {
    const environment = {
      RUN_LIVE_DB_TESTS: 'true',
      NODE_ENV: 'test',
      MONGODB_TARGET_ENV: 'development',
      MONGODB_AUTO_INDEX: 'false',
      MONGODB_DB_NAME: 'test',
      JWT_SECRET: 't'.repeat(32),
      MONGODB_URI:
        'mongodb+srv://test-user:test-password@cluster.example/',
    };
    assert.throws(
      () =>
        assertSafeLiveDatabaseEnvironment({
          ...environment,
          MONGODB_AUTO_INDEX: 'true',
        }),
      /MONGODB_AUTO_INDEX=false/
    );
    assert.throws(
      () =>
        assertSafeLiveDatabaseEnvironment({
          ...environment,
          JWT_SECRET: 'short',
        }),
      /JWT_SECRET/
    );
  });

  test('does not echo MongoDB URI credentials in preflight errors', () => {
    const credentials = 'private-test-user:private-test-password';
    const uri = `mongodb+srv://${credentials}@cluster.example/society_ease`;
    assert.throws(
      () =>
        assertSafeLiveDatabaseEnvironment({
          RUN_LIVE_DB_TESTS: 'true',
          NODE_ENV: 'test',
          MONGODB_AUTO_INDEX: 'false',
          JWT_SECRET: 't'.repeat(32),
          MONGODB_URI: uri,
        }),
      (error) => !error.message.includes(credentials)
    );
  });
});
