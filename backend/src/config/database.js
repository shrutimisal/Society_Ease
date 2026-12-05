const mongoose = require('mongoose');

const resolveAutoIndex = (environment = process.env) => {
  const configured = environment.MONGODB_AUTO_INDEX;
  if (configured === 'true' && environment.NODE_ENV === 'production') {
    throw new Error(
      'MONGODB_AUTO_INDEX cannot be enabled in production; use a reviewed index migration'
    );
  }
  if (configured === 'true') return true;
  if (configured === 'false') return false;
  if (configured !== undefined) {
    throw new Error('MONGODB_AUTO_INDEX must be "true" or "false"');
  }
  return false;
};

const connectDB = async ({
  exitOnFailure = true,
  autoIndex = resolveAutoIndex(),
  autoCreate = false,
  serverSelectionTimeoutMS = 10000,
} = {}) => {
  const mongoUri = process.env.MONGODB_URI;

  if (!mongoUri || !mongoUri.trim()) {
    const err = new Error('MONGODB_URI environment variable is not configured');
    console.error('MongoDB Connection Failed:', err.message);
    if (exitOnFailure) {
      process.exit(1);
    }
    throw err;
  }

  try {
    const databaseName = process.env.MONGODB_DB_NAME;
    const uriDatabaseName = decodeURIComponent(
      new URL(mongoUri).pathname.replace(/^\/+/, '')
    );
    if (databaseName && uriDatabaseName && databaseName !== uriDatabaseName) {
      throw new Error('MONGODB_DB_NAME must match the database name in MONGODB_URI');
    }

    const connectionOptions = {
      autoIndex,
      autoCreate,
      serverSelectionTimeoutMS,
      socketTimeoutMS: 45000,
    };
    if (databaseName) connectionOptions.dbName = databaseName;

    const connection = await mongoose.connect(mongoUri, {
      ...connectionOptions,
    });

    console.log(`MongoDB Connected: ${connection.connection.host}`);
    return connection;
  } catch (error) {
    console.error('MongoDB Connection Failed:', error.message);
    if (exitOnFailure) {
      process.exit(1);
    }
    throw error;
  }
};

module.exports = connectDB;
module.exports.resolveAutoIndex = resolveAutoIndex;
