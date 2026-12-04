const express = require('express');
const { requireAuth } = require('../../middleware/auth.middleware');
const {
  requireActiveMembership,
  requireRole,
  requireSocietyScope,
} = require('../../middleware/societyAuth.middleware');
const societyController = require('./society.controller');
const financeRoutes = require('../finance/finance.routes');

const router = express.Router();

// Authenticated user's societies across all memberships
router.get('/', requireAuth, societyController.listMySocieties);

// Active membership details for the requested society
router.get(
  '/:societyId/membership',
  requireAuth,
  requireActiveMembership('societyId'),
  requireSocietyScope,
  societyController.getMySocietyMembership
);

// Invite a member (existing user or unregistered email) — admin only
router.post(
  '/:societyId/members/invitations',
  requireAuth,
  requireActiveMembership('societyId'),
  requireSocietyScope,
  requireRole('admin'),
  societyController.inviteMember
);

// List society members — officers only (admin, secretary, treasurer)
router.get(
  '/:societyId/members',
  requireAuth,
  requireActiveMembership('societyId'),
  requireSocietyScope,
  requireRole('admin', 'secretary', 'treasurer'),
  societyController.listMembers
);

// Activate/suspend a member or assign/update role/flat — admin only
router.patch(
  '/:societyId/members/:membershipId',
  requireAuth,
  requireActiveMembership('societyId'),
  requireSocietyScope,
  requireRole('admin'),
  societyController.updateMember
);

router.use(
  '/:societyId',
  requireAuth,
  requireActiveMembership('societyId'),
  requireSocietyScope,
  financeRoutes
);

module.exports = router;
