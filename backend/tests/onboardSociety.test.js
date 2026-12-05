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
        '--invitations-out',
        'codes.jsonl',
        '--confirm-database',
        'test',
        '--confirm-committee-role-warnings',
      ]),
      {
        command: 'import',
        options: {
          societyId: 'society-id',
          csv: 'society.csv',
          invitationsOut: 'codes.jsonl',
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

  test('creates a society through the existing admin service and input validator', async () => {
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
        assert.match(output[0], /"created":true/);
      } finally {
        await fs.rm(directory, { recursive: true, force: true });
      }
    });
  });

  test('imports through admin services and writes invitation codes to a 0600 file only', async () => {
    await withCliEnvironment(async ({ actorId }) => {
      const directory = await fs.mkdtemp(path.join(os.tmpdir(), 'society-cli-'));
      try {
        const csvPath = path.join(directory, 'residents.csv');
        const invitationPath = path.join(directory, 'invitations.jsonl');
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
          issueResidentInvitation: async (input) => {
            assert.strictEqual(input.profileId, profileId);
            return {
              username: 'A-101-ABC',
              code: 'SE-ABCD-EFGH',
              expiresAt: '2027-01-01T00:00:00.000Z',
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
            '--invitations-out',
            invitationPath,
            '--confirm-database',
            'test',
          ],
          makeDependencies({ service, output: (message) => output.push(message), actorId })
        );
        assert.strictEqual(result.exitCode, 0);
        const stats = await fs.stat(invitationPath);
        assert.strictEqual(stats.mode & 0o777, 0o600);
        const [invitation] = (await fs.readFile(invitationPath, 'utf8'))
          .trim()
          .split('\n')
          .map((line) => JSON.parse(line));
        assert.strictEqual(invitation.invitationCode, 'SE-ABCD-EFGH');
        assert.strictEqual(invitation.assignedMembershipRole, 'treasurer');
        assert.doesNotMatch(output.join('\n'), /SE-ABCD-EFGH/);
        assert.match(output[0], /"invitationCount":1/);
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
});
