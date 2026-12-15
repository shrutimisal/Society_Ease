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
  validateSocietyActivationCodeInput,
  validateSocietyId,
} = require('../src/modules/admin/admin.validation');
const { jsonResidentsToCsv } = require('../src/modules/admin/csvImport');

const USAGE = `Usage:
  npm run onboard -- create-society --input <json-path> --confirm-database test
  npm run onboard -- set-activation-code --society-id <id> (--input <json-path> | --disable) --confirm-database test
  npm run onboard -- validate --society-id <id> (--csv <csv-path> | --json <json-path>) --confirm-database test
  npm run onboard -- import --society-id <id> (--csv <csv-path> | --json <json-path>) --confirm-database test [--confirm-committee-role-warnings]

The CLI only operates on MONGODB_DB_NAME=test and requires an active allowlisted
PLATFORM_ADMIN_USER_ID plus RESIDENT_ONBOARDING_ENABLED=true.`;

const OPTION_NAMES = new Map([
  ['--input', 'input'],
  ['--society-id', 'societyId'],
  ['--csv', 'csv'],
  ['--json', 'json'],
  ['--disable', 'disable'],
  ['--confirm-database', 'confirmDatabase'],
  ['--confirm-committee-role-warnings', 'confirmCommitteeRoleWarnings'],
  ['--help', 'help'],
]);

const parseArguments = (argv) => {
  const [command, ...tokens] = argv;
  if (!command || command === '--help' || command === '-h') {
    return { command: 'help', options: {} };
  }
  if (!['create-society', 'set-activation-code', 'validate', 'import'].includes(command)) {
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
    if (option === 'confirmCommitteeRoleWarnings' || option === 'disable') {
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
    'set-activation-code': ['societyId', 'confirmDatabase'],
    validate: ['societyId', 'confirmDatabase'],
    import: ['societyId', 'confirmDatabase'],
  };
  const allowedByCommand = {
    'create-society': new Set(['input', 'confirmDatabase']),
    'set-activation-code': new Set([
      'societyId',
      'input',
      'disable',
      'confirmDatabase',
    ]),
    validate: new Set(['societyId', 'csv', 'json', 'confirmDatabase']),
    import: new Set([
      'societyId',
      'csv',
      'json',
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
  if (command === 'set-activation-code' && Boolean(options.input) === Boolean(options.disable)) {
    throw new Error('Provide exactly one of --input or --disable.');
  }
  if ((command === 'validate' || command === 'import') && Boolean(options.csv) === Boolean(options.json)) {
    throw new Error('Provide exactly one of --csv or --json.');
  }
};

const runGuard = (guard, request) =>
  new Promise((resolve) => guard(request, {}, resolve));

const readJsonFile = async ({ inputPath, label, fsApi }) => {
  const resolvedPath = path.resolve(inputPath);
  const stats = await fsApi.stat(resolvedPath);
  if (!stats.isFile() || stats.size > 64_000) {
    throw new Error(`${label} must be a regular JSON file under 64 KB.`);
  }
  const rawJson = await fsApi.readFile(resolvedPath, 'utf8');
  try {
    return JSON.parse(rawJson);
  } catch {
    throw new Error(`${label} is not valid JSON.`);
  }
};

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
      const societyInput = await readJsonFile({
        inputPath: options.input,
        label: 'Society input',
        fsApi,
      });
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

    if (command === 'set-activation-code') {
      const rawInput = options.disable
        ? { activationCodeEnabled: false }
        : await readJsonFile({
            inputPath: options.input,
            label: 'Activation code input',
            fsApi,
          });
      const result = await service.updateSocietyActivationCode({
        societyId: validateSocietyId(options.societyId),
        actorId,
        input: validateSocietyActivationCodeInput(rawInput),
      });
      output(
        JSON.stringify({
          updated: true,
          ...result,
        })
      );
      return { exitCode: 0 };
    }

    const societyId = validateSocietyId(options.societyId);
    const recordsPath = options.csv || options.json;
    const { csvText } = await readRecordsFile({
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

    const result = await service.importFlatsCsv({
      societyId,
      actorId,
      csvText,
      confirmCommitteeRoleWarnings:
        options.confirmCommitteeRoleWarnings === true,
    });
    if (result.requiresRoleWarningConfirmation || !result.imported) {
      output(JSON.stringify(formatPreview(result), null, 2));
      return { exitCode: result.requiresRoleWarningConfirmation ? 2 : 1 };
    }
    output(
      JSON.stringify({
        imported: true,
        importedFlats: result.profiles.length,
        warnings: result.warnings,
      })
    );
    return { exitCode: 0 };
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
      process.exitCode = 1;
    });
}

module.exports = { USAGE, parseArguments, runCli };
