const mongoose = require('mongoose');
const AppError = require('../../utils/appError');
const { EMAIL_REGEX } = require('../auth/auth.validation');

const VALID_ROLES = ['resident', 'treasurer', 'secretary', 'admin'];
const VALID_STATUSES = ['invited', 'active', 'suspended'];

const ensurePlainObject = (body) => {
  if (!body || typeof body !== 'object' || Array.isArray(body)) {
    throw new AppError('Request body must be a JSON object', 400);
  }
};

const validateInviteMemberInput = (body) => {
  ensurePlainObject(body);

  if (body.status !== undefined || body.approvedBy !== undefined) {
    throw new AppError(
      'Invited memberships must start with status "invited" and cannot be pre-approved',
      403
    );
  }

  const { email, role = 'resident', flatId = null } = body;

  if (typeof email !== 'string' || !EMAIL_REGEX.test(email.trim())) {
    throw new AppError('A valid email address is required', 400);
  }

  if (typeof role !== 'string' || !VALID_ROLES.includes(role.trim())) {
    throw new AppError(
      `Role must be one of: ${VALID_ROLES.join(', ')}`,
      400
    );
  }

  if (flatId !== null && flatId !== undefined) {
    if (!mongoose.Types.ObjectId.isValid(flatId)) {
      throw new AppError('Invalid flatId format', 400);
    }
  }

  return {
    email: email.trim().toLowerCase(),
    role: role.trim(),
    flatId: flatId ? String(flatId) : null,
  };
};

const validateUpdateMemberInput = (body) => {
  ensurePlainObject(body);

  for (const immutableField of [
    'user',
    'userId',
    'society',
    'societyId',
    'invitedBy',
    'approvedBy',
    'activatedAt',
  ]) {
    if (body[immutableField] !== undefined) {
      throw new AppError(
        `Field "${immutableField}" cannot be supplied directly`,
        400
      );
    }
  }

  const { status, role, roles, flatId } = body;
  if (
    status === undefined &&
    role === undefined &&
    roles === undefined &&
    flatId === undefined
  ) {
    throw new AppError(
      'At least one of status, role, or flatId must be provided',
      400
    );
  }

  const result = {};
  if (role !== undefined && roles !== undefined) {
    throw new AppError('Provide either role or roles, not both', 400);
  }

  if (status !== undefined) {
    if (typeof status !== 'string' || !VALID_STATUSES.includes(status.trim())) {
      throw new AppError(
        `Status must be one of: ${VALID_STATUSES.join(', ')}`,
        400
      );
    }
    result.status = status.trim();
  }

  if (role !== undefined) {
    if (typeof role !== 'string' || !VALID_ROLES.includes(role.trim())) {
      throw new AppError(
        `Role must be one of: ${VALID_ROLES.join(', ')}`,
        400
      );
    }
    result.role = role.trim();
  }

  if (roles !== undefined) {
    if (
      !Array.isArray(roles) ||
      roles.length === 0 ||
      roles.some(
        (value) => typeof value !== 'string' || !VALID_ROLES.includes(value.trim())
      )
    ) {
      throw new AppError(
        `Roles must be a non-empty array containing only: ${VALID_ROLES.join(', ')}`,
        400
      );
    }
    result.roles = [...new Set(roles.map((value) => value.trim()))];
  }

  if (flatId !== undefined) {
    if (flatId !== null && !mongoose.Types.ObjectId.isValid(flatId)) {
      throw new AppError('Invalid flatId format', 400);
    }
    result.flatId = flatId ? String(flatId) : null;
  }

  return result;
};

const validateMemberListQuery = (query) => {
  const filters = {};

  if (query && query.status !== undefined) {
    if (
      typeof query.status !== 'string' ||
      !VALID_STATUSES.includes(query.status.trim())
    ) {
      throw new AppError(
        `Invalid status filter. Allowed: ${VALID_STATUSES.join(', ')}`,
        400
      );
    }
    filters.status = query.status.trim();
  }

  if (query && query.role !== undefined) {
    if (
      typeof query.role !== 'string' ||
      !VALID_ROLES.includes(query.role.trim())
    ) {
      throw new AppError(
        `Invalid role filter. Allowed: ${VALID_ROLES.join(', ')}`,
        400
      );
    }
    filters.role = query.role.trim();
  }

  return filters;
};

module.exports = {
  VALID_ROLES,
  VALID_STATUSES,
  validateInviteMemberInput,
  validateUpdateMemberInput,
  validateMemberListQuery,
};
