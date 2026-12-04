const { test, describe } = require('node:test');
const assert = require('node:assert');
const mongoose = require('mongoose');

const Society = require('../src/modules/societies/society.model');
const User = require('../src/modules/users/user.model');
const Flat = require('../src/modules/flats/flat.model');
const Membership = require('../src/modules/memberships/membership.model');

// Helper to run doc.validate() without deprecated validateSync()
const validateDoc = async (doc) => {
  try {
    await doc.validate();
    return null;
  } catch (err) {
    return err;
  }
};

describe('[Unit] Society Model Tests', () => {
  test('validates successfully with all required fields', async () => {
    const society = new Society({
      name: 'Greenfield Heights CHS',
      address: 'Plot 12, Sector 19',
      city: 'Navi Mumbai',
      state: 'Maharashtra',
      pincode: '400705',
    });

    const error = await validateDoc(society);
    assert.strictEqual(error, null);
    assert.strictEqual(society.totalWings, 0);
    assert.strictEqual(society.isActive, true);
    assert.strictEqual(society.registrationNumber, null);
  });

  test('fails validation when required fields are missing', async () => {
    const society = new Society({});
    const error = await validateDoc(society);

    assert.ok(error);
    assert.ok(error.errors.name);
    assert.ok(error.errors.address);
    assert.ok(error.errors.city);
    assert.ok(error.errors.state);
    assert.ok(error.errors.pincode);
  });

  test('trims string fields and rejects negative totalWings', async () => {
    const society = new Society({
      name: '  Greenfield Heights  ',
      registrationNumber: '  MAH/123/2020  ',
      address: '  Plot 12  ',
      city: '  Mumbai  ',
      state: '  Maharashtra  ',
      pincode: '  400001  ',
      totalWings: -1,
    });

    assert.strictEqual(society.name, 'Greenfield Heights');
    assert.strictEqual(society.registrationNumber, 'MAH/123/2020');
    assert.strictEqual(society.address, 'Plot 12');
    assert.strictEqual(society.city, 'Mumbai');
    assert.strictEqual(society.state, 'Maharashtra');
    assert.strictEqual(society.pincode, '400001');

    const error = await validateDoc(society);
    assert.ok(error);
    assert.ok(error.errors.totalWings);
  });
});

describe('[Unit] User Model Tests', () => {
  test('validates successfully with required fields', async () => {
    const user = new User({
      fullName: 'Rahul Sharma',
      email: 'rahul.sharma@example.com',
      phone: '+91 98201 44521',
      passwordHash: '$2b$10$abcdefghijklmnopqrstuvwxyz123456',
    });

    const error = await validateDoc(user);
    assert.strictEqual(error, null);
    assert.strictEqual(user.isActive, true);
  });

  test('fails validation when required fields are missing', async () => {
    const user = new User({});
    const error = await validateDoc(user);

    assert.ok(error);
    assert.ok(error.errors.fullName);
    assert.ok(error.errors.email);
    assert.ok(error.errors.phone);
    assert.ok(error.errors.passwordHash);
  });

  test('normalizes email to lowercase and trims whitespace', () => {
    const user = new User({
      fullName: '  Rahul Sharma  ',
      email: '  Rahul.SHARMA@Example.COM  ',
      phone: '  +91 98201 44521  ',
      passwordHash: 'hashed_password_val',
    });

    assert.strictEqual(user.fullName, 'Rahul Sharma');
    assert.strictEqual(user.email, 'rahul.sharma@example.com');
    assert.strictEqual(user.phone, '+91 98201 44521');
  });

  test('defines unique index on email and does not store role directly', () => {
    const emailIndexes = User.schema
      .indexes()
      .filter(([fields]) => fields.email !== undefined);

    assert.strictEqual(emailIndexes.length, 1);
    assert.strictEqual(emailIndexes[0][0].email, 1);
    assert.strictEqual(emailIndexes[0][1].unique, true);

    assert.strictEqual(User.schema.paths.role, undefined);
  });

  test('protects passwordHash from normal JSON serialization', () => {
    const rawHash = '$2b$10$SuperSecretHashedPassword123';
    const user = new User({
      fullName: 'Vikram Mehta',
      email: 'vikram.mehta@example.com',
      phone: '+91 98202 88192',
      passwordHash: rawHash,
    });

    assert.strictEqual(User.schema.path('passwordHash').options.select, false);

    const json = user.toJSON();
    assert.strictEqual(json.passwordHash, undefined);
    assert.strictEqual(json.fullName, 'Vikram Mehta');
    assert.strictEqual(json.email, 'vikram.mehta@example.com');

    const stringified = JSON.stringify(user);
    const parsed = JSON.parse(stringified);
    assert.strictEqual(parsed.passwordHash, undefined);
    assert.strictEqual(stringified.includes(rawHash), false);
  });
});

describe('[Unit] Flat Model Tests', () => {
  test('validates successfully with valid references and fields', async () => {
    const societyId = new mongoose.Types.ObjectId();
    const flat = new Flat({
      society: societyId,
      wing: 'A',
      flatNumber: '402',
      floor: 4,
      areaSqFt: 1150,
      flatType: '3BHK',
      parkingNumber: 'P-A42',
    });

    const error = await validateDoc(flat);
    assert.strictEqual(error, null);
    assert.strictEqual(flat.isOccupied, true);
    assert.strictEqual(flat.society.toString(), societyId.toString());
  });

  test('fails validation when required fields are missing or invalid ObjectId', async () => {
    const flat = new Flat({
      society: 'invalid-object-id',
    });
    const error = await validateDoc(flat);

    assert.ok(error);
    assert.ok(error.errors.society);
    assert.ok(error.errors.wing);
    assert.ok(error.errors.flatNumber);
  });

  test('verifies society reference and compound unique index on society + wing + flatNumber', () => {
    const societyPath = Flat.schema.path('society');
    assert.strictEqual(societyPath.instance, 'ObjectId');
    assert.strictEqual(societyPath.options.ref, 'Society');

    const compoundIndexes = Flat.schema.indexes().filter(([fields]) => {
      return (
        fields.society !== undefined &&
        fields.wing !== undefined &&
        fields.flatNumber !== undefined
      );
    });

    assert.strictEqual(compoundIndexes.length, 1);
    assert.deepStrictEqual(compoundIndexes[0][0], {
      society: 1,
      wing: 1,
      flatNumber: 1,
    });
    assert.strictEqual(compoundIndexes[0][1].unique, true);
  });
});

describe('[Unit] Membership Model Tests', () => {
  test('validates successfully with valid references, roles, and provenance fields', async () => {
    const userId = new mongoose.Types.ObjectId();
    const societyId = new mongoose.Types.ObjectId();
    const flatId = new mongoose.Types.ObjectId();
    const adminId = new mongoose.Types.ObjectId();

    const membership = new Membership({
      user: userId,
      society: societyId,
      flat: flatId,
      role: 'resident',
      status: 'active',
      invitedBy: adminId,
      approvedBy: adminId,
      activatedAt: new Date(),
    });

    const error = await validateDoc(membership);
    assert.strictEqual(error, null);
    assert.strictEqual(membership.role, 'resident');
    assert.strictEqual(membership.status, 'active');
    assert.strictEqual(membership.flat.toString(), flatId.toString());
    assert.strictEqual(membership.invitedBy.toString(), adminId.toString());
    assert.strictEqual(membership.approvedBy.toString(), adminId.toString());
    assert.ok(membership.activatedAt instanceof Date);
  });

  test('defaults status to "invited" and supports non-resident memberships without an associated flat', async () => {
    const userId = new mongoose.Types.ObjectId();
    const societyId = new mongoose.Types.ObjectId();

    const membership = new Membership({
      user: userId,
      society: societyId,
      role: 'treasurer',
    });

    const error = await validateDoc(membership);
    assert.strictEqual(error, null);
    assert.strictEqual(membership.flat, null);
    assert.strictEqual(membership.status, 'invited');
    assert.strictEqual(membership.invitedBy, null);
    assert.strictEqual(membership.approvedBy, null);
    assert.strictEqual(membership.activatedAt, null);
  });

  test('rejects null or empty status and fails when user or society is missing', async () => {
    const missingRefs = new Membership({});
    const refError = await validateDoc(missingRefs);
    assert.ok(refError);
    assert.ok(refError.errors.user);
    assert.ok(refError.errors.society);
    // status defaults to 'invited' when omitted
    assert.strictEqual(missingRefs.status, 'invited');

    // Explicit null status must fail required validation
    const nullStatus = new Membership({
      user: new mongoose.Types.ObjectId(),
      society: new mongoose.Types.ObjectId(),
      status: null,
    });
    const nullErr = await validateDoc(nullStatus);
    assert.ok(nullErr);
    assert.ok(nullErr.errors.status);

    // Explicit undefined overwritten after construction must fail required validation
    const clearedStatus = new Membership({
      user: new mongoose.Types.ObjectId(),
      society: new mongoose.Types.ObjectId(),
    });
    clearedStatus.status = undefined;
    const clearedErr = await validateDoc(clearedStatus);
    assert.ok(clearedErr);
    assert.ok(clearedErr.errors.status);
  });

  test('validates all allowed roles and rejects invalid roles', async () => {
    const userId = new mongoose.Types.ObjectId();
    const societyId = new mongoose.Types.ObjectId();

    const allowedRoles = ['resident', 'treasurer', 'secretary', 'admin'];
    for (const role of allowedRoles) {
      const membership = new Membership({
        user: userId,
        society: societyId,
        role,
      });
      const error = await validateDoc(membership);
      assert.strictEqual(
        error,
        null,
        `Expected role "${role}" to be valid`
      );
    }

    const invalidMembership = new Membership({
      user: userId,
      society: societyId,
      role: 'superadmin',
    });
    const error = await validateDoc(invalidMembership);
    assert.ok(error);
    assert.ok(error.errors.role);
  });

  test('validates all allowed statuses and rejects invalid statuses', async () => {
    const userId = new mongoose.Types.ObjectId();
    const societyId = new mongoose.Types.ObjectId();

    const allowedStatuses = ['invited', 'active', 'suspended'];
    for (const status of allowedStatuses) {
      const membership = new Membership({
        user: userId,
        society: societyId,
        role: 'resident',
        status,
      });
      const error = await validateDoc(membership);
      assert.strictEqual(
        error,
        null,
        `Expected status "${status}" to be valid`
      );
    }

    const invalidMembership = new Membership({
      user: userId,
      society: societyId,
      status: 'pending_approval',
    });
    const error = await validateDoc(invalidMembership);
    assert.ok(error);
    assert.ok(error.errors.status);
  });

  test('prevents self-approval, self-invitation, and self-service privilege escalation', async () => {
    const userId = new mongoose.Types.ObjectId();
    const societyId = new mongoose.Types.ObjectId();

    // 1. Self-approval blocked
    const selfApproved = new Membership({
      user: userId,
      society: societyId,
      status: 'active',
      approvedBy: userId,
    });
    const approveErr = await validateDoc(selfApproved);
    assert.ok(approveErr);
    assert.ok(approveErr.errors.approvedBy);

    // 2. Self-invitation blocked
    const selfInvited = new Membership({
      user: userId,
      society: societyId,
      invitedBy: userId,
    });
    const inviteErr = await validateDoc(selfInvited);
    assert.ok(inviteErr);
    assert.ok(inviteErr.errors.invitedBy);

    // 3. Safe self-signup builder strips privileged inputs and marks selfService
    const selfSignup = Membership.createSelfSignup({
      user: userId,
      society: societyId,
      role: 'admin',
      status: 'active',
    });
    assert.strictEqual(selfSignup.role, 'resident');
    assert.strictEqual(selfSignup.status, 'invited');
    assert.strictEqual(await validateDoc(selfSignup), null);

    // Mutating selfService instance to privileged role/active status fails validation
    selfSignup.role = 'treasurer';
    selfSignup.status = 'active';
    const selfEscalateErr = await validateDoc(selfSignup);
    assert.ok(selfEscalateErr);
    assert.ok(selfEscalateErr.errors.role);
    assert.ok(selfEscalateErr.errors.status);
  });

  test('blocks unauthorized query updates for role escalation or activation', async () => {
    const userId = new mongoose.Types.ObjectId();
    const adminId = new mongoose.Types.ObjectId();

    // Unapproved status activation via findOneAndUpdate is blocked
    await assert.rejects(
      () =>
        Membership.findOneAndUpdate(
          { user: userId },
          { $set: { status: 'active' } }
        ),
      /require an authorized backend operation/
    );

    // Unapproved role escalation via updateOne is blocked
    await assert.rejects(
      () =>
        Membership.updateOne(
          { user: userId },
          { $set: { role: 'treasurer' } }
        ),
      /require an authorized backend operation/
    );

    // Self-approval via query update is blocked
    await assert.rejects(
      () =>
        Membership.findOneAndUpdate(
          { user: userId },
          { $set: { status: 'active', approvedBy: userId } }
        ),
      /cannot approve their own membership/
    );

    // Bulk role/status update via updateMany is blocked
    await assert.rejects(
      () =>
        Membership.updateMany(
          {},
          { $set: { status: 'active', approvedBy: adminId } }
        ),
      /updateMany are not permitted/
    );

    // Altering immutable tenant/user binding is blocked
    await assert.rejects(
      () =>
        Membership.updateOne(
          { user: userId },
          { $set: { society: new mongoose.Types.ObjectId() } }
        ),
      /immutable/
    );
  });

  test('verifies ObjectId references and all Membership indexes', () => {
    assert.strictEqual(Membership.schema.path('user').options.ref, 'User');
    assert.strictEqual(
      Membership.schema.path('society').options.ref,
      'Society'
    );
    assert.strictEqual(Membership.schema.path('flat').options.ref, 'Flat');
    assert.strictEqual(
      Membership.schema.path('invitedBy').options.ref,
      'User'
    );
    assert.strictEqual(
      Membership.schema.path('approvedBy').options.ref,
      'User'
    );

    const indexes = Membership.schema.indexes();

    const userSocietyIdx = indexes.find(
      ([fields]) => fields.user === 1 && fields.society === 1
    );
    assert.ok(userSocietyIdx);
    assert.strictEqual(userSocietyIdx[1].unique, true);

    const societyRosterIdx = indexes.find(
      ([fields]) =>
        fields.society === 1 && fields.status === 1 && fields.role === 1
    );
    assert.ok(societyRosterIdx);

    const flatStatusIdx = indexes.find(
      ([fields]) => fields.flat === 1 && fields.status === 1
    );
    assert.ok(flatStatusIdx);
  });
});
