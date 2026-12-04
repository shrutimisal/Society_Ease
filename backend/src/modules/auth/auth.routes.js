const express = require('express');
const { requireAuth } = require('../../middleware/auth.middleware');
const {
  authStrictRateLimiter,
  authGeneralRateLimiter,
} = require('../../middleware/rateLimit.middleware');
const authController = require('./auth.controller');

const router = express.Router();

router.post('/register', authStrictRateLimiter, authController.register);
router.post('/login', authStrictRateLimiter, authController.login);
router.post('/logout', authGeneralRateLimiter, requireAuth, authController.logout);
router.get('/me', authGeneralRateLimiter, requireAuth, authController.getMe);

module.exports = router;
