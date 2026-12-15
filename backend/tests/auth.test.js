const { test, describe, before, after, beforeEach, mock } = require('node:test');
const assert = require('node:assert');
const express = require('express');
const mongoose = require('mongoose');
const jwt = require('jsonwebtoken');

// Configure test environment BEFORE requiring app/rate-limiters
process.env.JWT_SECRET =
  process.env.JWT_SECRET || 'test-only-super-secret-key-with-32-plus-chars';
process.env.JWT_EXPIRES_IN = '15m';
process.env.BCRYPT_SALT_ROUNDS = '10';
process.env.AUTH_RATE_LIMIT_MAX = '200';
process.env.AUTH_GENERAL_RATE_LIMIT_MAX = '500';

const app = require('../src/app');
const User = require('../src/modules/users/user.model');
const Society = require('../src/modules/societies/society.model');
const Flat = require('../src/modules/flats/flat.model');
const Membership = require('../src/modules/memberships/membership.model');
const Shop = require('../src/modules/shops/shop.model');
const ShopProfile = require('../src/modules/shops/shopProfile.model');
const AuditLog = require('../src/modules/audit/auditLog.model');
const ResidentProfile = require('../src/modules/residentProfiles/residentProfile.model');
const Payment = require('../src/modules/payments/payment.model');
const {
  clearRevokedTokens,
} = require('../src/modules/auth/tokenBlacklist.service');
const { createAuthRateLimiter } = require('../src/middleware/rateLimit.middleware');
const adminService = require('../src/modules/admin/admin.service');
const societyService = require('../src/modules/societies/society.service');
const {
  generateActivationCode,
  hashActivationCode,
} = require('../src/modules/societies/activationCode.utils');
const {
  JWT_ALGORITHM,
  JWT_ISSUER,
} = require('../src/utils/jwt');

/**
 * In-memory backing store + Mongoose hook runner so Phase 3 routes, DTOs,
 * JWTs, bcrypt, RBAC middleware, and schema validations execute end-to-end
 * over HTTP without requiring an external MongoDB connection.
 */
const createInMemoryStore = () => {
  const store = {
    users: new Map(),
    societies: new Map(),
    flats: new Map(),
    shops: new Map(),
    memberships: new Map(),
    residentProfiles: new Map(),
    shopProfiles: new Map(),
    auditLogs: [],
  };

  const makeChain = (resolver) => ({
    _select: null,
    _populates: [],
    select(fields) {
      this._select = fields;
      return this;
    },
    lean() {
      return this;
    },
    populate(field) {
      this._populates.push(field);
      return this;
    },
    sort() {
      return this;
    },
    session() {
      return this;
    },
    then(onFulfilled, onRejected) {
      return Promise.resolve()
        .then(() => resolver(this))
        .then(onFulfilled, onRejected);
    },
  });

  const matchesQuery = (raw, query = {}) => {
    for (const [k, v] of Object.entries(query)) {
      if (v === undefined) continue;
      if (k === '$or' && Array.isArray(v)) {
        if (!v.some((branch) => matchesQuery(raw, branch))) return false;
        continue;
      }
      const fieldVal = raw[k];
      if (v && typeof v === 'object' && !(v instanceof Date) && !v._bsontype) {
        if (v.$gt !== undefined && !(fieldVal > v.$gt)) return false;
        if (v.$ne !== undefined && String(fieldVal) === String(v.$ne)) return false;
        if (v.$in !== undefined) {
          const matched = Array.isArray(fieldVal)
            ? fieldVal.some((item) =>
                v.$in.some((value) => String(item) === String(value))
              )
            : v.$in.some((value) => String(fieldVal) === String(value));
          if (!matched) return false;
        }
        continue;
      }
      if (Array.isArray(fieldVal)) {
        if (!fieldVal.some((item) => String(item) === String(v))) return false;
      } else if (String(fieldVal) !== String(v)) {
        return false;
      }
    }
    return true;
  };

  const execPreSaveHooks = async (schema, doc) => {
    await schema.s.hooks.execPre('save', doc, []);
  };

  const attachSave = (doc, map, schema) => {
    doc.save = async () => {
      await doc.validate();
      await execPreSaveHooks(schema, doc);
      const raw = doc.toObject({ transform: false });
      map.set(String(raw._id), raw);
      doc.isNew = false;
      return doc;
    };
    return doc;
  };

  const hydrateUser = (raw, includePasswordHash) => {
    const data = { ...raw };
    if (!includePasswordHash) {
      delete data.passwordHash;
    }
    return User.hydrate(data);
  };

  const hydrateMembership = (raw, populates = []) => {
    const doc = Membership.hydrate({ ...raw });
    attachSave(doc, store.memberships, Membership.schema);
    if (populates.includes('user') && raw.user) {
      const u = store.users.get(String(raw.user));
      if (u) doc.set('user', hydrateUser(u, false), { strict: false });
    }
    if (populates.includes('society') && raw.society) {
      const s = store.societies.get(String(raw.society));
      if (s) doc.set('society', Society.hydrate({ ...s }), { strict: false });
    }
    if (populates.includes('flat') && raw.flat) {
      const f = store.flats.get(String(raw.flat));
      if (f) doc.set('flat', Flat.hydrate({ ...f }), { strict: false });
    }
    if (populates.includes('shops') && Array.isArray(raw.shops) && raw.shops.length > 0) {
      const hydratedShops = raw.shops
        .map((shopId) => store.shops.get(String(shopId)))
        .filter(Boolean)
        .map((s) => Shop.hydrate({ ...s }));
      doc.set('shops', hydratedShops, { strict: false });
    }
    return doc;
  };

  return {
    store,
    attachMocks() {
      mock.method(User, 'findOne', (query = {}) =>
        makeChain((q) => {
          for (const raw of store.users.values()) {
            if (matchesQuery(raw, query)) {
              const includeHash =
                typeof q._select === 'string' &&
                q._select.includes('+passwordHash');
              return hydrateUser(raw, includeHash);
            }
          }
          return null;
        })
      );

      mock.method(User, 'findById', (id) =>
        makeChain((q) => {
          const raw = store.users.get(String(id));
          if (!raw) return null;
          const includeHash =
            typeof q._select === 'string' &&
            q._select.includes('+passwordHash');
          return hydrateUser(raw, includeHash);
        })
      );

      mock.method(User, 'exists', async (query = {}) =>
        [...store.users.values()].some((raw) => matchesQuery(raw, query))
      );

      mock.method(User, 'create', async (data) => {
        const createOne = async (input) => {
          const doc = new User(input);
          await doc.validate();
          for (const existing of store.users.values()) {
            if (
              (doc.email && existing.email === doc.email) ||
              (doc.username && existing.username === doc.username)
            ) {
              const dup = new Error('Duplicate user identifier');
              dup.code = 11000;
              throw dup;
            }
          }
          const raw = doc.toObject({ transform: false });
          raw.createdAt = raw.createdAt || new Date();
          store.users.set(String(raw._id), raw);
          return hydrateUser(raw, false);
        };
        if (Array.isArray(data)) {
          const results = [];
          for (const input of data) results.push(await createOne(input));
          return results;
        }
        return createOne(data);
      });

      mock.method(Society, 'findById', (id) =>
        makeChain(() => {
          const raw = store.societies.get(String(id));
          return raw ? Society.hydrate({ ...raw }) : null;
        })
      );


      mock.method(Society, 'findOne', (query = {}) =>
        makeChain((q) => {
          for (const raw of store.societies.values()) {
            if (matchesQuery(raw, query)) {
              const society = Society.hydrate({ ...raw });
              society.set('activationCodeHash', raw.activationCodeHash);
              return attachSave(society, store.societies, Society.schema);
            }
          }
          return null;
        })
      );


      mock.method(Flat, 'find', (query = {}) =>
        makeChain(() =>
          [...store.flats.values()].filter((raw) => matchesQuery(raw, query))
        )
      );

      mock.method(Flat, 'insertMany', async (documents) => {
        const inserted = [];
        for (const input of documents) {
          const doc = new Flat(input);
          await doc.validate();
          const raw = doc.toObject({ transform: false });
          store.flats.set(String(raw._id), raw);
          inserted.push(Flat.hydrate({ ...raw }));
        }
        return inserted;
      });

      mock.method(ResidentProfile, 'exists', async (query = {}) =>
        [...store.residentProfiles.values()].some((raw) =>
          matchesQuery(raw, query)
        )
      );

      mock.method(ResidentProfile, 'find', (query = {}) =>
        makeChain(() =>
          [...store.residentProfiles.values()].filter((raw) =>
            matchesQuery(raw, query)
          )
        )
      );

      mock.method(ResidentProfile, 'insertMany', async (documents) => {
        const inserted = [];
        for (const input of documents) {
          const doc = new ResidentProfile(input);
          await doc.validate();
          const raw = doc.toObject({ transform: false });
          store.residentProfiles.set(String(raw._id), raw);
          inserted.push(ResidentProfile.hydrate({ ...raw }));
        }
        return inserted;
      });

      mock.method(ResidentProfile, 'findOne', (query = {}) =>
        makeChain(() => {
          for (const raw of store.residentProfiles.values()) {
            if (matchesQuery(raw, query)) return ResidentProfile.hydrate({ ...raw });
          }
          return null;
        })
      );
      mock.method(ResidentProfile, 'findOneAndUpdate', (query = {}, update = {}) =>
        makeChain(() => {
          for (const raw of store.residentProfiles.values()) {
            if (!matchesQuery(raw, query)) continue;
            Object.assign(raw, update.$set || update);
            return ResidentProfile.hydrate({ ...raw });
          }
          return null;
        })
      );
      mock.method(Shop, 'find', (query = {}) =>
        makeChain(() =>
          [...store.shops.values()].filter((raw) => matchesQuery(raw, query))
        )
      );
      mock.method(Shop, 'findOne', (query = {}) =>
        makeChain(() => {
          for (const raw of store.shops.values()) {
            if (matchesQuery(raw, query)) return Shop.hydrate({ ...raw });
          }
          return null;
        })
      );
      mock.method(Shop, 'insertMany', async (documents) => {
        const inserted = [];
        for (const input of documents) {
          const doc = new Shop(input);
          await doc.validate();
          const raw = doc.toObject({ transform: false });
          store.shops.set(String(raw._id), raw);
          inserted.push(Shop.hydrate({ ...raw }));
        }
        return inserted;
      });
      mock.method(ShopProfile, 'exists', async (query = {}) =>
        [...store.shopProfiles.values()].some((raw) => matchesQuery(raw, query))
      );
      mock.method(ShopProfile, 'find', (query = {}) =>
        makeChain(() =>
          [...store.shopProfiles.values()].filter((raw) => matchesQuery(raw, query))
        )
      );
      mock.method(ShopProfile, 'insertMany', async (documents) => {
        const inserted = [];
        for (const input of documents) {
          const doc = new ShopProfile(input);
          await doc.validate();
          const raw = doc.toObject({ transform: false });
          store.shopProfiles.set(String(raw._id), raw);
          inserted.push(ShopProfile.hydrate({ ...raw }));
        }
        return inserted;
      });
      mock.method(ShopProfile, 'findOne', (query = {}) =>
        makeChain(() => {
          for (const raw of store.shopProfiles.values()) {
            if (matchesQuery(raw, query)) return ShopProfile.hydrate({ ...raw });
          }
          return null;
        })
      );
      mock.method(ShopProfile, 'findOneAndUpdate', (query = {}, update = {}) =>
        makeChain(() => {
          for (const raw of store.shopProfiles.values()) {
            if (!matchesQuery(raw, query)) continue;
            Object.assign(raw, update.$set || update);
            return ShopProfile.hydrate({ ...raw });
          }
          return null;
        })
      );
      let transactionTail = Promise.resolve();
      mock.method(mongoose, 'startSession', async () => ({
        async withTransaction(operation) {
          const previous = transactionTail;
          let unlock;
          transactionTail = new Promise((resolve) => {
            unlock = resolve;
          });
          await previous;
          const snapshot = Object.fromEntries(
            [
              'users',
              'flats',
              'shops',
              'memberships',
              'residentProfiles',
              'shopProfiles',
            ].map(
              (name) => [
                name,
                new Map(
                  [...store[name].entries()].map(([key, value]) => [
                    key,
                    { ...value },
                  ])
                ),
              ]
            )
          );
          const auditLength = store.auditLogs.length;
          try {
            return await operation();
          } catch (error) {
            for (const [name, values] of Object.entries(snapshot)) {
              store[name].clear();
              for (const [key, value] of values) store[name].set(key, value);
            }
            store.auditLogs.length = auditLength;
            throw error;
          } finally {
            unlock();
          }
        },
        async endSession() {},
      }));

      mock.method(Flat, 'findOne', (query = {}) =>
        makeChain(() => {
          for (const raw of store.flats.values()) {
            if (matchesQuery(raw, query)) {
              return Flat.hydrate({ ...raw });
            }
          }
          return null;
        })
      );

      mock.method(Membership, 'findOne', (query = {}) =>
        makeChain((q) => {
          for (const raw of store.memberships.values()) {
            if (matchesQuery(raw, query)) {
              return hydrateMembership(raw, q._populates);
            }
          }
          return null;
        })
      );

      mock.method(Membership, 'find', (query = {}) =>
        makeChain((q) => {
          const results = [];
          for (const raw of store.memberships.values()) {
            if (matchesQuery(raw, query)) {
              results.push(hydrateMembership(raw, q._populates));
            }
          }
          return results;
        })
      );
      mock.method(Membership, 'findById', (id) =>
        makeChain((q) => {
          const raw = store.memberships.get(String(id));
          return raw ? hydrateMembership(raw, q._populates) : null;
        })
      );
      mock.method(Membership.prototype, 'save', async function () {
        await this.validate();
        await execPreSaveHooks(Membership.schema, this);
        const raw = this.toObject({ transform: false });
        store.memberships.set(String(raw._id), raw);
        this.isNew = false;
        return this;
      });

      mock.method(Membership, 'create', async (data) => {
        const doc = new Membership(data);
        await doc.validate();
        await execPreSaveHooks(Membership.schema, doc);
        const raw = doc.toObject({ transform: false });
        raw.createdAt = raw.createdAt || new Date();
        store.memberships.set(String(raw._id), raw);
        return hydrateMembership(raw);
      });

      mock.method(Membership, 'createSelfSignup', (args) => {
        const doc = new Membership({
          user: args.user,
          society: args.society,
          flat: args.flat || null,
          role: 'resident',
          status: 'invited',
        });
        doc.$locals.selfService = true;
        attachSave(doc, store.memberships, Membership.schema);
        return doc;
      });

      mock.method(AuditLog, 'create', async (data) => {
        const createOne = async (input) => {
          const doc = new AuditLog(input);
          await doc.validate();
          const raw = doc.toObject({ transform: false });
          raw.createdAt = new Date();
          store.auditLogs.push(raw);
          return doc;
        };
        if (Array.isArray(data)) {
          const results = [];
          for (const input of data) results.push(await createOne(input));
          return results;
        }
        return createOne(data);
      });
      mock.method(AuditLog, 'insertMany', async (documents) => {
        const inserted = [];
        for (const input of documents) {
          const doc = new AuditLog(input);
          await doc.validate();
          const raw = doc.toObject({ transform: false });
          raw.createdAt = new Date();
          store.auditLogs.push(raw);
          inserted.push(doc);
        }
        return inserted;
      });
    },
    // seedSociety(overrides = {}) {
    //   const id = new mongoose.Types.ObjectId();
    //   const raw = {
    //     _id: id,
    //     name: overrides.name || 'Greenfield Heights CHS',
    //     code: overrides.code || 'ABC',
    //     wings: overrides.wings || ['A', 'B'],
    //     registrationNumber: overrides.registrationNumber || 'REG-001',
    //     address: 'Plot 12, Sector 19',
    //     city: 'Navi Mumbai',
    //     state: 'Maharashtra',
    //     pincode: '400705',
    //     totalWings: 2,
    //     isActive: overrides.isActive ?? true,
    //   };
    //   store.societies.set(String(id), raw);
    //   return raw;
    // },


    seedSociety(overrides = {}) {
      const id = new mongoose.Types.ObjectId();
      const activationCode =
        overrides.activationCode === undefined
          ? generateActivationCode()
          : overrides.activationCode;

      const raw = {
        _id: id,
        name: overrides.name || 'Greenfield Heights CHS',
        code: overrides.code || 'ABC',
        wings: overrides.wings || ['A', 'B'],
        registrationNumber:
          overrides.registrationNumber !== undefined
            ? overrides.registrationNumber
            : null,
        address: 'Plot 12, Sector 19',
        city: 'Navi Mumbai',
        state: 'Maharashtra',
        pincode: '400705',
        totalWings: 2,
        isActive: overrides.isActive ?? true,
        activationCodeHash: activationCode
          ? hashActivationCode(activationCode)
          : null,
        activationCodeEnabled:
          overrides.activationCodeEnabled ?? Boolean(activationCode),
      };

      store.societies.set(String(id), raw);
      return { ...raw, activationCode };
    },

    seedFlat(societyId, overrides = {}) {
      const id = new mongoose.Types.ObjectId();
      const raw = {
        _id: id,
        society: societyId,
        wing: overrides.wing || 'A',
        flatNumber: overrides.flatNumber || '101',
        floor: 1,
        flatType: '2BHK',
      };
      store.flats.set(String(id), raw);
      return raw;
    },
    seedShop(societyId, overrides = {}) {
      const id = new mongoose.Types.ObjectId();
      const raw = {
        _id: id,
        society: societyId,
        shopNumber: overrides.shopNumber || 'S-01',
        shopName: overrides.shopName ?? 'Shop One',
        isActive: overrides.isActive ?? true,
      };
      store.shops.set(String(id), raw);
      return raw;
    },
    seedShopProfile({
      societyId,
      shopIds,
      username = 'SHOP-S01-ABC',
      ownerName = 'Shop Owner One',
      assignedMembershipRole = 'shop_owner',
      status = 'eligible',
    }) {
      const profileId = new mongoose.Types.ObjectId();
      const profile = {
        _id: profileId,
        society: societyId,
        shops: shopIds,
        username,
        assignedMembershipRole,
        ownerName,
        status,
        user: null,
      };
      store.shopProfiles.set(String(profileId), profile);
      return profile;
    },
    seedResidentProfile({
      societyId,
      flatId,
      username = 'A-101-ABC',
      status = 'eligible',
    }) {
      const profileId = new mongoose.Types.ObjectId();
      const profile = {
        _id: profileId,
        society: societyId,
        flat: flatId,
        username,
        residentName: 'Resident One',
        status,
        user: null,
      };
      store.residentProfiles.set(String(profileId), profile);
      return { profile };
    },
    async seedUserAndMembership({
      email,
      username,
      fullName = 'Seeded User',
      role = 'resident',
      roles,
      status = 'active',
      societyId,
      flatId = null,
      shopIds = [],
      isActive = true,
      password = 'Password123',
    }) {
      const { hashPassword } = require('../src/utils/password');
      const passwordHash = await hashPassword(password);
      const userId = new mongoose.Types.ObjectId();
      const userRaw = {
        _id: userId,
        fullName,
        phone: '+91 98200 00001',
        passwordHash,
        isActive,
        createdAt: new Date(),
        ...(email ? { email: email.toLowerCase() } : {}),
        ...(username ? { username } : {}),
      };
      store.users.set(String(userId), userRaw);

      let membershipRaw = null;
      if (societyId) {
        const membershipId = new mongoose.Types.ObjectId();
        membershipRaw = {
          _id: membershipId,
          user: userId,
          society: societyId,
          flat: flatId,
          shops: shopIds,
          role,
          roles: roles || [role],
          status,
          approvedBy: status === 'active' ? new mongoose.Types.ObjectId() : null,
          activatedAt: status === 'active' ? new Date() : null,
          createdAt: new Date(),
        };
        store.memberships.set(String(membershipId), membershipRaw);
      }

      return { user: userRaw, membership: membershipRaw };
    },
  };
};

describe('[Unit] Phase 3 Authentication & Authorization Tests', () => {
  let server;
  let baseUrl;
  let db;

  before(async () => {
    db = createInMemoryStore();
    db.attachMocks();

    await new Promise((resolve) => {
      server = app.listen(0, () => {
        baseUrl = `http://127.0.0.1:${server.address().port}`;
        resolve();
      });
    });
  });

  after(async () => {
    mock.restoreAll();
    clearRevokedTokens();
    if (server) {
      server.closeAllConnections?.();
      await new Promise((resolve) => server.close(resolve));
    }
  });

  beforeEach(() => {
    process.env.RESIDENT_ONBOARDING_ENABLED = 'true';
    db.store.users.clear();
    db.store.societies.clear();
    db.store.flats.clear();
    db.store.shops.clear();
    db.store.memberships.clear();
    db.store.residentProfiles.clear();
    db.store.shopProfiles.clear();
    db.store.auditLogs.length = 0;
    clearRevokedTokens();
  });

  const api = async (path, { method = 'GET', body, token } = {}) => {
    const headers = {};
    if (body !== undefined) {
      headers['Content-Type'] = 'application/json';
    }
    if (token) {
      headers.Authorization = `Bearer ${token}`;
    }
    const res = await fetch(`${baseUrl}${path}`, {
      method,
      headers,
      body: body !== undefined ? JSON.stringify(body) : undefined,
    });
    const json = await res.json();
    return { status: res.status, headers: res.headers, body: json };
  };

  test('activates the assigned flat once with society activation code and supports username login', async () => {
    const society = db.seedSociety();
    const flat = db.seedFlat(society._id);
    const { profile } = db.seedResidentProfile({
      societyId: society._id,
      flatId: flat._id,
    });
    const code = society.activationCode;
    profile.assignedMembershipRole = 'treasurer';

    const invalidCombination = await api('/api/v1/auth/register', {
      method: 'POST',
      body: {
        username: 'A-102-ABC',
        activationCode: code,
        password: 'StrongPassword1',
        confirmPassword: 'StrongPassword1',
      },
    });
    assert.strictEqual(invalidCombination.status, 401);

    const wrongCode = await api('/api/v1/auth/register', {
      method: 'POST',
      body: {
        username: profile.username,
        activationCode: generateActivationCode(),
        password: 'StrongPassword1',
        confirmPassword: 'StrongPassword1',
      },
    });
    assert.strictEqual(wrongCode.status, 401);

    const registration = await api('/api/v1/auth/register', {
      method: 'POST',
      body: {
        username: profile.username,
        activationCode: code,
        password: 'StrongPassword1',
        confirmPassword: 'StrongPassword1',
      },
    });

    assert.strictEqual(registration.status, 201);
    assert.ok(registration.body.data.accessToken);
    assert.strictEqual(registration.body.data.user.username, profile.username);
    assert.strictEqual(registration.body.data.user.passwordHash, undefined);
    assert.strictEqual(registration.body.data.membership.status, 'active');
    assert.strictEqual(registration.body.data.membership.role, 'treasurer');
    assert.deepStrictEqual(registration.body.data.membership.roles, [
      'resident',
      'treasurer',
    ]);
    assert.deepStrictEqual(
      registration.body.data.membership.dashboardPermissions,
      ['resident', 'treasurer']
    );
    assert.strictEqual(
      registration.body.data.membership.societyId,
      String(society._id)
    );
    assert.strictEqual(
      registration.body.data.membership.flatId,
      String(flat._id)
    );
    assert.strictEqual(
      db.store.residentProfiles.get(String(profile._id)).status,
      'active'
    );
    assert.ok(db.store.residentProfiles.get(String(profile._id)).user);
    assert.ok(
      db.store.users.get(registration.body.data.user.id).passwordHash.startsWith('$2')
    );
    assert.strictEqual(db.store.auditLogs[0].action, 'RESIDENT_ACCOUNT_ACTIVATED');
    assert.strictEqual(
      db.store.auditLogs[0].metadata.activationMode,
      'society_code'
    );

    const reusedCode = await api('/api/v1/auth/register', {
      method: 'POST',
      body: {
        username: profile.username,
        activationCode: code,
        password: 'AnotherPassword1',
        confirmPassword: 'AnotherPassword1',
      },
    });
    assert.strictEqual(reusedCode.status, 401);
    assert.strictEqual(db.store.users.size, 1);

    const login = await api('/api/v1/auth/login', {
      method: 'POST',
      body: { username: profile.username, password: 'StrongPassword1' },
    });
    assert.strictEqual(login.status, 200);
    assert.ok(login.body.data.accessToken);
    assert.strictEqual(login.body.data.memberships.length, 1);
    assert.strictEqual(login.body.data.memberships[0].status, 'active');
    assert.deepStrictEqual(login.body.data.memberships[0].roles, [
      'resident',
      'treasurer',
    ]);
    assert.deepStrictEqual(
      login.body.data.memberships[0].dashboardPermissions,
      ['resident', 'treasurer']
    );
    assert.deepStrictEqual(
      db.store.auditLogs[0].metadata.roles,
      ['resident', 'treasurer']
    );
  });

  test('imports flats through the resident workflow, then activates and logs in each role', async () => {
    const society = db.seedSociety({ code: 'ABC', wings: ['A'] });
    const actorId = new mongoose.Types.ObjectId();
    const csvText =
      'wing,flatNumber,residentName,ownerName,areaSqFt,flatType,parkingNumber,role\n' +
      'A,101,Resident One,Owner One,850,2BHK,P-A101,Resident\n' +
      'A,102,Treasurer One,Owner Two,900,2BHK,P-A102,Treasurer\n' +
      'A,103,Secretary One,Owner Three,950,3BHK,,Secretary\n';

    const imported = await adminService.importFlatsCsv({
      societyId: society._id,
      actorId,
      csvText,
    });
    assert.strictEqual(imported.imported, true);
    assert.strictEqual(imported.profiles.length, 3);
    assert.strictEqual(db.store.flats.size, 3);
    assert.strictEqual(db.store.residentProfiles.size, 3);

    const usernames = imported.profiles.map((profile) => profile.username);
    assert.deepStrictEqual(usernames, [
      'A-101-ABC',
      'A-102-ABC',
      'A-103-ABC',
    ]);
    assert.strictEqual(new Set(usernames).size, usernames.length);

    const code = society.activationCode;
assert.ok(code);

for (const [index, profile] of imported.profiles.entries()) {
  const registration = await api('/api/v1/auth/register', {
    method: 'POST',
    body: {
      username: profile.username,
      activationCode: code,
      password: 'StrongPassword1',
      confirmPassword: 'StrongPassword1',
    },
  });

  assert.strictEqual(registration.status, 201);
  assert.strictEqual(
    registration.body.data.membership.societyId,
    String(society._id)
  );
  assert.strictEqual(
    registration.body.data.membership.flatId,
    profile.flatId
  );

  const assignedRoles = [
    ['resident'],
    ['resident', 'treasurer'],
    ['resident', 'secretary'],
  ][index];

  assert.deepStrictEqual(
    registration.body.data.membership.roles,
    assignedRoles
  );
  assert.deepStrictEqual(
    registration.body.data.membership.dashboardPermissions,
    assignedRoles
  );

  const login = await api('/api/v1/auth/login', {
    method: 'POST',
    body: { username: profile.username, password: 'StrongPassword1' },
  });

  assert.strictEqual(login.status, 200);
  assert.deepStrictEqual(
    login.body.data.memberships[0].dashboardPermissions,
    assignedRoles
  );
  assert.strictEqual(login.body.data.memberships[0].flatId, profile.flatId);
}

    const wrongPassword = await api('/api/v1/auth/login', {
      method: 'POST',
      body: { username: usernames[0], password: 'WrongPassword1' },
    });
    assert.strictEqual(wrongPassword.status, 401);
    const unknownUsername = await api('/api/v1/auth/login', {
      method: 'POST',
      body: { username: 'A-999-ABC', password: 'StrongPassword1' },
    });
    assert.strictEqual(unknownUsername.status, 401);
  });

  test('only one concurrent request can activate a designated flat', async () => {
    const society = db.seedSociety();
    const flat = db.seedFlat(society._id);
    const { profile } = db.seedResidentProfile({
  societyId: society._id,
  flatId: flat._id,
});
const code = society.activationCode;
    const submit = () =>
      api('/api/v1/auth/register', {
        method: 'POST',
        body: {
          username: profile.username,
          activationCode: code,
          password: 'StrongPassword1',
          confirmPassword: 'StrongPassword1',
        },
      });

    const responses = await Promise.all([submit(), submit()]);
    assert.deepStrictEqual(
      responses.map((response) => response.status).sort(),
      [201, 401]
    );
    assert.strictEqual(db.store.users.size, 1);
    assert.strictEqual(db.store.memberships.size, 1);
  });

  test('rejects invalid, wrong, or disabled society activation codes and suspended profiles', async () => {
  const society = db.seedSociety();
  const flat = db.seedFlat(society._id);
  const flat2 = db.seedFlat(society._id, { flatNumber: '102' });

  const { profile } = db.seedResidentProfile({
    societyId: society._id,
    flatId: flat._id,
  });
  const { profile: suspendedProfile } = db.seedResidentProfile({
    societyId: society._id,
    flatId: flat2._id,
    username: 'A-102-ABC',
    status: 'suspended',
  });

  // Incorrect society activation code
  const wrongCode = await api('/api/v1/auth/register', {
    method: 'POST',
    body: {
      username: profile.username,
      activationCode: generateActivationCode(),
      password: 'StrongPassword1',
      confirmPassword: 'StrongPassword1',
    },
  });

  assert.strictEqual(wrongCode.status, 401);

  // Suspended profile cannot be activated even with valid society activation code
  const suspendedAttempt = await api('/api/v1/auth/register', {
    method: 'POST',
    body: {
      username: suspendedProfile.username,
      activationCode: society.activationCode,
      password: 'StrongPassword1',
      confirmPassword: 'StrongPassword1',
    },
  });
  assert.strictEqual(suspendedAttempt.status, 401);

  // Disable the society activation code
  db.store.societies.get(String(society._id)).activationCodeEnabled = false;

  const disabledCode = await api('/api/v1/auth/register', {
    method: 'POST',
    body: {
      username: profile.username,
      activationCode: society.activationCode,
      password: 'StrongPassword1',
      confirmPassword: 'StrongPassword1',
    },
  });

  assert.strictEqual(disabledCode.status, 401);
  assert.strictEqual(db.store.users.size, 0);
});

  test('blocks username login for invited and suspended memberships', async () => {
    const society = db.seedSociety();
    for (const [username, status] of [
      ['A-101-ABC', 'invited'],
      ['A-102-ABC', 'suspended'],
    ]) {
      await db.seedUserAndMembership({
        username,
        fullName: 'Resident Account',
        societyId: society._id,
        status,
        password: 'ValidPassword1',
      });
      const response = await api('/api/v1/auth/login', {
        method: 'POST',
        body: { username, password: 'ValidPassword1' },
      });
      assert.strictEqual(response.status, 403);
      assert.match(
        response.body.message,
        status === 'suspended' ? /suspended/i : /not activated/i
      );
    }

    const inactiveSociety = db.seedSociety({ isActive: false });
    await db.seedUserAndMembership({
      username: 'A-103-ABC',
      fullName: 'Resident Account',
      societyId: inactiveSociety._id,
      status: 'active',
      password: 'ValidPassword1',
    });
    const inactiveResponse = await api('/api/v1/auth/login', {
      method: 'POST',
      body: { username: 'A-103-ABC', password: 'ValidPassword1' },
    });
    assert.strictEqual(inactiveResponse.status, 403);
    assert.match(inactiveResponse.body.message, /inactive/i);
  });

  test('does not reassign a designated resident membership to a different flat', async () => {
    const society = db.seedSociety();
    const designatedFlat = db.seedFlat(society._id);
    const otherFlat = db.seedFlat(society._id, { flatNumber: '102' });
    const { user, membership } = await db.seedUserAndMembership({
      username: 'A-101-ABC',
      societyId: society._id,
      flatId: designatedFlat._id,
    });
    const profile = {
      _id: new mongoose.Types.ObjectId(),
      society: society._id,
      flat: designatedFlat._id,
      user: user._id,
      status: 'active',
    };
    db.store.residentProfiles.set(String(profile._id), profile);

    await assert.rejects(
      () =>
        societyService.updateSocietyMember({
          societyId: society._id,
          membershipId: String(membership._id),
          adminUserId: new mongoose.Types.ObjectId(),
          flatId: String(otherFlat._id),
        }),
      /designated resident flat cannot be changed/
    );
  });

  test('registers via society activation code, hashes password, returns safe DTO, and rejects reuse or legacy invitation tokens', async () => {
    const society = db.seedSociety();
    const flat = db.seedFlat(society._id);
    const { profile } = db.seedResidentProfile({
      societyId: society._id,
      flatId: flat._id,
      username: 'A-101-ABC',
    });

    const res = await api('/api/v1/auth/register', {
      method: 'POST',
      body: {
        username: 'a-101-abc',
        activationCode: society.activationCode,
        password: 'StrongPassword1',
        confirmPassword: 'StrongPassword1',
      },
    });

    assert.strictEqual(res.status, 201);
    assert.strictEqual(res.body.success, true);
    assert.ok(res.body.data.accessToken);
    assert.strictEqual(res.body.data.user.username, 'A-101-ABC');
    assert.strictEqual(res.body.data.user.passwordHash, undefined);
    assert.strictEqual(JSON.stringify(res.body).includes('activationCode'), false);
    assert.strictEqual(res.body.data.membership.role, 'resident');
    assert.strictEqual(res.body.data.membership.status, 'active');

    // Stored hash must not equal plain text
    const storedUser = db.store.users.get(res.body.data.user.id);
    assert.ok(storedUser.passwordHash.startsWith('$2'));
    assert.notStrictEqual(storedUser.passwordHash, 'StrongPassword1');

    // Re-activating same profile rejected
    const dupRes = await api('/api/v1/auth/register', {
      method: 'POST',
      body: {
        username: 'A-101-ABC',
        activationCode: society.activationCode,
        password: 'StrongPassword1',
        confirmPassword: 'StrongPassword1',
      },
    });
    assert.strictEqual(dupRes.status, 401);

    // Legacy email + invitationToken payload is rejected
    const legacyTokenReg = await api('/api/v1/auth/register', {
      method: 'POST',
      body: {
        fullName: 'Legacy User',
        email: 'legacy@example.com',
        phone: '+91 98201 11223',
        password: 'StrongPassword1',
        invitationToken: 'legacy.jwt.token',
      },
    });
    assert.strictEqual(legacyTokenReg.status, 400);
  });

  test('requires society activation code and rejects client-selected society, flat, shops, or removed invitation routes', async () => {
    const society = db.seedSociety();
    const flat = db.seedFlat(society._id);
    const { user: adminUser } = await db.seedUserAndMembership({
      email: 'route-admin@example.com',
      societyId: society._id,
      role: 'admin',
      status: 'active',
    });
    const loginRes = await api('/api/v1/auth/login', {
      method: 'POST',
      body: { email: 'route-admin@example.com', password: 'Password123' },
    });
    const adminToken = loginRes.body.data.accessToken;
    const removedInviteRoute = await api(
      `/api/v1/societies/${society._id}/members/invitations?role=admin`,
      {
        method: 'POST',
        token: adminToken,
        body: { email: 'removed@example.com', role: 'resident' },
      }
    );
    assert.strictEqual(removedInviteRoute.status, 404);

    const publicRegistration = await api('/api/v1/auth/register', {
      method: 'POST',
      body: {
        username: 'A-101-ABC',
        password: 'StrongPassword1',
        confirmPassword: 'StrongPassword1',
      },
    });
    assert.strictEqual(publicRegistration.status, 400);
    assert.match(publicRegistration.body.message, /activation code is required/i);

    const clientSelectedFlat = await api('/api/v1/auth/register', {
      method: 'POST',
      body: {
        username: 'A-101-ABC',
        activationCode: society.activationCode,
        password: 'StrongPassword1',
        confirmPassword: 'StrongPassword1',
        societyId: String(society._id),
        flatId: String(flat._id),
      },
    });
    assert.strictEqual(clientSelectedFlat.status, 400);
    assert.match(clientSelectedFlat.body.message, /cannot specify society, flat, or shop/i);
    assert.strictEqual(db.store.users.size, 1);
    assert.ok(adminUser);
  });

  test('prevents residents from assigning themselves Treasurer, Secretary, Admin, or active status on registration', async () => {
    const society = db.seedSociety();

    for (const forbiddenPayload of [
      { role: 'treasurer' },
      { role: 'secretary' },
      { role: 'admin' },
      { roles: ['resident', 'treasurer'] },
      { status: 'active' },
    ]) {
      const res = await api('/api/v1/auth/register', {
        method: 'POST',
        body: {
          username: 'A-101-ABC',
          activationCode: society.activationCode,
          password: 'Password123',
          confirmPassword: 'Password123',
          ...forbiddenPayload,
        },
      });
      assert.strictEqual(res.status, 403);
      assert.strictEqual(res.body.success, false);
    }
  });

  test('logs in with valid credentials, rejects invalid passwords, and never exposes passwordHash', async () => {
    const society = db.seedSociety();
    await db.seedUserAndMembership({
      email: 'resident@example.com',
      societyId: society._id,
      role: 'resident',
      status: 'active',
      password: 'ValidPassword1',
    });

    const badPass = await api('/api/v1/auth/login', {
      method: 'POST',
      body: { email: 'resident@example.com', password: 'WrongPassword1' },
    });
    assert.strictEqual(badPass.status, 401);
    assert.strictEqual(badPass.body.message, 'Invalid email or password');

    const unknownUser = await api('/api/v1/auth/login', {
      method: 'POST',
      body: { email: 'nobody@example.com', password: 'ValidPassword1' },
    });
    assert.strictEqual(unknownUser.status, 401);
    assert.strictEqual(unknownUser.body.message, 'Invalid email or password');

    const okLogin = await api('/api/v1/auth/login', {
      method: 'POST',
      body: { email: 'resident@example.com', password: 'ValidPassword1' },
    });
    assert.strictEqual(okLogin.status, 200);
    assert.ok(okLogin.body.data.accessToken);
    assert.strictEqual(okLogin.body.data.user.passwordHash, undefined);
    assert.strictEqual(
      JSON.stringify(okLogin.body).includes('passwordHash'),
      false
    );
    assert.strictEqual(okLogin.body.data.memberships.length, 1);
    assert.ok(okLogin.headers.get('ratelimit-policy'));
  });

  test('rejects missing tokens, malformed tokens, expired tokens, and tokens revoked via logout', async () => {
    const society = db.seedSociety();
    const { user } = await db.seedUserAndMembership({
      email: 'me@example.com',
      societyId: society._id,
      role: 'resident',
      status: 'active',
    });

    // Missing token
    const missing = await api('/api/v1/auth/me');
    assert.strictEqual(missing.status, 401);

    // Malformed token
    const malformed = await api('/api/v1/auth/me', { token: 'not.a.jwt' });
    assert.strictEqual(malformed.status, 401);

    // Expired token
    const expiredToken = jwt.sign(
      { sub: String(user._id), jti: 'expired-jti', type: 'access' },
      process.env.JWT_SECRET,
      { algorithm: JWT_ALGORITHM, issuer: JWT_ISSUER, expiresIn: -10 }
    );
    const expired = await api('/api/v1/auth/me', { token: expiredToken });
    assert.strictEqual(expired.status, 401);
    assert.match(expired.body.message, /expired/i);

    // Valid login -> /auth/me -> /auth/logout -> /auth/me fails
    const login = await api('/api/v1/auth/login', {
      method: 'POST',
      body: { email: 'me@example.com', password: 'Password123' },
    });
    const token = login.body.data.accessToken;

    const meRes = await api('/api/v1/auth/me', { token });
    assert.strictEqual(meRes.status, 200);
    assert.strictEqual(meRes.body.data.user.email, 'me@example.com');
    assert.strictEqual(meRes.body.data.user.passwordHash, undefined);

    const logoutRes = await api('/api/v1/auth/logout', {
      method: 'POST',
      token,
    });
    assert.strictEqual(logoutRes.status, 200);

    const afterLogout = await api('/api/v1/auth/me', { token });
    assert.strictEqual(afterLogout.status, 401);
    assert.match(afterLogout.body.message, /revoked/i);
  });

  test('invited memberships cannot access protected society endpoints until activated by admin', async () => {
    const society = db.seedSociety();
    await db.seedUserAndMembership({
      email: 'invited.user@example.com',
      societyId: society._id,
      role: 'resident',
      status: 'invited',
    });

    const login = await api('/api/v1/auth/login', {
      method: 'POST',
      body: { email: 'invited.user@example.com', password: 'Password123' },
    });
    const token = login.body.data.accessToken;

    // Can view own /auth/me and /societies list (shows status: invited)
    const societiesRes = await api('/api/v1/societies', { token });
    assert.strictEqual(societiesRes.status, 200);
    assert.strictEqual(
      societiesRes.body.data.societies[0].membership.status,
      'invited'
    );

    // Blocked from protected society endpoints
    const membershipRes = await api(
      `/api/v1/societies/${society._id}/membership`,
      { token }
    );
    assert.strictEqual(membershipRes.status, 403);
    assert.match(membershipRes.body.message, /Active membership is required/);

    const membersRes = await api(`/api/v1/societies/${society._id}/members`, {
      token,
    });
    assert.strictEqual(membersRes.status, 403);
  });

  test('enforces cross-society isolation so one society member cannot access another society', async () => {
    const societyA = db.seedSociety({ name: 'Society A' });
    const societyB = db.seedSociety({ name: 'Society B' });

    await db.seedUserAndMembership({
      email: 'admin.a@example.com',
      societyId: societyA._id,
      role: 'admin',
      status: 'active',
    });
    await db.seedUserAndMembership({
      email: 'resident.b@example.com',
      societyId: societyB._id,
      role: 'resident',
      status: 'active',
    });

    const loginA = await api('/api/v1/auth/login', {
      method: 'POST',
      body: { email: 'admin.a@example.com', password: 'Password123' },
    });
    const tokenA = loginA.body.data.accessToken;

    // Society A admin CANNOT access Society B membership, members, or update endpoints
    const crossMembership = await api(
      `/api/v1/societies/${societyB._id}/membership`,
      { token: tokenA }
    );
    assert.strictEqual(crossMembership.status, 403);

    const crossMembers = await api(
      `/api/v1/societies/${societyB._id}/members`,
      { token: tokenA }
    );
    assert.strictEqual(crossMembers.status, 403);

    const crossPatch = await api(
      `/api/v1/societies/${societyB._id}/members/${new mongoose.Types.ObjectId()}`,
      {
        method: 'PATCH',
        token: tokenA,
        body: { status: 'active' },
      }
    );
    assert.strictEqual(crossPatch.status, 403);

    // Mismatched societyId in body/query for own society route is rejected as scope violation
    const scopeMismatch = await api(
      `/api/v1/societies/${societyA._id}/members/${new mongoose.Types.ObjectId()}`,
      {
        method: 'PATCH',
        token: tokenA,
        body: {
          status: 'active',
          societyId: String(societyB._id),
        },
      }
    );
    assert.strictEqual(scopeMismatch.status, 403);
    assert.match(scopeMismatch.body.message, /Society scope violation/);
  });

  test('enforces role-based permissions across resident, treasurer, secretary, and admin', async () => {
    const society = db.seedSociety();
    const flat = db.seedFlat(society._id);
    const flat2 = db.seedFlat(society._id, { flatNumber: '102' });
    const shop = db.seedShop(society._id, { shopNumber: 'S-50', shopName: 'Plaza' });

    await db.seedUserAndMembership({
      email: 'admin@example.com',
      societyId: society._id,
      role: 'admin',
      status: 'active',
    });
    await db.seedUserAndMembership({
      email: 'treasurer@example.com',
      societyId: society._id,
      role: 'treasurer',
      status: 'active',
    });
    await db.seedUserAndMembership({
      email: 'secretary@example.com',
      societyId: society._id,
      role: 'secretary',
      status: 'active',
    });
    const { membership: residentMembership } = await db.seedUserAndMembership({
      email: 'resident@example.com',
      societyId: society._id,
      role: 'resident',
      status: 'active',
      flatId: flat._id,
    });
    const { membership: pendingMembership } = await db.seedUserAndMembership({
      email: 'pending.member@example.com',
      societyId: society._id,
      role: 'resident',
      status: 'invited',
      flatId: flat2._id,
    });
    const { membership: suspendedMembership } = await db.seedUserAndMembership({
      email: 'suspended.member@example.com',
      societyId: society._id,
      role: 'resident',
      status: 'suspended',
      flatId: flat2._id,
    });

    const loginAs = async (email) => {
      const res = await api('/api/v1/auth/login', {
        method: 'POST',
        body: { email, password: 'Password123' },
      });
      return res.body.data.accessToken;
    };

    const adminToken = await loginAs('admin@example.com');
    const treasurerToken = await loginAs('treasurer@example.com');
    const secretaryToken = await loginAs('secretary@example.com');
    const residentToken = await loginAs('resident@example.com');

    // Resident can read own membership, cannot list members or mutate roles
    assert.strictEqual(
      (await api(`/api/v1/societies/${society._id}/membership`, { token: residentToken })).status,
      200
    );
    assert.strictEqual(
      (await api(`/api/v1/societies/${society._id}/members`, { token: residentToken })).status,
      403
    );
    assert.strictEqual(
      (
        await api(
          `/api/v1/societies/${society._id}/members/${residentMembership._id}`,
          {
            method: 'PATCH',
            token: residentToken,
            body: { role: 'treasurer' },
          }
        )
      ).status,
      403
    );

    // Treasurer and Secretary can view members, cannot mutate roles
    assert.strictEqual(
      (await api(`/api/v1/societies/${society._id}/members`, { token: treasurerToken })).status,
      200
    );
    assert.strictEqual(
      (await api(`/api/v1/societies/${society._id}/members`, { token: secretaryToken })).status,
      200
    );
    assert.strictEqual(
      (
        await api(
          `/api/v1/societies/${society._id}/members/${residentMembership._id}`,
          {
            method: 'PATCH',
            token: secretaryToken,
            body: { role: 'treasurer' },
          }
        )
      ).status,
      403
    );

    // Admin activates invited membership -> becomes active with approvedBy & activatedAt
    const activateRes = await api(
      `/api/v1/societies/${society._id}/members/${pendingMembership._id}`,
      {
        method: 'PATCH',
        token: adminToken,
        body: { status: 'active' },
      }
    );
    assert.strictEqual(activateRes.status, 200);
    assert.strictEqual(activateRes.body.data.membership.status, 'active');
    assert.ok(activateRes.body.data.membership.approvedBy);
    assert.ok(activateRes.body.data.membership.activatedAt);

    // Suspended membership cannot be used to activate or attach units
    const suspendedActivate = await api(
      `/api/v1/societies/${society._id}/members/${suspendedMembership._id}`,
      {
        method: 'PATCH',
        token: adminToken,
        body: { status: 'active' },
      }
    );
    assert.strictEqual(suspendedActivate.status, 409);

    const suspendedAttachShop = await api(
      `/api/v1/societies/${society._id}/members/${suspendedMembership._id}`,
      {
        method: 'PATCH',
        token: adminToken,
        body: { shopIds: [String(shop._id)] },
      }
    );
    assert.strictEqual(suspendedAttachShop.status, 409);
  });

  test('preserves assigned committee roles when a society admin updates only a flat', async () => {
    const society = db.seedSociety();
    const flat = db.seedFlat(society._id);
    await db.seedUserAndMembership({
      email: 'role-admin@example.com',
      societyId: society._id,
      role: 'admin',
      status: 'active',
    });
    const { membership } = await db.seedUserAndMembership({
      email: 'assigned-treasurer@example.com',
      societyId: society._id,
      role: 'treasurer',
      status: 'active',
    });
    const adminLogin = await api('/api/v1/auth/login', {
      method: 'POST',
      body: {
        email: 'role-admin@example.com',
        password: 'Password123',
      },
    });

    const response = await api(
      `/api/v1/societies/${society._id}/members/${membership._id}`,
      {
        method: 'PATCH',
        token: adminLogin.body.data.accessToken,
        body: { flatId: String(flat._id) },
      }
    );

    assert.strictEqual(response.status, 200);
    assert.strictEqual(response.body.data.membership.role, 'treasurer');
    assert.deepStrictEqual(response.body.data.membership.roles, [
      'resident',
      'treasurer',
    ]);
  });

  test('prevents a Treasurer from verifying their own offline payment', async () => {
    const society = db.seedSociety();
    const { user } = await db.seedUserAndMembership({
      email: 'self-approving.treasurer@example.com',
      societyId: society._id,
      role: 'treasurer',
      status: 'active',
    });
    const login = await api('/api/v1/auth/login', {
      method: 'POST',
      body: {
        email: 'self-approving.treasurer@example.com',
        password: 'Password123',
      },
    });
    const paymentId = new mongoose.Types.ObjectId();
    const payment = {
      _id: paymentId,
      payer: user._id,
      status: 'pending_verification',
      verification: {},
    };
    mock.method(Payment, 'findOne', () => ({
      session: async () => payment,
    }));
    const response = await api(
      `/api/v1/societies/${society._id}/payments/${paymentId}/verification?role=treasurer`,
      {
        method: 'PATCH',
        token: login.body.data.accessToken,
        body: { decision: 'approve' },
      }
    );

    assert.strictEqual(response.status, 403);
    assert.strictEqual(
      response.body.message,
      'Treasurers cannot verify their own payments'
    );
  });

  test('activates shop-only owner via society code and enforces shop-scoped access', async () => {
    const society = db.seedSociety();
    const shop1 = db.seedShop(society._id, { shopNumber: 'S-01', shopName: 'Alpha Mart' });
    const shop2 = db.seedShop(society._id, { shopNumber: 'S-02', shopName: 'Beta Salon' });
    const foreignShop = db.seedShop(society._id, { shopNumber: 'S-03', shopName: 'Other Store' });
    const profile = db.seedShopProfile({
      societyId: society._id,
      shopIds: [shop1._id, shop2._id],
      username: 'SHOP-S01-ABC',
      ownerName: 'Meera Nair',
    });

    const activation = await api('/api/v1/auth/register', {
      method: 'POST',
      body: {
        username: profile.username,
        activationCode: society.activationCode,
        password: 'StrongPassword1',
        confirmPassword: 'StrongPassword1',
      },
    });
    assert.strictEqual(activation.status, 201);
    assert.strictEqual(activation.body.data.membership.role, 'shop_owner');
    assert.strictEqual(activation.body.data.membership.flatId, null);
    assert.deepStrictEqual(
      activation.body.data.membership.dashboardPermissions,
      ['shop_owner']
    );
    assert.strictEqual(activation.body.data.membership.shopIds.length, 2);
    assert.strictEqual(activation.body.data.membership.shops.length, 2);

    const token = activation.body.data.accessToken;
    const shopsRes = await api(
      `/api/v1/societies/${society._id}/shops?role=shop_owner`,
      { token }
    );
    assert.strictEqual(shopsRes.status, 200);
    assert.deepStrictEqual(
      shopsRes.body.data.shops.map((s) => s.shopNumber),
      ['S-01', 'S-02']
    );

    const forbiddenShop = await api(
      `/api/v1/societies/${society._id}/shops/${foreignShop._id}?role=shop_owner`,
      { token }
    );
    assert.strictEqual(forbiddenShop.status, 404);
  });

  test('dual-unit resident (flat + multiple shops) retains resident dashboard without shop_owner switch and isolates foreign shops', async () => {
    const society = db.seedSociety();
    const flat = db.seedFlat(society._id, { wing: 'A', flatNumber: '101' });
    const shop1 = db.seedShop(society._id, { shopNumber: 'S-11', shopName: 'Chemists' });
    const shop2 = db.seedShop(society._id, { shopNumber: 'S-12', shopName: 'Dairy' });
    const foreignShop = db.seedShop(society._id, { shopNumber: 'S-99', shopName: 'Foreign' });

    await db.seedUserAndMembership({
      email: 'dual.owner@example.com',
      societyId: society._id,
      flatId: flat._id,
      shopIds: [shop1._id, shop2._id],
      role: 'resident',
      roles: ['resident'],
      status: 'active',
    });

    const login = await api('/api/v1/auth/login', {
      method: 'POST',
      body: {
        email: 'dual.owner@example.com',
        password: 'Password123',
      },
    });
    assert.strictEqual(login.status, 200);
    const membership = login.body.data.memberships[0];
    assert.strictEqual(membership.flatId, String(flat._id));
    assert.strictEqual(membership.shopIds.length, 2);
    assert.deepStrictEqual(membership.dashboardPermissions, ['resident']);

    const token = login.body.data.accessToken;
    const ownShops = await api(
      `/api/v1/societies/${society._id}/shops?role=resident`,
      { token }
    );
    assert.strictEqual(ownShops.status, 200);
    assert.deepStrictEqual(
      ownShops.body.data.shops.map((s) => s.shopNumber),
      ['S-11', 'S-12']
    );

    const otherShop = await api(
      `/api/v1/societies/${society._id}/shops/${foreignShop._id}?role=resident`,
      { token }
    );
    assert.strictEqual(otherShop.status, 404);

    const blockedShopRoleDash = await api(
      `/api/v1/societies/${society._id}/dashboard?role=shop_owner`,
      { token }
    );
    assert.strictEqual(blockedShopRoleDash.status, 403);
  });

  test('blocks cross-society shop assignment, invalid role-unit updates, and dual-unit shop_owner switch via HTTP', async () => {
    const societyA = db.seedSociety({ code: 'SOCA' });
    const societyB = db.seedSociety({ code: 'SOCB' });
    const flatA = db.seedFlat(societyA._id, { wing: 'A', flatNumber: '101' });
    const shopA1 = db.seedShop(societyA._id, { shopNumber: 'S-01' });
    const shopA2 = db.seedShop(societyA._id, { shopNumber: 'S-02' });
    const shopB1 = db.seedShop(societyB._id, { shopNumber: 'SB-01' });

    await db.seedUserAndMembership({
      email: 'soc-a-admin@example.com',
      societyId: societyA._id,
      role: 'admin',
      status: 'active',
    });
    const { membership: dualMember } = await db.seedUserAndMembership({
      email: 'soc-a-dual@example.com',
      societyId: societyA._id,
      flatId: flatA._id,
      shopIds: [shopA1._id, shopA2._id],
      role: 'resident',
      roles: ['resident', 'shop_owner'],
      status: 'active',
    });
    const { membership: shopOnlyMember } = await db.seedUserAndMembership({
      email: 'soc-a-shoponly@example.com',
      societyId: societyA._id,
      flatId: null,
      shopIds: [shopA1._id],
      role: 'shop_owner',
      roles: ['shop_owner'],
      status: 'active',
    });

    const loginToken = async (email) => {
      const res = await api('/api/v1/auth/login', {
        method: 'POST',
        body: { email, password: 'Password123' },
      });
      return { token: res.body.data.accessToken, memberships: res.body.data.memberships };
    };

    const { token: adminToken } = await loginToken('soc-a-admin@example.com');
    const { token: dualToken, memberships: dualMemberships } = await loginToken(
      'soc-a-dual@example.com'
    );
    const { token: shopOnlyToken, memberships: shopOnlyMemberships } = await loginToken(
      'soc-a-shoponly@example.com'
    );

    // Dual-unit resident gets only resident permission and cannot switch to shop_owner on any route.
    assert.deepStrictEqual(dualMemberships[0].dashboardPermissions, ['resident']);
    assert.deepStrictEqual(dualMemberships[0].shopIds.length, 2);
    assert.strictEqual(
      (
        await api(`/api/v1/societies/${societyA._id}/dashboard?role=shop_owner`, {
          token: dualToken,
        })
      ).status,
      403
    );
    assert.strictEqual(
      (
        await api(`/api/v1/societies/${societyA._id}/shops?role=shop_owner`, {
          token: dualToken,
        })
      ).status,
      403
    );

    // Shop-only owner receives only shop_owner permissions and cannot read residential flats.
    assert.deepStrictEqual(shopOnlyMemberships[0].dashboardPermissions, ['shop_owner']);
    assert.strictEqual(
      (
        await api(`/api/v1/societies/${societyA._id}/dashboard?role=resident`, {
          token: shopOnlyToken,
        })
      ).status,
      403
    );
    assert.strictEqual(
      (
        await api(`/api/v1/societies/${societyA._id}/flats/${flatA._id}?role=shop_owner`, {
          token: shopOnlyToken,
        })
      ).status,
      404
    );

    // Reject assigning a Shop from Society B to a Society A membership.
    const crossSocietyPatch = await api(
      `/api/v1/societies/${societyA._id}/members/${dualMember._id}`,
      {
        method: 'PATCH',
        token: adminToken,
        body: { shopIds: [String(shopB1._id)] },
      }
    );
    assert.strictEqual(crossSocietyPatch.status, 404);
    assert.deepStrictEqual(
      db.store.memberships.get(String(dualMember._id)).shops.map(String),
      [String(shopA1._id), String(shopA2._id)]
    );

    // Reject converting a resident with a flat into shop_owner without clearing flatId: null.
    const invalidShopOnlyWithFlat = await api(
      `/api/v1/societies/${societyA._id}/members/${dualMember._id}`,
      {
        method: 'PATCH',
        token: adminToken,
        body: { role: 'shop_owner' },
      }
    );
    assert.strictEqual(invalidShopOnlyWithFlat.status, 400);
    assert.strictEqual(
      db.store.memberships.get(String(dualMember._id)).role,
      'resident'
    );

    // Reject removing all shops from a shop-only membership.
    const emptyShopOnlyUpdate = await api(
      `/api/v1/societies/${societyA._id}/members/${shopOnlyMember._id}`,
      {
        method: 'PATCH',
        token: adminToken,
        body: { shopIds: [] },
      }
    );
    assert.strictEqual(emptyShopOnlyUpdate.status, 400);
    assert.strictEqual(
      db.store.memberships.get(String(shopOnlyMember._id)).shops.length,
      1
    );

    // Reject invalid membership role/unit update combinations.
    const residentWithoutFlat = await api(
      `/api/v1/societies/${societyA._id}/members/${dualMember._id}`,
      {
        method: 'PATCH',
        token: adminToken,
        body: { role: 'resident', flatId: null },
      }
    );
    assert.strictEqual(residentWithoutFlat.status, 400);

    const residentWithShopNoFlat = await api(
      `/api/v1/societies/${societyA._id}/members/${dualMember._id}`,
      {
        method: 'PATCH',
        token: adminToken,
        body: {
          role: 'resident',
          flatId: null,
          shopIds: [String(shopA2._id)],
        },
      }
    );
    assert.strictEqual(residentWithShopNoFlat.status, 400);

    // Committee member (treasurer + flat) receives shops without incorrectly becoming shop_owner
    const shopA3 = db.seedShop(societyA._id, {
      shopNumber: 'S-03',
      shopName: 'Committee Shop',
    });
    const { membership: treasurerWithFlat } = await db.seedUserAndMembership({
      email: 'soc-a-treasurer@example.com',
      societyId: societyA._id,
      flatId: flatA._id,
      role: 'treasurer',
      roles: ['resident', 'treasurer'],
      status: 'active',
    });
    const treasurerShopPatch = await api(
      `/api/v1/societies/${societyA._id}/members/${treasurerWithFlat._id}`,
      {
        method: 'PATCH',
        token: adminToken,
        body: { shopIds: [String(shopA3._id)] },
      }
    );
    assert.strictEqual(treasurerShopPatch.status, 200);
    assert.deepStrictEqual(treasurerShopPatch.body.data.membership.roles, [
      'resident',
      'treasurer',
    ]);
    assert.deepStrictEqual(
      treasurerShopPatch.body.data.membership.dashboardPermissions,
      ['resident', 'treasurer']
    );
  });

  test('activation registration is atomic so failed Membership creation never leaves an orphaned User', async () => {
    const society = db.seedSociety({ code: 'ATOM' });
    const flat = db.seedFlat(society._id, { wing: 'A', flatNumber: '404' });
    const { profile } = db.seedResidentProfile({
      societyId: society._id,
      flatId: flat._id,
      username: 'A-404-ATOM',
    });

    const originalSave = Membership.prototype.save;
    let shouldFailSave = true;
    Membership.prototype.save = async function (...args) {
      if (shouldFailSave) {
        throw new Error('Simulated membership persistence failure');
      }
      return originalSave.apply(this, args);
    };

    try {
      const failedReg = await api('/api/v1/auth/register', {
        method: 'POST',
        body: {
          username: profile.username,
          activationCode: society.activationCode,
          password: 'StrongPassword1',
          confirmPassword: 'StrongPassword1',
        },
      });
      assert.strictEqual(failedReg.status, 500);
      assert.strictEqual(
        [...db.store.users.values()].some((u) => u.username === profile.username),
        false
      );
      assert.strictEqual(
        [...db.store.memberships.values()].some(
          (m) => String(m.flat) === String(flat._id)
        ),
        false
      );
      assert.strictEqual(
        db.store.residentProfiles.get(String(profile._id)).status,
        'eligible'
      );

      // Subsequent retry succeeds cleanly because no orphaned User record remained.
      shouldFailSave = false;
      const retryReg = await api('/api/v1/auth/register', {
        method: 'POST',
        body: {
          username: profile.username,
          activationCode: society.activationCode,
          password: 'StrongPassword1',
          confirmPassword: 'StrongPassword1',
        },
      });
      assert.strictEqual(retryReg.status, 201);
      assert.strictEqual(retryReg.body.data.user.username, profile.username);
      assert.strictEqual(retryReg.body.data.membership.flatId, String(flat._id));
      assert.strictEqual(
        [...db.store.users.values()].filter((u) => u.username === profile.username).length,
        1
      );
    } finally {
      Membership.prototype.save = originalSave;
    }
  });

  test('authorized operator can configure, rotate, disable, and re-enable society activation code via HTTP without leaking secrets', async () => {
    const society = db.seedSociety({
      activationCode: null,
      activationCodeEnabled: false,
    });
    const flat1 = db.seedFlat(society._id, { wing: 'A', flatNumber: '101' });
    const flat2 = db.seedFlat(society._id, { wing: 'A', flatNumber: '102' });
    const { profile: profile1 } = db.seedResidentProfile({
      societyId: society._id,
      flatId: flat1._id,
      username: 'A-101-ABC',
    });
    const { profile: profile2 } = db.seedResidentProfile({
      societyId: society._id,
      flatId: flat2._id,
      username: 'A-102-ABC',
    });

    const { user: operator } = await db.seedUserAndMembership({
      email: 'platform.op@example.com',
      societyId: null,
      password: 'Password123',
    });
    const { user: societyAdmin } = await db.seedUserAndMembership({
      email: 'society.admin@example.com',
      societyId: society._id,
      role: 'admin',
      status: 'active',
      password: 'Password123',
    });

    const loginOp = await api('/api/v1/auth/login', {
      method: 'POST',
      body: { email: 'platform.op@example.com', password: 'Password123' },
    });
    const opToken = loginOp.body.data.accessToken;

    const loginSocietyAdmin = await api('/api/v1/auth/login', {
      method: 'POST',
      body: { email: 'society.admin@example.com', password: 'Password123' },
    });
    const societyAdminToken = loginSocietyAdmin.body.data.accessToken;

    // Removed flat override route returns 404 even for active society admins
    const removedOverrideRoute = await api(
      `/api/v1/societies/${society._id}/flats/${flat1._id}/charges?role=admin`,
      {
        method: 'PATCH',
        token: societyAdminToken,
        body: { maintenanceRateOverride: 3.5 },
      }
    );
    assert.strictEqual(removedOverrideRoute.status, 404);

    // Membership responses omit removed invitedBy field
    const meRes = await api('/api/v1/auth/me', { token: societyAdminToken });
    assert.strictEqual(meRes.status, 200);
    assert.strictEqual(
      Object.hasOwn(meRes.body.data.memberships[0], 'invitedBy'),
      false
    );

    const prevPlatformAdmins = process.env.PLATFORM_ADMIN_USER_IDS;
    process.env.PLATFORM_ADMIN_USER_IDS = String(operator._id);
    try {
      // Non-platform admin (even society admin) is blocked from activation-code admin endpoint
      const forbiddenRes = await api(
        `/api/v1/admin/societies/${society._id}/activation-code`,
        {
          method: 'PATCH',
          token: societyAdminToken,
          body: { activationCode: generateActivationCode() },
        }
      );
      assert.strictEqual(forbiddenRes.status, 403);

      // 1. Configure initial society activation code
      const code1 = generateActivationCode();
      const configureRes = await api(
        `/api/v1/admin/societies/${society._id}/activation-code`,
        {
          method: 'PATCH',
          token: opToken,
          body: { activationCode: code1 },
        }
      );
      assert.strictEqual(configureRes.status, 200);
      assert.deepStrictEqual(configureRes.body.data.activation, {
        societyId: String(society._id),
        code: society.code,
        activationCodeConfigured: true,
        activationCodeEnabled: true,
      });
      assert.strictEqual(JSON.stringify(configureRes.body).includes(code1), false);
      assert.strictEqual(
        JSON.stringify(configureRes.body).includes(hashActivationCode(code1)),
        false
      );

      // Resident can activate with configured code
      const reg1 = await api('/api/v1/auth/register', {
        method: 'POST',
        body: {
          username: profile1.username,
          activationCode: code1,
          password: 'Password123',
          confirmPassword: 'Password123',
        },
      });
      assert.strictEqual(reg1.status, 201);

      // 2. Rotate activation code -> old code stops working, new code works
      const code2 = generateActivationCode();
      const rotateRes = await api(
        `/api/v1/admin/societies/${society._id}/activation-code`,
        {
          method: 'PATCH',
          token: opToken,
          body: { activationCode: code2 },
        }
      );
      assert.strictEqual(rotateRes.status, 200);
      assert.strictEqual(
        rotateRes.body.data.activation.activationCodeConfigured,
        true
      );
      assert.strictEqual(
        rotateRes.body.data.activation.activationCodeEnabled,
        true
      );
      assert.strictEqual(JSON.stringify(rotateRes.body).includes(code2), false);

      const staleCodeAttempt = await api('/api/v1/auth/register', {
        method: 'POST',
        body: {
          username: profile2.username,
          activationCode: code1,
          password: 'Password123',
          confirmPassword: 'Password123',
        },
      });
      assert.strictEqual(staleCodeAttempt.status, 401);

      // 3. Disable activation code -> valid rotated code is rejected
      const disableRes = await api(
        `/api/v1/admin/societies/${society._id}/activation-code`,
        {
          method: 'PATCH',
          token: opToken,
          body: { activationCodeEnabled: false },
        }
      );
      assert.strictEqual(disableRes.status, 200);
      assert.strictEqual(
        disableRes.body.data.activation.activationCodeEnabled,
        false
      );

      const disabledAttempt = await api('/api/v1/auth/register', {
        method: 'POST',
        body: {
          username: profile2.username,
          activationCode: code2,
          password: 'Password123',
          confirmPassword: 'Password123',
        },
      });
      assert.strictEqual(disabledAttempt.status, 401);

      // 4. Re-enable without changing code -> rotated code works again
      const enableRes = await api(
        `/api/v1/admin/societies/${society._id}/activation-code`,
        {
          method: 'PATCH',
          token: opToken,
          body: { activationCodeEnabled: true },
        }
      );
      assert.strictEqual(enableRes.status, 200);
      assert.strictEqual(
        enableRes.body.data.activation.activationCodeEnabled,
        true
      );

      const reg2 = await api('/api/v1/auth/register', {
        method: 'POST',
        body: {
          username: profile2.username,
          activationCode: code2,
          password: 'Password123',
          confirmPassword: 'Password123',
        },
      });
      assert.strictEqual(reg2.status, 201);

      const logsText = JSON.stringify(db.store.auditLogs);
      assert.strictEqual(logsText.includes(code1), false);
      assert.strictEqual(logsText.includes(code2), false);
      assert.strictEqual(logsText.includes(hashActivationCode(code1)), false);
      assert.strictEqual(logsText.includes(hashActivationCode(code2)), false);
      assert.ok(societyAdmin);
    } finally {
      if (prevPlatformAdmins === undefined) {
        delete process.env.PLATFORM_ADMIN_USER_IDS;
      } else {
        process.env.PLATFORM_ADMIN_USER_IDS = prevPlatformAdmins;
      }
    }
  });

  test('enforces rate limiting on auth endpoints returning HTTP 429', async () => {
    const miniApp = express();
    miniApp.use(express.json());
    const strictLimiter = createAuthRateLimiter({
      windowMs: 60 * 1000,
      limit: 2,
      message: 'Rate limit exceeded',
    });
    miniApp.post('/login', strictLimiter, (req, res) => {
      res.status(200).json({ success: true });
    });

    const miniServer = await new Promise((resolve) => {
      const s = miniApp.listen(0, () => resolve(s));
    });

    try {
      const url = `http://127.0.0.1:${miniServer.address().port}/login`;
      const r1 = await fetch(url, { method: 'POST' });
      const r2 = await fetch(url, { method: 'POST' });
      const r3 = await fetch(url, { method: 'POST' });

      assert.strictEqual(r1.status, 200);
      assert.strictEqual(r2.status, 200);
      assert.strictEqual(r3.status, 429);
      const body3 = await r3.json();
      assert.strictEqual(body3.success, false);
      assert.strictEqual(body3.message, 'Rate limit exceeded');
    } finally {
      await new Promise((resolve) => miniServer.close(resolve));
    }
  });
});
