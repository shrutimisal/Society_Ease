const express = require('express');
const { requireRole } = require('../../middleware/societyAuth.middleware');
const controller = require('./finance.controller');

const router = express.Router();

router.get('/flats', controller.listFlats);
router.get('/flats/:flatId', controller.getFlat);
router.patch(
  '/flats/:flatId/charges',
  requireRole('secretary', 'treasurer', 'admin'),
  controller.updateFlatChargeOverrides
);

router.get('/maintenance-config', controller.getMaintenanceConfig);
router.patch(
  '/maintenance-config',
  requireRole('secretary', 'treasurer', 'admin'),
  controller.updateMaintenanceConfig
);

router.post(
  '/bills/generate',
  requireRole('treasurer', 'admin'),
  controller.generateBills
);
router.get('/bills', controller.listBills);
router.get('/bills/:billId', controller.getBill);
router.post('/bills/:billId/payments/offline', controller.submitOfflinePayment);

router.get('/payments', controller.listPayments);
router.patch(
  '/payments/:paymentId/verification',
  requireRole('treasurer'),
  controller.verifyPayment
);

router.get('/receipts', controller.listReceipts);
router.get('/receipts/:receiptId', controller.getReceipt);
router.get('/dashboard', controller.getDashboard);

module.exports = router;
