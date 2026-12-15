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
router.patch(
  '/societies/:societyId/activation-code',
  adminController.updateSocietyActivationCode
);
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
router.patch(
  '/societies/:societyId/resident-accounts/:profileId/username',
  adminController.correctUsername
);
router.post(
  '/societies/:societyId/shops',
  adminController.createShop
);
router.post(
  '/societies/:societyId/shops/import/validate',
  adminController.previewShops
);
router.post(
  '/societies/:societyId/shops/import',
  adminController.importShops
);
router.get(
  '/societies/:societyId/shop-accounts',
  adminController.listShopAccounts
);
router.patch(
  '/societies/:societyId/shop-accounts/:profileId/username',
  adminController.correctShopUsername
);

module.exports = router;
