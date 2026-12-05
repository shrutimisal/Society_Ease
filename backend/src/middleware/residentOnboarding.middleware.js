const AppError = require('../utils/appError');

const requireResidentOnboardingEnabled = (req, res, next) => {
  if (process.env.RESIDENT_ONBOARDING_ENABLED !== 'true') {
    return next(
      new AppError(
        'Resident onboarding is disabled until its database migration is approved and applied',
        503
      )
    );
  }
  return next();
};

module.exports = { requireResidentOnboardingEnabled };
