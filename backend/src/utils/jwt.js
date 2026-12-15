const crypto = require('crypto');
const jwt = require('jsonwebtoken');
const AppError = require('./appError');

const JWT_ALGORITHM = 'HS256';
const JWT_ISSUER = 'society-ease-api';
const DEFAULT_ACCESS_EXPIRES_IN = '15m';

const getJwtSecret = () => {
  const secret = process.env.JWT_SECRET;
  if (!secret || secret.trim().length < 32) {
    throw new AppError(
      'JWT_SECRET environment variable must be configured with at least 32 characters',
      500
    );
  }
  return secret;
};

/**
 * Signs a short-lived JWT access token containing only identity and revocation metadata.
 * Authorization roles and society memberships are always resolved server-side from MongoDB.
 * @param {string} userId
 * @returns {{ token: string, jti: string, expiresIn: string, expiresAt: number }}
 */
const signAccessToken = (userId) => {
  const secret = getJwtSecret();
  const jti = crypto.randomUUID();
  const expiresIn = process.env.JWT_EXPIRES_IN || DEFAULT_ACCESS_EXPIRES_IN;

  const token = jwt.sign(
    {
      sub: String(userId),
      jti,
      type: 'access',
    },
    secret,
    {
      algorithm: JWT_ALGORITHM,
      issuer: JWT_ISSUER,
      expiresIn,
    }
  );

  const decoded = jwt.decode(token);
  return {
    token,
    jti,
    expiresIn,
    expiresAt: decoded.exp,
  };
};

/**
 * Verifies a JWT and ensures its token type matches expectation.
 * @param {string} token
 * @param {'access'} expectedType
 * @returns {object}
 */
const verifyJwtToken = (token, expectedType) => {
  const secret = getJwtSecret();

  let decoded;
  try {
    decoded = jwt.verify(token, secret, {
      algorithms: [JWT_ALGORITHM],
      issuer: JWT_ISSUER,
    });
  } catch (error) {
    if (error.name === 'TokenExpiredError') {
      throw new AppError('Authentication token has expired', 401);
    }
    throw new AppError('Invalid authentication token', 401);
  }

  if (!decoded || decoded.type !== expectedType) {
    throw new AppError('Invalid token type', 401);
  }

  return decoded;
};

module.exports = {
  JWT_ALGORITHM,
  JWT_ISSUER,
  signAccessToken,
  verifyJwtToken,
};
