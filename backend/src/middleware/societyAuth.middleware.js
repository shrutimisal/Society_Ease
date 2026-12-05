const mongoose = require('mongoose');
const AppError = require('../utils/appError');
const Society = require('../modules/societies/society.model');
const Membership = require('../modules/memberships/membership.model');
const {
  toSocietyDTO,
  toMembershipDTO,
} = require('../modules/societies/society.dto');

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
      if (!req.membership || req.membership.status !== 'active') {
        throw new AppError('Active society membership is required', 403);
      }

      const membershipRoles = Array.isArray(req.membership.roles)
        ? req.membership.roles
        : [req.membership.role];
      if (!allowedRoles.some((role) => membershipRoles.includes(role))) {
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
  requireSocietyScope,
};
