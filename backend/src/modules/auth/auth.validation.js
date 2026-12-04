const mongoose = require('mongoose');
const AppError = require('../../utils/appError');

const EMAIL_REGEX = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const PHONE_REGEX = /^[+\d\s()-]{7,20}$/;
const PASSWORD_COMPLEXITY_REGEX = /^(?=.*[A-Za-z])(?=.*\d).{8,128}$/;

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

  const { fullName, email, phone, password, societyId, flatId, invitationToken } =
    body;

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
    if (societyId !== undefined || flatId !== undefined) {
      throw new AppError(
        'Cannot specify societyId or flatId alongside an invitationToken',
        400
      );
    }
  }

  if (societyId !== undefined && !mongoose.Types.ObjectId.isValid(societyId)) {
    throw new AppError('Invalid societyId format', 400);
  }

  if (flatId !== undefined) {
    if (!societyId) {
      throw new AppError('flatId requires a valid societyId', 400);
    }
    if (!mongoose.Types.ObjectId.isValid(flatId)) {
      throw new AppError('Invalid flatId format', 400);
    }
  }

  return {
    fullName: fullName.trim(),
    email: email.trim().toLowerCase(),
    phone: phone.trim(),
    password,
    societyId: societyId ? String(societyId) : null,
    flatId: flatId ? String(flatId) : null,
    invitationToken: invitationToken ? invitationToken.trim() : null,
  };
};

const validateLoginInput = (body) => {
  ensurePlainObject(body);

  const { email, password } = body;

  if (typeof email !== 'string' || !EMAIL_REGEX.test(email.trim())) {
    throw new AppError('A valid email address is required', 400);
  }

  if (typeof password !== 'string' || password.length === 0) {
    throw new AppError('Password is required', 400);
  }

  return {
    email: email.trim().toLowerCase(),
    password,
  };
};

module.exports = {
  EMAIL_REGEX,
  validateRegisterInput,
  validateLoginInput,
};
