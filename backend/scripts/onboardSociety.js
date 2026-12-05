const fs = require('node:fs/promises');
const path = require('node:path');
const mongoose = require('mongoose');
const adminService = require('../src/modules/admin/admin.service');
const connectDB = require('../src/config/database');
const User = require('../src/modules/users/user.model');
const {
  requirePlatformAdmin,
} = require('../src/middleware/platformAdmin.middleware');
const {
  requireResidentOnboardingEnabled,
} = require('../src/middleware/residentOnboarding.middleware');
const {
  validateCreateSocietyInput,
  validateSocietyId,
} = require('../src/modules/admin/admin.validation');
const { jsonResidentsToCsv } = require('../src/modules/admin/csvImport');

const USAGE = `Usage:
  npm run onboard -- create-society --input <json-path> --confirm-database test
  npm run onboard -- validate --society-id <id> (--csv <csv-path> | --json <json-path>) --confirm-database test
  npm run onboard -- import --society-id <id> (--csv <csv-path> | --json <json-path>) --invitations-out <private-jsonl-path> --confirm-database test [--confirm-committee-role-warnings]

The CLI only operates on MONGODB_DB_NAME=test and requires an active allowlisted
PLATFORM_ADMIN_USER_ID plus RESIDENT_ONBOARDING_ENABLED=true.`;

const OPTION_NAMES = new Map([
  ['--input', 'input'],
  ['--society-id', 'societyId'],
  ['--csv', 'csv'],
  ['--json', 'json'],
  ['--invitations-out', 'invitationsOut'],
  ['--confirm-database', 'confirmDatabase'],
  ['--confirm-committee-role-warnings', 'confirmCommitteeRoleWarnings'],
  ['--help', 'help'],
]);

const parseArguments = (argv) => {
  const [command, ...tokens] = argv;
  if (!command || command === '--help' || command === '-h') {
    return { command: 'help', options: {} };
  }
  if (!['create-society', 'validate', 'import'].includes(command)) {
    throw new Error(`Unknown onboarding command "${command}".\n${USAGE}`);
  }

  const options = {};
  for (let index = 0; index < tokens.length; index += 1) {
    const option = OPTION_NAMES.get(tokens[index]);
    if (!option) throw new Error(`Unknown option "${tokens[index]}".`);
    if (options[option] !== undefined) {
      throw new Error(`Option "${tokens[index]}" was supplied more than once.`);
    }
    if (option === 'help') return { command: 'help', options: {} };
    if (option === 'confirmCommitteeRoleWarnings') {
      options[option] = true;
      continue;
    }
    const value = tokens[index + 1];
    if (!value || value.startsWith('--')) {
      throw new Error(`Option "${tokens[index]}" requires a value.`);
    }
    options[option] = value;
    index += 1;
  }

  return { command, options };
};

const requireOptions = (command, options) => {
  const requiredByCommand = {
    'create-society': ['input', 'confirmDatabase'],
    validate: ['societyId', 'confirmDatabase'],
    import: ['societyId', 'invitationsOut', 'confirmDatabase'],
  };
  const allowedByCommand = {
    'create-society': new Set(['input', 'confirmDatabase']),
    validate: new Set(['societyId', 'csv', 'json', 'confirmDatabase']),
    import: new Set([
      'societyId',
      'csv',
      'json',
      'invitationsOut',
      'confirmDatabase',
      'confirmCommitteeRoleWarnings',
    ]),
  };

  const unknown = Object.keys(options).filter(
    (option) => !allowedByCommand[command].has(option)
  );
  if (unknown.length) throw new Error(`Unsupported option "${unknown[0]}".`);
  const missing = requiredByCommand[command].filter(
    (option) => options[option] === undefined || options[option] === ''
  );
  if (missing.length) {
    throw new Error(
      `Missing required options: ${missing.map((option) => `--${option.replace(/[A-Z]/g, (letter) => `-${letter.toLowerCase()}`)}`).join(', ')}`
    );
  }
  if (command !== 'create-society' && Boolean(options.csv) === Boolean(options.json)) {
    throw new Error('Provide exactly one of --csv or --json.');
  }
};

const runGuard = (guard, request) =>
  new Promise((resolve) => guard(request, {}, resolve));

const readRecordsFile = async ({ inputPath, format, fsApi }) => {
  const resolvedPath = path.resolve(inputPath);
  const stats = await fsApi.stat(resolvedPath);
  if (!stats.isFile() || stats.size > 1_000_000) {
    throw new Error('Resident input must be a regular file no larger than 1 MB.');
  }
  const input = await fsApi.readFile(resolvedPath, 'utf8');
  return {
    resolvedPath,
    csvText: format === 'json' ? jsonResidentsToCsv(input) : input,
  };
};

const formatPreview = (preview) => ({
  valid: preview.valid,
  totalRows: preview.totalRows,
  validRows: preview.validRows.length,
  errors: preview.errors,
  warnings: preview.warnings,
});

const runCli = async (
  argv,
  {
    fsApi = fs,
    output = (message) => console.log(message),
    connect = connectDB,
    disconnect = () => mongoose.disconnect(),
    service = adminService,
    UserModel = User,
    mongooseApi = mongoose,
  } = {}
) => {
  const { command, options } = parseArguments(argv);
  if (command === 'help') {
    output(USAGE);
    return { exitCode: 0 };
  }
  requireOptions(command, options);

  if (process.env.MONGODB_DB_NAME !== 'test') {
    throw new Error('Onboarding CLI is restricted to MONGODB_DB_NAME=test.');
  }
  if (options.confirmDatabase !== 'test') {
    throw new Error('Pass --confirm-database test to confirm the target database.');
  }
  if (!process.env.MONGODB_URI) {
    throw new Error('MONGODB_URI must be configured in the backend environment.');
  }
  if (process.env.RESIDENT_ONBOARDING_ENABLED !== 'true') {
    throw new Error(
      'Resident onboarding is disabled; apply the approved migration before enabling it.'
    );
  }
  const actorId = process.env.PLATFORM_ADMIN_USER_ID;
  if (!mongooseApi.Types.ObjectId.isValid(actorId || '')) {
    throw new Error('PLATFORM_ADMIN_USER_ID must be a valid user ID.');
  }

  await connect({ exitOnFailure: false, autoIndex: false, autoCreate: false });
  try {
    const platformAdminError = await runGuard(requirePlatformAdmin, {
      user: { id: actorId },
    });
    if (platformAdminError) throw platformAdminError;
    const onboardingError = await runGuard(requireResidentOnboardingEnabled, {});
    if (onboardingError) throw onboardingError;

    const actor = await UserModel.findById(actorId);
    if (!actor || !actor.isActive) {
      throw new Error('Configured platform administrator is missing or inactive.');
    }

    if (command === 'create-society') {
      const inputPath = path.resolve(options.input);
      const stats = await fsApi.stat(inputPath);
      if (!stats.isFile() || stats.size > 64_000) {
        throw new Error('Society input must be a regular JSON file under 64 KB.');
      }
      const societyJson = await fsApi.readFile(inputPath, 'utf8');
      let societyInput;
      try {
        societyInput = JSON.parse(societyJson);
      } catch {
        throw new Error('Society input is not valid JSON.');
      }
      const society = await service.createSociety({
        actorId,
        input: validateCreateSocietyInput(societyInput),
      });
      output(
        JSON.stringify({
          created: true,
          societyId: String(society._id),
          code: society.code,
        })
      );
      return { exitCode: 0 };
    }

    const societyId = validateSocietyId(options.societyId);
    const recordsPath = options.csv || options.json;
    const { csvText, resolvedPath: csvPath } = await readRecordsFile({
      inputPath: recordsPath,
      format: options.json ? 'json' : 'csv',
      fsApi,
    });
    const preview = await service.previewFlatsCsv({ societyId, csvText });
    const previewSummary = formatPreview(preview);

    if (command === 'validate') {
      output(JSON.stringify(previewSummary, null, 2));
      return { exitCode: preview.valid ? 0 : 1 };
    }
    if (!preview.valid) {
      output(JSON.stringify(previewSummary, null, 2));
      return { exitCode: 1 };
    }
    if (
      preview.warnings.length &&
      !options.confirmCommitteeRoleWarnings
    ) {
      output(
        JSON.stringify(
          {
            ...previewSummary,
            imported: false,
            actionRequired:
              'Review warnings, then rerun import with --confirm-committee-role-warnings.',
          },
          null,
          2
        )
      );
      return { exitCode: 2 };
    }

    const invitationsPath = path.resolve(options.invitationsOut);
    if (invitationsPath === csvPath) {
      throw new Error('Invitation output path must not overwrite the CSV input.');
    }
    const invitationFile = await fsApi.open(invitationsPath, 'wx', 0o600);
    let imported = false;
    let invitationCount = 0;
    let closed = false;
    try {
      await invitationFile.chmod(0o600);
      const result = await service.importFlatsCsv({
        societyId,
        actorId,
        csvText,
        confirmCommitteeRoleWarnings:
          options.confirmCommitteeRoleWarnings === true,
      });
      if (result.requiresRoleWarningConfirmation || !result.imported) {
        await invitationFile.close();
        closed = true;
        await fsApi.unlink(invitationsPath);
        output(JSON.stringify(formatPreview(result), null, 2));
        return { exitCode: result.requiresRoleWarningConfirmation ? 2 : 1 };
      }
      imported = true;
      for (const profile of result.profiles) {
        const invitation = await service.issueResidentInvitation({
          societyId,
          profileId: profile.id,
          actorId,
        });
        const line = {
          username: invitation.username,
          wing: profile.flat?.wing,
          flatNumber: profile.flat?.flatNumber,
          assignedMembershipRole: profile.assignedMembershipRole,
          invitationCode: invitation.code,
          expiresAt: invitation.expiresAt,
        };
        await invitationFile.writeFile(`${JSON.stringify(line)}\n`, 'utf8');
        await invitationFile.sync();
        invitationCount += 1;
      }
      await invitationFile.close();
      closed = true;
      output(
        JSON.stringify({
          imported: true,
          importedFlats: result.profiles.length,
          invitationCount,
          invitationFile: invitationsPath,
          fileMode: '0600',
          warnings: result.warnings,
        })
      );
      return { exitCode: 0 };
    } catch (error) {
      if (!closed) await invitationFile.close();
      if (!imported) {
        await fsApi.unlink(invitationsPath).catch((cleanupError) => {
          error.cleanupError = cleanupError.message;
        });
      } else {
        error.partialInvitationFile = invitationsPath;
        error.generatedInvitationCount = invitationCount;
      }
      throw error;
    }
  } finally {
    await disconnect();
  }
};

if (require.main === module) {
  require('dotenv').config({
    path: path.resolve(__dirname, '../.env'),
  });
  runCli(process.argv.slice(2))
    .then(({ exitCode }) => {
      process.exitCode = exitCode;
    })
    .catch((error) => {
      const safeMessage = error.message.replace(
        process.env.MONGODB_URI || '\u0000',
        '[configured MongoDB URI]'
      ).replace(/SE-[A-HJ-NP-Z2-9]{4}-[A-HJ-NP-Z2-9]{4}/gi, '[redacted code]');
      console.error(`Onboarding CLI failed: ${safeMessage}`);
      if (error.partialInvitationFile) {
        console.error(
          `Import completed, but invitation generation was partial (${error.generatedInvitationCount} codes). Secure output: ${error.partialInvitationFile}`
        );
      }
      if (error.cleanupError) {
        console.error('Temporary invitation output cleanup also failed.');
      }
      process.exitCode = 1;
    });
}

module.exports = { USAGE, parseArguments, runCli };
