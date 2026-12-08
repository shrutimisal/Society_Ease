/**
 * Explicit, guarded reconciliation for the approved Society Ease index set.
 *
 * This script does not load .env and never changes documents. It refuses to
 * run without an explicit confirmation flag and performs all duplicate,
 * preservation, and current-definition checks before the first index mutation.
 *
 * The staged sparse email index is also the permanent final index. Its stable
 * name is email_1_sparse, which is declared by the User schema. Keeping that
 * staged index avoids an unsafe drop-and-rename gap.
 *
 * Usage (later, after separate approval):
 *   MONGODB_URI="$MONGODB_URI" MONGODB_DB_NAME="$MONGODB_DB_NAME" \
 *   node scripts/reconcileSocietyEaseIndexes.js \
 *   --confirm-society-ease-index-migration
 */

const mongoose = require('mongoose');
const User = require('../src/modules/users/user.model');
const Membership = require('../src/modules/memberships/membership.model');
const Payment = require('../src/modules/payments/payment.model');
const {
  describeIndex,
  findDuplicateGroups,
  optionDifferences,
  sameIndexDefinition,
  sameIndexKey,
  sameKeyParallelPartialIndex,
  sameNamedIndexDefinition,
  unexpectedIndexOptionKeys,
} = require('./indexAuditUtils');

const CONFIRMATION_FLAG = '--confirm-society-ease-index-migration';
const LEGACY_EMAIL_INDEX_NAME = 'email_1';
const FINAL_EMAIL_INDEX_NAME = 'email_1_sparse';

const EXPECTED = Object.freeze({
  userEmail: {
    label: 'User email',
    collection: () => User.collection,
    index: {
      key: { email: 1 },
      unique: true,
      sparse: true,
      name: FINAL_EMAIL_INDEX_NAME,
    },
  },
  userUsername: {
    label: 'User username',
    collection: () => User.collection,
    index: {
      key: { username: 1 },
      unique: true,
      sparse: true,
      name: 'username_1',
    },
  },
  membershipFlat: {
    label: 'Membership society/flat',
    collection: () => Membership.collection,
    index: {
      key: { society: 1, flat: 1 },
      unique: true,
      partialFilterExpression: { flat: { $type: 'objectId' } },
      name: 'one_membership_per_flat',
    },
  },
  gatewayPaymentId: {
    label: 'Payment gateway payment ID',
    collection: () => Payment.collection,
    index: {
      key: { gatewayPaymentId: 1 },
      unique: true,
      partialFilterExpression: { gatewayPaymentId: { $type: 'string' } },
      name: 'payment_gateway_payment_unique',
    },
  },
  activeOnlineBill: {
    label: 'Payment active online bill',
    collection: () => Payment.collection,
    index: {
      key: { bill: 1 },
      unique: true,
      partialFilterExpression: { paymentMethod: 'online', status: 'initiated' },
      name: 'online_initiated_bill_unique',
    },
  },
});

const PRESERVED_INDEXES = Object.freeze([
  {
    label: 'Membership user/society binding',
    collection: () => Membership.collection,
    index: { key: { user: 1, society: 1 }, unique: true, name: 'user_1_society_1' },
  },
  {
    label: 'Membership society/status/role lookup',
    collection: () => Membership.collection,
    index: { key: { society: 1, status: 1, role: 1 }, name: 'society_1_status_1_role_1' },
  },
  {
    label: 'Membership flat/status lookup',
    collection: () => Membership.collection,
    index: { key: { flat: 1, status: 1 }, name: 'flat_1_status_1' },
  },
  {
    label: 'Payment completed-payment protection',
    collection: () => Payment.collection,
    index: {
      key: { bill: 1 },
      unique: true,
      partialFilterExpression: { status: 'completed' },
      name: 'bill_1',
    },
  },
  {
    label: 'Payment offline transaction-reference protection',
    collection: () => Payment.collection,
    index: {
      key: { society: 1, transactionReference: 1 },
      unique: true,
      partialFilterExpression: {
        paymentMethod: 'offline',
        transactionReference: { $type: 'string' },
        status: { $in: ['pending_verification', 'completed'] },
      },
      name: 'society_1_transactionReference_1',
    },
  },
  {
    label: 'Payment gateway-order protection',
    collection: () => Payment.collection,
    index: {
      key: { gatewayOrderId: 1 },
      unique: true,
      partialFilterExpression: { gatewayOrderId: { $type: 'string' } },
      name: 'gatewayOrderId_1',
    },
  },
  {
    label: 'Payment society recency lookup',
    collection: () => Payment.collection,
    index: { key: { society: 1, createdAt: -1 }, name: 'society_1_createdAt_-1' },
  },
  {
    label: 'Payment society/status recency lookup',
    collection: () => Payment.collection,
    index: {
      key: { society: 1, status: 1, createdAt: -1 },
      name: 'society_1_status_1_createdAt_-1',
    },
  },
  {
    label: 'Payment flat recency lookup',
    collection: () => Payment.collection,
    index: { key: { flat: 1, createdAt: -1 }, name: 'flat_1_createdAt_-1' },
  },
  {
    label: 'Payment payer recency lookup',
    collection: () => Payment.collection,
    index: { key: { payer: 1, createdAt: -1 }, name: 'payer_1_createdAt_-1' },
  },
]);

const LEGACY_EMAIL_INDEX = {
  key: { email: 1 },
  unique: true,
  sparse: false,
  name: LEGACY_EMAIL_INDEX_NAME,
};

const completedPaymentProtection = {
  key: { bill: 1 },
  unique: true,
  partialFilterExpression: { status: 'completed' },
  name: 'bill_1',
};

const databaseNameFromUri = (uri) =>
  decodeURIComponent(new URL(uri).pathname.replace(/^\/+/, ''));

const indexesWithKey = (indexes, key) =>
  indexes.filter((index) => sameIndexKey(index.key, key));

const createIndexOptions = (index) => {
  const { key, ...options } = index;
  return options;
};

const assertExactNamedIndex = (indexes, expected, label) => {
  const actual = indexes.find((index) => index.name === expected.name);
  if (!actual || !sameNamedIndexDefinition(expected, actual)) {
    throw new Error(
      `${label} is missing or has changed options: expected ${JSON.stringify(
        describeIndex(expected)
      )}`
    );
  }
  if (unexpectedIndexOptionKeys(actual).length > 0) {
    throw new Error(`${label} has unexpected index options; aborting`);
  }
  return actual;
};

const assertExactLegacyEmailIndex = (indexes) => {
  const sameKey = indexesWithKey(indexes, LEGACY_EMAIL_INDEX.key);
  const legacy = sameKey.find((index) => index.name === LEGACY_EMAIL_INDEX_NAME);
  const unexpectedSameKey = sameKey.filter(
    (index) =>
      index.name !== LEGACY_EMAIL_INDEX_NAME && index.name !== FINAL_EMAIL_INDEX_NAME
  );
  if (!legacy || unexpectedSameKey.length > 0) {
    throw new Error('Expected the exact legacy User email index named email_1; aborting');
  }
  if (!sameIndexDefinition(LEGACY_EMAIL_INDEX, legacy)) {
    throw new Error(
      `Legacy User email index options differ: ${JSON.stringify(
        optionDifferences(LEGACY_EMAIL_INDEX, legacy)
      )}`
    );
  }
  if (unexpectedIndexOptionKeys(legacy).length > 0) {
    throw new Error('Legacy User email index has unexpected options; aborting');
  }
  return legacy;
};

const assertNoDuplicateData = async (operation) => {
  const duplicateGroups = await findDuplicateGroups(operation.collection, operation.index);
  if (duplicateGroups.duplicateGroups > 0) {
    throw new Error(
      `${operation.label} has ${duplicateGroups.duplicateGroups} duplicate group(s); no index changes were made`
    );
  }
};

const inspectEmailOperation = async (operation) => {
  const indexes = await operation.collection.indexes();
  const final = indexes.find((index) =>
    sameNamedIndexDefinition(operation.index, index)
  );
  const legacy = indexes.find((index) => index.name === LEGACY_EMAIL_INDEX_NAME);
  const sameKey = indexesWithKey(indexes, operation.index.key);

  if (final) {
    if (unexpectedIndexOptionKeys(final).length > 0) {
      throw new Error('Final User email index has unexpected options; aborting');
    }
    if (legacy) {
      assertExactLegacyEmailIndex(indexes);
      return { ...operation, indexes, action: 'drop-legacy', existing: final, legacy };
    }
    if (sameKey.some((index) => index.name !== FINAL_EMAIL_INDEX_NAME)) {
      throw new Error('An unexpected second User email index exists; aborting');
    }
    return { ...operation, indexes, action: 'skip', existing: final, legacy: null };
  }

  if (legacy) {
    assertExactLegacyEmailIndex(indexes);
    if (sameKey.length !== 1) {
      throw new Error('A second User email index has incompatible options; aborting');
    }
    return { ...operation, indexes, action: 'stage-email', existing: null, legacy };
  }

  if (sameKey.length > 0) {
    throw new Error('An unexpected User email index exists; aborting');
  }
  return { ...operation, indexes, action: 'create', existing: null, legacy: null };
};

const inspectOperation = async (operation) => {
  if (operation.label === EXPECTED.userEmail.label) {
    return inspectEmailOperation(operation);
  }

  const indexes = await operation.collection.indexes();
  const exact = indexes.find((index) =>
    sameNamedIndexDefinition(operation.index, index)
  );
  if (exact) {
    if (unexpectedIndexOptionKeys(exact).length > 0) {
      throw new Error(`${operation.label} has unexpected index options; aborting`);
    }
    return { ...operation, indexes, action: 'skip', existing: exact };
  }

  const sameKey = indexesWithKey(indexes, operation.index.key);
  if (sameKey.length === 0) {
    return { ...operation, indexes, action: 'create', existing: null };
  }

  const parallelPartial = sameKey.every((index) =>
    sameKeyParallelPartialIndex(operation.index, index)
  );
  if (parallelPartial) {
    return { ...operation, indexes, action: 'create', existing: null };
  }

  throw new Error(
    `${operation.label} has incompatible existing index options: ${JSON.stringify(
      sameKey.map(describeIndex)
    )}`
  );
};

const validatePreservedIndexes = (indexes, preservedIndexes = PRESERVED_INDEXES) => {
  for (const preserved of preservedIndexes) {
    assertExactNamedIndex(indexes, preserved.index, preserved.label);
  }
  return true;
};

const assertPreservedIndexes = async () => {
  for (const collection of [Membership.collection, Payment.collection]) {
    const indexes = await collection.indexes();
    const preservedForCollection = PRESERVED_INDEXES.filter(
      (preserved) => preserved.collection().collectionName === collection.collectionName
    );
    validatePreservedIndexes(indexes, preservedForCollection);
  }
};

const captureAffectedIndexes = async () =>
  new Map(
    await Promise.all(
      [User.collection, Membership.collection, Payment.collection].map(async (collection) => [
        collection.collectionName,
        await collection.indexes(),
      ])
    )
  );

const assertNoDuplicateDataForTargets = async (operations) => {
  for (const operation of operations) {
    await assertNoDuplicateData(operation);
  }
};

const assertAffectedIndexesUnchanged = async (before) => {
  const allowedAdded = new Set(Object.values(EXPECTED).map((operation) => operation.index.name));
  for (const collection of [User.collection, Membership.collection, Payment.collection]) {
    const previous = before.get(collection.collectionName) || [];
    const current = await collection.indexes();
    for (const oldIndex of previous) {
      if (oldIndex.name === LEGACY_EMAIL_INDEX_NAME) continue;
      assertExactNamedIndex(current, oldIndex, `Preserved ${collection.collectionName}.${oldIndex.name}`);
    }
    for (const currentIndex of current) {
      const existed = previous.some((oldIndex) => oldIndex.name === currentIndex.name);
      if (!existed && !allowedAdded.has(currentIndex.name)) {
        throw new Error(
          `Unexpected index appeared on ${collection.collectionName}: ${currentIndex.name}`
        );
      }
    }
  }
};

const planOperations = async () => {
  await assertPreservedIndexes();
  const operations = [];
  for (const operation of Object.values(EXPECTED)) {
    const inspected = await inspectOperation({
      ...operation,
      collection: operation.collection(),
    });
    operations.push(inspected);
  }
  await assertNoDuplicateDataForTargets(operations);
  return { operations, before: await captureAffectedIndexes() };
};

const verifyCreatedIndex = async (operation) => {
  const indexes = await operation.collection.indexes();
  return assertExactNamedIndex(indexes, operation.index, operation.label);
};

const createAndVerifyIndex = async (operation) => {
  console.log(`Creating ${operation.label}: ${JSON.stringify(describeIndex(operation.index))}`);
  await operation.collection.createIndex(
    operation.index.key,
    createIndexOptions(operation.index)
  );
  await verifyCreatedIndex(operation);
};

const dropLegacyAfterFinalVerified = async (operation) => {
  await verifyCreatedIndex(operation);
  const indexes = await operation.collection.indexes();
  const legacy = assertExactLegacyEmailIndex(indexes);
  console.log(`Dropping only verified legacy User email index ${legacy.name}`);
  await operation.collection.dropIndex(LEGACY_EMAIL_INDEX_NAME);
  await verifyCreatedIndex(operation);
  const afterDrop = await operation.collection.indexes();
  if (afterDrop.some((index) => index.name === LEGACY_EMAIL_INDEX_NAME)) {
    throw new Error('Legacy User email index still exists after drop; aborting');
  }
};

const executeOperation = async (operation) => {
  if (operation.action === 'skip') {
    console.log(`Already compliant: ${operation.label}`);
    return;
  }
  if (operation.action === 'drop-legacy') {
    await dropLegacyAfterFinalVerified(operation);
    return;
  }
  if (operation.action === 'stage-email') {
    await createAndVerifyIndex(operation);
    await dropLegacyAfterFinalVerified(operation);
    return;
  }
  await createAndVerifyIndex(operation);
};

const verifyFinalState = async (before) => {
  await assertPreservedIndexes();
  for (const operation of Object.values(EXPECTED)) {
    await verifyCreatedIndex({
      ...operation,
      collection: operation.collection(),
    });
  }
  await assertAffectedIndexesUnchanged(before);
};

const run = async () => {
  if (!process.argv.includes(CONFIRMATION_FLAG)) {
    throw new Error(`Refusing to run without ${CONFIRMATION_FLAG}`);
  }
  if (!process.env.MONGODB_URI || !process.env.MONGODB_DB_NAME) {
    throw new Error('MONGODB_URI and MONGODB_DB_NAME must be provided explicitly');
  }
  const uriDatabase = databaseNameFromUri(process.env.MONGODB_URI);
  if (uriDatabase && uriDatabase !== process.env.MONGODB_DB_NAME) {
    throw new Error('MONGODB_URI database path does not match MONGODB_DB_NAME');
  }

  await mongoose.connect(process.env.MONGODB_URI, {
    dbName: process.env.MONGODB_DB_NAME,
    autoIndex: false,
    autoCreate: false,
    serverSelectionTimeoutMS: 10000,
  });

  try {
    const { operations, before } = await planOperations();
    console.log(
      `Preflight passed. Planned actions: ${JSON.stringify(
        operations.map(({ label, action }) => ({ label, action }))
      )}`
    );
    for (const operation of operations) {
      await executeOperation(operation);
    }
    await verifyFinalState(before);
    console.log('Index reconciliation completed. No documents or unrelated indexes were modified.');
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
    console.error(`Index reconciliation stopped: ${message || error.codeName || error.name || 'Error'}`);
    process.exitCode = 1;
  });
}

module.exports = {
  CONFIRMATION_FLAG,
  EXPECTED,
  FINAL_EMAIL_INDEX_NAME,
  LEGACY_EMAIL_INDEX,
  completedPaymentProtection,
  PRESERVED_INDEXES,
  assertAffectedIndexesUnchanged,
  assertExactLegacyEmailIndex,
  assertPreservedIndexes,
  executeOperation,
  inspectOperation,
  planOperations,
  validatePreservedIndexes,
  run,
  verifyCreatedIndex,
};
