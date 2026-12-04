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
const AuditLog = require('../src/modules/audit/auditLog.model');
const {
  clearRevokedTokens,
} = require('../src/modules/auth/tokenBlacklist.service');
const { createAuthRateLimiter } = require('../src/middleware/rateLimit.middleware');
const { JWT_ALGORITHM, JWT_ISSUER } = require('../src/utils/jwt');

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
    memberships: new Map(),
    auditLogs: [],
  };

  const makeChain = (resolver) => ({
    _select: null,
    _populates: [],
    select(fields) {
      this._select = fields;
      return this;
    },
    populate(field) {
      this._populates.push(field);
      return this;
    },
    sort() {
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
      if (String(raw[k]) !== String(v)) {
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

      mock.method(User, 'create', async (data) => {
        const doc = new User(data);
        await doc.validate();
        for (const existing of store.users.values()) {
          if (existing.email === doc.email) {
            const dup = new Error('Duplicate email');
            dup.code = 11000;
            throw dup;
          }
        }
        const raw = doc.toObject({ transform: false });
        raw.createdAt = raw.createdAt || new Date();
        store.users.set(String(raw._id), raw);
        return hydrateUser(raw, false);
      });

      mock.method(Society, 'findById', (id) =>
        makeChain(() => {
          const raw = store.societies.get(String(id));
          return raw ? Society.hydrate({ ...raw }) : null;
        })
      );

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
        const doc = new AuditLog(data);
        await doc.validate();
        const raw = doc.toObject({ transform: false });
        raw.createdAt = new Date();
        store.auditLogs.push(raw);
        return doc;
      });
    },
    seedSociety(overrides = {}) {
      const id = new mongoose.Types.ObjectId();
      const raw = {
        _id: id,
        name: overrides.name || 'Greenfield Heights CHS',
        registrationNumber: overrides.registrationNumber || 'REG-001',
        address: 'Plot 12, Sector 19',
        city: 'Navi Mumbai',
        state: 'Maharashtra',
        pincode: '400705',
        totalWings: 2,
        isActive: overrides.isActive ?? true,
      };
      store.societies.set(String(id), raw);
      return raw;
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
        isOccupied: true,
      };
      store.flats.set(String(id), raw);
      return raw;
    },
    async seedUserAndMembership({
      email,
      fullName = 'Seeded User',
      role = 'resident',
      status = 'active',
      societyId,
      flatId = null,
      isActive = true,
      password = 'Password123',
    }) {
      const { hashPassword } = require('../src/utils/password');
      const passwordHash = await hashPassword(password);
      const userId = new mongoose.Types.ObjectId();
      const userRaw = {
        _id: userId,
        fullName,
        email: email.toLowerCase(),
        phone: '+91 98200 00001',
        passwordHash,
        isActive,
        createdAt: new Date(),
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
          role,
          status,
          invitedBy: null,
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
    db.store.users.clear();
    db.store.societies.clear();
    db.store.flats.clear();
    db.store.memberships.clear();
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

  test('registers a new user, hashes password, returns safe DTO, and blocks duplicate email', async () => {
    const society = db.seedSociety();
    const flat = db.seedFlat(society._id);

    const res = await api('/api/v1/auth/register', {
      method: 'POST',
      body: {
        fullName: 'Aarav Patel',
        email: 'Aarav.Patel@Example.COM',
        phone: '+91 98201 11223',
        password: 'StrongPassword1',
        societyId: String(society._id),
        flatId: String(flat._id),
      },
    });

    assert.strictEqual(res.status, 201);
    assert.strictEqual(res.body.success, true);
    assert.ok(res.body.data.accessToken);
    assert.strictEqual(res.body.data.user.email, 'aarav.patel@example.com');
    assert.strictEqual(res.body.data.user.passwordHash, undefined);
    // Self-signup membership MUST start as resident + invited
    assert.strictEqual(res.body.data.membership.role, 'resident');
    assert.strictEqual(res.body.data.membership.status, 'invited');

    // Stored hash must not equal plain text
    const storedUser = db.store.users.get(res.body.data.user.id);
    assert.ok(storedUser.passwordHash.startsWith('$2'));
    assert.notStrictEqual(storedUser.passwordHash, 'StrongPassword1');

    // Duplicate email rejected with 409
    const dupRes = await api('/api/v1/auth/register', {
      method: 'POST',
      body: {
        fullName: 'Duplicate User',
        email: 'aarav.patel@example.com',
        phone: '+91 98201 11223',
        password: 'StrongPassword1',
      },
    });
    assert.strictEqual(dupRes.status, 409);
  });

  test('prevents residents from assigning themselves Treasurer, Secretary, Admin, or active status on registration', async () => {
    const society = db.seedSociety();

    for (const forbiddenPayload of [
      { role: 'treasurer' },
      { role: 'secretary' },
      { role: 'admin' },
      { status: 'active' },
    ]) {
      const res = await api('/api/v1/auth/register', {
        method: 'POST',
        body: {
          fullName: 'Escalation Attempt',
          email: `attacker_${Object.keys(forbiddenPayload)[0]}@example.com`,
          phone: '+91 98201 99999',
          password: 'Password123',
          societyId: String(society._id),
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

    // Society A admin CANNOT access Society B membership, members, or invite endpoints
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

    const crossInvite = await api(
      `/api/v1/societies/${societyB._id}/members/invitations`,
      {
        method: 'POST',
        token: tokenA,
        body: { email: 'someone@example.com', role: 'resident' },
      }
    );
    assert.strictEqual(crossInvite.status, 403);

    // Mismatched societyId in body/query for own society route is rejected as scope violation
    const scopeMismatch = await api(
      `/api/v1/societies/${societyA._id}/members/invitations`,
      {
        method: 'POST',
        token: tokenA,
        body: {
          email: 'someone@example.com',
          role: 'resident',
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
    await db.seedUserAndMembership({
      email: 'registered.no.society@example.com',
      societyId: null,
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

    // Resident can read own membership, cannot list members or invite or update roles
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
        await api(`/api/v1/societies/${society._id}/members/invitations`, {
          method: 'POST',
          token: residentToken,
          body: { email: 'registered.no.society@example.com', role: 'treasurer' },
        })
      ).status,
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

    // Treasurer and Secretary can view members, cannot invite or mutate roles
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
        await api(`/api/v1/societies/${society._id}/members/invitations`, {
          method: 'POST',
          token: secretaryToken,
          body: { email: 'registered.no.society@example.com', role: 'resident' },
        })
      ).status,
      403
    );

    // Admin invites existing registered user -> creates 'invited' membership
    const inviteExisting = await api(
      `/api/v1/societies/${society._id}/members/invitations`,
      {
        method: 'POST',
        token: adminToken,
        body: {
          email: 'registered.no.society@example.com',
          role: 'treasurer',
          flatId: String(flat._id),
        },
      }
    );
    assert.strictEqual(inviteExisting.status, 201);
    assert.strictEqual(inviteExisting.body.data.invitationType, 'membership_created');
    assert.strictEqual(inviteExisting.body.data.membership.status, 'invited');
    assert.strictEqual(inviteExisting.body.data.membership.role, 'treasurer');

    const invitedMembershipId = inviteExisting.body.data.membership.id;

    // Admin activates membership -> becomes active with approvedBy & activatedAt
    const activateRes = await api(
      `/api/v1/societies/${society._id}/members/${invitedMembershipId}`,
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

    // Admin invites unregistered user -> returns invitationToken, user registers via token
    const inviteNew = await api(
      `/api/v1/societies/${society._id}/members/invitations`,
      {
        method: 'POST',
        token: adminToken,
        body: {
          email: 'brand.new@example.com',
          role: 'secretary',
        },
      }
    );
    assert.strictEqual(inviteNew.status, 201);
    assert.strictEqual(
      inviteNew.body.data.invitationType,
      'registration_required'
    );
    const invitationToken = inviteNew.body.data.invitationToken;
    assert.ok(invitationToken);

    const registerWithInvite = await api('/api/v1/auth/register', {
      method: 'POST',
      body: {
        fullName: 'New Secretary',
        email: 'brand.new@example.com',
        phone: '+91 98201 55555',
        password: 'Password123',
        invitationToken,
      },
    });
    assert.strictEqual(registerWithInvite.status, 201);
    assert.strictEqual(registerWithInvite.body.data.membership.role, 'secretary');
    assert.strictEqual(registerWithInvite.body.data.membership.status, 'invited');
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
