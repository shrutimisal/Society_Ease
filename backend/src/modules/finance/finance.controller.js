const financeService = require('./finance.service');
const {
  validateMaintenanceConfigInput,
  validateFlatChargeInput,
  validateBillGenerationInput,
  validateOfflinePaymentInput,
  validateVerificationInput,
  validateListQuery,
  validateObjectId,
} = require('./finance.validation');

const listFlats = async (req, res, next) => {
  try {
    const flats = await financeService.listFlats({
      societyId: req.societyScope.society,
      membership: req.membership,
    });
    res.status(200).json({ success: true, data: { flats } });
  } catch (error) {
    next(error);
  }
};

const getFlat = async (req, res, next) => {
  try {
    const flat = await financeService.getFlat({
      societyId: req.societyScope.society,
      flatId: validateObjectId(req.params.flatId, 'flatId'),
      membership: req.membership,
    });
    res.status(200).json({ success: true, data: { flat } });
  } catch (error) {
    next(error);
  }
};

const updateFlatChargeOverrides = async (req, res, next) => {
  try {
    const updates = validateFlatChargeInput(req.body);
    const flat = await financeService.updateFlatChargeOverrides({
      societyId: req.societyScope.society,
      flatId: validateObjectId(req.params.flatId, 'flatId'),
      actorId: req.user.id,
      updates,
    });
    res.status(200).json({
      success: true,
      message: 'Flat charge overrides updated',
      data: { flat },
    });
  } catch (error) {
    next(error);
  }
};

const getMaintenanceConfig = async (req, res, next) => {
  try {
    const maintenanceConfig = await financeService.getMaintenanceConfig(
      req.societyScope.society
    );
    res.status(200).json({ success: true, data: { maintenanceConfig } });
  } catch (error) {
    next(error);
  }
};

const updateMaintenanceConfig = async (req, res, next) => {
  try {
    const updates = validateMaintenanceConfigInput(req.body);
    const maintenanceConfig = await financeService.updateMaintenanceConfig({
      societyId: req.societyScope.society,
      actorId: req.user.id,
      updates,
    });
    res.status(200).json({
      success: true,
      message: 'Maintenance configuration updated',
      data: { maintenanceConfig },
    });
  } catch (error) {
    next(error);
  }
};

const generateBills = async (req, res, next) => {
  try {
    const cycle = validateBillGenerationInput(req.body);
    const bills = await financeService.generateBills({
      societyId: req.societyScope.society,
      actorId: req.user.id,
      ...cycle,
    });
    res.status(201).json({
      success: true,
      message: 'Bills generated successfully',
      data: { bills, count: bills.length },
    });
  } catch (error) {
    next(error);
  }
};

const listBills = async (req, res, next) => {
  try {
    const filters = validateListQuery(req.query, {
      statuses: ['unpaid', 'paid', 'overdue'],
    });
    const result = await financeService.listBills({
      societyId: req.societyScope.society,
      membership: req.membership,
      filters,
    });
    res.status(200).json({ success: true, data: result });
  } catch (error) {
    next(error);
  }
};

const getBill = async (req, res, next) => {
  try {
    const bill = await financeService.getBill({
      societyId: req.societyScope.society,
      billId: validateObjectId(req.params.billId, 'billId'),
      membership: req.membership,
    });
    res.status(200).json({ success: true, data: { bill } });
  } catch (error) {
    next(error);
  }
};

const listPayments = async (req, res, next) => {
  try {
    const filters = validateListQuery(req.query, {
      statuses: [
        'initiated',
        'pending_verification',
        'completed',
        'rejected',
        'failed',
      ],
      billId: true,
    });
    const result = await financeService.listPayments({
      societyId: req.societyScope.society,
      membership: req.membership,
      filters,
    });
    res.status(200).json({ success: true, data: result });
  } catch (error) {
    next(error);
  }
};

const submitOfflinePayment = async (req, res, next) => {
  try {
    const input = validateOfflinePaymentInput(req.body);
    const payment = await financeService.submitOfflinePayment({
      societyId: req.societyScope.society,
      billId: validateObjectId(req.params.billId, 'billId'),
      userId: req.user.id,
      membership: req.membership,
      ...input,
    });
    res.status(201).json({
      success: true,
      message: 'Offline payment submitted for verification',
      data: { payment },
    });
  } catch (error) {
    next(error);
  }
};

const verifyPayment = async (req, res, next) => {
  try {
    const input = validateVerificationInput(req.body);
    const result = await financeService.verifyOfflinePayment({
      societyId: req.societyScope.society,
      paymentId: validateObjectId(req.params.paymentId, 'paymentId'),
      actorId: req.user.id,
      ...input,
    });
    res.status(200).json({
      success: true,
      message: input.decision === 'approve' ? 'Payment verified' : 'Payment rejected',
      data: result,
    });
  } catch (error) {
    next(error);
  }
};

const listReceipts = async (req, res, next) => {
  try {
    const filters = validateListQuery(req.query, { chargeType: true });
    const result = await financeService.listReceipts({
      societyId: req.societyScope.society,
      membership: req.membership,
      filters,
    });
    res.status(200).json({ success: true, data: result });
  } catch (error) {
    next(error);
  }
};

const getReceipt = async (req, res, next) => {
  try {
    const receipt = await financeService.getReceipt({
      societyId: req.societyScope.society,
      receiptId: validateObjectId(req.params.receiptId, 'receiptId'),
      membership: req.membership,
    });
    res.status(200).json({ success: true, data: { receipt } });
  } catch (error) {
    next(error);
  }
};

const getDashboard = async (req, res, next) => {
  try {
    const dashboard = await financeService.dashboard({
      societyId: req.societyScope.society,
      membership: req.membership,
    });
    res.status(200).json({ success: true, data: { dashboard } });
  } catch (error) {
    next(error);
  }
};

module.exports = {
  listFlats,
  getFlat,
  updateFlatChargeOverrides,
  getMaintenanceConfig,
  updateMaintenanceConfig,
  generateBills,
  listBills,
  getBill,
  listPayments,
  submitOfflinePayment,
  verifyPayment,
  listReceipts,
  getReceipt,
  getDashboard,
};
