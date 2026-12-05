const mongoose = require('mongoose');
const AppError = require('../../utils/appError');
const { USERNAME_REGEX } = require('../auth/auth.validation');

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

module.exports = {
  validateCreateSocietyInput,
  validateSocietyId,
  validateProfileId,
  validateCsvInput,
  validateImportCsvInput,
  validateUsernameInput,
};
