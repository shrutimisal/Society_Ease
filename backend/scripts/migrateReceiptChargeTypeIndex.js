/**
 * Explicit, guarded migration from single-receipt-per-bill/payment indexes to
 * one receipt per (bill, payment, chargeType) with non-unique payment lookup.
 *
 * This script never reads .env, changes receipt documents, or runs implicitly.
 * See docs/receipt-index-migration.md before any operator runs it.
 */
const mongoose = require('mongoose');
const Receipt = require('../src/modules/receipts/receipt.model');
const {
  sameIndexDefinition,
  sameIndexKey,
} = require('./indexAuditUtils');

const CONFIRMATION_FLAG = '--confirm-receipt-index-migration';

const EXPECTED_RECEIPT_UNIQUE_INDEX = Object.freeze({
  key: { bill: 1, payment: 1, chargeType: 1 },
  unique: true,
  name: 'bill_payment_charge_type_unique',
});

const LEGACY_UNIQUE_KEY_SETS = Object.freeze([
  Object.freeze({ bill: 1 }),
  Object.freeze({ payment: 1 }),
  Object.freeze({ bill: 1, payment: 1 }),
]);

const databaseNameFromUri = (uri) =>
  decodeURIComponent(new URL(uri).pathname.replace(/^\/+/, ''));

const isLegacyConflictingUniqueIndex = (index) =>
  index?.unique === true &&
  LEGACY_UNIQUE_KEY_SETS.some((legacyKey) => sameIndexKey(legacyKey, index.key || {}));

const runPreflight = async (db) => {
  const existing = new Set(
    (await db.listCollections().toArray()).map((c) => c.name)
  );
  if (!existing.has(Receipt.collection.collectionName)) {
    return { collectionMissing: true };
  }

  const collection = db.collection(Receipt.collection.collectionName);
  const invalidChargeType = await collection.countDocuments({
    chargeType: {
      $exists: true,
      $ne: null,
      $nin: ['maintenance', 'parking'],
    },
  });
  if (invalidChargeType > 0) {
    throw new Error(
      `${invalidChargeType} receipt(s) have an unsupported chargeType; no changes were made`
    );
  }

  const duplicates = await collection
    .aggregate([
      {
        $group: {
          _id: {
            bill: '$bill',
            payment: '$payment',
            chargeType: '$chargeType',
          },
          count: { $sum: 1 },
        },
      },
      { $match: { count: { $gt: 1 } } },
      { $limit: 1 },
    ])
    .toArray();
  if (duplicates.length > 0) {
    throw new Error(
      'Duplicate (bill, payment, chargeType) receipt groups exist; no changes were made'
    );
  }

  return { collectionMissing: false };
};

const inspectReceiptIndexes = async (collection) => {
  const indexes = await collection.indexes();
  const sameKeyTargets = indexes.filter((index) =>
    sameIndexKey(EXPECTED_RECEIPT_UNIQUE_INDEX.key, index.key || {})
  );
  const incompatibleTarget = sameKeyTargets.find(
    (index) => !sameIndexDefinition(EXPECTED_RECEIPT_UNIQUE_INDEX, index)
  );
  if (incompatibleTarget) {
    throw new Error(
      `Existing index "${incompatibleTarget.name || '(unnamed)'}" has (bill, payment, chargeType) keys with incompatible options; aborting`
    );
  }

  const target = sameKeyTargets.find((index) =>
    sameIndexDefinition(EXPECTED_RECEIPT_UNIQUE_INDEX, index)
  );
  const legacyUniqueIndexes = indexes.filter(isLegacyConflictingUniqueIndex);

  if (!target && legacyUniqueIndexes.length > 0) {
    return { action: 'stage-compound', target: null, legacyUniqueIndexes };
  }
  if (!target) {
    return { action: 'create', target: null, legacyUniqueIndexes: [] };
  }
  if (legacyUniqueIndexes.length > 0) {
    return { action: 'drop-legacy', target, legacyUniqueIndexes };
  }
  return { action: 'skip', target, legacyUniqueIndexes: [] };
};

const ensureSchemaIndexes = async (
  collection,
  schemaIndexes = Receipt.schema.indexes()
) => {
  const current = await collection.indexes();
  for (const [key, options = {}] of schemaIndexes) {
    if (sameIndexKey(key, EXPECTED_RECEIPT_UNIQUE_INDEX.key)) continue;
    const expected = { key, ...options };
    const existingExact = current.find((index) => sameIndexDefinition(expected, index));
    if (existingExact) continue;
    const sameKeyConflict = current.find(
      (index) => sameIndexKey(key, index.key || {}) && !sameIndexDefinition(expected, index)
    );
    if (sameKeyConflict) {
      throw new Error(
        `Existing Receipt index "${sameKeyConflict.name || '(unnamed)'}" conflicts with expected schema index ${JSON.stringify(key)}; aborting`
      );
    }
    await collection.createIndex(key, options);
  }
};

const executeReceiptIndexMigration = async (
  collection,
  { schemaIndexes = Receipt.schema.indexes() } = {}
) => {
  const plan = await inspectReceiptIndexes(collection);

  if (plan.action === 'create' || plan.action === 'stage-compound') {
    const { key, ...options } = EXPECTED_RECEIPT_UNIQUE_INDEX;
    await collection.createIndex(key, options);
    const afterCreate = await collection.indexes();
    const verified = afterCreate.find((index) =>
      sameIndexDefinition(EXPECTED_RECEIPT_UNIQUE_INDEX, index)
    );
    if (!verified) {
      throw new Error('Failed to verify newly created Receipt compound unique index');
    }
  }

  if (plan.action === 'stage-compound' || plan.action === 'drop-legacy') {
    for (const legacyIndex of plan.legacyUniqueIndexes) {
      await collection.dropIndex(legacyIndex.name);
      console.log(`Dropped obsolete unique index ${legacyIndex.name}`);
    }
    const afterDrop = await collection.indexes();
    if (afterDrop.some(isLegacyConflictingUniqueIndex)) {
      throw new Error(
        'Conflicting legacy Receipt unique index still exists after drop; aborting'
      );
    }
  }

  await ensureSchemaIndexes(collection, schemaIndexes);
  return plan;
};

const run = async () => {
  if (!process.argv.includes(CONFIRMATION_FLAG)) {
    throw new Error(`Refusing to run without ${CONFIRMATION_FLAG}`);
  }
  if (!process.env.MONGODB_URI || !process.env.MONGODB_DB_NAME) {
    throw new Error('MONGODB_URI and MONGODB_DB_NAME must be provided explicitly');
  }
  const uriDb = databaseNameFromUri(process.env.MONGODB_URI);
  if (uriDb && uriDb !== process.env.MONGODB_DB_NAME) {
    throw new Error('MONGODB_URI database path does not match MONGODB_DB_NAME');
  }

  await mongoose.connect(process.env.MONGODB_URI, {
    dbName: process.env.MONGODB_DB_NAME,
    autoIndex: false,
    autoCreate: false,
    serverSelectionTimeoutMS: 10000,
  });

  try {
    const preflight = await runPreflight(mongoose.connection.db);
    if (preflight.collectionMissing) {
      console.log('Receipt collection does not exist; skipping index migration.');
      return { skipped: true, reason: 'collection_missing' };
    }
    const plan = await executeReceiptIndexMigration(Receipt.collection);
    console.log('Receipt charge-type index migration completed. No documents were modified.');
    return plan;
  } finally {
    if (mongoose.connection.readyState !== 0) {
      await mongoose.disconnect();
    }
  }
};

if (require.main === module) {
  run().catch((error) => {
    const message = String(error.message || '').replace(
      /mongodb(?:\+srv)?:\/\/[^\s]+/gi,
      'mongodb://[redacted]'
    );
    console.error(`Receipt index migration stopped: ${message}`);
    process.exitCode = 1;
  });
}

module.exports = {
  CONFIRMATION_FLAG,
  EXPECTED_RECEIPT_UNIQUE_INDEX,
  LEGACY_UNIQUE_KEY_SETS,
  isLegacyConflictingUniqueIndex,
  runPreflight,
  inspectReceiptIndexes,
  executeReceiptIndexMigration,
  run,
};
