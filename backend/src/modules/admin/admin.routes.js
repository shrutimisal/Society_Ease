const express = require('express');
const { requireAuth } = require('../../middleware/auth.middleware');
const { requirePlatformAdmin } = require('../../middleware/platformAdmin.middleware');
const { authGeneralRateLimiter } = require('../../middleware/rateLimit.middleware');
const {
  requireResidentOnboardingEnabled,
} = require('../../middleware/residentOnboarding.middleware');
const adminController = require('./admin.controller');

const router = express.Router();

router.use(
  authGeneralRateLimiter,
  requireAuth,
  requirePlatformAdmin,
  requireResidentOnboardingEnabled
);

router.post('/societies', adminController.createSociety);
router.post(
  '/societies/:societyId/flats/import/validate',
  adminController.previewFlats
);
router.post(
  '/societies/:societyId/flats/import',
  adminController.importFlats
);
router.get(
  '/societies/:societyId/resident-accounts',
  adminController.listResidentAccounts
);
router.post(
  '/societies/:societyId/resident-accounts/:profileId/invitations',
  adminController.issueInvitation
);
router.delete(
  '/societies/:societyId/resident-accounts/:profileId/invitations',
  adminController.revokeInvitation
);
router.patch(
  '/societies/:societyId/resident-accounts/:profileId/username',
  adminController.correctUsername
);

module.exports = router;
