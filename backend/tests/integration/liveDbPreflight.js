const APPROVED_DATABASE_NAME = 'test';

const assertSafeLiveDatabaseEnvironment = (environment = process.env) => {
  if (environment.RUN_LIVE_DB_TESTS !== 'true') {
    throw new Error('Set RUN_LIVE_DB_TESTS=true to enable live database tests');
  }
  if (environment.NODE_ENV !== 'test') {
    throw new Error('Live database tests require NODE_ENV=test');
  }
  if (environment.MONGODB_TARGET_ENV !== 'development') {
    throw new Error(
      'Live database tests require MONGODB_TARGET_ENV=development'
    );
  }
  if (environment.MONGODB_AUTO_INDEX !== 'false') {
    throw new Error('Live database tests require MONGODB_AUTO_INDEX=false');
  }
  if (!environment.JWT_SECRET || environment.JWT_SECRET.trim().length < 32) {
    throw new Error('JWT_SECRET must be configured with at least 32 characters');
  }

  if (environment.MONGODB_DB_NAME !== APPROVED_DATABASE_NAME) {
    throw new Error(
      `Live database tests require MONGODB_DB_NAME=${APPROVED_DATABASE_NAME}`
    );
  }

  const uri = environment.MONGODB_URI;
  if (!uri) {
    throw new Error('MONGODB_URI must be configured');
  }

  let parsedUri;
  let databaseName;
  try {
    parsedUri = new URL(uri);
    databaseName = decodeURIComponent(parsedUri.pathname.replace(/^\/+/, ''));
  } catch {
    throw new Error('MONGODB_URI must be a valid MongoDB URI');
  }

  if (!['mongodb:', 'mongodb+srv:'].includes(parsedUri.protocol)) {
    throw new Error('MONGODB_URI must use the MongoDB protocol');
  }
  if (databaseName && databaseName !== APPROVED_DATABASE_NAME) {
    throw new Error(
      'MONGODB_URI database path does not match MONGODB_DB_NAME'
    );
  }

  return true;
};

module.exports = { assertSafeLiveDatabaseEnvironment };
