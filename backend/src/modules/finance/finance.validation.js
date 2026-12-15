const mongoose = require('mongoose');
const AppError = require('../../utils/appError');
const Payment = require('../payments/payment.model');

const CONFIG_FIELDS = Object.freeze([
  'maintenanceMethod',
  'fixedMonthlyAmount',
  'bhkRates',
  'paymentCycle',
  'interestRate',
  'gracePeriodDays',
  'parkingPerSlot',
  'dueDay',
]);
const SHOP_CONFIG_FIELDS = Object.freeze([
  'fixedMonthlyAmount',
  'paymentCycle',
  'dueDay',
  'interestRate',
  'gracePeriodDays',
]);
const SHOP_FIELDS = Object.freeze([
  'shopNumber',
  'shopName',
  'isActive',
]);

const ensurePlainObject = (value, label) => {
  if (!value || typeof value !== 'object' || Array.isArray(value)) {
    throw new AppError(`${label} must be a JSON object`, 400);
  }
};

const rejectUnknownFields = (value, allowedFields) => {
  const unknown = Object.keys(value).find((key) => !allowedFields.includes(key));
  if (unknown) {
    throw new AppError(`Field "${unknown}" is not allowed`, 400);
  }
};

const validateMaintenanceConfigInput = (body) => {
  ensurePlainObject(body, 'Maintenance configuration');
  rejectUnknownFields(body, CONFIG_FIELDS);
  if (Object.keys(body).length === 0) {
    throw new AppError('At least one configuration field is required', 400);
  }

  const config = {};
  for (const [field, value] of Object.entries(body)) {
    if (field === 'maintenanceMethod') {
      if (!['fixed_per_flat', 'by_bhk'].includes(value)) {
        throw new AppError('maintenanceMethod must be fixed_per_flat or by_bhk', 400);
      }
      config[field] = value;
      continue;
    }
    if (field === 'paymentCycle') {
      if (value !== 'monthly') throw new AppError('paymentCycle must be monthly', 400);
      config[field] = value;
      continue;
    }
    if (field === 'bhkRates') {
      if (!Array.isArray(value) || value.length === 0) {
        throw new AppError('bhkRates must be a non-empty array', 400);
      }
      const seen = new Set();
      config[field] = value.map((rate) => {
        if (!rate || typeof rate !== 'object' || Array.isArray(rate) ||
            typeof rate.bhkType !== 'string' || !/^[1-9][0-9]*BHK$/i.test(rate.bhkType.trim()) ||
            typeof rate.amount !== 'number' || !Number.isFinite(rate.amount) || rate.amount <= 0 ||
            Object.keys(rate).some((key) => !['bhkType', 'amount'].includes(key))) {
          throw new AppError('Each BHK rate requires a valid bhkType and positive amount', 400);
        }
        const bhkType = rate.bhkType.trim().toUpperCase();
        if (seen.has(bhkType)) throw new AppError('BHK maintenance types must be unique', 400);
        seen.add(bhkType);
        return { bhkType, amount: rate.amount };
      });
      continue;
    }
    if (typeof value !== 'number' || !Number.isFinite(value) || value < 0) {
      throw new AppError(`${field} must be a non-negative number`, 400);
    }
    if (field === 'fixedMonthlyAmount' && value <= 0) {
      throw new AppError('fixedMonthlyAmount must be positive', 400);
    }
    if (field === 'gracePeriodDays' && !Number.isInteger(value)) {
      throw new AppError('gracePeriodDays must be a non-negative integer', 400);
    }
    if (field === 'dueDay') {
      if (!Number.isInteger(value) || value < 1 || value > 28) {
        throw new AppError('dueDay must be an integer from 1 to 28', 400);
      }
    } else if (!['interestRate', 'gracePeriodDays'].includes(field) && value > 1000000) {
      throw new AppError(`${field} exceeds the supported maximum`, 400);
    }
    config[field] = value;
  }
  if (config.maintenanceMethod === 'fixed_per_flat' &&
      config.fixedMonthlyAmount === undefined) {
    throw new AppError('fixedMonthlyAmount is required for fixed_per_flat maintenance', 400);
  }
  if (config.maintenanceMethod === 'by_bhk' && config.bhkRates === undefined) {
    throw new AppError('bhkRates are required for by_bhk maintenance', 400);
  }
  return config;
};

const validateShopMaintenanceConfigInput = (body) => {
  ensurePlainObject(body, 'Shop maintenance configuration');
  rejectUnknownFields(body, SHOP_CONFIG_FIELDS);
  if (Object.keys(body).length === 0) {
    throw new AppError('At least one shop configuration field is required', 400);
  }

  const config = {};
  for (const [field, value] of Object.entries(body)) {
    if (field === 'paymentCycle') {
      if (value !== 'monthly') {
        throw new AppError('paymentCycle must be monthly', 400);
      }
      config[field] = value;
      continue;
    }
    if (typeof value !== 'number' || !Number.isFinite(value) || value < 0) {
      throw new AppError(`${field} must be a non-negative number`, 400);
    }
    if (field === 'fixedMonthlyAmount') {
      if (value <= 0 || value > 1000000) {
        throw new AppError(
          'fixedMonthlyAmount must be positive and within the supported maximum',
          400
        );
      }
    } else if (field === 'dueDay') {
      if (!Number.isInteger(value) || value < 1 || value > 28) {
        throw new AppError('dueDay must be an integer from 1 to 28', 400);
      }
    } else if (field === 'gracePeriodDays' && !Number.isInteger(value)) {
      throw new AppError('gracePeriodDays must be a non-negative integer', 400);
    }
    config[field] = value;
  }
  return config;
};

const validateShopInput = (body, { isUpdate = false } = {}) => {
  ensurePlainObject(body, 'Shop request');
  rejectUnknownFields(body, SHOP_FIELDS);
  if (Object.keys(body).length === 0) {
    throw new AppError('At least one shop field is required', 400);
  }
  const result = {};

  if (!isUpdate || body.shopNumber !== undefined) {
    if (
      typeof body.shopNumber !== 'string' ||
      body.shopNumber.trim().length === 0 ||
      body.shopNumber.trim().length > 30
    ) {
      throw new AppError('shopNumber is required and must be at most 30 characters', 400);
    }
    result.shopNumber = body.shopNumber.trim();
  }

  if (!isUpdate || body.shopName !== undefined) {
    if (
      typeof body.shopName !== 'string' ||
      body.shopName.trim().length === 0 ||
      body.shopName.trim().length > 100
    ) {
      throw new AppError('shopName is required and must be at most 100 characters', 400);
    }
    result.shopName = body.shopName.trim();
  }

  if (body.isActive !== undefined) {
    if (typeof body.isActive !== 'boolean') {
      throw new AppError('isActive must be a boolean', 400);
    }
    result.isActive = body.isActive;
  }

  return result;
};

const validateBillGenerationInput = (body) => {
  ensurePlainObject(body, 'Bill generation request');
  rejectUnknownFields(body, ['billingMonth', 'billingYear']);
  const { billingMonth, billingYear } = body;
  if (!Number.isInteger(billingMonth) || billingMonth < 1 || billingMonth > 12) {
    throw new AppError('billingMonth must be an integer from 1 to 12', 400);
  }
  if (
    !Number.isInteger(billingYear) ||
    billingYear < 2000 ||
    billingYear > 9999
  ) {
    throw new AppError('billingYear must be an integer from 2000 to 9999', 400);
  }
  return { billingMonth, billingYear };
};

const validateOfflinePaymentInput = (body) => {
  ensurePlainObject(body, 'Offline payment request');
  rejectUnknownFields(body, ['offlineMode', 'transactionReference']);
  const { offlineMode, transactionReference } = body;
  if (!Payment.OFFLINE_MODES.includes(offlineMode)) {
    throw new AppError(
      `offlineMode must be one of: ${Payment.OFFLINE_MODES.join(', ')}`,
      400
    );
  }
  if (
    transactionReference !== undefined &&
    (typeof transactionReference !== 'string' ||
      transactionReference.trim().length > 128)
  ) {
    throw new AppError('transactionReference must be at most 128 characters', 400);
  }
  const reference = transactionReference?.trim() || null;
  if (offlineMode !== 'cash' && !reference) {
    throw new AppError(
      'transactionReference is required for this offline payment method',
      400
    );
  }
  if (
    reference &&
    (reference.length < 3 || !/^[A-Za-z0-9][A-Za-z0-9._/-]{2,127}$/.test(reference))
  ) {
    throw new AppError(
      'transactionReference must be 3 to 128 valid reference characters',
      400
    );
  }
  return { offlineMode, transactionReference: reference };
};

const validateVerificationInput = (body) => {
  ensurePlainObject(body, 'Payment verification request');
  rejectUnknownFields(body, ['decision', 'rejectionReason']);
  if (!['approve', 'reject'].includes(body.decision)) {
    throw new AppError('decision must be "approve" or "reject"', 400);
  }
  if (body.decision === 'reject') {
    if (
      typeof body.rejectionReason !== 'string' ||
      !body.rejectionReason.trim() ||
      body.rejectionReason.trim().length > 500
    ) {
      throw new AppError(
        'A rejectionReason between 1 and 500 characters is required',
        400
      );
    }
  } else if (body.rejectionReason !== undefined) {
    throw new AppError('rejectionReason is only allowed when rejecting', 400);
  }
  return {
    decision: body.decision,
    rejectionReason: body.rejectionReason?.trim() || null,
  };
};

const validateRazorpayVerificationInput = (body) => {
  ensurePlainObject(body, 'Razorpay payment verification request');
  rejectUnknownFields(body, [
    'razorpay_order_id',
    'razorpay_payment_id',
    'razorpay_signature',
  ]);
  for (const field of [
    'razorpay_order_id',
    'razorpay_payment_id',
    'razorpay_signature',
  ]) {
    if (
      typeof body[field] !== 'string' ||
      body[field].trim().length < 8 ||
      body[field].trim().length > 256
    ) {
      throw new AppError(`${field} is invalid`, 400);
    }
  }
  return {
    orderId: body.razorpay_order_id.trim(),
    paymentId: body.razorpay_payment_id.trim(),
    signature: body.razorpay_signature.trim(),
  };
};

const validateListQuery = (
  query,
  { statuses = [], chargeType = false, billId = false } = {}
) => {
  ensurePlainObject(query, 'Query');
  const allowed = [
    'status',
    'flatId',
    'shopId',
    'unitType',
    'page',
    'limit',
    'society',
    'societyId',
    'role',
  ];
  if (chargeType) allowed.push('chargeType');
  if (billId) allowed.push('billId');
  rejectUnknownFields(query, allowed);

  const result = {};
  if (query.status !== undefined) {
    if (!statuses.includes(query.status)) {
      throw new AppError(`Invalid status filter. Allowed: ${statuses.join(', ')}`, 400);
    }
    result.status = query.status;
  }
  if (query.unitType !== undefined) {
    if (!['flat', 'shop'].includes(query.unitType)) {
      throw new AppError('unitType must be "flat" or "shop"', 400);
    }
    result.unitType = query.unitType;
  }
  if (query.flatId !== undefined) {
    if (!mongoose.Types.ObjectId.isValid(query.flatId)) {
      throw new AppError('Invalid flatId format', 400);
    }
    result.flatId = String(query.flatId);
  }
  if (query.shopId !== undefined) {
    if (!mongoose.Types.ObjectId.isValid(query.shopId)) {
      throw new AppError('Invalid shopId format', 400);
    }
    result.shopId = String(query.shopId);
  }
  if (result.flatId && result.shopId) {
    throw new AppError('Cannot filter by both flatId and shopId', 400);
  }
  if (query.billId !== undefined) {
    if (!billId) {
      throw new AppError('billId is not allowed for this query', 400);
    }
    if (!mongoose.Types.ObjectId.isValid(query.billId)) {
      throw new AppError('Invalid billId format', 400);
    }
    result.billId = String(query.billId);
  }
  if (query.chargeType !== undefined) {
    if (!chargeType || !['maintenance', 'parking'].includes(query.chargeType)) {
      throw new AppError('chargeType must be "maintenance" or "parking"', 400);
    }
    result.chargeType = query.chargeType;
  }

  const parsePage = (value, fallback, field, maximum) => {
    if (value === undefined) return fallback;
    const parsed = Number(value);
    if (!Number.isInteger(parsed) || parsed < 1 || parsed > maximum) {
      throw new AppError(`${field} must be an integer from 1 to ${maximum}`, 400);
    }
    return parsed;
  };
  result.page = parsePage(query.page, 1, 'page', 1000000);
  result.limit = parsePage(query.limit, 50, 'limit', 100);
  return result;
};

const validateShopListQuery = (query) => {
  ensurePlainObject(query, 'Query');
  rejectUnknownFields(query, ['isActive', 'society', 'societyId', 'role']);
  const result = {};
  if (query.isActive !== undefined) {
    if (!['true', 'false'].includes(String(query.isActive))) {
      throw new AppError('isActive must be true or false', 400);
    }
    result.isActive = String(query.isActive) === 'true';
  }
  return result;
};

const validateObjectId = (id, fieldName) => {
  if (!mongoose.Types.ObjectId.isValid(id)) {
    throw new AppError(`Invalid ${fieldName} format`, 400);
  }
  return String(id);
};

module.exports = {
  CONFIG_FIELDS,
  SHOP_CONFIG_FIELDS,
  SHOP_FIELDS,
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
};
