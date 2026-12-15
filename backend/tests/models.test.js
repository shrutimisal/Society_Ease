const { test, describe } = require('node:test');
const assert = require('node:assert');
const mongoose = require('mongoose');

const Society = require('../src/modules/societies/society.model');
const User = require('../src/modules/users/user.model');
const Flat = require('../src/modules/flats/flat.model');
const Membership = require('../src/modules/memberships/membership.model');
const { toSocietyDTO } = require('../src/modules/societies/society.dto');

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
      code: 'GHCHS',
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

    // Explicitly verify registrationNumber remains optional whether omitted or supplied
    const societyWithReg = new Society({
      name: 'Greenfield Two CHS',
      code: 'GHCHS2',
      registrationNumber: 'MH-THN-12345',
      address: 'Plot 14, Sector 19',
      city: 'Navi Mumbai',
      state: 'Maharashtra',
      pincode: '400705',
    });
    assert.strictEqual(await validateDoc(societyWithReg), null);
    assert.strictEqual(societyWithReg.registrationNumber, 'MH-THN-12345');
  });

  test('fails validation when required fields are missing', async () => {
    const society = new Society({});
    const error = await validateDoc(society);

    assert.ok(error);
    assert.ok(error.errors.name);
    assert.ok(error.errors.code);
    assert.ok(error.errors.address);
    assert.ok(error.errors.city);
    assert.ok(error.errors.state);
    assert.ok(error.errors.pincode);
  });

  test('trims string fields and rejects negative totalWings', async () => {
    const society = new Society({
      name: '  Greenfield Heights  ',
      code: '  ghchs  ',
      registrationNumber: '  MAH/123/2020  ',
      address: '  Plot 12  ',
      city: '  Mumbai  ',
      state: '  Maharashtra  ',
      pincode: '  400001  ',
      totalWings: -1,
    });

    assert.strictEqual(society.name, 'Greenfield Heights');
    assert.strictEqual(society.code, 'GHCHS');
    assert.strictEqual(society.registrationNumber, 'MAH/123/2020');
    assert.strictEqual(society.address, 'Plot 12');
    assert.strictEqual(society.city, 'Mumbai');
    assert.strictEqual(society.state, 'Maharashtra');
    assert.strictEqual(society.pincode, '400001');

    const error = await validateDoc(society);
    assert.ok(error);
    assert.ok(error.errors.totalWings);
  });

  test('stores declared flat count and validates maintenance configuration while preserving legacy records', async () => {
    const oldSociety = new Society({ name: 'Old', code: 'OLD1', address: 'A', city: 'B', state: 'C', pincode: '1' });
    assert.strictEqual(await validateDoc(oldSociety), null);
    assert.strictEqual(oldSociety.maintenanceConfig.maintenanceMethod, undefined);
    assert.strictEqual(oldSociety.totalFlats, 0);

    const fixed = new Society({ name: 'Fixed', code: 'FIX1', address: 'A', city: 'B', state: 'C', pincode: '1', totalFlats: 40,
      maintenanceConfig: { maintenanceMethod: 'fixed_per_flat', fixedMonthlyAmount: 3000, parkingPerSlot: 400, paymentCycle: 'monthly', dueDay: 10, interestRate: 1.5, gracePeriodDays: 7 } });
    assert.strictEqual(await validateDoc(fixed), null);
    assert.strictEqual(fixed.totalFlats, 40);
    assert.strictEqual(fixed.maintenanceConfig.fixedMonthlyAmount, 3000);

    const byBhk = new Society({ name: 'BHK', code: 'BHK1', address: 'A', city: 'B', state: 'C', pincode: '1',
      maintenanceConfig: { maintenanceMethod: 'by_bhk', bhkRates: [{ bhkType: '1BHK', amount: 2000 }, { bhkType: '2BHK', amount: 3000 }, { bhkType: '3BHK', amount: 4000 }] } });
    assert.strictEqual(await validateDoc(byBhk), null);
    byBhk.maintenanceConfig.bhkRates[0].amount = 0;
    assert.ok((await validateDoc(byBhk)).errors['maintenanceConfig.bhkRates.0.amount']);
  });

  test('rejects unsupported methods, invalid due day, negative rates, and fractional grace periods', async () => {
    const society = new Society({ name: 'Invalid', code: 'INV1', address: 'A', city: 'B', state: 'C', pincode: '1', totalFlats: -1,
      maintenanceConfig: { maintenanceMethod: 'per_sq_ft', fixedMonthlyAmount: -1, parkingPerSlot: -1, paymentCycle: 'quarterly', dueDay: 31, interestRate: -1, gracePeriodDays: 1.5 } });
    const error = await validateDoc(society);
    assert.ok(error.errors.totalFlats);
    assert.ok(error.errors['maintenanceConfig.maintenanceMethod']);
    assert.ok(error.errors['maintenanceConfig.fixedMonthlyAmount']);
    assert.ok(error.errors['maintenanceConfig.parkingPerSlot']);
    assert.ok(error.errors['maintenanceConfig.paymentCycle']);
    assert.ok(error.errors['maintenanceConfig.dueDay']);
    assert.ok(error.errors['maintenanceConfig.interestRate']);
    assert.ok(error.errors['maintenanceConfig.gracePeriodDays']);
  });

  test('society DTO exposes configuration basics without internal activation fields', () => {
    const dto = toSocietyDTO({ _id: new mongoose.Types.ObjectId(), name: 'Public', code: 'PUB1', address: 'A', city: 'B', state: 'C', pincode: '1', totalFlats: 12, activationCodeHash: 'secret', activationCodeEnabled: true });
    assert.strictEqual(dto.totalFlats, 12);
    assert.strictEqual(dto.activationCodeHash, undefined);
    assert.strictEqual(dto.activationCodeEnabled, undefined);
    for (const removedPath of [
      'maintenanceConfig.maintenancePerSqFt',
      'maintenanceConfig.waterPerSqFt',
      'maintenanceConfig.sinkingFundPerSqFt',
      'maintenanceConfig.repairFundPerSqFt',
      'maintenanceConfig.otherPerFlat',
    ]) {
      assert.strictEqual(Society.schema.path(removedPath), undefined);
    }
    assert.strictEqual(
      mongoose.model('Flat').schema.path('maintenanceRateOverride'),
      undefined
    );
    assert.strictEqual(
      mongoose.model('Flat').schema.path('parkingChargeOverride'),
      undefined
    );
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

  test('requires account identity and password while allowing missing contact details', async () => {
    const user = new User({});
    const error = await validateDoc(user);

    assert.ok(error);
    assert.ok(error.errors.fullName);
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
    assert.strictEqual(emailIndexes[0][1].sparse, true);

    const usernameIndexes = User.schema
      .indexes()
      .filter(([fields]) => fields.username !== undefined);
    assert.strictEqual(usernameIndexes.length, 1);
    assert.strictEqual(usernameIndexes[0][1].unique, true);
    assert.strictEqual(usernameIndexes[0][1].sparse, true);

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
    assert.ok(error.errors.areaSqFt);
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
      approvedBy: adminId,
      activatedAt: new Date(),
    });

    const error = await validateDoc(membership);
    assert.strictEqual(error, null);
    assert.strictEqual(membership.role, 'resident');
    assert.strictEqual(membership.status, 'active');
    assert.strictEqual(membership.flat.toString(), flatId.toString());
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
    const flatId = new mongoose.Types.ObjectId();

    const allowedRoles = ['resident', 'treasurer', 'secretary', 'admin'];
    for (const role of allowedRoles) {
      const membership = new Membership({
        user: userId,
        society: societyId,
        ...(role === 'resident' ? { flat: flatId } : {}),
        role,
      });
      const error = await validateDoc(membership);
      assert.strictEqual(
        error,
        null,
        `Expected role "${role}" to be valid`
      );
    }

    const residentWithoutFlat = new Membership({
      user: userId,
      society: societyId,
      role: 'resident',
      flat: null,
    });
    const noFlatErr = await validateDoc(residentWithoutFlat);
    assert.ok(noFlatErr);
    assert.ok(noFlatErr.errors.flat);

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
    const flatId = new mongoose.Types.ObjectId();

    const allowedStatuses = ['invited', 'active', 'suspended'];
    for (const status of allowedStatuses) {
      const membership = new Membership({
        user: userId,
        society: societyId,
        flat: flatId,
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
      flat: flatId,
      status: 'pending_approval',
    });
    const error = await validateDoc(invalidMembership);
    assert.ok(error);
    assert.ok(error.errors.status);
  });

  test('prevents self-approval, self-invitation, and self-service privilege escalation', async () => {
    const userId = new mongoose.Types.ObjectId();
    const societyId = new mongoose.Types.ObjectId();
    const flatId = new mongoose.Types.ObjectId();

    // 1. Self-approval blocked
    const selfApproved = new Membership({
      user: userId,
      society: societyId,
      flat: flatId,
      status: 'active',
      approvedBy: userId,
    });
    const approveErr = await validateDoc(selfApproved);
    assert.ok(approveErr);
    assert.ok(approveErr.errors.approvedBy);

    // 2. Removed invitedBy field is not retained on Membership schema
    assert.strictEqual(Membership.schema.path('invitedBy'), undefined);

    // 3. Safe self-signup builder strips privileged inputs and marks selfService
    const selfSignup = Membership.createSelfSignup({
      user: userId,
      society: societyId,
      flat: flatId,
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

    const selfRoleList = Membership.createSelfSignup({
      user: userId,
      society: societyId,
      flat: flatId,
    });
    selfRoleList.roles = ['resident', 'treasurer'];
    const selfRoleListErr = await validateDoc(selfRoleList);
    assert.ok(selfRoleListErr);
    assert.ok(selfRoleListErr.errors.roles);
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

    await assert.rejects(
      () =>
        Membership.updateOne(
          { user: userId },
          { $addToSet: { roles: 'treasurer' } }
        ).exec(),
      /authorized backend operation/
    );
    await assert.rejects(
      () =>
        Membership.updateOne(
          { user: userId },
          { $set: { 'roles.0': 'treasurer' } }
        ),
      /authorized backend operation/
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
    assert.strictEqual(Membership.schema.path('invitedBy'), undefined);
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

    const oneMembershipPerFlatIdx = indexes.find(
      ([fields]) => fields.society === 1 && fields.flat === 1
    );
    assert.ok(oneMembershipPerFlatIdx);
    assert.strictEqual(oneMembershipPerFlatIdx[1].unique, true);
    assert.deepStrictEqual(oneMembershipPerFlatIdx[1].partialFilterExpression, {
      flat: { $type: 'objectId' },
    });
  });
});
