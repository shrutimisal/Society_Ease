const express = require('express');
const healthRoutes = require('./health.routes');
const authRoutes = require('../modules/auth/auth.routes');
const societyRoutes = require('../modules/societies/society.routes');

const router = express.Router();

// Mount routes under /api/v1
router.use('/', healthRoutes);
router.use('/auth', authRoutes);
router.use('/societies', societyRoutes);

module.exports = router;
