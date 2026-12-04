const AppError = require('../utils/appError');
const { verifyJwtToken } = require('../utils/jwt');
const User = require('../modules/users/user.model');
const { toUserDTO } = require('../modules/auth/auth.dto');
const { isTokenRevoked } = require('../modules/auth/tokenBlacklist.service');

/**
 * Extracts bearer token from Authorization header.
 * @param {string|undefined} authHeader
 * @returns {string|null}
 */
const extractBearerToken = (authHeader) => {
  if (!authHeader || typeof authHeader !== 'string') {
    return null;
  }
  const parts = authHeader.trim().split(/\s+/);
  if (parts.length !== 2 || parts[0].toLowerCase() !== 'bearer') {
    return null;
  }
  return parts[1] || null;
};

/**
 * Middleware requiring a valid, non-revoked JWT access token and active User account.
 */
const requireAuth = async (req, res, next) => {
  try {
    const token = extractBearerToken(req.headers.authorization);
    if (!token) {
      throw new AppError('Authentication token is required', 401);
    }

    const decoded = verifyJwtToken(token, 'access');
    if (!decoded.sub || !decoded.jti) {
      throw new AppError('Malformed authentication token payload', 401);
    }

    if (isTokenRevoked(decoded.jti)) {
      throw new AppError('Authentication token has been revoked', 401);
    }

    const user = await User.findById(decoded.sub);
    if (!user) {
      throw new AppError('User account no longer exists', 401);
    }

    if (!user.isActive) {
      throw new AppError('User account is deactivated', 403);
    }

    req.user = toUserDTO(user);
    req.auth = Object.freeze({
      userId: req.user.id,
      jti: decoded.jti,
      exp: decoded.exp,
    });

    next();
  } catch (error) {
    next(error);
  }
};

module.exports = {
  requireAuth,
  extractBearerToken,
};
