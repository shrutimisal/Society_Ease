const mongoose = require('mongoose');
const AppError = require('../../utils/appError');
const { USERNAME_REGEX } = require('../auth/auth.validation');
const {
  ACTIVATION_CODE_PATTERN,
  normalizeActivationCode,
  hashActivationCode,
} = require('../societies/activationCode.utils');

const ensurePlainObject = (body) => {
  if (!body || typeof body !== 'object' || Array.isArray(body)) {
    throw new AppError('Request body must be a JSON object', 400);
  }
};

const requiredString = (value, label, maxLength) => {
  if (
    typeof value !== 'string' ||
    value.trim().length === 0 ||
    value.trim().length > maxLength
  ) {
    throw new AppError(`${label} is required and must be at most ${maxLength} characters`, 400);
  }
  return value.trim();
};

const parseActivationCodeFields = (body, { allowEmptyCode = false } = {}) => {
  if (
    body.activationCodeEnabled !== undefined &&
    typeof body.activationCodeEnabled !== 'boolean'
  ) {
    throw new AppError('activationCodeEnabled must be a boolean', 400);
  }

  const hasCode =
    body.activationCode !== undefined &&
    body.activationCode !== null &&
    body.activationCode !== '';

  if (body.activationCode !== undefined && !hasCode && !allowEmptyCode) {
    throw new AppError('A valid society activation code is required', 400);
  }

  if (hasCode) {
    const normalizedCode = normalizeActivationCode(body.activationCode);
    if (!ACTIVATION_CODE_PATTERN.test(normalizedCode)) {
      throw new AppError('A valid society activation code is required', 400);
    }
    return {
      activationCodeHash: hashActivationCode(normalizedCode),
      activationCodeEnabled:
        body.activationCodeEnabled === undefined
          ? true
          : body.activationCodeEnabled,
    };
  }

  if (allowEmptyCode) {
    if (body.activationCodeEnabled === true) {
      throw new AppError(
        'activationCode must be provided before enabling society activation',
        400
      );
    }
    return {
      activationCodeHash: null,
      activationCodeEnabled: false,
    };
  }

  return {
    ...(body.activationCodeEnabled !== undefined
      ? { activationCodeEnabled: body.activationCodeEnabled }
      : {}),
  };
};

const validateSocietyActivationCodeInput = (body) => {
  ensurePlainObject(body);
  const allowedFields = new Set(['activationCode', 'activationCodeEnabled']);
  const unknownField = Object.keys(body).find((field) => !allowedFields.has(field));
  if (unknownField) {
    throw new AppError(`Field "${unknownField}" is not allowed`, 400);
  }
  if (
    body.activationCode === undefined &&
    body.activationCodeEnabled === undefined
  ) {
    throw new AppError(
      'Provide activationCode and/or activationCodeEnabled',
      400
    );
  }
  return parseActivationCodeFields(body, { allowEmptyCode: false });
};

const validateCreateSocietyInput = (body) => {
  ensurePlainObject(body);
  if (!Array.isArray(body.wings) || body.wings.length === 0) {
    throw new AppError('At least one society wing must be configured', 400);
  }
  const wings = body.wings.map((wing) => requiredString(wing, 'Wing', 20));
  const normalizedWings = wings.map((wing) => wing.toUpperCase());
  if (new Set(normalizedWings).size !== wings.length) {
    throw new AppError('Society wings must be unique', 400);
  }
  const code = requiredString(body.code, 'Society code', 12).toUpperCase();
  if (!/^[A-Z0-9]{2,12}$/.test(code)) {
    throw new AppError('Society code must contain 2-12 letters or numbers', 400);
  }

  return {
    name: requiredString(body.name, 'Society name', 120),
    code,
    wings,
    totalWings: wings.length,
    totalFlats:
      body.totalFlats === undefined ? 0 : (() => {
        if (!Number.isInteger(body.totalFlats) || body.totalFlats < 0) {
          throw new AppError('totalFlats must be a non-negative integer', 400);
        }
        return body.totalFlats;
      })(),
    address: requiredString(body.address, 'Address', 200),
    city: requiredString(body.city, 'City', 100),
    state: requiredString(body.state, 'State', 100),
    pincode: requiredString(body.pincode, 'Pincode', 20),
    registrationNumber:
      body.registrationNumber === undefined || body.registrationNumber === ''
        ? null
        : requiredString(body.registrationNumber, 'Registration number', 100),
    ...parseActivationCodeFields(body, { allowEmptyCode: true }),
  };
};

const validateSocietyId = (value) => {
  if (!mongoose.Types.ObjectId.isValid(value)) {
    throw new AppError('Invalid society identifier', 400);
  }
  return String(value);
};

const validateProfileId = (value) => {
  if (!mongoose.Types.ObjectId.isValid(value)) {
    throw new AppError('Invalid resident profile identifier', 400);
  }
  return String(value);
};

const validateCsvInput = (body) => {
  ensurePlainObject(body);
  if (typeof body.csv !== 'string') {
    throw new AppError('CSV content is required', 400);
  }
  return body.csv;
};

const validateImportCsvInput = (body) => {
  ensurePlainObject(body);
  const allowedFields = new Set(['csv', 'confirmCommitteeRoleWarnings']);
  if (Object.keys(body).some((field) => !allowedFields.has(field))) {
    throw new AppError('Import accepts only CSV content and role-warning confirmation', 400);
  }
  const csv = validateCsvInput(body);
  const confirmCommitteeRoleWarnings = body.confirmCommitteeRoleWarnings;
  if (
    confirmCommitteeRoleWarnings !== undefined &&
    typeof confirmCommitteeRoleWarnings !== 'boolean'
  ) {
    throw new AppError('Role-warning confirmation must be a boolean', 400);
  }
  return {
    csv,
    confirmCommitteeRoleWarnings: confirmCommitteeRoleWarnings === true,
  };
};

const validateUsernameInput = (body) => {
  ensurePlainObject(body);
  const username =
    typeof body.username === 'string' ? body.username.trim().toUpperCase() : '';
  if (!USERNAME_REGEX.test(username)) {
    throw new AppError('A valid username is required', 400);
  }
  return username;
};

const validateShopInput = (body) => {
  ensurePlainObject(body);
  const allowed = new Set([
    'shopNumber',
    'shopName',
    'isActive',
    'existingUsername',
    'ownerName',
    'contactEmail',
    'contactPhone',
    'assignedMembershipRole',
  ]);
  const unknown = Object.keys(body).find((key) => !allowed.has(key));
  if (unknown) {
    throw new AppError(`Field "${unknown}" is not allowed`, 400);
  }
  const shopNumber = requiredString(body.shopNumber, 'Shop number', 30);
  const shopName = requiredString(body.shopName, 'Shop name', 100);
  const result = {
    shopNumber,
    shopName,
    isActive: body.isActive === undefined ? true : Boolean(body.isActive),
  };

  if (body.existingUsername !== undefined && body.existingUsername !== null) {
    const existingUsername =
      typeof body.existingUsername === 'string'
        ? body.existingUsername.trim().toUpperCase()
        : '';
    if (!USERNAME_REGEX.test(existingUsername)) {
      throw new AppError('A valid existingUsername is required', 400);
    }
    result.existingUsername = existingUsername;
  }

  if (body.ownerName !== undefined && body.ownerName !== null) {
    result.ownerName = requiredString(body.ownerName, 'Owner name', 100);
  }

  if (body.contactEmail !== undefined && body.contactEmail !== null) {
    if (
      typeof body.contactEmail !== 'string' ||
      !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(body.contactEmail.trim())
    ) {
      throw new AppError('contactEmail is invalid', 400);
    }
    result.contactEmail = body.contactEmail.trim().toLowerCase();
  }

  if (body.contactPhone !== undefined && body.contactPhone !== null) {
    if (
      typeof body.contactPhone !== 'string' ||
      !/^[+\d\s()-]{7,20}$/.test(body.contactPhone.trim())
    ) {
      throw new AppError('contactPhone is invalid', 400);
    }
    result.contactPhone = body.contactPhone.trim();
  }

  if (body.assignedMembershipRole !== undefined) {
    if (
      !['shop_owner', 'treasurer', 'secretary'].includes(
        body.assignedMembershipRole
      )
    ) {
      throw new AppError(
        'assignedMembershipRole must be shop_owner, treasurer, or secretary',
        400
      );
    }
    result.assignedMembershipRole = body.assignedMembershipRole;
  }

  return result;
};

module.exports = {
  validateCreateSocietyInput,
  validateSocietyActivationCodeInput,
  validateSocietyId,
  validateProfileId,
  validateCsvInput,
  validateImportCsvInput,
  validateUsernameInput,
  validateShopInput,
};
