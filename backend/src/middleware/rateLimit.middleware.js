const rateLimit = require('express-rate-limit');

const createAuthRateLimiter = ({
  windowMs = 15 * 60 * 1000,
  limit = 20,
  message = 'Too many authentication attempts. Please try again later.',
} = {}) =>
  rateLimit({
    windowMs,
    limit,
    standardHeaders: 'draft-7',
    legacyHeaders: false,
    handler: (req, res) => {
      res.status(429).json({
        success: false,
        message,
      });
    },
  });

const authStrictRateLimiter = createAuthRateLimiter({
  windowMs: 15 * 60 * 1000,
  limit: Number(process.env.AUTH_RATE_LIMIT_MAX) || 20,
  message: 'Too many authentication attempts. Please try again later.',
});

const authGeneralRateLimiter = createAuthRateLimiter({
  windowMs: 15 * 60 * 1000,
  limit: Number(process.env.AUTH_GENERAL_RATE_LIMIT_MAX) || 100,
  message: 'Too many requests to authentication endpoints. Please try again later.',
});

module.exports = {
  createAuthRateLimiter,
  authStrictRateLimiter,
  authGeneralRateLimiter,
};
