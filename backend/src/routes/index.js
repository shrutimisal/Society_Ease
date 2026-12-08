const express = require('express');
const healthRoutes = require('./health.routes');
const authRoutes = require('../modules/auth/auth.routes');
const societyRoutes = require('../modules/societies/society.routes');
const adminRoutes = require('../modules/admin/admin.routes');
const paymentRoutes = require('../modules/payments/payment.routes');

const router = express.Router();

// Mount routes under /api/v1
router.use('/', healthRoutes);
router.use('/auth', authRoutes);
router.use('/societies', societyRoutes);
router.use('/admin', adminRoutes);
router.use('/webhooks', paymentRoutes);

module.exports = router;
