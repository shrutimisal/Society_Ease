const mongoose = require('mongoose');

const CONFIRMATION_FLAG = '--confirm-remove-legacy-flat-state';
const LEGACY_FIELDS = Object.freeze({
  flats: ['isOccupied', 'is_occupied', 'occupancyStatus', 'occupancy_status'],
  residentprofiles: [
    'isOccupied',
    'is_occupied',
    'occupancyStatus',
    'occupancy_status',
  ],
});

const removeLegacyFlatState = async (db) => {
  const collections = new Set(
    (await db.listCollections().toArray()).map(({ name }) => name)
  );
  const results = [];

  for (const [collectionName, fields] of Object.entries(LEGACY_FIELDS)) {
    if (!collections.has(collectionName)) {
      results.push({ collection: collectionName, modifiedCount: 0 });
      continue;
    }

    const collection = db.collection(collectionName);
    const result = await collection.updateMany(
      { $or: fields.map((field) => ({ [field]: { $exists: true } })) },
      { $unset: Object.fromEntries(fields.map((field) => [field, ''])) }
    );
    results.push({
      collection: collectionName,
      matchedCount: result.matchedCount,
      modifiedCount: result.modifiedCount,
    });
  }
  return results;
};

const run = async () => {
  if (!process.argv.includes(CONFIRMATION_FLAG)) {
    throw new Error(`Pass ${CONFIRMATION_FLAG} after backup and review.`);
  }
  if (!process.env.MONGODB_URI || process.env.MONGODB_DB_NAME !== 'test') {
    throw new Error(
      'Provide MONGODB_URI and explicitly set MONGODB_DB_NAME=test.'
    );
  }

  let uriDatabase;
  try {
    uriDatabase = decodeURIComponent(
      new URL(process.env.MONGODB_URI).pathname.replace(/^\/+/, '')
    );
  } catch {
    throw new Error('MONGODB_URI is not a valid MongoDB URI.');
  }
  if (uriDatabase && uriDatabase !== 'test') {
    throw new Error('MONGODB_URI database path must be test.');
  }

  await mongoose.connect(process.env.MONGODB_URI, {
    dbName: 'test',
    autoIndex: false,
    autoCreate: false,
    serverSelectionTimeoutMS: 10000,
  });
  try {
    const results = await removeLegacyFlatState(mongoose.connection.db);
    console.log(JSON.stringify({ cleanup: 'completed', results }));
  } finally {
    await mongoose.disconnect();
  }
};

if (require.main === module) {
  run().catch((error) => {
    const safeMessage = error.message.replace(
      process.env.MONGODB_URI || '\u0000',
      '[configured MongoDB URI]'
    );
    console.error(`Legacy flat-state cleanup stopped: ${safeMessage}`);
    process.exitCode = 1;
  });
}

module.exports = { LEGACY_FIELDS, removeLegacyFlatState };
