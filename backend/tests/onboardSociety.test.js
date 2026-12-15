const { test, describe } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs/promises');
const os = require('node:os');
const path = require('node:path');
const mongoose = require('mongoose');
const { parseArguments, runCli } = require('../scripts/onboardSociety');

const withCliEnvironment = async (callback) => {
  const keys = [
    'MONGODB_DB_NAME',
    'MONGODB_URI',
    'RESIDENT_ONBOARDING_ENABLED',
    'PLATFORM_ADMIN_USER_ID',
    'PLATFORM_ADMIN_USER_IDS',
  ];
  const previous = Object.fromEntries(
    keys.map((key) => [key, process.env[key]])
  );
  const actorId = new mongoose.Types.ObjectId().toString();
  Object.assign(process.env, {
    MONGODB_DB_NAME: 'test',
    MONGODB_URI: 'mongodb://127.0.0.1:27017/test',
    RESIDENT_ONBOARDING_ENABLED: 'true',
    PLATFORM_ADMIN_USER_ID: actorId,
    PLATFORM_ADMIN_USER_IDS: actorId,
  });
  try {
    await callback({ actorId });
  } finally {
    for (const key of keys) {
      if (previous[key] === undefined) delete process.env[key];
      else process.env[key] = previous[key];
    }
  }
};

const makeDependencies = ({ service, output, actorId }) => ({
  service,
  output,
  connect: async (options) => {
    assert.deepStrictEqual(options, {
      exitOnFailure: false,
      autoIndex: false,
      autoCreate: false,
    });
  },
  disconnect: async () => {},
  UserModel: {
    findById: async (id) => {
      assert.strictEqual(id, actorId);
      return { isActive: true };
    },
  },
});

describe('[Unit] Society onboarding CLI', () => {
  test('parses validate and import commands and rejects unknown options', () => {
    assert.deepStrictEqual(
      parseArguments([
        'import',
        '--society-id',
        'society-id',
        '--csv',
        'society.csv',
        '--confirm-database',
        'test',
        '--confirm-committee-role-warnings',
      ]),
      {
        command: 'import',
        options: {
          societyId: 'society-id',
          csv: 'society.csv',
          confirmDatabase: 'test',
          confirmCommitteeRoleWarnings: true,
        },
      }
    );
    assert.deepStrictEqual(
      parseArguments([
        'validate',
        '--society-id',
        'society-id',
        '--json',
        'residents.json',
        '--confirm-database',
        'test',
      ]).options,
      {
        societyId: 'society-id',
        json: 'residents.json',
        confirmDatabase: 'test',
      }
    );
    assert.throws(
      () => parseArguments(['validate', '--unexpected']),
      /Unknown option/
    );
  });

  test('validates JSON records through the existing import service', async () => {
    await withCliEnvironment(async ({ actorId }) => {
      const directory = await fs.mkdtemp(path.join(os.tmpdir(), 'society-cli-'));
      try {
        const jsonPath = path.join(directory, 'residents.json');
        await fs.writeFile(
          jsonPath,
          JSON.stringify([
            {
              wing: 'A',
              flatNumber: '101',
              residentName: 'Resident, One',
              role: 'Treasurer',
            },
          ])
        );
        const output = [];
        let receivedCsv;
        const service = {
          previewFlatsCsv: async ({ csvText }) => {
            receivedCsv = csvText;
            return {
              valid: true,
              totalRows: 1,
              validRows: [{}],
              errors: [],
              warnings: [],
            };
          },
        };
        const result = await runCli(
          [
            'validate',
            '--society-id',
            '507f1f77bcf86cd799439011',
            '--json',
            jsonPath,
            '--confirm-database',
            'test',
          ],
          makeDependencies({
            service,
            output: (message) => output.push(message),
            actorId,
          })
        );
        assert.strictEqual(result.exitCode, 0);
        assert.match(receivedCsv, /"Resident, One"/);
        assert.match(receivedCsv, /"Treasurer"/);
        assert.match(output[0], /"validRows": 1/);
      } finally {
        await fs.rm(directory, { recursive: true, force: true });
      }
    });
  });

  test('validates using the existing service and omits resident data from output', async () => {
    await withCliEnvironment(async ({ actorId }) => {
      const directory = await fs.mkdtemp(path.join(os.tmpdir(), 'society-cli-'));
      try {
        const csvPath = path.join(directory, 'residents.csv');
        await fs.writeFile(csvPath, 'wing,flatNumber,residentName\nA,101,Private Name\n');
        const output = [];
        let importCalled = false;
        const service = {
          previewFlatsCsv: async ({ societyId, csvText }) => {
            assert.strictEqual(societyId, '507f1f77bcf86cd799439011');
            assert.match(csvText, /Private Name/);
            return {
              valid: true,
              totalRows: 1,
              validRows: [{ residentName: 'Private Name' }],
              errors: [],
              warnings: [],
            };
          },
          importFlatsCsv: async () => {
            importCalled = true;
          },
        };
        const result = await runCli(
          [
            'validate',
            '--society-id',
            '507f1f77bcf86cd799439011',
            '--csv',
            csvPath,
            '--confirm-database',
            'test',
          ],
          makeDependencies({ service, output: (message) => output.push(message), actorId })
        );
        assert.strictEqual(result.exitCode, 0);
        assert.strictEqual(importCalled, false);
        assert.strictEqual(output.length, 1);
        assert.doesNotMatch(output[0], /Private Name/);
        assert.match(output[0], /"validRows": 1/);
      } finally {
        await fs.rm(directory, { recursive: true, force: true });
      }
    });
  });

  test('creates a society with optional registrationNumber and hashed activation code without leaking plaintext', async () => {
    await withCliEnvironment(async ({ actorId }) => {
      const directory = await fs.mkdtemp(path.join(os.tmpdir(), 'society-cli-'));
      try {
        const inputPath = path.join(directory, 'society.json');
        await fs.writeFile(
          inputPath,
          JSON.stringify({
            name: 'Greenfield Heights',
            code: 'GFH',
            wings: ['A', 'B'],
            address: '1 Example Road',
            city: 'Pune',
            state: 'Maharashtra',
            pincode: '411001',
            activationCode: 'se-7k9p-x4qm',
          })
        );
        const output = [];
        let received;
        const service = {
          createSociety: async (input) => {
            received = input;
            return {
              _id: new mongoose.Types.ObjectId(),
              code: input.input.code,
            };
          },
        };
        const result = await runCli(
          [
            'create-society',
            '--input',
            inputPath,
            '--confirm-database',
            'test',
          ],
          makeDependencies({ service, output: (message) => output.push(message), actorId })
        );
        assert.strictEqual(result.exitCode, 0);
        assert.strictEqual(received.actorId, actorId);
        assert.deepStrictEqual(received.input.wings, ['A', 'B']);
        assert.strictEqual(received.input.registrationNumber, null);
        assert.strictEqual(received.input.activationCodeEnabled, true);
        assert.match(received.input.activationCodeHash, /^[a-f0-9]{64}$/);
        assert.strictEqual(received.input.activationCode, undefined);
        assert.match(output[0], /"created":true/);
        assert.doesNotMatch(output[0], /7K9P/i);
      } finally {
        await fs.rm(directory, { recursive: true, force: true });
      }
    });
  });

  test('imports flats and profiles through admin services without generating individual invitations', async () => {
    await withCliEnvironment(async ({ actorId }) => {
      const directory = await fs.mkdtemp(path.join(os.tmpdir(), 'society-cli-'));
      try {
        const csvPath = path.join(directory, 'residents.csv');
        await fs.writeFile(csvPath, 'wing,flatNumber,residentName\nA,101,Private Name\n');
        const output = [];
        const profileId = new mongoose.Types.ObjectId().toString();
        const service = {
          previewFlatsCsv: async () => ({
            valid: true,
            totalRows: 1,
            validRows: [{ residentName: 'Private Name' }],
            errors: [],
            warnings: [],
          }),
          importFlatsCsv: async (input) => {
            assert.strictEqual(input.actorId, actorId);
            return {
              imported: true,
              warnings: [],
              profiles: [
                {
                  id: profileId,
                  assignedMembershipRole: 'treasurer',
                  flat: { wing: 'A', flatNumber: '101' },
                },
              ],
            };
          },
        };
        const result = await runCli(
          [
            'import',
            '--society-id',
            '507f1f77bcf86cd799439011',
            '--csv',
            csvPath,
            '--confirm-database',
            'test',
          ],
          makeDependencies({ service, output: (message) => output.push(message), actorId })
        );
        assert.strictEqual(result.exitCode, 0);
        assert.match(output[0], /"importedFlats":1/);
      } finally {
        await fs.rm(directory, { recursive: true, force: true });
      }
    });
  });

  test('requires an allowlisted active Platform Admin before running service operations', async () => {
    await withCliEnvironment(async ({ actorId }) => {
      process.env.PLATFORM_ADMIN_USER_IDS = new mongoose.Types.ObjectId().toString();
      const output = [];
      let serviceCalled = false;
      await assert.rejects(
        () =>
          runCli(
            [
              'validate',
              '--society-id',
              '507f1f77bcf86cd799439011',
              '--csv',
              '/not-read.csv',
              '--confirm-database',
              'test',
            ],
            makeDependencies({
              service: {
                previewFlatsCsv: async () => {
                  serviceCalled = true;
                },
              },
              output: (message) => output.push(message),
              actorId,
            })
          ),
        /Platform administrator access is required/
      );
      assert.strictEqual(serviceCalled, false);
    });
  });

  test('refuses a database target unless both configuration and confirmation match test', async () => {
    await withCliEnvironment(async ({ actorId }) => {
      process.env.MONGODB_DB_NAME = 'production';
      let connected = false;
      await assert.rejects(
        () =>
          runCli(
            [
              'validate',
              '--society-id',
              '507f1f77bcf86cd799439011',
              '--csv',
              '/not-read.csv',
              '--confirm-database',
              'production',
            ],
            {
              ...makeDependencies({ service: {}, output: () => {}, actorId }),
              connect: async () => {
                connected = true;
              },
            }
          ),
        /restricted to MONGODB_DB_NAME=test/
      );
      assert.strictEqual(connected, false);
    });
  });

  test('supports configuring, rotating, and disabling society activation code through CLI without leaking code or hash', async () => {
    await withCliEnvironment(async ({ actorId }) => {
      const directory = await fs.mkdtemp(path.join(os.tmpdir(), 'society-code-cli-'));
      try {
        const societyId = new mongoose.Types.ObjectId().toString();
        const codePath = path.join(directory, 'activation-code.json');
        await fs.writeFile(
          codePath,
          JSON.stringify({ activationCode: 'se-8m2n-w5qr' })
        );

        const outputs = [];
        const calls = [];
        const service = {
          updateSocietyActivationCode: async (payload) => {
            calls.push(payload);
            return {
              societyId: payload.societyId,
              code: 'ABC',
              activationCodeConfigured: true,
              activationCodeEnabled: payload.input.activationCodeEnabled ?? true,
            };
          },
        };

        const setResult = await runCli(
          [
            'set-activation-code',
            '--society-id',
            societyId,
            '--input',
            codePath,
            '--confirm-database',
            'test',
          ],
          makeDependencies({
            service,
            output: (message) => outputs.push(message),
            actorId,
          })
        );
        assert.strictEqual(setResult.exitCode, 0);
        assert.match(calls[0].input.activationCodeHash, /^[a-f0-9]{64}$/);
        assert.strictEqual(calls[0].input.activationCodeEnabled, true);
        assert.strictEqual(calls[0].input.activationCode, undefined);
        assert.match(outputs[0], /"updated":true/);
        assert.doesNotMatch(outputs[0], /8M2N/i);
        assert.doesNotMatch(outputs[0], new RegExp(calls[0].input.activationCodeHash));

        const disableResult = await runCli(
          [
            'set-activation-code',
            '--society-id',
            societyId,
            '--disable',
            '--confirm-database',
            'test',
          ],
          makeDependencies({
            service,
            output: (message) => outputs.push(message),
            actorId,
          })
        );
        assert.strictEqual(disableResult.exitCode, 0);
        assert.deepStrictEqual(calls[1].input, { activationCodeEnabled: false });
        assert.match(outputs[1], /"activationCodeEnabled":false/);
      } finally {
        await fs.rm(directory, { recursive: true, force: true });
      }
    });
  });
});
