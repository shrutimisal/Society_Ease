const mongoose = require('mongoose');
const AppError = require('../../utils/appError');
const { normalizeMembershipRoles } = require('../memberships/membership.roles');

const VALID_ROLES = ['resident', 'shop_owner', 'treasurer', 'secretary', 'admin'];
const VALID_STATUSES = ['invited', 'active', 'suspended'];

const ensurePlainObject = (body) => {
  if (!body || typeof body !== 'object' || Array.isArray(body)) {
    throw new AppError('Request body must be a JSON object', 400);
  }
};

const validateShopIds = (shopIds) => {
  if (!Array.isArray(shopIds)) {
    throw new AppError('shopIds must be an array of valid shop IDs', 400);
  }
  const seen = new Set();
  const normalized = [];
  for (const shopId of shopIds) {
    if (!mongoose.Types.ObjectId.isValid(shopId)) {
      throw new AppError('Invalid shopId format in shopIds', 400);
    }
    const idStr = String(shopId);
    if (!seen.has(idStr)) {
      seen.add(idStr);
      normalized.push(idStr);
    }
  }
  return normalized;
};

const validateUpdateMemberInput = (body) => {
  ensurePlainObject(body);

  for (const immutableField of [
    'user',
    'userId',
    'society',
    'societyId',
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

  const { status, role, roles, flatId, shopIds } = body;
  if (
    status === undefined &&
    role === undefined &&
    roles === undefined &&
    flatId === undefined &&
    shopIds === undefined
  ) {
    throw new AppError(
      'At least one of status, role, roles, flatId, or shopIds must be provided',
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

  if (shopIds !== undefined) {
    result.shopIds = validateShopIds(shopIds);
  }

  const candidateRoles =
    result.role !== undefined || result.roles !== undefined
      ? normalizeMembershipRoles(
          result.role || result.roles[0],
          result.roles || [result.role]
        )
      : [];
  const hasExplicitShopOnly =
    candidateRoles.includes('shop_owner') &&
    !candidateRoles.includes('resident');

  if (result.flatId && hasExplicitShopOnly) {
    throw new AppError(
      'Shop-only memberships without the resident role cannot retain a flat association',
      400
    );
  }
  if (
    result.shopIds !== undefined &&
    result.shopIds.length === 0 &&
    candidateRoles.includes('shop_owner')
  ) {
    throw new AppError(
      'Memberships with the shop_owner role must be assigned at least one shop',
      400
    );
  }
  if (
    result.flatId === null &&
    ((result.shopIds && result.shopIds.length > 0 && candidateRoles.includes('resident')) ||
      result.role === 'resident' ||
      (candidateRoles.includes('resident') &&
        !candidateRoles.some((r) => ['treasurer', 'secretary', 'admin'].includes(r))))
  ) {
    throw new AppError(
      'Resident membership requires a valid residential flat',
      400
    );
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
  validateUpdateMemberInput,
  validateMemberListQuery,
};
