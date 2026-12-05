const AppError = require('../../utils/appError');

const EMAIL_REGEX = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const PHONE_REGEX = /^[+\d\s()-]{7,20}$/;
const PASSWORD_COMPLEXITY_REGEX = /^(?=.*[A-Za-z])(?=.*\d).{8,128}$/;
const USERNAME_REGEX = /^[A-Z0-9]+(?:-[A-Z0-9]+)*$/;
const INVITATION_CODE_REGEX = /^SE-[A-HJ-NP-Z2-9]{4}-[A-HJ-NP-Z2-9]{4}$/;

const FORBIDDEN_SELF_ASSIGNMENT_FIELDS = [
  'role',
  'status',
  'isActive',
  'approvedBy',
  'invitedBy',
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

  if (body.username !== undefined || body.invitationCode !== undefined) {
    const allowedFields = new Set([
      'username',
      'invitationCode',
      'password',
      'confirmPassword',
    ]);
    if (Object.keys(body).some((field) => !allowedFields.has(field))) {
      throw new AppError(
        'Resident registration accepts only the assigned username, invitation code, and password fields',
        400
      );
    }
    const username =
      typeof body.username === 'string' ? body.username.trim().toUpperCase() : '';
    const invitationCode =
      typeof body.invitationCode === 'string'
        ? body.invitationCode.trim().toUpperCase()
        : '';
    const { password, confirmPassword } = body;

    if (!USERNAME_REGEX.test(username)) {
      throw new AppError('A valid assigned username is required', 400);
    }
    if (!INVITATION_CODE_REGEX.test(invitationCode)) {
      throw new AppError('A valid invitation code is required', 400);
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
    return { mode: 'resident', username, invitationCode, password };
  }

  const { fullName, email, phone, password, invitationToken } = body;

  if (typeof fullName !== 'string' || fullName.trim().length < 2 || fullName.trim().length > 100) {
    throw new AppError(
      'Full name must be between 2 and 100 characters',
      400
    );
  }

  if (typeof email !== 'string' || !EMAIL_REGEX.test(email.trim())) {
    throw new AppError('A valid email address is required', 400);
  }

  if (typeof phone !== 'string' || !PHONE_REGEX.test(phone.trim())) {
    throw new AppError('A valid phone number (7-20 characters) is required', 400);
  }

  if (typeof password !== 'string' || !PASSWORD_COMPLEXITY_REGEX.test(password)) {
    throw new AppError(
      'Password must be 8-128 characters and include at least one letter and one number',
      400
    );
  }

  if (invitationToken !== undefined) {
    if (typeof invitationToken !== 'string' || !invitationToken.trim()) {
      throw new AppError('Invalid invitation token format', 400);
    }
    if (body.societyId !== undefined || body.flatId !== undefined) {
      throw new AppError(
        'Cannot specify societyId or flatId alongside an invitationToken',
        400
      );
    }
  } else {
    throw new AppError('A valid society invitation is required to register', 403);
  }

  return {
    fullName: fullName.trim(),
    email: email.trim().toLowerCase(),
    phone: phone.trim(),
    password,
    invitationToken: invitationToken ? invitationToken.trim() : null,
  };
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
  INVITATION_CODE_REGEX,
  validateRegisterInput,
  validateLoginInput,
};
