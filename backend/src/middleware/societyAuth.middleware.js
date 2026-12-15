const mongoose = require('mongoose');
const AppError = require('../utils/appError');
const Society = require('../modules/societies/society.model');
const Membership = require('../modules/memberships/membership.model');
const {
  toSocietyDTO,
  toMembershipDTO,
} = require('../modules/societies/society.dto');
const {
  getDashboardPermissions,
  isDashboardCapableRole,
} = require('../modules/memberships/membership.roles');

/**
 * Middleware requiring that the authenticated user holds an ACTIVE membership
 * in the requested :societyId (never trusting client-supplied role or userId).
 */
const requireActiveMembership = (paramName = 'societyId') => {
  return async (req, res, next) => {
    try {
      if (!req.user || !req.user.id) {
        throw new AppError('Authentication is required', 401);
      }

      const societyId = req.params[paramName];
      if (!societyId || !mongoose.Types.ObjectId.isValid(societyId)) {
        throw new AppError('Invalid society identifier', 400);
      }

      const society = await Society.findById(societyId);
      if (!society || !society.isActive) {
        throw new AppError('Society not found or inactive', 404);
      }

      const membership = await Membership.findOne({
        user: req.user.id,
        society: societyId,
      });

      if (!membership) {
        throw new AppError('Access denied: not a member of this society', 403);
      }

      if (membership.status !== 'active') {
        throw new AppError(
          `Access denied: membership status is "${membership.status}". Active membership is required`,
          403
        );
      }

      req.societyId = String(society._id);
      req.society = toSocietyDTO(society);
      req.membership = toMembershipDTO(membership);

      next();
    } catch (error) {
      next(error);
    }
  };
};

/**
 * Middleware requiring that the verified active society membership matches
 * one of the allowed server-resolved roles.
 */
const requireRole = (...allowedRoles) => {
  return (req, res, next) => {
    try {
      const membership = req.effectiveMembership || req.membership;
      if (!membership || membership.status !== 'active') {
        throw new AppError('Active society membership is required', 403);
      }

      const permitted = req.effectiveMembership
        ? allowedRoles.includes(membership.role)
        : (Array.isArray(membership.roles)
            ? membership.roles
            : [membership.role]
          ).some((role) => allowedRoles.includes(role));
      if (!permitted) {
        throw new AppError(
          `Insufficient permissions. Required role: ${allowedRoles.join(' or ')}`,
          403
        );
      }

      next();
    } catch (error) {
      next(error);
    }
  };
};

const resolveMembershipRole = ({ required = false, dashboardOnly = false } = {}) => {
  return (req, res, next) => {
    try {
      if (!req.membership || req.membership.status !== 'active') {
        throw new AppError('Active society membership is required', 403);
      }

      const selectedRole = req.query.role;
      if (selectedRole === undefined && required) {
        throw new AppError('A selected role is required', 400);
      }
      if (
        selectedRole !== undefined &&
        (typeof selectedRole !== 'string' || selectedRole.trim() === '')
      ) {
        throw new AppError(
          'A selected role must be a single non-empty string',
          400
        );
      }

      const role = selectedRole === undefined
        ? req.membership.role
        : selectedRole.trim().toLowerCase();
      const membershipRoles = Array.isArray(req.membership.roles)
        ? req.membership.roles
        : [req.membership.role];
      if (!membershipRoles.includes(role)) {
        throw new AppError(
          'Access denied: the selected role is not assigned to this membership',
          403
        );
      }
      if (role === 'shop_owner' && membershipRoles.includes('resident')) {
        throw new AppError(
          'Access denied: residents with shops must use their Resident role',
          403
        );
      }
      if (
        dashboardOnly &&
        (!isDashboardCapableRole(role) ||
          !getDashboardPermissions(membershipRoles).includes(role))
      ) {
        throw new AppError(
          'Access denied: the selected role cannot access a finance dashboard',
          403
        );
      }

      req.effectiveMembership = Object.freeze({ ...req.membership, role });
      if (dashboardOnly) req.dashboardMembership = req.effectiveMembership;
      next();
    } catch (error) {
      next(error);
    }
  };
};

const resolveSelectedRole = resolveMembershipRole({ required: true });
const resolveDashboardRole = resolveMembershipRole({
  required: true,
  dashboardOnly: true,
});

/**
 * Middleware enforcing strict society-level data isolation.
 * Rejects mismatched society identifiers in request body/query and binds req.societyScope.
 */
const requireSocietyScope = (req, res, next) => {
  try {
    if (!req.societyId || !req.membership) {
      throw new AppError('Active society context is required', 403);
    }

    const bodySocietyId =
      req.body && typeof req.body === 'object'
        ? req.body.societyId || req.body.society
        : undefined;
    const querySocietyId =
      req.query && typeof req.query === 'object'
        ? req.query.societyId || req.query.society
        : undefined;

    if (
      bodySocietyId !== undefined &&
      String(bodySocietyId) !== String(req.societyId)
    ) {
      throw new AppError(
        'Society scope violation: request payload society does not match route context',
        403
      );
    }

    if (
      querySocietyId !== undefined &&
      String(querySocietyId) !== String(req.societyId)
    ) {
      throw new AppError(
        'Society scope violation: query society does not match route context',
        403
      );
    }

    req.societyScope = Object.freeze({
      society: req.societyId,
    });

    next();
  } catch (error) {
    next(error);
  }
};

module.exports = {
  requireActiveMembership,
  requireRole,
  resolveSelectedRole,
  resolveDashboardRole,
  requireSocietyScope,
};
