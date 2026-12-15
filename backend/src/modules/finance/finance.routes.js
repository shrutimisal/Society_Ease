const express = require('express');
const {
  requireRole,
  resolveDashboardRole,
  resolveSelectedRole,
} = require('../../middleware/societyAuth.middleware');
const controller = require('./finance.controller');

const router = express.Router();

// Resolve client-selected views once, then use the authenticated membership's
// validated role for all finance reads and role-protected writes.
router.use(resolveSelectedRole);

router.get('/flats', controller.listFlats);
router.get('/flats/:flatId', controller.getFlat);

router.get('/shops', controller.listShops);
router.post(
  '/shops',
  requireRole('secretary', 'treasurer', 'admin'),
  controller.createShop
);
router.get('/shops/:shopId', controller.getShop);
router.patch(
  '/shops/:shopId',
  requireRole('secretary', 'treasurer', 'admin'),
  controller.updateShop
);

router.get('/maintenance-config', controller.getMaintenanceConfig);
router.patch(
  '/maintenance-config',
  requireRole('secretary', 'treasurer', 'admin'),
  controller.updateMaintenanceConfig
);

router.get('/shop-maintenance-config', controller.getShopMaintenanceConfig);
router.patch(
  '/shop-maintenance-config',
  requireRole('secretary', 'treasurer', 'admin'),
  controller.updateShopMaintenanceConfig
);

router.post(
  '/bills/generate',
  requireRole('treasurer', 'admin'),
  controller.generateBills
);
router.post(
  '/shop-bills/generate',
  requireRole('treasurer', 'admin'),
  controller.generateShopBills
);
router.get('/bills', controller.listBills);
router.get('/bills/:billId', controller.getBill);
router.post('/bills/:billId/payments/offline', controller.submitOfflinePayment);
router.post(
  '/bills/:billId/payments/razorpay/order',
  requireRole('resident', 'shop_owner'),
  controller.createRazorpayOrder
);

router.get('/payments', controller.listPayments);
router.patch(
  '/payments/:paymentId/verification',
  requireRole('treasurer'),
  controller.verifyPayment
);
router.post(
  '/payments/razorpay/verify',
  requireRole('resident', 'shop_owner'),
  controller.verifyRazorpayPayment
);

router.get('/receipts', controller.listReceipts);
router.get('/receipts/:receiptId', controller.getReceipt);
router.get('/dashboard', resolveDashboardRole, controller.getDashboard);

module.exports = router;
