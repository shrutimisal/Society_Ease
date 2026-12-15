/**
 * Explicit, guarded index migration and duplicate preflight for the Shop Owner module.
 *
 * This script does not load .env, does not alter documents, and refuses to run
 * without --confirm-shop-module-index-migration and explicit MONGODB_URI / MONGODB_DB_NAME.
 * See docs/shop-module-migration.md before running against any live database.
 */

const mongoose = require('mongoose');
const Shop = require('../src/modules/shops/shop.model');
const ShopProfile = require('../src/modules/shops/shopProfile.model');
const Membership = require('../src/modules/memberships/membership.model');
const Bill = require('../src/modules/bills/bill.model');
const Payment = require('../src/modules/payments/payment.model');
const PaymentWebhookEvent = require('../src/modules/payments/paymentWebhookEvent.model');
const Receipt = require('../src/modules/receipts/receipt.model');
const {
  findDuplicateGroups,
  sameIndexDefinition,
  sameIndexKey,
  sameNamedIndexDefinition,
} = require('./indexAuditUtils');

const CONFIRMATION_FLAG = '--confirm-shop-module-index-migration';
const LEGACY_BILL_CYCLE_INDEX_NAME = 'society_1_flat_1_billingYear_1_billingMonth_1';

const EXPECTED_BILL_FLAT_CYCLE_INDEX = Object.freeze({
  key: { society: 1, flat: 1, billingYear: 1, billingMonth: 1 },
  unique: true,
  partialFilterExpression: { flat: { $type: 'objectId' } },
  name: 'one_bill_per_flat_cycle',
});

const EXPECTED_BILL_SHOP_CYCLE_INDEX = Object.freeze({
  key: { society: 1, shop: 1, billingYear: 1, billingMonth: 1 },
  unique: true,
  partialFilterExpression: { shop: { $type: 'objectId' } },
  name: 'one_bill_per_shop_cycle',
});

const EXPECTED_MEMBERSHIP_SHOP_INDEX = Object.freeze({
  key: { society: 1, shops: 1 },
  unique: true,
  partialFilterExpression: { shops: { $type: 'objectId' } },
  name: 'one_membership_per_shop',
});

const LEGACY_BILL_CYCLE_INDEX = Object.freeze({
  key: { society: 1, flat: 1, billingYear: 1, billingMonth: 1 },
  unique: true,
  sparse: false,
  name: LEGACY_BILL_CYCLE_INDEX_NAME,
});

const databaseNameFromUri = (uri) =>
  decodeURIComponent(new URL(uri).pathname.replace(/^\/+/, ''));

const findUnwoundShopDuplicates = async (collection, arrayField = 'shops') => {
  const result = await collection
    .aggregate([
      { $match: { [arrayField]: { $type: 'objectId' } } },
      { $unwind: `$${arrayField}` },
      {
        $group: {
          _id: { society: '$society', shop: `$${arrayField}` },
          count: { $sum: 1 },
        },
      },
      { $match: { count: { $gt: 1 } } },
      { $count: 'duplicateGroups' },
    ])
    .toArray();
  return result[0]?.duplicateGroups || 0;
};

const inspectBillCycleIndex = async (collection) => {
  const indexes = await collection.indexes();
  const partialFlat = indexes.find((index) =>
    sameNamedIndexDefinition(EXPECTED_BILL_FLAT_CYCLE_INDEX, index)
  );
  const legacyFlat = indexes.find(
    (index) => index.name === LEGACY_BILL_CYCLE_INDEX_NAME
  );
  const sameKey = indexes.filter((index) =>
    sameIndexKey(EXPECTED_BILL_FLAT_CYCLE_INDEX.key, index.key)
  );

  if (partialFlat) {
    if (legacyFlat) {
      if (!sameIndexDefinition(LEGACY_BILL_CYCLE_INDEX, legacyFlat)) {
        throw new Error(
          `Legacy Bill cycle index "${legacyFlat.name}" has unexpected options; aborting`
        );
      }
      return { action: 'drop-legacy', partialFlat, legacyFlat };
    }
    if (
      sameKey.some((index) => index.name !== EXPECTED_BILL_FLAT_CYCLE_INDEX.name)
    ) {
      throw new Error('Unexpected duplicate Bill flat cycle index exists; aborting');
    }
    return { action: 'skip', partialFlat, legacyFlat: null };
  }

  if (legacyFlat) {
    if (!sameIndexDefinition(LEGACY_BILL_CYCLE_INDEX, legacyFlat)) {
      throw new Error(
        `Legacy Bill cycle index "${legacyFlat.name}" has unexpected options; aborting`
      );
    }
    return { action: 'stage-partial', partialFlat: null, legacyFlat };
  }

  if (sameKey.length > 0) {
    throw new Error('Incompatible Bill flat cycle index exists; aborting');
  }
  return { action: 'create', partialFlat: null, legacyFlat: null };
};

const executeBillCycleMigration = async (collection) => {
  const plan = await inspectBillCycleIndex(collection);
  if (plan.action === 'skip') {
    return plan;
  }

  if (plan.action === 'create' || plan.action === 'stage-partial') {
    const { key, ...options } = EXPECTED_BILL_FLAT_CYCLE_INDEX;
    await collection.createIndex(key, options);
    const indexes = await collection.indexes();
    const verified = indexes.find((index) =>
      sameNamedIndexDefinition(EXPECTED_BILL_FLAT_CYCLE_INDEX, index)
    );
    if (!verified) {
      throw new Error('Failed to verify newly created partial Bill flat cycle index');
    }
  }

  if (plan.action === 'stage-partial' || plan.action === 'drop-legacy') {
    await collection.dropIndex(LEGACY_BILL_CYCLE_INDEX_NAME);
    const afterDrop = await collection.indexes();
    if (afterDrop.some((index) => index.name === LEGACY_BILL_CYCLE_INDEX_NAME)) {
      throw new Error('Legacy Bill cycle index still exists after drop; aborting');
    }
  }

  return plan;
};

const ensureModelIndexes = async (Model) => {
  for (const [key, options] of Model.schema.indexes()) {
    await Model.collection.createIndex(key, options);
  }
};

const runPreflight = async (db) => {
  const existing = new Set(
    (await db.listCollections().toArray()).map((c) => c.name)
  );

  if (existing.has(Shop.collection.collectionName)) {
    const dupShops = await findDuplicateGroups(Shop.collection, {
      key: { society: 1, shopNumber: 1 },
      unique: true,
    });
    if (dupShops.duplicateGroups > 0) {
      throw new Error('Duplicate (society, shopNumber) shops exist; aborting');
    }
  }

  if (existing.has(Membership.collection.collectionName)) {
    const dupMembershipShops = await findUnwoundShopDuplicates(
      Membership.collection,
      'shops'
    );
    if (dupMembershipShops > 0) {
      throw new Error('Duplicate (society, shop) membership links exist; aborting');
    }
  }

  if (existing.has(ShopProfile.collection.collectionName)) {
    const dupProfileShops = await findUnwoundShopDuplicates(
      ShopProfile.collection,
      'shops'
    );
    if (dupProfileShops > 0) {
      throw new Error('Duplicate (society, shop) shop profiles exist; aborting');
    }
  }

  if (existing.has(Bill.collection.collectionName)) {
    const invalidBills = await Bill.collection.countDocuments({
      $and: [
        { flat: { $not: { $type: 'objectId' } } },
        { shop: { $not: { $type: 'objectId' } } },
      ],
    });
    if (invalidBills > 0) {
      throw new Error(
        `${invalidBills} bill(s) have neither a flat nor a shop ObjectId; aborting`
      );
    }

    const dupFlatBills = await findDuplicateGroups(
      Bill.collection,
      EXPECTED_BILL_FLAT_CYCLE_INDEX
    );
    if (dupFlatBills.duplicateGroups > 0) {
      throw new Error('Duplicate flat bills exist for a billing cycle; aborting');
    }

    const dupShopBills = await findDuplicateGroups(
      Bill.collection,
      EXPECTED_BILL_SHOP_CYCLE_INDEX
    );
    if (dupShopBills.duplicateGroups > 0) {
      throw new Error('Duplicate shop bills exist for a billing cycle; aborting');
    }
  }

  if (existing.has(PaymentWebhookEvent.collection.collectionName)) {
    const dupWebhookEvents = await findDuplicateGroups(
      PaymentWebhookEvent.collection,
      {
        key: { provider: 1, eventId: 1 },
        unique: true,
      }
    );
    if (dupWebhookEvents.duplicateGroups > 0) {
      throw new Error('Duplicate (provider, eventId) payment webhook events exist; aborting');
    }
  }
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
    await runPreflight(mongoose.connection.db);
    await executeBillCycleMigration(Bill.collection);
    await ensureModelIndexes(Bill);
    await ensureModelIndexes(Payment);
    await ensureModelIndexes(PaymentWebhookEvent);
    await ensureModelIndexes(Receipt);
    await ensureModelIndexes(Membership);
    await ensureModelIndexes(Shop);
    await ensureModelIndexes(ShopProfile);
    console.log('Shop module index migration completed. No documents were modified.');
  } finally {
    await mongoose.disconnect();
  }
};

if (require.main === module) {
  run().catch((error) => {
    const message = String(error.message || '').replace(
      /mongodb(?:\+srv)?:\/\/[^\s]+/gi,
      'mongodb://[redacted]'
    );
    console.error(`Shop module index migration stopped: ${message}`);
    process.exitCode = 1;
  });
}

module.exports = {
  CONFIRMATION_FLAG,
  LEGACY_BILL_CYCLE_INDEX_NAME,
  EXPECTED_BILL_FLAT_CYCLE_INDEX,
  EXPECTED_BILL_SHOP_CYCLE_INDEX,
  EXPECTED_MEMBERSHIP_SHOP_INDEX,
  findUnwoundShopDuplicates,
  inspectBillCycleIndex,
  executeBillCycleMigration,
  runPreflight,
  run,
};
