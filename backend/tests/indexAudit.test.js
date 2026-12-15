const { test } = require('node:test');
const assert = require('node:assert/strict');

const {
  buildDuplicatePipeline,
  optionDifferences,
  sameIndexDefinition,
  sameKeyParallelPartialIndex,
} = require('../scripts/indexAuditUtils');
const {
  EXPECTED,
  FINAL_EMAIL_INDEX_NAME,
  PRESERVED_INDEXES,
  assertExactLegacyEmailIndex,
  executeOperation,
  inspectOperation,
  validatePreservedIndexes,
  completedPaymentProtection,
} = require('../scripts/reconcileSocietyEaseIndexes');
const Receipt = require('../src/modules/receipts/receipt.model');
const PaymentWebhookEvent = require('../src/modules/payments/paymentWebhookEvent.model');
const {
  MODELS: VERIFY_MODELS,
  auditModel,
  collectBlockers,
  schemaIndex,
} = require('../scripts/verifyIndexes');
const {
  EXPECTED_RECEIPT_UNIQUE_INDEX,
  executeReceiptIndexMigration,
  inspectReceiptIndexes,
} = require('../scripts/migrateReceiptChargeTypeIndex');

const legacyEmailIndex = () => ({
  key: { email: 1 },
  name: 'email_1',
  unique: true,
  sparse: false,
});

const finalEmailIndex = () => ({
  key: { email: 1 },
  name: FINAL_EMAIL_INDEX_NAME,
  unique: true,
  sparse: true,
});

const fakeCollection = (initialIndexes, { createIndex } = {}) => {
  let indexes = initialIndexes.map((index) => ({ ...index }));
  return {
    collectionName: 'fake',
    async indexes() {
      return indexes.map((index) => ({ ...index }));
    },
    async createIndex(key, options) {
      if (createIndex) return createIndex({ key, options, indexes });
      indexes.push({ key: { ...key }, ...options });
      return options.name;
    },
    async dropIndex(name) {
      indexes = indexes.filter((index) => index.name !== name);
    },
  };
};

test('index audit distinguishes User email sparse option mismatch', () => {
  const expected = EXPECTED.userEmail.index;
  const live = { key: { email: 1 }, name: 'email_1', unique: true, sparse: false };

  assert.equal(sameIndexDefinition(expected, live), false);
  assert.deepEqual(optionDifferences(expected, live), [
    { option: 'sparse', expected: true, actual: false },
  ]);
});

test('different partial filters on the same key are treated as parallel indexes', () => {
  assert.equal(
    sameKeyParallelPartialIndex(EXPECTED.activeOnlineBill.index, {
      key: { bill: 1 },
      name: 'bill_1',
      unique: true,
      partialFilterExpression: { status: 'completed' },
    }),
    true
  );
  assert.equal(
    sameIndexDefinition(EXPECTED.activeOnlineBill.index, completedPaymentProtection),
    false
  );
});

test('unique duplicate preflight honors partial filters and sparse fields', () => {
  const pipeline = buildDuplicatePipeline(EXPECTED.membershipFlat.index);
  assert.deepEqual(pipeline.count[0], {
    $match: { flat: { $type: 'objectId' } },
  });
  assert.deepEqual(pipeline.count[1].$group._id, {
    society: '$society',
    flat: '$flat',
  });

  const emailPipeline = buildDuplicatePipeline(EXPECTED.userEmail.index);
  assert.deepEqual(emailPipeline.count[0], {
    $match: { email: { $exists: true } },
  });
});

test('legacy email validation requires exact name and rejects unexpected options', () => {
  assert.doesNotThrow(() => assertExactLegacyEmailIndex([legacyEmailIndex()]));
  assert.throws(
    () => assertExactLegacyEmailIndex([{ ...legacyEmailIndex(), name: 'email_old' }]),
    /email_1/
  );
  assert.throws(
    () => assertExactLegacyEmailIndex([{ ...legacyEmailIndex(), hidden: true }]),
    /unexpected options/
  );
});

test('staged email index is created and verified before legacy deletion', async () => {
  const collection = fakeCollection([legacyEmailIndex()]);
  const operation = {
    ...EXPECTED.userEmail,
    collection,
    action: 'stage-email',
  };

  await executeOperation(operation);
  assert.deepEqual(await collection.indexes(), [finalEmailIndex()]);
});

test('email staging failure leaves the legacy index untouched', async () => {
  let dropped = false;
  const collection = fakeCollection([legacyEmailIndex()], {
    createIndex: async () => {
      throw new Error('simulated create failure');
    },
  });
  collection.dropIndex = async () => {
    dropped = true;
  };

  await assert.rejects(
    () =>
      executeOperation({
        ...EXPECTED.userEmail,
        collection,
        action: 'stage-email',
      }),
    /simulated create failure/
  );
  assert.equal(dropped, false);
  assert.deepEqual(await collection.indexes(), [legacyEmailIndex()]);
});

test('rerun handles staged final index with legacy index still present', async () => {
  const collection = fakeCollection([legacyEmailIndex(), finalEmailIndex()]);
  const planned = await inspectOperation({ ...EXPECTED.userEmail, collection });
  assert.equal(planned.action, 'drop-legacy');
  await executeOperation(planned);
  assert.deepEqual(await collection.indexes(), [finalEmailIndex()]);
});

test('rerun after legacy deletion skips the correct final index', async () => {
  const collection = fakeCollection([finalEmailIndex()]);
  const planned = await inspectOperation({ ...EXPECTED.userEmail, collection });
  assert.equal(planned.action, 'skip');
  await executeOperation(planned);
  assert.deepEqual(await collection.indexes(), [finalEmailIndex()]);
});

test('post-create verification failure stops the operation', async () => {
  const collection = fakeCollection([], {
    createIndex: async ({ key, options, indexes }) => {
      indexes.push({ key, ...options, sparse: false });
      return options.name;
    },
  });
  await assert.rejects(
    () =>
      executeOperation({
        ...EXPECTED.userUsername,
        collection,
        action: 'create',
      }),
    /changed options/
  );
});

test('preserved-index validation blocks missing indexes before mutation', () => {
  const inventory = PRESERVED_INDEXES.map(({ index }) => ({ ...index }));
  assert.doesNotThrow(() => validatePreservedIndexes(inventory, PRESERVED_INDEXES));
  assert.throws(
    () => validatePreservedIndexes(inventory.slice(1), PRESERVED_INDEXES),
    /missing or has changed options/
  );
});

test('the five-index reconciliation excludes deprecated Invitation indexes and retains expected indexes', () => {
  assert.deepEqual(Object.keys(EXPECTED), [
    'userEmail',
    'userUsername',
    'membershipFlat',
    'gatewayPaymentId',
    'activeOnlineBill',
  ]);
  assert.equal(
    PRESERVED_INDEXES.some(({ label }) => label.toLowerCase().includes('invitation')),
    false
  );
  assert.throws(
    () => require('../src/modules/invitations/invitation.model'),
    /Cannot find module/
  );
});

test('Receipt index migration stages compound unique index before dropping legacy subset unique indexes and restores non-unique payment index', async () => {
  const operations = [];
  const legacyBillIdx = { key: { bill: 1 }, name: 'bill_1', unique: true };
  const legacyPaymentIdx = { key: { payment: 1 }, name: 'payment_1', unique: true };
  const legacyPairIdx = {
    key: { bill: 1, payment: 1 },
    name: 'bill_1_payment_1',
    unique: true,
  };
  const receiptNumberIdx = {
    key: { society: 1, receiptNumber: 1 },
    name: 'society_1_receiptNumber_1',
    unique: true,
  };

  let indexes = [receiptNumberIdx, legacyBillIdx, legacyPaymentIdx, legacyPairIdx];
  const collection = {
    collectionName: 'receipts',
    async indexes() {
      return indexes.map((idx) => ({ ...idx }));
    },
    async createIndex(key, options = {}) {
      operations.push({ op: 'create', key, name: options.name || null, unique: Boolean(options.unique) });
      indexes.push({
        key: { ...key },
        name: options.name || Object.entries(key).map(([k, v]) => `${k}_${v}`).join('_'),
        ...options,
      });
    },
    async dropIndex(name) {
      operations.push({ op: 'drop', name });
      indexes = indexes.filter((idx) => idx.name !== name);
    },
  };

  const plan = await executeReceiptIndexMigration(collection, {
    schemaIndexes: Receipt.schema.indexes(),
  });
  assert.equal(plan.action, 'stage-compound');

  // Compound unique index must be created BEFORE dropping any legacy unique index.
  assert.equal(operations[0].op, 'create');
  assert.deepEqual(operations[0].key, EXPECTED_RECEIPT_UNIQUE_INDEX.key);
  assert.equal(operations[0].unique, true);

  const dropIndices = operations.filter((item) => item.op === 'drop').map((item) => item.name);
  assert.deepEqual(dropIndices, ['bill_1', 'payment_1', 'bill_1_payment_1']);

  const liveAfter = await collection.indexes();
  assert.ok(
    liveAfter.some(
      (idx) =>
        sameIndexDefinition(EXPECTED_RECEIPT_UNIQUE_INDEX, idx) && idx.unique === true
    )
  );
  assert.ok(
    liveAfter.some(
      (idx) =>
        idx.key.payment === 1 &&
        Object.keys(idx.key).length === 1 &&
        idx.unique !== true
    )
  );
  assert.equal(liveAfter.some((idx) => idx.name === 'bill_1' || idx.name === 'bill_1_payment_1'), false);

  // Rerunning the migration is completely idempotent.
  const rerunPlan = await inspectReceiptIndexes(collection);
  assert.equal(rerunPlan.action, 'skip');
  const createCountBeforeRerun = operations.length;
  await executeReceiptIndexMigration(collection, {
    schemaIndexes: Receipt.schema.indexes(),
  });
  assert.equal(operations.length, createCountBeforeRerun);
});

test('Receipt index migration leaves legacy unique indexes untouched if compound index creation fails', async () => {
  let dropped = false;
  const legacyBillIdx = { key: { bill: 1 }, name: 'bill_1', unique: true };
  const legacyPaymentIdx = { key: { payment: 1 }, name: 'payment_1', unique: true };
  const collection = {
    collectionName: 'receipts',
    async indexes() {
      return [{ ...legacyBillIdx }, { ...legacyPaymentIdx }];
    },
    async createIndex() {
      throw new Error('simulated duplicate key or build failure');
    },
    async dropIndex() {
      dropped = true;
    },
  };

  await assert.rejects(
    () => executeReceiptIndexMigration(collection, { schemaIndexes: Receipt.schema.indexes() }),
    /simulated duplicate key or build failure/
  );
  assert.equal(dropped, false);
});

test('verifyIndexes audits PaymentWebhookEvent and blocks stale Receipt subset unique indexes', async () => {
  assert.ok(VERIFY_MODELS.includes(PaymentWebhookEvent));

  const originalIndexes = Object.getOwnPropertyDescriptor(Receipt.collection, 'indexes');
  const originalAggregate = Receipt.collection.aggregate;
  try {
    const staleIndexes = [
      { key: { _id: 1 }, name: '_id_' },
      { key: { society: 1, receiptNumber: 1 }, name: 'society_1_receiptNumber_1', unique: true },
      { key: { bill: 1 }, name: 'bill_1', unique: true },
      { key: { payment: 1 }, name: 'payment_1', unique: true },
      { key: { bill: 1, payment: 1 }, name: 'bill_1_payment_1', unique: true },
    ];
    Object.defineProperty(Receipt.collection, 'indexes', {
      configurable: true,
      value: async () => staleIndexes,
    });
    Receipt.collection.aggregate = () => ({
      async toArray() {
        return [];
      },
    });

    const staleReport = await auditModel(Receipt, {
      existingCollectionNames: new Set([Receipt.collection.collectionName]),
    });
    const staleBlockers = collectBlockers([staleReport]);
    assert.ok(
      staleBlockers.some((msg) => msg.includes('Receipt: conflicting unique index bill_1'))
    );
    assert.ok(
      staleBlockers.some((msg) => msg.includes('Receipt: conflicting unique index bill_1_payment_1'))
    );
    assert.ok(
      staleBlockers.some((msg) => msg.includes('Receipt: incompatible index options for {"payment":1}'))
    );

    const healthyIndexes = [
      { key: { _id: 1 }, name: '_id_' },
      ...Receipt.schema.indexes().map(schemaIndex),
    ];
    Object.defineProperty(Receipt.collection, 'indexes', {
      configurable: true,
      value: async () => healthyIndexes,
    });

    const healthyReport = await auditModel(Receipt, {
      existingCollectionNames: new Set([Receipt.collection.collectionName]),
    });
    assert.equal(healthyReport.missing.length, 0);
    assert.equal(healthyReport.optionMismatches.length, 0);
    assert.equal(healthyReport.conflictingUniqueIndexes.length, 0);
    assert.deepEqual(collectBlockers([healthyReport]), []);
    const missingReport = await auditModel(Receipt, {
      existingCollectionNames: new Set(),
    });
    assert.equal(missingReport.collectionMissing, true);
    assert.equal(missingReport.missing.length, Receipt.schema.indexes().length);
    assert.deepEqual(collectBlockers([missingReport]), [
      'Receipt: collection is missing',
    ]);
    assert.deepEqual(
      collectBlockers([missingReport], { allowMissingCollections: true }),
      []
    );
    assert.ok(
      collectBlockers([missingReport, staleReport], {
        allowMissingCollections: true,
      }).some((msg) => msg.includes('conflicting unique index'))
    );
  } finally {
    if (originalIndexes) {
      Object.defineProperty(Receipt.collection, 'indexes', originalIndexes);
    } else {
      delete Receipt.collection.indexes;
    }
    Receipt.collection.aggregate = originalAggregate;
  }
});
