const AppError = require('../../utils/appError');

const EMAIL_REGEX = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const PHONE_REGEX = /^[+\d\s()-]{7,20}$/;
const PASSWORD_COMPLEXITY_REGEX = /^(?=.*[A-Za-z])(?=.*\d).{8,128}$/;
const USERNAME_REGEX = /^[A-Z0-9]+(?:-[A-Z0-9]+)*$/;
const ACTIVATION_CODE_REGEX = /^SE-[A-HJ-NP-Z2-9]{4}-[A-HJ-NP-Z2-9]{4}$/;

const FORBIDDEN_SELF_ASSIGNMENT_FIELDS = [
  'role',
  'roles',
  'status',
  'isActive',
  'approvedBy',
  'activatedAt',
];

const ensurePlainObject = (body) => {
  if (!body || typeof body !== 'object' || Array.isArray(body)) {
    throw new AppError('Request body must be a JSON object', 400);
  }
};

const validateRegisterInput = (body) => {
  ensurePlainObject(body);

  for (const field of FORBIDDEN_SELF_ASSIGNMENT_FIELDS) {
    if (body[field] !== undefined) {
      throw new AppError(
        'Self-assignment of roles or activation status is not permitted',
        403
      );
    }
  }

  if (
    body.societyId !== undefined ||
    body.society !== undefined ||
    body.flatId !== undefined ||
    body.flat !== undefined ||
    body.shopIds !== undefined ||
    body.shops !== undefined
  ) {
    throw new AppError(
      'Clients cannot specify society, flat, or shop assignments during registration',
      400
    );
  }

  const allowedFields = new Set([
    'username',
    'activationCode',
    'password',
    'confirmPassword',
  ]);
  if (Object.keys(body).some((field) => !allowedFields.has(field))) {
    throw new AppError(
      'Registration accepts only the assigned username, society activation code, and password fields',
      400
    );
  }

  const username =
    typeof body.username === 'string' ? body.username.trim().toUpperCase() : '';
  const activationCode =
    typeof body.activationCode === 'string'
      ? body.activationCode.trim().toUpperCase()
      : '';
  const { password, confirmPassword } = body;

  if (!USERNAME_REGEX.test(username)) {
    throw new AppError('A valid assigned username is required', 400);
  }
  if (!ACTIVATION_CODE_REGEX.test(activationCode)) {
    throw new AppError('A valid society activation code is required', 400);
  }
  if (
    typeof password !== 'string' ||
    !PASSWORD_COMPLEXITY_REGEX.test(password)
  ) {
    throw new AppError(
      'Password must be 8-128 characters and include at least one letter and one number',
      400
    );
  }
  if (confirmPassword !== password) {
    throw new AppError('Password and confirmation do not match', 400);
  }

  return { username, activationCode, password };
};

const validateLoginInput = (body) => {
  ensurePlainObject(body);

  const { email, username, password } = body;

  if ((email === undefined) === (username === undefined)) {
    throw new AppError('Username and password are required', 400);
  }
  if (
    username !== undefined &&
    (typeof username !== 'string' ||
      !USERNAME_REGEX.test(username.trim().toUpperCase()))
  ) {
    throw new AppError('A valid username is required', 400);
  }
  if (
    email !== undefined &&
    (typeof email !== 'string' || !EMAIL_REGEX.test(email.trim()))
  ) {
    throw new AppError('A valid email address is required', 400);
  }

  if (typeof password !== 'string' || password.length === 0) {
    throw new AppError('Password is required', 400);
  }

  return {
    ...(username !== undefined
      ? { username: username.trim().toUpperCase() }
      : { email: email.trim().toLowerCase() }),
    password,
  };
};

module.exports = {
  EMAIL_REGEX,
  USERNAME_REGEX,
  ACTIVATION_CODE_REGEX,
  validateRegisterInput,
  validateLoginInput,
};
