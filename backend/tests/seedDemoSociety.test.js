const { test, describe, afterEach, mock } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs/promises');
const os = require('node:os');
const path = require('node:path');
const mongoose = require('mongoose');

const Society = require('../src/modules/societies/society.model');
const Flat = require('../src/modules/flats/flat.model');
const Shop = require('../src/modules/shops/shop.model');
const User = require('../src/modules/users/user.model');
const Membership = require('../src/modules/memberships/membership.model');
const ResidentProfile = require('../src/modules/residentProfiles/residentProfile.model');
const ShopProfile = require('../src/modules/shops/shopProfile.model');
const Bill = require('../src/modules/bills/bill.model');
const Payment = require('../src/modules/payments/payment.model');
const Receipt = require('../src/modules/receipts/receipt.model');
const AuditLog = require('../src/modules/audit/auditLog.model');
const {
  normalizeMembershipRoles,
} = require('../src/modules/memberships/membership.roles');

const {
  APPROVED_TARGET_DB_NAME,
  SOCIETY_CODE,
  SOCIETY_NAME,
  BILLING_MONTH,
  BILLING_YEAR,
  SEED_MODELS,
  demoConfig,
  legacyResidentialConfig,
  legacyShopMaintenanceConfig,
  legacyPaidFlatNumbers,
  flatSpecs,
  shopSpecs,
  shopOwnerSpecs,
  demoShopMaintenanceConfig,
  paymentSpecs,
  expectedReceiptSpecs,
  loadCliEnvironment,
  ensureSafeEnvironment,
  assertConnectedDatabase,
  inspectDatabaseIndexes,
  buildPlan,
  parseArgs,
  run,
} = require('../scripts/seedDemoSociety');

const createEnv = (overrides = {}) => ({
  NODE_ENV: 'test',
  MONGODB_TARGET_ENV: 'development',
  MONGODB_AUTO_INDEX: 'false',
  MONGODB_DB_NAME: 'test1',
  RESIDENT_ONBOARDING_ENABLED: 'true',
  MONGODB_URI: 'mongodb+srv://cluster.example/?retryWrites=true',
  ...overrides,
});

const createHealthyMockDb = () => {
  const indexMap = new Map(
    SEED_MODELS.map((Model) => [
      Model.collection.collectionName,
      Model.schema.indexes().map(([key, options = {}]) => ({
        key: { ...key },
        ...options,
      })),
    ])
  );
  return {
    databaseName: 'test1',
    listCollections: () => ({
      async toArray() {
        return [...indexMap.keys()].map((name) => ({ name }));
      },
    }),
    indexMap,
  };
};

const createInMemorySeederStore = () => {
  const collections = {
    societies: new Map(),
    users: new Map(),
    flats: new Map(),
    shops: new Map(),
    memberships: new Map(),
    residentProfiles: new Map(),
    shopProfiles: new Map(),
    bills: new Map(),
    payments: new Map(),
    receipts: new Map(),
    auditLogs: new Map(),
  };

  const modelMap = new Map([
    ['Society', { Model: Society, bucket: 'societies' }],
    ['User', { Model: User, bucket: 'users' }],
    ['Flat', { Model: Flat, bucket: 'flats' }],
    ['Shop', { Model: Shop, bucket: 'shops' }],
    ['Membership', { Model: Membership, bucket: 'memberships' }],
    ['ResidentProfile', { Model: ResidentProfile, bucket: 'residentProfiles' }],
    ['ShopProfile', { Model: ShopProfile, bucket: 'shopProfiles' }],
    ['Bill', { Model: Bill, bucket: 'bills' }],
    ['Payment', { Model: Payment, bucket: 'payments' }],
    ['Receipt', { Model: Receipt, bucket: 'receipts' }],
    ['AuditLog', { Model: AuditLog, bucket: 'auditLogs' }],
  ]);

  const matches = (raw, query = {}) => {
    for (const [key, expected] of Object.entries(query)) {
      if (key === '$or') {
        if (!expected.some((branch) => matches(raw, branch))) return false;
        continue;
      }
      const actual = raw[key];
      if (
        expected &&
        typeof expected === 'object' &&
        !Array.isArray(expected) &&
        !(expected instanceof mongoose.Types.ObjectId)
      ) {
        if (expected.$in !== undefined) {
          const hit = expected.$in.some((item) => String(item) === String(actual));
          if (!hit) return false;
          continue;
        }
      }
      if (String(actual) !== String(expected)) return false;
    }
    return true;
  };

  const chain = (resolver) => ({
    select() {
      return this;
    },
    session() {
      return this;
    },
    then(resolve, reject) {
      return Promise.resolve().then(resolver).then(resolve, reject);
    },
  });

  const attachMocks = ({ db = createHealthyMockDb(), failOnSave = null } = {}) => {
    const snapshots = [];

    mock.method(mongoose, 'startSession', async () => ({
      async withTransaction(fn) {
        const snap = Object.fromEntries(
          Object.entries(collections).map(([k, m]) => [
            k,
            new Map([...m.entries()].map(([id, doc]) => [id, { ...doc }])),
          ])
        );
        snapshots.push(snap);
        try {
          return await fn({ id: 'mock-tx-session' });
        } catch (error) {
          const rollback = snapshots.pop();
          for (const [k, m] of Object.entries(rollback)) {
            collections[k] = m;
          }
          throw error;
        }
      },
      async endSession() {},
    }));

    for (const { Model, bucket } of modelMap.values()) {
      const store = () => collections[bucket];

      mock.method(Model, 'findById', (id) =>
        chain(() => {
          const raw = store().get(String(id));
          return raw ? Model.hydrate({ ...raw }) : null;
        })
      );

      mock.method(Model, 'findOne', (query = {}) =>
        chain(() => {
          for (const raw of store().values()) {
            if (matches(raw, query)) {
              return Model.hydrate({ ...raw });
            }
          }
          return null;
        })
      );

      mock.method(Model, 'find', (query = {}) =>
        chain(() =>
          [...store().values()]
            .filter((raw) => matches(raw, query))
            .map((raw) => Model.hydrate({ ...raw }))
        )
      );

      mock.method(Model, 'countDocuments', async (query = {}) =>
        [...store().values()].filter((raw) => matches(raw, query)).length
      );

      mock.method(Model, 'exists', async (query = {}) =>
        [...store().values()].some((raw) => matches(raw, query)) ? { _id: true } : null
      );

      mock.method(Model.prototype, 'save', async function mockSave() {
        await this.validate();
        const hooks = Model.schema.s?.hooks;
        if (hooks?.execPre) {
          await hooks.execPre('save', this, []);
        }
        if (failOnSave) {
          failOnSave(Model.modelName, this);
        }
        const raw = this.toObject({ transform: false });
        if (store().has(String(raw._id)) && this.isNew) {
          const dup = new Error(`E11000 duplicate key on ${Model.modelName}`);
          dup.code = 11000;
          throw dup;
        }
        store().set(String(raw._id), raw);
        this.isNew = false;
        if (typeof this.$__reset === 'function') {
          this.$__reset();
        }
        return this;
      });

      mock.method(Model.collection, 'indexes', async () =>
        db.indexMap?.get(Model.collection.collectionName) || []
      );
    }

    mock.method(AuditLog, 'create', async (entries) => {
      const list = Array.isArray(entries) ? entries : [entries];
      const saved = [];
      for (const entry of list) {
        const doc = new AuditLog(entry);
        await doc.save();
        saved.push(doc);
      }
      return Array.isArray(entries) ? saved : saved[0];
    });

    return db;
  };

  return { collections, attachMocks };
};

const seedLegacyResidentialState = async (store, plan) => {
  const toRaw = (doc) => doc.toObject({ transform: false });
  const society = toRaw(plan.society);
  society.totalShops = 0;
  society.maintenanceConfig = { ...legacyResidentialConfig };
  society.shopMaintenanceConfig = { ...legacyShopMaintenanceConfig };
  store.collections.societies.set(String(society._id), society);

  for (const doc of plan.users) {
    const raw = toRaw(doc);
    store.collections.users.set(String(raw._id), raw);
  }
  for (const doc of plan.flats) {
    const raw = toRaw(doc);
    store.collections.flats.set(String(raw._id), raw);
  }
  for (const doc of plan.memberships) {
    const raw = toRaw(doc);
    store.collections.memberships.set(String(raw._id), raw);
  }

  const flatBillByNumber = new Map(
    plan.bills
      .filter((bill) => bill.unitType === 'flat')
      .map((bill) => [bill.flat.toString(), toRaw(bill)])
  );
  for (let index = 0; index < flatSpecs.length; index += 1) {
    const spec = flatSpecs[index];
    const profile = toRaw(plan.profiles[index]);
    const flatId = flatSpecs[index] && plan.flats[index]._id;
    profile.user = null;
    profile.status = 'eligible';
    if (legacyPaidFlatNumbers.includes(spec.flatNumber)) {
      const userId = new mongoose.Types.ObjectId();
      const user = {
        _id: userId,
        fullName: spec.residentName,
        username: profile.username,
        email: profile.contactEmail,
        phone: profile.contactPhone,
        passwordHash: 'test-only-placeholder',
        isActive: true,
      };
      store.collections.users.set(String(userId), user);
      profile.user = userId;
      profile.status = 'active';
      profile.activatedAt = new Date('2026-12-06T00:00:00.000Z');
      const membership = new Membership({
        _id: new mongoose.Types.ObjectId(),
        user: userId,
        society: society._id,
        flat: flatId,
        role: spec.role,
        roles: normalizeMembershipRoles(spec.role, [spec.role]),
        status: 'active',
        activatedAt: new Date('2026-12-06T00:00:00.000Z'),
      });
      store.collections.memberships.set(String(membership._id), toRaw(membership));
    }
    store.collections.residentProfiles.set(String(profile._id), profile);

    const bill = flatBillByNumber.get(String(flatId));
    bill.status = legacyPaidFlatNumbers.includes(spec.flatNumber) ? 'paid' : 'overdue';
    store.collections.bills.set(String(bill._id), bill);
  }

  const legacyBillsByFlat = new Map(
    flatSpecs
      .filter((spec) => legacyPaidFlatNumbers.includes(spec.flatNumber))
      .map((spec) => [spec.flatNumber, flatBillByNumber.get(String(plan.flats[flatSpecs.indexOf(spec)]._id))])
  );
  for (const flatNumber of legacyPaidFlatNumbers) {
    const bill = legacyBillsByFlat.get(flatNumber);
    const paymentId = new mongoose.Types.ObjectId();
    store.collections.payments.set(String(paymentId), {
      _id: paymentId,
      society: society._id,
      unitType: 'flat',
      status: 'completed',
      bill: bill._id,
    });
    const chargeTypes = flatNumber === '102' ? ['maintenance', 'parking'] : ['maintenance'];
    for (const chargeType of chargeTypes) {
      const receiptId = new mongoose.Types.ObjectId();
      store.collections.receipts.set(String(receiptId), {
        _id: receiptId,
        society: society._id,
        unitType: 'flat',
        bill: bill._id,
        chargeType,
      });
    }
  }
};

describe('[Unit] Demo society seeder for test1', () => {
  afterEach(() => {
    mock.restoreAll();
  });

  test('requires explicit test1 database target, rejects test/production, and never silently falls back', async () => {
    assert.strictEqual(APPROVED_TARGET_DB_NAME, 'test1');
    assert.doesNotThrow(() => ensureSafeEnvironment(createEnv()));

    for (const badEnv of [
      createEnv({ MONGODB_DB_NAME: 'test' }),
      createEnv({ MONGODB_DB_NAME: 'production' }),
      createEnv({ MONGODB_DB_NAME: undefined }),
      createEnv({ MONGODB_DB_NAME: '' }),
      createEnv({ NODE_ENV: 'production' }),
      createEnv({ MONGODB_TARGET_ENV: 'production' }),
      createEnv({ MONGODB_AUTO_INDEX: 'true' }),
      createEnv({ MONGODB_URI: '' }),
      createEnv({ MONGODB_URI: 'mongodb+srv://cluster.example/test?retryWrites=true' }),
      createEnv({ MONGODB_URI: 'mongodb+srv://cluster.example/other' }),
    ]) {
      assert.throws(() => ensureSafeEnvironment(badEnv));
    }

    assert.doesNotThrow(() =>
      ensureSafeEnvironment(
        createEnv({ MONGODB_URI: 'mongodb+srv://cluster.example/test1?retryWrites=true' })
      )
    );

    assert.doesNotThrow(() =>
      assertConnectedDatabase({ name: 'test1', db: { databaseName: 'test1' } })
    );
    assert.throws(
      () => assertConnectedDatabase({ name: 'test', db: { databaseName: 'test' } }),
      /expected "test1"/
    );
    assert.throws(() => assertConnectedDatabase(null), /expected "test1"/);

    assert.deepStrictEqual(parseArgs(['--dry-run']), { execute: false });
    assert.deepStrictEqual(
      parseArgs(['--execute', '--confirm-code', 'SEDMO', '--confirm-database', 'test1']),
      { execute: true }
    );
    assert.throws(
      () => parseArgs(['--execute', '--confirm-code', 'SEDMO', '--confirm-database', 'test']),
      /confirm-database test1/
    );

    // Caller MONGODB_DB_NAME=test1 survives .env/.env.test overrides during CLI env load;
    // when omitted, .env.test's MONGODB_DB_NAME=test remains and triggers refusal.
    const tmpDir = await fs.mkdtemp(path.join(os.tmpdir(), 'seed-env-test-'));
    try {
      await fs.writeFile(
        path.join(tmpDir, '.env'),
        'MONGODB_DB_NAME=test\nMONGODB_URI=mongodb+srv://cluster.example/\n'
      );
      await fs.writeFile(
        path.join(tmpDir, '.env.test'),
        'NODE_ENV=test\nMONGODB_DB_NAME=test\nMONGODB_TARGET_ENV=development\nMONGODB_AUTO_INDEX=false\n'
      );

      const envWithTest1 = { MONGODB_DB_NAME: 'test1' };
      loadCliEnvironment({ env: envWithTest1, backendPath: tmpDir });
      assert.strictEqual(envWithTest1.MONGODB_DB_NAME, 'test1');
      assert.strictEqual(envWithTest1.NODE_ENV, 'test');

      const envWithoutOverride = {};
      loadCliEnvironment({ env: envWithoutOverride, backendPath: tmpDir });
      assert.strictEqual(envWithoutOverride.MONGODB_DB_NAME, 'test');
      assert.throws(() => ensureSafeEnvironment(envWithoutOverride), /"test"/);
    } finally {
      await fs.rm(tmpDir, { recursive: true, force: true });
    }
  });

  test('produces payloads matching finalized Society, Flat, Membership, ResidentProfile, and Bill schemas without obsolete fields', async () => {
    assert.deepStrictEqual(Object.keys(Shop.schema.paths).filter((p) => !p.startsWith('_')), [
      'society',
      'shopNumber',
      'shopName',
      'isActive',
      'createdAt',
      'updatedAt',
    ]);

    const plan = await buildPlan({
      hashPasswords: true,
      activationCodeHash: 'a'.repeat(64),
    });

    const societyObj = plan.society.toObject();
    assert.strictEqual(societyObj.code, SOCIETY_CODE);
    assert.strictEqual(societyObj.name, SOCIETY_NAME);
    assert.strictEqual(societyObj.registrationNumber, null);
    assert.strictEqual(societyObj.maintenanceConfig.maintenanceMethod, 'by_bhk');
    assert.strictEqual(societyObj.maintenanceConfig.parkingPerSlot, 500);
    assert.strictEqual(societyObj.activationCodeEnabled, true);
    assert.match(plan.society.activationCodeHash, /^[a-f0-9]{64}$/);
    for (const removedConfigKey of [
      'maintenancePerSqFt',
      'waterPerSqFt',
      'sinkingFundPerSqFt',
      'repairFundPerSqFt',
      'otherPerFlat',
    ]) {
      assert.strictEqual(Object.hasOwn(societyObj.maintenanceConfig, removedConfigKey), false);
    }

    assert.strictEqual(plan.flats.length, 12);
    assert.strictEqual(plan.shops.length, 3);
    assert.strictEqual(plan.shopProfiles.length, 2);
    assert.strictEqual(plan.society.totalShops, 3);
    assert.deepStrictEqual(
      plan.society.shopMaintenanceConfig.toObject(),
      demoShopMaintenanceConfig,
    );
    for (const flat of plan.flats) {
      const obj = flat.toObject();
      assert.strictEqual(Object.hasOwn(obj, 'maintenanceRateOverride'), false);
      assert.strictEqual(Object.hasOwn(obj, 'parkingChargeOverride'), false);
    }

    assert.strictEqual(plan.memberships.length, 1);
    const adminMembershipObj = plan.memberships[0].toObject();
    assert.strictEqual(adminMembershipObj.role, 'admin');
    assert.deepStrictEqual(adminMembershipObj.roles, ['admin']);
    assert.strictEqual(adminMembershipObj.flat, null);
    assert.deepStrictEqual(adminMembershipObj.shops, []);
    assert.strictEqual(Object.hasOwn(adminMembershipObj, 'invitedBy'), false);

    assert.strictEqual(plan.profiles.length, 12);
    assert.ok(plan.profiles.every((p) => p.status === 'eligible' && p.user === null));

    // Maintenance math by BHK & parking only when parkingNumber exists
    assert.strictEqual(plan.bills.length, 15);
    const flatBills = plan.bills.filter((bill) => bill.unitType === 'flat');
    const byFlatNumber = new Map(
      flatSpecs.map((spec, idx) => [spec.flatNumber, flatBills[idx]])
    );
    const flat101Bill = byFlatNumber.get('101');
    assert.strictEqual(flat101Bill.unitType, 'flat');
    assert.strictEqual(flat101Bill.shop, null);
    assert.strictEqual(flat101Bill.chargeBreakdown.maintenance, 2000);
    assert.strictEqual(flat101Bill.chargeBreakdown.parking, 0);
    assert.strictEqual(flat101Bill.chargeBreakdown.water, 0);
    assert.strictEqual(flat101Bill.totalAmount, 2000);

    const flat104Bill = byFlatNumber.get('104');
    assert.strictEqual(flat104Bill.chargeBreakdown.maintenance, 3000);
    assert.strictEqual(flat104Bill.chargeBreakdown.parking, 500);
    assert.strictEqual(flat104Bill.totalAmount, 3500);

    const snapshot = flat104Bill.billingCalculationSnapshot;
    assert.strictEqual(snapshot.rates.maintenanceMethod, 'by_bhk');
    assert.strictEqual(snapshot.rates.maintenancePerSqFt, undefined);
    assert.strictEqual(snapshot.flatMaintenanceOverrideApplied, undefined);
    assert.strictEqual(snapshot.flatParkingOverrideApplied, undefined);

    const shopBills = plan.bills.filter((bill) => bill.unitType === 'shop');
    assert.strictEqual(shopBills.length, shopSpecs.length);
    assert.ok(shopBills.every((bill) => bill.flat === null));
    assert.ok(shopBills.every((bill) => bill.shop != null));
    assert.ok(
      shopBills.every(
        (bill) => bill.totalAmount === demoShopMaintenanceConfig.fixedMonthlyAmount
      )
    );
    assert.ok(
      shopBills.every(
        (bill) =>
          bill.billingCalculationSnapshot.rates.maintenanceMethod ===
          'fixed_per_shop'
      )
    );
    assert.deepStrictEqual(
      plan.shopProfiles.map((profile) => profile.shops.length).sort(),
      shopOwnerSpecs.map((owner) => owner.shopNumbers.length).sort(),
    );
  });

  test('refuses execution if test1 collections or indexes have not been initialized', async () => {
    const store = createInMemorySeederStore();
    const uninitializedDb = {
      databaseName: 'test1',
      listCollections: () => ({ async toArray() { return []; } }),
      indexMap: new Map(),
    };
    store.attachMocks({ db: uninitializedDb });

    await assert.rejects(
      () =>
        run(['--execute', '--confirm-code', 'SEDMO', '--confirm-database', 'test1'], {
          env: createEnv(),
          connect: async () => {},
          disconnect: async () => {},
          getConnection: () => ({ name: 'test1', db: uninitializedDb }),
          output: () => {},
        }),
      /db:init-indexes/
    );
    assert.strictEqual(store.collections.societies.size, 0);
  });

  test('executes Stage 1, enforces idempotency, completes Stage 2 after resident activations with offline-only payments, and detects partial conflicts', async () => {
    const store = createInMemorySeederStore();
    const db = store.attachMocks();
    const outputs = [];
    const deps = {
      env: createEnv(),
      connect: async () => {},
      disconnect: async () => {},
      getConnection: () => ({ name: 'test1', db }),
      output: (text) => outputs.push(JSON.parse(text)),
    };

    // 1. Dry-run performs zero writes and omits plaintext activation code
    await run(['--dry-run'], deps);
    assert.strictEqual(outputs[0].mode, 'dry-run-no-writes');
    assert.strictEqual(outputs[0].database, 'test1');
    assert.strictEqual(outputs[0].activationCode, undefined);
    assert.strictEqual(outputs[0].indexes.ready, true);
    assert.strictEqual(store.collections.societies.size, 0);

    // 2. Stage 1 execute inserts society, admin, 12 flats, 12 eligible profiles, 12 overdue bills
    await run(
      ['--execute', '--confirm-code', 'SEDMO', '--confirm-database', 'test1'],
      deps
    );
    const stage1Output = outputs[1];
    assert.strictEqual(stage1Output.mode, 'execute');
    assert.strictEqual(stage1Output.activationCode, undefined);
    assert.strictEqual(stage1Output.users[0].password, undefined);
    assert.strictEqual(stage1Output.society.activationCodeHashStored, undefined);
    assert.strictEqual(store.collections.societies.size, 1);
    assert.strictEqual(store.collections.flats.size, 12);
    assert.strictEqual(store.collections.shops.size, 3);
    assert.strictEqual(store.collections.shopProfiles.size, 2);
    assert.strictEqual(store.collections.residentProfiles.size, 12);
    assert.strictEqual(store.collections.users.size, 1);
    assert.strictEqual(store.collections.memberships.size, 1);
    assert.strictEqual(store.collections.bills.size, 15);
    assert.strictEqual(store.collections.payments.size, 0);
    assert.strictEqual(store.collections.receipts.size, 0);

    const savedSociety = [...store.collections.societies.values()][0];
    assert.match(savedSociety.activationCodeHash, /^[a-f0-9]{64}$/);

    // 3. Re-running Stage 1 before residents activate is a safe no-op with zero duplicates
    await run(
      ['--execute', '--confirm-code', 'SEDMO', '--confirm-database', 'test1'],
      deps
    );
    assert.strictEqual(outputs[2].mode, 'already-seeded-no-op');
    assert.strictEqual(store.collections.shops.size, 3);
    assert.strictEqual(store.collections.shopProfiles.size, 2);
    assert.strictEqual(store.collections.bills.size, 15);
    assert.strictEqual(store.collections.payments.size, 0);

    // 4. Simulate activation of all 12 residents through the shared code workflow
    for (const profileRaw of store.collections.residentProfiles.values()) {
      const userId = new mongoose.Types.ObjectId();
      const spec = flatSpecs.find((f) => `SEDMO-${f.wing}${f.flatNumber}` === profileRaw.username);
      const user = new User({
        _id: userId,
        fullName: spec.residentName,
        username: profileRaw.username,
        email: profileRaw.contactEmail,
        phone: profileRaw.contactPhone,
        passwordHash: '$2b$10$activatedHashPlaceholderForSeedUnitTest000000000000',
        isActive: true,
      });
      await user.save();

      profileRaw.user = userId;
      profileRaw.status = 'active';
      profileRaw.activatedAt = new Date('2026-12-06T00:00:00.000Z');

      const roles = normalizeMembershipRoles(spec.role, [spec.role]);
      const membership = new Membership({
        user: userId,
        society: savedSociety._id,
        flat: profileRaw.flat,
        role: spec.role,
        roles,
        status: 'active',
        activatedAt: new Date('2026-12-06T00:00:00.000Z'),
      });
      membership.$locals.authorizedOperation = true;
      await membership.save();
    }

    // 5. Stage 2 execute seeds 4 offline payments & 3 receipts (101 M; 104 M+P)
    await run(
      ['--execute', '--confirm-code', 'SEDMO', '--confirm-database', 'test1'],
      deps
    );
    const stage2Output = outputs[3];
    assert.strictEqual(stage2Output.mode, 'payment-stage-execute');
    assert.strictEqual(store.collections.payments.size, paymentSpecs.length);
    assert.strictEqual(store.collections.receipts.size, expectedReceiptSpecs().length);
    assert.strictEqual(store.collections.auditLogs.size, 2);
    for (const paymentRaw of store.collections.payments.values()) {
      assert.strictEqual(paymentRaw.unitType, 'flat');
      assert.strictEqual(paymentRaw.paymentMethod, 'offline');
      assert.strictEqual(paymentRaw.gatewayOrderId, null);
      assert.strictEqual(paymentRaw.gatewayPaymentId, null);
      assert.strictEqual(paymentRaw.gatewayStatus, null);
    }

    // 6. Re-running after Stage 2 completes is idempotent and reports paymentStageSeeded cleanly
    await run(
      ['--execute', '--confirm-code', 'SEDMO', '--confirm-database', 'test1'],
      deps
    );
    assert.strictEqual(outputs[4].mode, 'already-seeded-no-op');
    assert.strictEqual(outputs[4].paymentsAndReceipts.alreadySeeded, true);
    assert.strictEqual(outputs[4].paymentsAndReceipts.existingReceipts, 3);
    assert.strictEqual(store.collections.payments.size, paymentSpecs.length);

    // 7. Partial/conflicting DB state is rejected safely
    const firstBillKey = [...store.collections.bills.keys()][0];
    const removedBill = store.collections.bills.get(firstBillKey);
    store.collections.bills.delete(firstBillKey);
    await assert.rejects(
      () => run(['--dry-run'], deps),
      /unexpected shops, ShopProfiles, flats or bills/
    );
    store.collections.bills.set(firstBillKey, removedBill);
  });

  test('rolls back transaction completely on mid-seed failure', async () => {
    const store = createInMemorySeederStore();
    let failedOnce = false;
    const db = store.attachMocks({
      failOnSave(modelName) {
        if (!failedOnce && modelName === 'Bill') {
          failedOnce = true;
          throw new Error('Simulated mid-transaction failure on Bill');
        }
      },
    });
    let disconnected = false;

    await assert.rejects(
      () =>
        run(['--execute', '--confirm-code', 'SEDMO', '--confirm-database', 'test1'], {
          env: createEnv(),
          connect: async () => {},
          disconnect: async () => {
            disconnected = true;
          },
          getConnection: () => ({ name: 'test1', db }),
          output: () => {},
        }),
      /Simulated mid-transaction failure/
    );
    assert.strictEqual(disconnected, true);
    assert.strictEqual(store.collections.societies.size, 0);
    assert.strictEqual(store.collections.users.size, 0);
    assert.strictEqual(store.collections.flats.size, 0);
    assert.strictEqual(store.collections.bills.size, 0);

    const inspected = await inspectDatabaseIndexes(db);
    assert.strictEqual(inspected.inspected, true);
    assert.strictEqual(inspected.ready, true);
  });

  test('refuses execution when onboarding flag is disabled, rejects unexpected Shop records, and rolls back Stage 2 on failure', async () => {
    const store = createInMemorySeederStore();
    const db = store.attachMocks();
    const deps = {
      env: createEnv(),
      connect: async () => {},
      disconnect: async () => {},
      getConnection: () => ({ name: 'test1', db }),
      output: () => {},
    };

    await assert.rejects(
      () =>
        run(['--execute', '--confirm-code', 'SEDMO', '--confirm-database', 'test1'], {
          ...deps,
          env: createEnv({ RESIDENT_ONBOARDING_ENABLED: 'false' }),
        }),
      /RESIDENT_ONBOARDING_ENABLED=true/
    );

    // Stage 1 succeeds
    await run(
      ['--execute', '--confirm-code', 'SEDMO', '--confirm-database', 'test1'],
      deps
    );
    const savedSociety = [...store.collections.societies.values()][0];

    // Partial conflict: unexpected Shop record for SEDMO blocks subsequent runs
    const shopId = new mongoose.Types.ObjectId();
    store.collections.shops.set(String(shopId), {
      _id: shopId,
      society: savedSociety._id,
      shopNumber: 'S-01',
      shopName: 'Stray Shop',
      isActive: true,
    });
    await assert.rejects(() => run(['--dry-run'], deps), /unexpected shop/i);
    store.collections.shops.delete(String(shopId));

    // Activate all 12 residents, then simulate mid-Stage-2 failure on Receipt save
    for (const profileRaw of store.collections.residentProfiles.values()) {
      const userId = new mongoose.Types.ObjectId();
      const spec = flatSpecs.find((f) => `SEDMO-${f.wing}${f.flatNumber}` === profileRaw.username);
      const user = new User({
        _id: userId,
        fullName: spec.residentName,
        username: profileRaw.username,
        email: profileRaw.contactEmail,
        phone: profileRaw.contactPhone,
        passwordHash: '$2b$10$activatedHashPlaceholderForSeedUnitTest000000000000',
        isActive: true,
      });
      await user.save();
      profileRaw.user = userId;
      profileRaw.status = 'active';
      profileRaw.activatedAt = new Date('2026-12-06T00:00:00.000Z');
      const membership = new Membership({
        user: userId,
        society: savedSociety._id,
        flat: profileRaw.flat,
        role: spec.role,
        roles: normalizeMembershipRoles(spec.role, [spec.role]),
        status: 'active',
        activatedAt: new Date('2026-12-06T00:00:00.000Z'),
      });
      membership.$locals.authorizedOperation = true;
      await membership.save();
    }

    mock.restoreAll();
    store.attachMocks({
      db,
      failOnSave(modelName) {
        if (modelName === 'Receipt') {
          throw new Error('Simulated Stage 2 receipt write failure');
        }
      },
    });
    await assert.rejects(
      () => run(['--execute', '--confirm-code', 'SEDMO', '--confirm-database', 'test1'], deps),
      /Simulated Stage 2 receipt write failure/
    );
    assert.strictEqual(store.collections.payments.size, 0);
    assert.strictEqual(store.collections.receipts.size, 0);
    assert.strictEqual(store.collections.auditLogs.size, 0);
    assert.ok([...store.collections.bills.values()].every((b) => b.status === 'overdue'));
  });

  test('recognizes the exact legacy residential state and reports the Shop-extension dry-run without writes', async () => {
    const store = createInMemorySeederStore();
    const db = store.attachMocks();
    const plan = await buildPlan({ activationCodeHash: 'a'.repeat(64) });
    await seedLegacyResidentialState(store, plan);
    const outputs = [];

    await run(['--dry-run'], {
      env: createEnv(),
      connect: async () => {},
      disconnect: async () => {},
      getConnection: () => ({ name: 'test1', db }),
      output: (text) => outputs.push(JSON.parse(text)),
    });

    assert.strictEqual(outputs.length, 1);
    assert.strictEqual(outputs[0].mode, 'shop-extension-dry-run-no-writes');
    assert.deepStrictEqual(outputs[0].shopExtension.additions, {
      shops: 3,
      shopProfiles: 2,
      shopBills: 3,
    });
    assert.deepStrictEqual(outputs[0].shopExtension.preservedRecordCounts, {
      societies: 1,
      users: 4,
      flats: 12,
      residentProfiles: 12,
      memberships: 4,
      residentialBills: 12,
      payments: 3,
      receipts: 4,
    });
    assert.deepStrictEqual(outputs[0].existingRecords, {
      societies: 1,
      users: 4,
      flats: 12,
      shops: 0,
      memberships: 4,
      residentProfiles: 12,
      shopProfiles: 0,
      bills: 12,
      residentialBills: 12,
      shopBills: 0,
      payments: 3,
      receipts: 4,
    });
    assert.deepStrictEqual(outputs[0].plannedAdditions, {
      societies: 0,
      users: 0,
      flats: 0,
      shops: 3,
      memberships: 0,
      residentProfiles: 0,
      shopProfiles: 2,
      bills: 3,
      residentialBills: 0,
      shopBills: 3,
      payments: 0,
      receipts: 0,
    });
    assert.deepStrictEqual(outputs[0].projectedRecords, {
      societies: 1,
      users: 4,
      flats: 12,
      shops: 3,
      memberships: 4,
      residentProfiles: 12,
      shopProfiles: 2,
      bills: 15,
      residentialBills: 12,
      shopBills: 3,
      payments: 3,
      receipts: 4,
    });
    assert.deepStrictEqual(
      Object.fromEntries(outputs[0].billingCycle.existingResidentialBills.map((bill) => [bill.flat, bill.status])),
      {
        '101': 'paid',
        '102': 'paid',
        '103': 'paid',
        '104': 'overdue',
        '201': 'overdue',
        '202': 'overdue',
        '203': 'overdue',
        '204': 'overdue',
        '301': 'overdue',
        '302': 'overdue',
        '303': 'overdue',
        '304': 'overdue',
      }
    );
    assert.strictEqual(outputs[0].billingCycle.existingShopBills.length, 0);
    assert.strictEqual(outputs[0].billingCycle.plannedResidentialBills.length, 0);
    assert.strictEqual(outputs[0].billingCycle.plannedShopBills.length, 3);
    assert.ok(outputs[0].billingCycle.plannedShopBills.every((bill) => bill.unitType === 'shop'));
    assert.strictEqual(outputs[0].password, undefined);
    assert.strictEqual(outputs[0].activationCode, undefined);
    assert.strictEqual(outputs[0].activationCodeHash, undefined);
    assert.strictEqual(JSON.stringify(outputs[0]).includes('Demo@SocEase2026!'), false);
    assert.strictEqual(outputs[0].paymentsAndReceipts.alreadyPreserved, true);
    assert.strictEqual(store.collections.shops.size, 0);
    assert.strictEqual(store.collections.shopProfiles.size, 0);
    assert.strictEqual(store.collections.bills.size, 12);
    assert.strictEqual(store.collections.payments.size, 3);
    assert.strictEqual(store.collections.receipts.size, 4);
  });

  test('extends the legacy state transactionally while preserving residential records and payment history', async () => {
    const store = createInMemorySeederStore();
    const db = store.attachMocks();
    const plan = await buildPlan({ activationCodeHash: 'a'.repeat(64) });
    await seedLegacyResidentialState(store, plan);
    const preserved = ['flats', 'residentProfiles', 'memberships', 'bills', 'payments', 'receipts']
      .reduce((snapshot, bucket) => {
        const entries = bucket === 'bills'
          ? [...store.collections[bucket].entries()].filter(([, bill]) => bill.unitType === 'flat')
          : [...store.collections[bucket].entries()];
        snapshot[bucket] = JSON.stringify(entries);
        return snapshot;
      }, {});

    await run(['--execute', '--confirm-code', 'SEDMO', '--confirm-database', 'test1'], {
      env: createEnv(),
      connect: async () => {},
      disconnect: async () => {},
      getConnection: () => ({ name: 'test1', db }),
      output: () => {},
    });

    assert.strictEqual(store.collections.shops.size, 3);
    assert.strictEqual(store.collections.shopProfiles.size, 2);
    assert.strictEqual(store.collections.bills.size, 15);
    assert.strictEqual(store.collections.payments.size, 3);
    assert.strictEqual(store.collections.receipts.size, 4);
    const society = [...store.collections.societies.values()][0];
    assert.strictEqual(society.totalShops, 3);
    assert.deepStrictEqual(society.maintenanceConfig, legacyResidentialConfig);
    assert.deepStrictEqual(society.shopMaintenanceConfig, demoShopMaintenanceConfig);
    for (const bucket of Object.keys(preserved)) {
      const entries = bucket === 'bills'
        ? [...store.collections[bucket].entries()].filter(([, bill]) => bill.unitType === 'flat')
        : [...store.collections[bucket].entries()];
      assert.strictEqual(
        JSON.stringify(entries),
        preserved[bucket],
        `${bucket} was changed during Shop extension`
      );
    }
  });

  test('prevents duplicate Shop-extension writes on retry', async () => {
    const store = createInMemorySeederStore();
    const db = store.attachMocks();
    const plan = await buildPlan({ activationCodeHash: 'a'.repeat(64) });
    await seedLegacyResidentialState(store, plan);
    const outputs = [];
    const deps = {
      env: createEnv(),
      connect: async () => {},
      disconnect: async () => {},
      getConnection: () => ({ name: 'test1', db }),
      output: (text) => outputs.push(JSON.parse(text)),
    };

    await run(['--execute', '--confirm-code', 'SEDMO', '--confirm-database', 'test1'], deps);
    await run(['--execute', '--confirm-code', 'SEDMO', '--confirm-database', 'test1'], deps);

    assert.strictEqual(outputs[1].mode, 'already-seeded-no-op');
    assert.strictEqual(store.collections.shops.size, 3);
    assert.strictEqual(store.collections.shopProfiles.size, 2);
    assert.strictEqual(store.collections.bills.size, 15);
  });

  test('rolls back the complete Shop extension when a Shop write fails', async () => {
    const store = createInMemorySeederStore();
    const initialDb = store.attachMocks();
    const plan = await buildPlan({ activationCodeHash: 'a'.repeat(64) });
    await seedLegacyResidentialState(store, plan);
    const residentialBefore = {
      society: JSON.stringify([...store.collections.societies.entries()]),
      bills: JSON.stringify([...store.collections.bills.entries()]),
      payments: JSON.stringify([...store.collections.payments.entries()]),
      receipts: JSON.stringify([...store.collections.receipts.entries()]),
    };

    mock.restoreAll();
    const db = store.attachMocks({
      db: initialDb,
      failOnSave(modelName) {
        if (modelName === 'ShopProfile') throw new Error('Simulated Shop extension failure');
      },
    });
    await assert.rejects(
      () => run(['--execute', '--confirm-code', 'SEDMO', '--confirm-database', 'test1'], {
        env: createEnv(),
        connect: async () => {},
        disconnect: async () => {},
        getConnection: () => ({ name: 'test1', db }),
        output: () => {},
      }),
      /Simulated Shop extension failure/
    );
    assert.strictEqual(store.collections.shops.size, 0);
    assert.strictEqual(store.collections.shopProfiles.size, 0);
    assert.strictEqual(store.collections.bills.size, 12);
    assert.strictEqual(JSON.stringify([...store.collections.societies.entries()]), residentialBefore.society);
    assert.strictEqual(JSON.stringify([...store.collections.bills.entries()]), residentialBefore.bills);
    assert.strictEqual(JSON.stringify([...store.collections.payments.entries()]), residentialBefore.payments);
    assert.strictEqual(JSON.stringify([...store.collections.receipts.entries()]), residentialBefore.receipts);
  });

  test('rejects unexpected Shop data instead of treating an incomplete database as legacy', async () => {
    const store = createInMemorySeederStore();
    const db = store.attachMocks();
    const plan = await buildPlan({ activationCodeHash: 'a'.repeat(64) });
    await seedLegacyResidentialState(store, plan);
    const strayId = new mongoose.Types.ObjectId();
    store.collections.shops.set(String(strayId), {
      _id: strayId,
      society: plan.society._id,
      shopNumber: 'STRAY',
      shopName: 'Unexpected Shop',
      isActive: true,
    });

    await assert.rejects(
      () => run(['--dry-run'], {
        env: createEnv(),
        connect: async () => {},
        disconnect: async () => {},
        getConnection: () => ({ name: 'test1', db }),
        output: () => {},
      }),
      /not the recognized legacy residential seed/
    );
    assert.strictEqual(store.collections.shopProfiles.size, 0);
    assert.strictEqual(store.collections.bills.size, 12);
  });
});
