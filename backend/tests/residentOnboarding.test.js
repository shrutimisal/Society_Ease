const { test, describe, mock } = require('node:test');
const assert = require('node:assert/strict');
const mongoose = require('mongoose');
const {
  validateRegisterInput,
  validateLoginInput,
} = require('../src/modules/auth/auth.validation');
const {
  ACTIVATION_CODE_PATTERN,
  normalizeActivationCode,
  generateActivationCode,
  hashActivationCode,
  activationCodesMatch,
} = require('../src/modules/societies/activationCode.utils');
const {
  normalizeUsername,
  buildUsernameBase,
  makeUniqueUsernames,
} = require('../src/modules/residentProfiles/residentProfile.utils');
const {
  parseCsv,
  jsonResidentsToCsv,
  normalizeImportRows,
} = require('../src/modules/admin/csvImport');
const adminService = require('../src/modules/admin/admin.service');
const Society = require('../src/modules/societies/society.model');
const Flat = require('../src/modules/flats/flat.model');
const Membership = require('../src/modules/memberships/membership.model');
const ResidentProfile = require('../src/modules/residentProfiles/residentProfile.model');
const AuditLog = require('../src/modules/audit/auditLog.model');
const { requirePlatformAdmin } = require('../src/middleware/platformAdmin.middleware');
const {
  validateImportCsvInput,
  validateSocietyActivationCodeInput,
} = require('../src/modules/admin/admin.validation');
const {
  requireResidentOnboardingEnabled,
} = require('../src/middleware/residentOnboarding.middleware');

describe('[Unit] First-society resident onboarding', () => {
  test('normalizes usernames and generates distinct deterministic collision suffixes', () => {
    assert.strictEqual(normalizeUsername('  a 101 / abc  '), 'A-101-ABC');
    assert.strictEqual(
      buildUsernameBase({ wing: 'A', flatNumber: '101', societyCode: 'abc' }),
      'A-101-ABC'
    );
    assert.deepStrictEqual(
      makeUniqueUsernames(
        [
          { wing: 'A', flatNumber: '101', societyCode: 'ABC' },
          { wing: 'A', flatNumber: '102', societyCode: 'ABC' },
        ],
        new Set(['A-101-ABC', 'A-102-ABC'])
      ),
      ['A-101-ABC-2', 'A-102-ABC-2']
    );
  });

  test('generates random society activation codes and verifies only their SHA-256 hash', () => {
    const codes = new Set(Array.from({ length: 100 }, generateActivationCode));
    assert.strictEqual(codes.size, 100);
    for (const code of codes) {
      assert.match(code, ACTIVATION_CODE_PATTERN);
      assert.strictEqual(normalizeActivationCode(` ${code.toLowerCase()} `), code);
      const hash = hashActivationCode(code);
      assert.match(hash, /^[a-f0-9]{64}$/);
      assert.notStrictEqual(hash, code);
      assert.strictEqual(activationCodesMatch(` ${code.toLowerCase()} `, hash), true);
      assert.strictEqual(activationCodesMatch(generateActivationCode(), hash), false);
    }
    assert.throws(
      () => require('../src/modules/invitations/invitation.model'),
      /Cannot find module/
    );
  });

  test('requires an assigned username, valid society activation code, and matching passwords', () => {
    assert.deepStrictEqual(
      validateRegisterInput({
        username: 'a-101-abc',
        activationCode: 'se-7k9p-x4qm',
        password: 'StrongPassword1',
        confirmPassword: 'StrongPassword1',
      }),
      {
        username: 'A-101-ABC',
        activationCode: 'SE-7K9P-X4QM',
        password: 'StrongPassword1',
      }
    );
    assert.throws(
      () =>
        validateRegisterInput({
          username: 'A-101-ABC',
          activationCode: 'SE-7K9P-X4QM',
          password: 'StrongPassword1',
          confirmPassword: 'DifferentPassword1',
        }),
      /confirmation do not match/
    );
    assert.throws(
      () =>
        validateRegisterInput({
          username: 'A-101-ABC',
          activationCode: 'SE-7K9P-X4QM',
          societyId: 'client-selected',
          password: 'StrongPassword1',
          confirmPassword: 'StrongPassword1',
        }),
      /cannot specify society/i
    );
    assert.throws(
      () =>
        validateRegisterInput({
          username: 'A-101-ABC',
          activationCode: 'SE-7K9P-X4QM',
          password: 'StrongPassword1',
          confirmPassword: 'StrongPassword1',
          roles: ['resident', 'treasurer'],
        }),
      /Self-assignment of roles/
    );
  });

  test('accepts username login without an activation code and preserves legacy email login', () => {
    assert.deepStrictEqual(validateLoginInput({
      username: 'a-101-abc',
      password: 'StrongPassword1',
    }), {
      username: 'A-101-ABC',
      password: 'StrongPassword1',
    });
    assert.deepStrictEqual(
      validateLoginInput({
        email: ' Resident@Example.test ',
        password: 'StrongPassword1',
      }),
      { email: 'resident@example.test', password: 'StrongPassword1' }
    );
    assert.throws(
      () =>
        validateLoginInput({
          username: 'A-101-ABC',
          email: 'resident@example.test',
          password: 'StrongPassword1',
        }),
      /Username and password/
    );
  });

  test('validates CSV shape, configured wings, duplicates and flat measurements', () => {
    const parsed = parseCsv(
      'wing,flatNumber,residentName,ownerName,areaSqFt,parkingNumber\n' +
        'A,101,"Resident, One",Owner One,850,P-01\n' +
        'A,101,Resident Two,,900,\n'
    );
    const result = normalizeImportRows(parsed, ['A', 'B']);
    assert.strictEqual(result.rows.length, 1);
    assert.strictEqual(result.rows[0].residentName, 'Resident, One');
    assert.strictEqual(result.rows[0].areaSqFt, 850);
    assert.strictEqual(result.rows[0].assignedMembershipRole, 'resident');
    assert.deepStrictEqual(result.rows[0].roles, ['resident']);
    assert.strictEqual(result.errors.length, 1);
    assert.match(result.errors[0].message, /Duplicate wing and flat number/);

    assert.throws(
      () => parseCsv('wing,flatNumber\nA,101'),
      /Missing required columns/
    );
    assert.throws(
      () =>
        parseCsv(
          'wing,flatNumber,residentName\n"A,101'
        ),
      /unclosed quoted/
    );
    const missingArea = normalizeImportRows(
      parseCsv(
        'wing,flatNumber,residentName,areaSqFt\nA,102,No Area,\n'
      ),
      ['A']
    );
    assert.deepStrictEqual(missingArea.errors, [
      {
        row: 2,
        field: 'areaSqFt',
        message: 'Area is required and must be a positive number',
      },
    ]);
  });

  test('normalizes JSON flat records through the existing CSV validator', () => {
    const csv = jsonResidentsToCsv(
      JSON.stringify([
        {
          wing: 'A',
          flatNumber: '101',
          residentName: 'Resident, One',
          ownerName: 'Owner One',
          areaSqFt: 850,
          flatType: '2BHK',
          parkingNumber: 'P-01',
          role: 'Treasurer',
        },
      ])
    );
    const result = normalizeImportRows(parseCsv(csv), ['A']);
    assert.deepStrictEqual(result.errors, []);
    assert.strictEqual(result.rows[0].residentName, 'Resident, One');
    assert.strictEqual(result.rows[0].areaSqFt, 850);
    assert.deepStrictEqual(result.rows[0].roles, ['resident', 'treasurer']);
    assert.throws(
      () =>
        jsonResidentsToCsv(
          JSON.stringify([{ wing: 'A', flatNumber: '101', unknownField: 'x' }])
        ),
      /unsupported field/
    );
  });

  test('maps Resident, Treasurer and Secretary imports to Resident-inclusive roles', () => {
    const parsed = parseCsv(
      'wing,flatNumber,residentName,role,areaSqFt\n' +
        'A,101,Resident One,Resident,850\n' +
        'A,102,Treasurer One,Treasurer,900\n' +
        'A,103,Secretary One,Secretary,950\n'
    );
    const result = normalizeImportRows(parsed, ['A']);
    assert.deepStrictEqual(result.errors, []);
    assert.deepStrictEqual(
      result.rows.map((row) => [row.assignedMembershipRole, row.roles]),
      [
        ['resident', ['resident']],
        ['treasurer', ['resident', 'treasurer']],
        ['secretary', ['resident', 'secretary']],
      ]
    );
    assert.deepStrictEqual(result.warnings, []);
  });

  test('rejects invalid import roles with a row-specific validation error', () => {
    const result = normalizeImportRows(
      parseCsv(
        'wing,flatNumber,residentName,role,areaSqFt\nA,101,Resident One,Platform Admin,850\n'
      ),
      ['A']
    );
    assert.strictEqual(result.rows.length, 0);
    assert.deepStrictEqual(result.errors[0], {
      row: 2,
      field: 'role',
      message: 'Role must be Resident, Treasurer, or Secretary',
    });
  });

  test('warns about multiple Treasurer and Secretary assignments in the import', () => {
    const result = normalizeImportRows(
      parseCsv(
        'wing,flatNumber,residentName,role,areaSqFt\n' +
          'A,101,Treasurer One,Treasurer,850\n' +
          'A,102,Treasurer Two,Treasurer,900\n' +
          'A,103,Secretary One,Secretary,950\n' +
          'A,104,Secretary Two,Secretary,1000\n'
      ),
      ['A']
    );
    assert.deepStrictEqual(
      result.warnings.map(({ role, importRows }) => [role, importRows]),
      [
        ['treasurer', [2, 3]],
        ['secretary', [4, 5]],
      ]
    );
  });

  test('committee assignment warnings only include the imported society', async () => {
    const societyA = new mongoose.Types.ObjectId();
    const societyB = new mongoose.Types.ObjectId();
    const existingProfile = {
      user: null,
      assignedMembershipRole: 'treasurer',
    };
    const queryFor = (data) => {
      const query = {
        select() {
          return query;
        },
        then(resolve, reject) {
          return Promise.resolve(data).then(resolve, reject);
        },
      };
      return query;
    };
    const membershipSocietyQueries = [];
    mock.method(Society, 'findById', async (id) => ({
      _id: id,
      code: 'ABC',
      wings: ['A'],
      isActive: true,
    }));
    mock.method(Flat, 'find', () => ({
      select() {
        return {
          lean: async () => [],
        };
      },
    }));
    mock.method(ResidentProfile, 'find', (query) =>
      queryFor(String(query.society) === String(societyA) ? [existingProfile] : [])
    );
    mock.method(Membership, 'find', (query) => {
      membershipSocietyQueries.push(String(query.society));
      return queryFor([]);
    });

    try {
      const csv =
        'wing,flatNumber,residentName,role,areaSqFt\nA,101,New Treasurer,Treasurer,850\n';
      const previewB = await adminService.previewFlatsCsv({
        societyId: societyB,
        csvText: csv,
      });
      assert.deepStrictEqual(previewB.warnings, []);
      assert.strictEqual(
        membershipSocietyQueries[0],
        String(societyB)
      );

      const previewA = await adminService.previewFlatsCsv({
        societyId: societyA,
        csvText: csv,
      });
      assert.strictEqual(previewA.warnings.length, 1);
      assert.match(previewA.warnings[0].message, /1 existing, 1 in this import/);
      assert.strictEqual(
        membershipSocietyQueries[1],
        String(societyA)
      );
      const blockedImport = await adminService.importFlatsCsv({
        societyId: societyA,
        actorId: new mongoose.Types.ObjectId(),
        csvText: csv,
      });
      assert.strictEqual(blockedImport.imported, false);
      assert.strictEqual(blockedImport.requiresRoleWarningConfirmation, true);
    } finally {
      mock.restoreAll();
    }
  });

  test('platform-admin authorization is required and import warning confirmation is typed', () => {
    const previousAllowedIds = process.env.PLATFORM_ADMIN_USER_IDS;
    try {
      process.env.PLATFORM_ADMIN_USER_IDS = 'trusted-admin-id';
      let unauthorizedError;
      requirePlatformAdmin(
        { user: { id: 'society-treasurer-id' } },
        {},
        (error) => {
          unauthorizedError = error;
        }
      );
      assert.strictEqual(unauthorizedError.statusCode, 403);

      let authorized = false;
      requirePlatformAdmin(
        { user: { id: 'trusted-admin-id' } },
        {},
        (error) => {
          assert.strictEqual(error, undefined);
          authorized = true;
        }
      );
      assert.strictEqual(authorized, true);

      assert.deepStrictEqual(
        validateImportCsvInput({
          csv: 'wing,flatNumber,residentName\nA,101,Resident',
          confirmCommitteeRoleWarnings: true,
        }),
        {
          csv: 'wing,flatNumber,residentName\nA,101,Resident',
          confirmCommitteeRoleWarnings: true,
        }
      );
      assert.throws(
        () =>
          validateImportCsvInput({
            csv: 'wing,flatNumber,residentName\nA,101,Resident',
            confirmCommitteeRoleWarnings: 'yes',
          }),
        /must be a boolean/
      );
    } finally {
      if (previousAllowedIds === undefined) {
        delete process.env.PLATFORM_ADMIN_USER_IDS;
      } else {
        process.env.PLATFORM_ADMIN_USER_IDS = previousAllowedIds;
      }
    }
  });

  
  test('stores the society activation code securely', () => {
    const hashPath = Society.schema.path('activationCodeHash');
    const enabledPath = Society.schema.path('activationCodeEnabled');

    assert.strictEqual(hashPath.options.select, false);
    assert.strictEqual(hashPath.defaultValue, null);
    assert.strictEqual(enabledPath.defaultValue, false);

    assert.strictEqual(
      hashPath.doValidateSync('a'.repeat(64)),
      undefined
    );

    assert.ok(
      hashPath.doValidateSync('plaintext-code')
    );
  });


  test('declares uniqueness boundaries for one resident profile per flat and username', () => {
    const assignedRolePath = ResidentProfile.schema.path(
      'assignedMembershipRole'
    );
    assert.deepStrictEqual(assignedRolePath.enumValues, [
      'resident',
      'treasurer',
      'secretary',
    ]);
    assert.strictEqual(assignedRolePath.defaultValue, 'resident');
    const indexes = ResidentProfile.schema.indexes();
    assert.ok(
      indexes.some(
        ([fields, options]) =>
          fields.society === 1 && fields.flat === 1 && options.unique
      )
    );
    assert.ok(
      indexes.some(
        ([fields, options]) => fields.username === 1 && options.unique
      )
    );
  });

  test('keeps onboarding disabled until explicitly enabled after migration', () => {
    const previousValue = process.env.RESIDENT_ONBOARDING_ENABLED;
    delete process.env.RESIDENT_ONBOARDING_ENABLED;
    let disabledError;
    requireResidentOnboardingEnabled({}, {}, (error) => {
      disabledError = error;
    });
    assert.strictEqual(disabledError.statusCode, 503);

    process.env.RESIDENT_ONBOARDING_ENABLED = 'true';
    let passed = false;
    requireResidentOnboardingEnabled({}, {}, (error) => {
      assert.strictEqual(error, undefined);
      passed = true;
    });
    assert.strictEqual(passed, true);

    if (previousValue === undefined) {
      delete process.env.RESIDENT_ONBOARDING_ENABLED;
    } else {
      process.env.RESIDENT_ONBOARDING_ENABLED = previousValue;
    }
  });

  test('validates and updates single society activation code configure, rotate, disable, and re-enable without exposing plaintext or hash', async () => {
    const initialCode = generateActivationCode();
    const rotatedCode = generateActivationCode();

    const parsed = validateSocietyActivationCodeInput({
      activationCode: ` ${initialCode.toLowerCase()} `,
    });
    assert.strictEqual(parsed.activationCodeEnabled, true);
    assert.strictEqual(parsed.activationCodeHash, hashActivationCode(initialCode));
    assert.strictEqual(parsed.activationCode, undefined);

    assert.deepStrictEqual(
      validateSocietyActivationCodeInput({ activationCodeEnabled: false }),
      { activationCodeEnabled: false }
    );
    assert.throws(
      () => validateSocietyActivationCodeInput({}),
      /Provide activationCode/
    );
    assert.throws(
      () => validateSocietyActivationCodeInput({ activationCode: '' }),
      /valid society activation code/
    );
    assert.throws(
      () => validateSocietyActivationCodeInput({ activationCodeHash: 'a'.repeat(64) }),
      /not allowed/
    );

    const societyId = new mongoose.Types.ObjectId();
    const actorId = new mongoose.Types.ObjectId();
    const societyRecord = {
      _id: societyId,
      code: 'ABC',
      activationCodeHash: null,
      activationCodeEnabled: false,
      isActive: true,
      async save() {
        return this;
      },
    };
    const auditEntries = [];

    mock.method(mongoose, 'startSession', async () => ({
      async withTransaction(fn) {
        return fn();
      },
      async endSession() {},
    }));
    mock.method(Society, 'findOne', () => ({
      select() {
        return this;
      },
      session() {
        return Promise.resolve(societyRecord);
      },
    }));
    mock.method(AuditLog, 'create', async (entries) => {
      for (const entry of entries) {
        const doc = new AuditLog(entry);
        await doc.validate();
        auditEntries.push(entry);
      }
      return entries;
    });

    try {
      await assert.rejects(
        () =>
          adminService.updateSocietyActivationCode({
            societyId: String(societyId),
            actorId: String(actorId),
            input: validateSocietyActivationCodeInput({
              activationCodeEnabled: true,
            }),
          }),
        /activationCode must be provided/
      );

      const configured = await adminService.updateSocietyActivationCode({
        societyId: String(societyId),
        actorId: String(actorId),
        input: validateSocietyActivationCodeInput({
          activationCode: initialCode,
        }),
      });
      assert.deepStrictEqual(configured, {
        societyId: String(societyId),
        code: 'ABC',
        activationCodeConfigured: true,
        activationCodeEnabled: true,
      });
      assert.strictEqual(
        activationCodesMatch(initialCode, societyRecord.activationCodeHash),
        true
      );

      const rotated = await adminService.updateSocietyActivationCode({
        societyId: String(societyId),
        actorId: String(actorId),
        input: validateSocietyActivationCodeInput({
          activationCode: rotatedCode,
        }),
      });
      assert.strictEqual(rotated.activationCodeConfigured, true);
      assert.strictEqual(rotated.activationCodeEnabled, true);
      assert.strictEqual(
        activationCodesMatch(initialCode, societyRecord.activationCodeHash),
        false
      );
      assert.strictEqual(
        activationCodesMatch(rotatedCode, societyRecord.activationCodeHash),
        true
      );
      assert.strictEqual(auditEntries[1].metadata.activationCodeRotated, true);

      const disabled = await adminService.updateSocietyActivationCode({
        societyId: String(societyId),
        actorId: String(actorId),
        input: validateSocietyActivationCodeInput({
          activationCodeEnabled: false,
        }),
      });
      assert.strictEqual(disabled.activationCodeConfigured, true);
      assert.strictEqual(disabled.activationCodeEnabled, false);
      assert.strictEqual(societyRecord.activationCodeEnabled, false);

      const serialized = JSON.stringify({ configured, rotated, disabled, auditEntries });
      assert.strictEqual(serialized.includes(initialCode), false);
      assert.strictEqual(serialized.includes(rotatedCode), false);
      assert.strictEqual(serialized.includes(societyRecord.activationCodeHash), false);
    } finally {
      mock.restoreAll();
    }
  });
});
