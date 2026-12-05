const AppError = require('../utils/appError');

const requirePlatformAdmin = (req, res, next) => {
  const allowedUserIds = (process.env.PLATFORM_ADMIN_USER_IDS || '')
    .split(',')
    .map((value) => value.trim())
    .filter(Boolean);

  if (!allowedUserIds.length) {
    return next(new AppError('Platform administrator access is not configured', 403));
  }
  if (!req.user || !allowedUserIds.includes(String(req.user.id))) {
    return next(new AppError('Platform administrator access is required', 403));
  }
  return next();
};

module.exports = { requirePlatformAdmin };
