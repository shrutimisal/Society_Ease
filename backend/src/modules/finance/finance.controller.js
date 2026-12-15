const financeService = require('./finance.service');
const {
  validateMaintenanceConfigInput,
  validateShopMaintenanceConfigInput,
  validateShopInput,
  validateBillGenerationInput,
  validateOfflinePaymentInput,
  validateVerificationInput,
  validateRazorpayVerificationInput,
  validateListQuery,
  validateShopListQuery,
  validateObjectId,
} = require('./finance.validation');

const listFlats = async (req, res, next) => {
  try {
    const flats = await financeService.listFlats({
      societyId: req.societyScope.society,
      membership: req.effectiveMembership,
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
      membership: req.effectiveMembership,
    });
    res.status(200).json({ success: true, data: { flat } });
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

const listShops = async (req, res, next) => {
  try {
    const filters = validateShopListQuery(req.query);
    const shops = await financeService.listShops({
      societyId: req.societyScope.society,
      membership: req.effectiveMembership,
      filters,
    });
    res.status(200).json({ success: true, data: { shops } });
  } catch (error) {
    next(error);
  }
};

const getShop = async (req, res, next) => {
  try {
    const shop = await financeService.getShop({
      societyId: req.societyScope.society,
      shopId: validateObjectId(req.params.shopId, 'shopId'),
      membership: req.effectiveMembership,
    });
    res.status(200).json({ success: true, data: { shop } });
  } catch (error) {
    next(error);
  }
};

const createShop = async (req, res, next) => {
  try {
    const payload = validateShopInput(req.body, { partial: false });
    const shop = await financeService.createShop({
      societyId: req.societyScope.society,
      actorId: req.user.id,
      payload,
    });
    res.status(201).json({
      success: true,
      message: 'Shop created successfully',
      data: { shop },
    });
  } catch (error) {
    next(error);
  }
};

const updateShop = async (req, res, next) => {
  try {
    const updates = validateShopInput(req.body, { partial: true });
    const shop = await financeService.updateShop({
      societyId: req.societyScope.society,
      shopId: validateObjectId(req.params.shopId, 'shopId'),
      actorId: req.user.id,
      updates,
    });
    res.status(200).json({
      success: true,
      message: 'Shop updated successfully',
      data: { shop },
    });
  } catch (error) {
    next(error);
  }
};

const getShopMaintenanceConfig = async (req, res, next) => {
  try {
    const shopMaintenanceConfig = await financeService.getShopMaintenanceConfig(
      req.societyScope.society
    );
    res.status(200).json({ success: true, data: { shopMaintenanceConfig } });
  } catch (error) {
    next(error);
  }
};

const updateShopMaintenanceConfig = async (req, res, next) => {
  try {
    const updates = validateShopMaintenanceConfigInput(req.body);
    const shopMaintenanceConfig = await financeService.updateShopMaintenanceConfig({
      societyId: req.societyScope.society,
      actorId: req.user.id,
      updates,
    });
    res.status(200).json({
      success: true,
      message: 'Shop maintenance configuration updated',
      data: { shopMaintenanceConfig },
    });
  } catch (error) {
    next(error);
  }
};

const generateShopBills = async (req, res, next) => {
  try {
    const cycle = validateBillGenerationInput(req.body);
    const bills = await financeService.generateShopBills({
      societyId: req.societyScope.society,
      actorId: req.user.id,
      ...cycle,
    });
    res.status(201).json({
      success: true,
      message: 'Shop bills generated successfully',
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
      membership: req.effectiveMembership,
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
      membership: req.effectiveMembership,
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
      membership: req.effectiveMembership,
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
      membership: req.effectiveMembership,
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

const createRazorpayOrder = async (req, res, next) => {
  try {
    const order = await financeService.createRazorpayOrder({
      societyId: req.societyScope.society,
      billId: validateObjectId(req.params.billId, 'billId'),
      userId: req.user.id,
      membership: req.effectiveMembership,
    });
    res.status(order.reused ? 200 : 201).json({
      success: true,
      data: { order },
    });
  } catch (error) {
    next(error);
  }
};

const verifyRazorpayPayment = async (req, res, next) => {
  try {
    const input = validateRazorpayVerificationInput(req.body);
    const result = await financeService.verifyRazorpayPayment({
      societyId: req.societyScope.society,
      userId: req.user.id,
      membership: req.effectiveMembership,
      ...input,
    });
    res.status(200).json({
      success: true,
      message: 'Online payment verified and completed',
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
      membership: req.effectiveMembership,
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
      membership: req.effectiveMembership,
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
      membership: req.dashboardMembership,
    });
    res.status(200).json({ success: true, data: { dashboard } });
  } catch (error) {
    next(error);
  }
};

module.exports = {
  listFlats,
  getFlat,
  listShops,
  getShop,
  createShop,
  updateShop,
  getMaintenanceConfig,
  updateMaintenanceConfig,
  getShopMaintenanceConfig,
  updateShopMaintenanceConfig,
  generateBills,
  generateShopBills,
  listBills,
  getBill,
  listPayments,
  submitOfflinePayment,
  verifyPayment,
  createRazorpayOrder,
  verifyRazorpayPayment,
  listReceipts,
  getReceipt,
  getDashboard,
};
