const mongoose = require('mongoose');
const AppError = require('../../utils/appError');
const Society = require('../societies/society.model');
const Flat = require('../flats/flat.model');
const Membership = require('../memberships/membership.model');
const Bill = require('../bills/bill.model');
const Payment = require('../payments/payment.model');
const Receipt = require('../receipts/receipt.model');
const AuditLog = require('../audit/auditLog.model');
const PaymentWebhookEvent = require('../payments/paymentWebhookEvent.model');
const RazorpayGateway = require('../payments/razorpay.service');
const { getRazorpayConfig } = require('../../config/razorpay');
const {
  toFlatDTO,
  toBillDTO,
  toPaymentDTO,
  toReceiptDTO,
  toMaintenanceConfigDTO,
} = require('./finance.dto');

const RESIDENT_ROLE = 'resident';
const roundCurrency = (amount) => Math.round((amount + Number.EPSILON) * 100) / 100;
const idString = (value) => String(value?._id || value);
const toPaise = (amount) => {
  const paise = Math.round((Number(amount) + Number.EPSILON) * 100);
  if (!Number.isSafeInteger(paise) || paise <= 0) {
    throw new AppError('The bill has an invalid payable amount', 409);
  }
  return paise;
};

const assertResidentPaymentRole = (membership) => {
  if (membership.role !== RESIDENT_ROLE) {
    throw new AppError('Select the Resident role to make an online payment', 403);
  }
  return assertResidentFlat(membership);
};

const gatewayUnavailable = () => {
  return new AppError(
    'Razorpay Test Mode is temporarily unavailable. Please retry without creating another payment.',
    503
  );
};

const assertResidentFlat = (membership) => {
  if (!membership.flatId) {
    throw new AppError('An active flat membership is required', 403);
  }
  return idString(membership.flatId);
};

const audit = ({ societyId, actorId, action, entityType, entityId, metadata }) =>
  AuditLog.create({
    society: societyId,
    actor: actorId,
    action,
    entityType,
    entityId,
    metadata,
  });

const listFlats = async ({ societyId, membership }) => {
  const filter = { society: societyId };
  if (membership.role === RESIDENT_ROLE) {
    filter._id = assertResidentFlat(membership);
  }
  const flats = await Flat.find(filter).sort({ wing: 1, flatNumber: 1 });
  return flats.map(toFlatDTO);
};

const getFlat = async ({ societyId, flatId, membership }) => {
  if (
    membership.role === RESIDENT_ROLE &&
    String(flatId) !== assertResidentFlat(membership)
  ) {
    throw new AppError('Flat not found in this society', 404);
  }
  const flat = await Flat.findOne({ _id: flatId, society: societyId });
  if (!flat) throw new AppError('Flat not found in this society', 404);
  return toFlatDTO(flat);
};

const updateFlatChargeOverrides = async ({
  societyId,
  flatId,
  actorId,
  updates,
}) => {
  const flat = await Flat.findOne({ _id: flatId, society: societyId });
  if (!flat) throw new AppError('Flat not found in this society', 404);
  const previous = {};
  for (const [field, value] of Object.entries(updates)) {
    previous[field] = flat[field] ?? null;
    flat[field] = value;
  }
  await flat.save();
  await audit({
    societyId,
    actorId,
    action: 'FLAT_UPDATED',
    entityType: 'Flat',
    entityId: flat._id,
    metadata: {
      updatedFields: Object.keys(updates),
      previous,
      updated: updates,
    },
  });
  return toFlatDTO(flat);
};

const getMaintenanceConfig = async (societyId) => {
  const society = await Society.findById(societyId);
  if (!society) throw new AppError('Society not found', 404);
  return toMaintenanceConfigDTO(society);
};

const updateMaintenanceConfig = async ({ societyId, actorId, updates }) => {
  const society = await Society.findById(societyId);
  if (!society) throw new AppError('Society not found', 404);
  const previous = {};
  for (const [field, value] of Object.entries(updates)) {
    previous[field] = society.maintenanceConfig?.[field] ?? null;
    society.set(`maintenanceConfig.${field}`, value);
  }
  await society.save();
  await audit({
    societyId,
    actorId,
    action: 'FINANCIAL_CONFIG_UPDATED',
    entityType: 'Society',
    entityId: society._id,
    metadata: {
      updatedFields: Object.keys(updates),
      previous,
      updated: updates,
    },
  });
  return toMaintenanceConfigDTO(society);
};

const calculateBillCharges = (flat, config) => {
  const area = Number(flat.areaSqFt);
  const legacy = !config.maintenanceMethod;
  if (legacy && (!Number.isFinite(area) || area <= 0)) {
    throw new AppError(
      `Flat ${flat.wing}-${flat.flatNumber} must have a positive areaSqFt before billing`,
      409
    );
  }
  if (legacy && config.maintenancePerSqFt <= 0) {
    throw new AppError(
      'Configure a positive maintenancePerSqFt rate before generating bills',
      409
    );
  }

  let maintenance;
  let rate = null;
  if (config.maintenanceMethod === 'fixed_per_flat') {
    maintenance = config.fixedMonthlyAmount;
  } else if (config.maintenanceMethod === 'by_bhk') {
    const bhkRate = (config.bhkRates || []).find(
      (entry) => entry.bhkType === String(flat.flatType || '').trim().toUpperCase()
    );
    maintenance = bhkRate?.amount;
  } else {
    rate = flat.maintenanceRateOverride ?? config.maintenancePerSqFt;
    maintenance = rate * area;
  }
  if (!Number.isFinite(maintenance) || maintenance <= 0) {
    throw new AppError(
      `Configure a positive maintenance amount for flat ${flat.wing}-${flat.flatNumber}`,
      409
    );
  }
  const hasParking = Boolean(flat.parkingNumber);
  const parking = hasParking
    ? flat.parkingChargeOverride ?? config.parkingPerSlot
    : 0;
  const chargeBreakdown = {
    maintenance: roundCurrency(maintenance),
    water: roundCurrency((config.waterPerSqFt || 0) * (area || 0)),
    sinkingFund: roundCurrency((config.sinkingFundPerSqFt || 0) * (area || 0)),
    repairFund: roundCurrency((config.repairFundPerSqFt || 0) * (area || 0)),
    parking: roundCurrency(parking),
    other: roundCurrency(config.otherPerFlat),
  };
  const totalAmount = roundCurrency(
    Object.values(chargeBreakdown).reduce((sum, amount) => sum + amount, 0)
  );
  if (totalAmount <= 0) {
    throw new AppError(
      `Flat ${flat.wing}-${flat.flatNumber} has no billable charges`,
      409
    );
  }
  return {
    chargeBreakdown,
    totalAmount,
    billingCalculationSnapshot: {
      areaSqFt: Number.isFinite(area) ? area : null,
      rates: {
        maintenanceMethod: config.maintenanceMethod || 'legacy_per_sq_ft',
        maintenancePerSqFt: rate,
        fixedMonthlyAmount: config.fixedMonthlyAmount ?? null,
        bhkRates: config.bhkRates ?? [],
        waterPerSqFt: config.waterPerSqFt,
        sinkingFundPerSqFt: config.sinkingFundPerSqFt,
        repairFundPerSqFt: config.repairFundPerSqFt,
        parkingPerSlot: parking,
        otherPerFlat: config.otherPerFlat,
      },
      flatMaintenanceOverrideApplied:
        flat.maintenanceRateOverride !== null &&
        flat.maintenanceRateOverride !== undefined,
      flatParkingOverrideApplied:
        flat.parkingChargeOverride !== null &&
        flat.parkingChargeOverride !== undefined,
    },
  };
};

const generateBills = async ({
  societyId,
  actorId,
  billingMonth,
  billingYear,
}) => {
  const cycleExists = await Bill.exists({
    society: societyId,
    billingMonth,
    billingYear,
  });
  if (cycleExists) {
    throw new AppError('Bills already exist for this billing cycle', 409);
  }

  const [society, flats] = await Promise.all([
    Society.findById(societyId),
    Flat.find({ society: societyId }).sort({
      wing: 1,
      flatNumber: 1,
    }),
  ]);
  if (!society) throw new AppError('Society not found', 404);
  if (flats.length === 0) {
    throw new AppError('No flats are available for billing', 409);
  }

  const config = toMaintenanceConfigDTO(society);
  const dueDate = new Date(
    billingYear,
    billingMonth - 1,
    config.dueDay,
    23,
    59,
    59,
    999
  );
  const now = new Date();
  const billsToCreate = flats.map((flat) => {
    const calculation = calculateBillCharges(flat, config);
    const flatLabel = `${flat.wing}${flat.flatNumber}`.replace(/[^a-zA-Z0-9-]/g, '');
    return {
      society: societyId,
      flat: flat._id,
      billingMonth,
      billingYear,
      billNumber: `BILL-${billingYear}${String(billingMonth).padStart(2, '0')}-${flatLabel}`,
      chargeBreakdown: calculation.chargeBreakdown,
      totalAmount: calculation.totalAmount,
      dueDate,
      billingCalculationSnapshot: {
        ...calculation.billingCalculationSnapshot,
        configVersion: 1,
        calculatedAt: now.toISOString(),
      },
      status: dueDate < now ? 'overdue' : 'unpaid',
    };
  });

  let bills;
  try {
    bills = await Bill.create(billsToCreate);
  } catch (error) {
    if (error.code === 11000) {
      throw new AppError('Bills already exist for this billing cycle', 409);
    }
    throw error;
  }

  await AuditLog.insertMany(
    bills.map((bill) => ({
      society: societyId,
      actor: actorId,
      action: 'BILL_GENERATED',
      entityType: 'Bill',
      entityId: bill._id,
      metadata: {
        billingMonth,
        billingYear,
        flatId: String(bill.flat),
        totalAmount: bill.totalAmount,
      },
    }))
  );
  return bills.map((bill) => toBillDTO(bill));
};

const buildPagination = (page, limit, total) => ({
  page,
  limit,
  total,
  pages: Math.ceil(total / limit),
});

const listBills = async ({ societyId, membership, filters }) => {
  const query = { society: societyId };
  if (membership.role === RESIDENT_ROLE) {
    const ownFlat = assertResidentFlat(membership);
    query.flat = filters.flatId && filters.flatId !== ownFlat ? null : ownFlat;
  } else if (filters.flatId) {
    query.flat = filters.flatId;
  }
  if (filters.status === 'overdue') {
    query.$or = [
      { status: 'overdue' },
      { status: 'unpaid', dueDate: { $lt: new Date() } },
    ];
  } else if (filters.status === 'unpaid') {
    query.status = 'unpaid';
    query.dueDate = { $gte: new Date() };
  } else if (filters.status) {
    query.status = filters.status;
  }

  const [bills, total] = await Promise.all([
    Bill.find(query)
      .populate('flat')
      .sort({ billingYear: -1, billingMonth: -1, createdAt: -1 })
      .skip((filters.page - 1) * filters.limit)
      .limit(filters.limit),
    Bill.countDocuments(query),
  ]);
  return {
    bills: bills.map((bill) => toBillDTO(bill, bill.flat)),
    pagination: buildPagination(filters.page, filters.limit, total),
  };
};

const getBill = async ({ societyId, billId, membership }) => {
  const bill = await Bill.findOne({ _id: billId, society: societyId }).populate('flat');
  if (!bill) throw new AppError('Bill not found in this society', 404);
  if (
    membership.role === RESIDENT_ROLE &&
    String(bill.flat?._id || bill.flat) !== assertResidentFlat(membership)
  ) {
    throw new AppError('Bill not found in this society', 404);
  }
  return toBillDTO(bill, bill.flat);
};

const listPayments = async ({ societyId, membership, filters }) => {
  const query = { society: societyId };
  if (membership.role === RESIDENT_ROLE) {
    const ownFlat = assertResidentFlat(membership);
    query.flat = filters.flatId && filters.flatId !== ownFlat ? null : ownFlat;
  } else if (filters.flatId) {
    query.flat = filters.flatId;
  }
  if (filters.billId) query.bill = filters.billId;
  if (filters.status) query.status = filters.status;

  const [payments, total] = await Promise.all([
    Payment.find(query)
      .populate('flat', 'wing flatNumber')
      .populate('bill', 'billNumber billingMonth billingYear')
      .sort({ createdAt: -1 })
      .skip((filters.page - 1) * filters.limit)
      .limit(filters.limit),
    Payment.countDocuments(query),
  ]);
  return {
    payments: payments.map(toPaymentDTO),
    pagination: buildPagination(filters.page, filters.limit, total),
  };
};

const issuePaymentReceipts = async ({
  session,
  societyId,
  bill,
  payment,
  paymentDate,
  actorId,
  source,
}) => {
  const parkingAmount = roundCurrency(bill.chargeBreakdown.parking || 0);
  const maintenanceAmount = roundCurrency(bill.totalAmount - parkingAmount);
  const receiptTypes = [];
  if (maintenanceAmount > 0) {
    receiptTypes.push({
      chargeType: 'maintenance',
      amountReceived: maintenanceAmount,
    });
  }
  if (parkingAmount > 0) {
    receiptTypes.push({
      chargeType: 'parking',
      amountReceived: parkingAmount,
    });
  }
  const receiptDocs = receiptTypes.map(({ chargeType, amountReceived }) => ({
    society: societyId,
    flat: bill.flat,
    bill: bill._id,
    payment: payment._id,
    chargeType,
    receiptNumber: `RCT-${bill.billNumber}-${chargeType === 'parking' ? 'P' : 'M'}`,
    amountReceived,
    paymentDate,
    issuedAt: paymentDate,
  }));
  const receipts = receiptDocs.length
    ? await Receipt.create(receiptDocs, { session, ordered: true })
    : [];
  return { receipts, source };
};

const completePaymentInTransaction = async ({
  session,
  societyId,
  paymentId,
  actorId,
  source,
  gatewayPayment = null,
}) => {
  const payment = await Payment.findOne({
    _id: paymentId,
    society: societyId,
    paymentMethod: gatewayPayment ? 'online' : 'offline',
  }).session(session);
  if (!payment) {
    throw new AppError('Payment not found in this society', 404);
  }

  if (payment.status === 'completed') {
    const receipts = await Receipt.find({ payment: payment._id }).session(session);
    return { payment: toPaymentDTO(payment), receipts: receipts.map(toReceiptDTO) };
  }
  if (payment.status !== (gatewayPayment ? 'initiated' : 'pending_verification')) {
    throw new AppError('This payment is not eligible for completion', 409);
  }

  const bill = await Bill.findOne({
    _id: payment.bill,
    society: societyId,
    flat: payment.flat,
  }).session(session);
  if (!bill) throw new AppError('Bill linked to payment was not found', 409);
  if (bill.status === 'paid') {
    throw new AppError('Bill already has a completed payment', 409);
  }

  const completedAt = new Date();
  if (gatewayPayment) {
    const duplicateGatewayPayment = await Payment.findOne({
      gatewayPaymentId: gatewayPayment.id,
      _id: { $ne: payment._id },
    }).session(session);
    if (duplicateGatewayPayment) {
      throw new AppError('This Razorpay payment is already linked to another payment', 409);
    }
    payment.status = 'completed';
    payment.gatewayPaymentId = gatewayPayment.id;
    payment.gatewayCurrency = gatewayPayment.currency;
    payment.gatewayAmount = gatewayPayment.amount;
    payment.gatewayStatus = gatewayPayment.status;
    payment.gatewayOrderState = 'created';
    payment.$locals.allowGatewayUpdate = true;
  } else {
    payment.status = 'completed';
    payment.verification.verifiedBy = actorId;
    payment.verification.verificationDate = completedAt;
  }
  await payment.save({ session });

  bill.status = 'paid';
  await bill.save({ session });

  const { receipts } = await issuePaymentReceipts({
    session,
    societyId,
    bill,
    payment,
    paymentDate: completedAt,
    actorId,
    source,
  });
  const auditEntries = [
    {
      society: societyId,
      actor: actorId || payment.payer,
      action: gatewayPayment ? 'PAYMENT_COMPLETED' : 'PAYMENT_VERIFIED',
      entityType: 'Payment',
      entityId: payment._id,
      metadata: {
        billId: String(bill._id),
        amount: payment.amount,
        source,
      },
    },
    {
      society: societyId,
      actor: actorId || payment.payer,
      action: 'BILL_MARKED_PAID',
      entityType: 'Bill',
      entityId: bill._id,
      metadata: { paymentId: String(payment._id), source },
    },
    ...receipts.map((receipt) => ({
      society: societyId,
      actor: actorId || payment.payer,
      action: 'RECEIPT_ISSUED',
      entityType: 'Receipt',
      entityId: receipt._id,
      metadata: {
        billId: String(bill._id),
        paymentId: String(payment._id),
        chargeType: receipt.chargeType,
        amountReceived: receipt.amountReceived,
        source,
      },
    })),
  ];
  await AuditLog.create(auditEntries, { session, ordered: true });
  return {
    payment: toPaymentDTO(payment),
    receipts: receipts.map(toReceiptDTO),
  };
};

const submitOfflinePayment = async ({
  societyId,
  billId,
  userId,
  membership,
  offlineMode,
  transactionReference,
}) => {
  const bill = await Bill.findOne({ _id: billId, society: societyId });
  if (!bill) throw new AppError('Bill not found in this society', 404);
  if (
    membership.role === RESIDENT_ROLE &&
    String(bill.flat) !== assertResidentFlat(membership)
  ) {
    throw new AppError('Bill not found in this society', 404);
  }
  if (bill.status === 'paid') {
    throw new AppError('This bill has already been paid', 409);
  }
  const [pendingPayment, completedPayment, activeOnlinePayment] = await Promise.all([
    Payment.exists({
      bill: bill._id,
      society: societyId,
      paymentMethod: 'offline',
      status: 'pending_verification',
    }),
    Payment.exists({
      bill: bill._id,
      society: societyId,
      status: 'completed',
    }),
    Payment.exists({
      bill: bill._id,
      society: societyId,
      paymentMethod: 'online',
      status: 'initiated',
    }),
  ]);
  if (pendingPayment) {
    throw new AppError('A payment is already awaiting verification for this bill', 409);
  }
  if (completedPayment) {
    throw new AppError('This bill already has a completed payment', 409);
  }
  if (activeOnlinePayment) {
    throw new AppError('An online payment is already in progress for this bill', 409);
  }

  let payment;
  try {
    payment = await Payment.create({
      society: societyId,
      flat: bill.flat,
      bill: bill._id,
      payer: userId,
      paymentMethod: 'offline',
      offlineMode,
      transactionReference,
      amount: bill.totalAmount,
      status: 'pending_verification',
    });
  } catch (error) {
    if (error.code === 11000) {
      throw new AppError(
        'An active payment already uses this transaction reference',
        409
      );
    }
    throw error;
  }
  if (bill.dueDate < new Date() && bill.status === 'unpaid') {
    bill.status = 'overdue';
    await bill.save();
  }
  await audit({
    societyId,
    actorId: userId,
    action: 'PAYMENT_OFFLINE_SUBMITTED',
    entityType: 'Payment',
    entityId: payment._id,
    metadata: { billId: String(bill._id), amount: payment.amount, offlineMode },
  });
  return toPaymentDTO(payment);
};

const verifyOfflinePayment = async ({
  societyId,
  paymentId,
  actorId,
  decision,
  rejectionReason,
}) => {
  if (!mongoose.Types.ObjectId.isValid(paymentId)) {
    throw new AppError('Invalid paymentId format', 400);
  }

  const session = await mongoose.startSession();
  let result;
  try {
    await session.withTransaction(async () => {
      const payment = await Payment.findOne({
        _id: paymentId,
        society: societyId,
        paymentMethod: 'offline',
      }).session(session);
      if (!payment) {
        throw new AppError('Offline payment not found in this society', 404);
      }
      if (payment.status !== 'pending_verification') {
        throw new AppError('Only pending offline payments can be verified', 409);
      }
      if (String(payment.payer) === String(actorId)) {
        throw new AppError('Treasurers cannot verify their own payments', 403);
      }

      if (decision === 'reject') {
        payment.status = 'rejected';
        payment.verification.rejectionReason = rejectionReason;
        await payment.save({ session });
        await AuditLog.create(
          [{
            society: societyId,
            actor: actorId,
            action: 'PAYMENT_REJECTED',
            entityType: 'Payment',
            entityId: payment._id,
            metadata: { rejectionReason },
          }],
          { session }
        );
        result = { payment: toPaymentDTO(payment), receipts: [] };
        return;
      }

      result = await completePaymentInTransaction({
        session,
        societyId,
        paymentId: payment._id,
        actorId,
        source: 'offline_treasurer_approval',
      });
    });
  } catch (error) {
    if (error.code === 11000) {
      throw new AppError('The payment or its receipts have already been issued', 409);
    }
    throw error;
  } finally {
    await session.endSession();
  }
  return result;
};

const buildRazorpayOrderResponse = (payment, { reused = false } = {}) => {
  const { keyId } = getRazorpayConfig();
  return {
    paymentId: String(payment._id),
    orderId: payment.gatewayOrderId,
    amount: toPaise(payment.amount),
    currency: payment.gatewayCurrency || 'INR',
    keyId,
    status: payment.status,
    reused,
  };
};

const saveGatewayState = async (payment, updates) => {
  Object.assign(payment, updates);
  if (updates.gatewayOrderId !== undefined || updates.gatewayPaymentId !== undefined) {
    payment.$locals.allowGatewayUpdate = true;
  }
  await payment.save();
  return payment;
};

const reconcileOnlineAttempt = async ({ payment, actorId = null }) => {
  if (!payment.gatewayOrderId) {
    throw new AppError(
      'This payment order has an uncertain gateway outcome. Retry after reconciliation.',
      409
    );
  }

  let order;
  try {
    order = await RazorpayGateway.fetchOrder(payment.gatewayOrderId);
  } catch (error) {
    throw gatewayUnavailable(error);
  }

  const expectedAmount = toPaise(payment.amount);
  if (Number(order.amount) !== expectedAmount || order.currency !== 'INR') {
    await saveGatewayState(payment, {
      gatewayOrderState: 'uncertain',
      gatewayStatus: 'uncertain',
    });
    throw new AppError('The Razorpay order does not match the bill amount or currency', 409);
  }

  let gatewayPayments;
  try {
    gatewayPayments = await RazorpayGateway.fetchOrderPayments(payment.gatewayOrderId);
  } catch (error) {
    throw gatewayUnavailable(error);
  }
  const payments = Array.isArray(gatewayPayments?.items) ? gatewayPayments.items : [];
  const captured = payments.find(
    (candidate) =>
      candidate.order_id === payment.gatewayOrderId &&
      candidate.status === 'captured'
  );
  if (captured) {
    return completeOnlinePayment({
      societyId: String(payment.society),
      paymentId: payment._id,
      actorId: actorId || payment.payer,
      gatewayPayment: captured,
      source: 'razorpay_reconciliation',
    });
  }

  const failed = payments.find((candidate) => candidate.status === 'failed');
  await saveGatewayState(payment, {
    gatewayOrderState: ['created', 'attempted'].includes(order.status)
      ? 'created'
      : failed
      ? 'failed'
      : 'uncertain',
    gatewayStatus: failed?.status || order.status || 'uncertain',
    status: failed ? 'failed' : payment.status,
  });
  return {
    completed: false,
    order: buildRazorpayOrderResponse(payment, { reused: true }),
  };
};

const createRazorpayOrder = async ({ societyId, billId, userId, membership }) => {
  const flatId = assertResidentPaymentRole(membership);
  const bill = await Bill.findOne({ _id: billId, society: societyId, flat: flatId });
  if (!bill) throw new AppError('Bill not found in this society', 404);
  if (bill.status === 'paid') {
    throw new AppError('This bill has already been paid', 409);
  }

  const amount = Number(bill.totalAmount);
  const amountPaise = toPaise(amount);
  const [pendingOfflinePayment, completedPayment] = await Promise.all([
    Payment.exists({
      bill: bill._id,
      society: societyId,
      paymentMethod: 'offline',
      status: 'pending_verification',
    }),
    Payment.exists({ bill: bill._id, society: societyId, status: 'completed' }),
  ]);
  if (pendingOfflinePayment) {
    throw new AppError('An offline payment is already awaiting verification for this bill', 409);
  }
  if (completedPayment) {
    throw new AppError('This bill already has a completed payment', 409);
  }
  let payment = await Payment.findOne({
    society: societyId,
    flat: flatId,
    bill: bill._id,
    payer: userId,
    paymentMethod: 'online',
    status: 'initiated',
  });

  if (payment) {
    if (payment.gatewayOrderId && payment.gatewayOrderState !== 'uncertain') {
      return buildRazorpayOrderResponse(payment, { reused: true });
    }
    if (payment.gatewayOrderId && payment.gatewayOrderState === 'uncertain') {
      const reconciled = await reconcileOnlineAttempt({ payment, actorId: userId });
      if (reconciled.completed === false) return reconciled.order;
      return buildRazorpayOrderResponse(reconciled.payment, { reused: true });
    }
    throw new AppError(
      'Payment order creation is already in progress. Retry shortly without creating another payment.',
      409
    );
  }

  try {
    payment = await Payment.create({
      society: societyId,
      flat: flatId,
      bill: bill._id,
      payer: userId,
      paymentMethod: 'online',
      amount,
      gatewayCurrency: 'INR',
      gatewayAmount: amountPaise,
      gatewayOrderState: 'creating',
      status: 'initiated',
    });
  } catch (error) {
    if (error.code === 11000) {
      payment = await Payment.findOne({
        society: societyId,
        flat: flatId,
        bill: bill._id,
        paymentMethod: 'online',
        status: 'initiated',
      });
      if (payment?.gatewayOrderId) {
        return buildRazorpayOrderResponse(payment, { reused: true });
      }
      throw new AppError(
        'Another payment order is being created for this bill. Retry shortly.',
        409
      );
    }
    throw error;
  }

  let gatewayOrder;
  try {
    gatewayOrder = await RazorpayGateway.createOrder({
      amount: amountPaise,
      receipt: `SE-${String(payment._id)}`,
      notes: {
        society_id: String(societyId),
        bill_id: String(bill._id),
        payment_id: String(payment._id),
      },
    });
  } catch (error) {
    await saveGatewayState(payment, {
      gatewayOrderState: 'uncertain',
      gatewayStatus: 'uncertain',
    }).catch(() => {});
    throw gatewayUnavailable(error);
  }

  if (
    !gatewayOrder?.id ||
    Number(gatewayOrder.amount) !== amountPaise ||
    gatewayOrder.currency !== 'INR'
  ) {
    await saveGatewayState(payment, {
      gatewayOrderState: 'uncertain',
      gatewayStatus: 'uncertain',
    }).catch(() => {});
    throw new AppError('Razorpay returned an invalid order response', 502);
  }

  try {
    await saveGatewayState(payment, {
      gatewayOrderId: gatewayOrder.id,
      gatewayCurrency: gatewayOrder.currency,
      gatewayAmount: gatewayOrder.amount,
      gatewayStatus: gatewayOrder.status || 'created',
      gatewayOrderState: 'created',
    });
  } catch (error) {
    await saveGatewayState(payment, {
      gatewayOrderState: 'uncertain',
      gatewayStatus: 'uncertain',
    }).catch(() => {});
    throw gatewayUnavailable(error);
  }
  return buildRazorpayOrderResponse(payment);
};

const completeOnlinePayment = async ({
  societyId,
  paymentId,
  actorId,
  gatewayPayment,
  source,
}) => {
  const session = await mongoose.startSession();
  let result;
  try {
    await session.withTransaction(async () => {
      result = await completePaymentInTransaction({
        session,
        societyId,
        paymentId,
        actorId,
        source,
        gatewayPayment,
      });
    });
  } catch (error) {
    if (error.code === 11000) {
      throw new AppError('This online payment has already been completed', 409);
    }
    throw error;
  } finally {
    await session.endSession();
  }
  return result;
};

const verifyRazorpayPayment = async ({
  societyId,
  userId,
  membership,
  orderId,
  paymentId,
  signature,
}) => {
  const flatId = assertResidentPaymentRole(membership);
  const payment = await Payment.findOne({
    society: societyId,
    flat: flatId,
    payer: userId,
    paymentMethod: 'online',
    gatewayOrderId: orderId,
  });
  if (!payment) throw new AppError('Online payment order was not found', 404);

  if (payment.status === 'completed') {
    if (payment.gatewayPaymentId !== paymentId) {
      throw new AppError('This payment order was completed with another payment ID', 409);
    }
    const receipts = await Receipt.find({ payment: payment._id });
    return { payment: toPaymentDTO(payment), receipts: receipts.map(toReceiptDTO) };
  }
  if (payment.status !== 'initiated') {
    throw new AppError('This online payment is no longer active', 409);
  }

  if (!RazorpayGateway.verifyCheckoutSignature({ orderId: payment.gatewayOrderId, paymentId, signature })) {
    throw new AppError('Razorpay payment signature is invalid', 400);
  }

  let gatewayOrder;
  let gatewayPayment;
  try {
    [gatewayOrder, gatewayPayment] = await Promise.all([
      RazorpayGateway.fetchOrder(payment.gatewayOrderId),
      RazorpayGateway.fetchPayment(paymentId),
    ]);
  } catch (error) {
    throw gatewayUnavailable(error);
  }

  const expectedAmount = toPaise(payment.amount);
  if (
    gatewayOrder?.id !== payment.gatewayOrderId ||
    gatewayPayment?.order_id !== payment.gatewayOrderId ||
    Number(gatewayOrder?.amount) !== expectedAmount ||
    Number(gatewayPayment?.amount) !== expectedAmount ||
    gatewayOrder?.currency !== 'INR' ||
    gatewayPayment?.currency !== 'INR'
  ) {
    throw new AppError('Razorpay payment details do not match the bill', 409);
  }
  if (gatewayPayment.id !== paymentId) {
    throw new AppError('Razorpay payment ID does not match the fetched payment', 409);
  }
  if (gatewayPayment.status !== 'captured') {
    await saveGatewayState(payment, {
      gatewayStatus: gatewayPayment.status || 'uncertain',
      gatewayOrderState: 'uncertain',
    });
    throw new AppError('Razorpay payment has not been captured yet', 409);
  }

  return completeOnlinePayment({
    societyId,
    paymentId: payment._id,
    actorId: userId,
    gatewayPayment,
    source: 'razorpay_checkout_verification',
  });
};

const processRazorpayWebhook = async ({ eventType, payload }) => {
  const paymentEntity = payload?.payment?.entity;
  const orderEntity = payload?.order?.entity;
  const orderId = paymentEntity?.order_id || orderEntity?.id;
  if (!orderId) return { ignored: true };

  const localPayment = await Payment.findOne({
    gatewayOrderId: orderId,
    paymentMethod: 'online',
  });
  if (!localPayment) return { ignored: true };
  if (localPayment.status === 'completed') return { completed: true };

  if (eventType === 'payment.failed') {
    await saveGatewayState(localPayment, {
      gatewayPaymentId: paymentEntity?.id || undefined,
      gatewayStatus: 'failed',
      gatewayOrderState: 'failed',
      status: 'failed',
    });
    return { failed: true };
  }

  if (eventType === 'payment.authorized') {
    await saveGatewayState(localPayment, {
      gatewayPaymentId: paymentEntity?.id || undefined,
      gatewayStatus: 'authorized',
    });
    return { authorized: true };
  }

  if (!['payment.captured', 'order.paid'].includes(eventType)) {
    return { ignored: true };
  }

  let gatewayPayment = paymentEntity;
  try {
    const gatewayOrder = await RazorpayGateway.fetchOrder(orderId);
    if (!gatewayPayment?.id) {
      const payments = await RazorpayGateway.fetchOrderPayments(orderId);
      gatewayPayment = (payments?.items || []).find(
        (candidate) => candidate.order_id === orderId && candidate.status === 'captured'
      );
    } else {
      gatewayPayment = await RazorpayGateway.fetchPayment(gatewayPayment.id);
    }
    if (
      !gatewayPayment ||
      !['attempted', 'paid'].includes(gatewayOrder.status) ||
      gatewayPayment.status !== 'captured'
    ) {
      return { pending: true };
    }
    const expectedAmount = toPaise(localPayment.amount);
    if (
      gatewayOrder.id !== orderId ||
      gatewayPayment.order_id !== orderId ||
      Number(gatewayOrder.amount) !== expectedAmount ||
      Number(gatewayPayment.amount) !== expectedAmount ||
      gatewayOrder.currency !== 'INR' ||
      gatewayPayment.currency !== 'INR'
    ) {
      throw new AppError('Razorpay webhook payment details do not match the bill', 409);
    }
  } catch (error) {
    if (error instanceof AppError && error.statusCode === 409) throw error;
    throw gatewayUnavailable(error);
  }

  return completeOnlinePayment({
    societyId: String(localPayment.society),
    paymentId: localPayment._id,
    actorId: localPayment.payer,
    gatewayPayment,
    source: `razorpay_webhook:${eventType}`,
  });
};

const claimWebhookEvent = async ({
  eventId,
  eventType,
  gatewayOrderId,
  gatewayPaymentId,
  payloadHash,
}) => {
  try {
    return {
      event: await PaymentWebhookEvent.create({
        eventId,
        eventType,
        gatewayOrderId,
        gatewayPaymentId,
        payloadHash,
        status: 'processing',
      }),
      duplicate: false,
    };
  } catch (error) {
    if (error.code !== 11000) throw error;
    const existing = await PaymentWebhookEvent.findOne({ provider: 'razorpay', eventId });
    return { event: existing, duplicate: true };
  }
};

const markWebhookEvent = async ({ eventId, status, failureMessage = null }) =>
  PaymentWebhookEvent.updateOne(
    { provider: 'razorpay', eventId },
    {
      $set: {
        status,
        failureMessage,
        processedAt: status === 'completed' ? new Date() : null,
      },
    }
  );

const listReceipts = async ({ societyId, membership, filters }) => {
  const query = { society: societyId };
  if (membership.role === RESIDENT_ROLE) {
    const ownFlat = assertResidentFlat(membership);
    query.flat = filters.flatId && filters.flatId !== ownFlat ? null : ownFlat;
  } else if (filters.flatId) {
    query.flat = filters.flatId;
  }
  if (filters.chargeType) query.chargeType = filters.chargeType;

  const [receipts, total] = await Promise.all([
    Receipt.find(query)
      .sort({ issuedAt: -1 })
      .skip((filters.page - 1) * filters.limit)
      .limit(filters.limit),
    Receipt.countDocuments(query),
  ]);
  return {
    receipts: receipts.map(toReceiptDTO),
    pagination: buildPagination(filters.page, filters.limit, total),
  };
};

const getReceipt = async ({ societyId, receiptId, membership }) => {
  if (!mongoose.Types.ObjectId.isValid(receiptId)) {
    throw new AppError('Invalid receiptId format', 400);
  }
  const receipt = await Receipt.findOne({ _id: receiptId, society: societyId });
  if (!receipt) throw new AppError('Receipt not found in this society', 404);
  if (
    membership.role === RESIDENT_ROLE &&
    String(receipt.flat) !== assertResidentFlat(membership)
  ) {
    throw new AppError('Receipt not found in this society', 404);
  }
  return toReceiptDTO(receipt);
};

const dashboardOverdueExpression = (now) => ({
  $or: [
    { $eq: ['$status', 'overdue'] },
    {
      $and: [
        { $eq: ['$status', 'unpaid'] },
        { $lt: ['$dueDate', now] },
      ],
    },
  ],
});

const dashboardBillPipeline = ({ societyId, flatId, now }) => {
  const match = { society: societyId, ...(flatId ? { flat: flatId } : {}) };
  const overdue = dashboardOverdueExpression(now);
  return [
    { $match: match },
    {
      $facet: {
        totals: [
          {
            $group: {
              _id: null,
              count: { $sum: 1 },
              billedAmount: { $sum: '$totalAmount' },
              outstandingAmount: {
                $sum: {
                  $cond: [{ $eq: ['$status', 'paid'] }, 0, '$totalAmount'],
                },
              },
              overdueCount: { $sum: { $cond: [overdue, 1, 0] } },
              overdueAmount: {
                $sum: { $cond: [overdue, '$totalAmount', 0] },
              },
            },
          },
        ],
        nextDueDate: [
          { $match: { status: 'unpaid', dueDate: { $gte: now } } },
          { $sort: { dueDate: 1 } },
          { $limit: 1 },
          { $project: { _id: 0, dueDate: 1 } },
        ],
        flatCompliance: [
          { $group: {
            _id: '$flat',
            outstandingBills: {
              $sum: { $cond: [{ $eq: ['$status', 'paid'] }, 0, 1] },
            },
            overdueBills: { $sum: { $cond: [overdue, 1, 0] } },
          } },
          { $group: {
            _id: null,
            billedFlats: { $sum: 1 },
            fullyPaidFlats: {
              $sum: { $cond: [{ $eq: ['$outstandingBills', 0] }, 1, 0] },
            },
            flatsWithOutstanding: {
              $sum: { $cond: [{ $gt: ['$outstandingBills', 0] }, 1, 0] },
            },
            overdueFlats: {
              $sum: { $cond: [{ $gt: ['$overdueBills', 0] }, 1, 0] },
            },
          } },
        ],
      },
    },
  ];
};

const dashboardPaymentPipeline = ({ societyId, flatId, payerId }) => [
  {
    $match: {
      society: societyId,
      ...(flatId ? { flat: flatId } : {}),
      status: { $in: ['completed', 'pending_verification'] },
      ...(payerId
        ? {
            $or: [
              { status: 'completed' },
              { status: 'pending_verification', payer: payerId },
            ],
          }
        : {}),
    },
  },
  {
    $lookup: {
      from: Bill.collection.name,
      let: {
        paymentBill: '$bill',
        paymentSociety: '$society',
        paymentFlat: '$flat',
      },
      pipeline: [
        {
          $match: {
            $expr: {
              $and: [
                { $eq: ['$_id', '$$paymentBill'] },
                { $eq: ['$society', '$$paymentSociety'] },
                { $eq: ['$flat', '$$paymentFlat'] },
              ],
            },
          },
        },
        { $project: { status: 1 } },
      ],
      as: 'linkedBill',
    },
  },
  { $unwind: '$linkedBill' },
  {
    $match: {
      $expr: {
        $or: [
          {
            $and: [
              { $eq: ['$status', 'completed'] },
              { $eq: ['$linkedBill.status', 'paid'] },
            ],
          },
          {
            $and: [
              { $eq: ['$status', 'pending_verification'] },
              { $in: ['$linkedBill.status', ['unpaid', 'overdue']] },
            ],
          },
        ],
      },
    },
  },
  {
    $group: {
      _id: '$status',
      count: { $sum: 1 },
      amount: { $sum: '$amount' },
    },
  },
];

const dashboard = async ({ societyId, membership }) => {
  const isResident = membership.role === RESIDENT_ROLE;
  const societyObjectId = new mongoose.Types.ObjectId(societyId);
  const flatId = isResident
    ? new mongoose.Types.ObjectId(assertResidentFlat(membership))
    : null;
  const billMatch = {
    society: societyObjectId,
    ...(flatId ? { flat: flatId } : {}),
  };
  const now = new Date();

  const [billAggregates, paymentAggregates, flatCount, recentBills, recentPayments] =
    await Promise.all([
      Bill.aggregate(
        dashboardBillPipeline({ societyId: societyObjectId, flatId, now })
      ),
      Payment.aggregate(
        dashboardPaymentPipeline({
          societyId: societyObjectId,
          flatId,
          payerId: isResident
            ? new mongoose.Types.ObjectId(membership.userId)
            : null,
        })
      ),
      isResident
        ? Promise.resolve(null)
        : Flat.countDocuments({ society: societyObjectId }),
      Bill.find(billMatch)
        .populate('flat')
        .sort({ billingYear: -1, billingMonth: -1, createdAt: -1 })
        .limit(5),
      Payment.find({
        ...billMatch,
        status: { $in: ['initiated', 'pending_verification', 'completed', 'rejected', 'failed'] },
      })
        .populate('flat', 'wing flatNumber')
        .populate('bill', 'billNumber billingMonth billingYear')
        .sort({ createdAt: -1 })
        .limit(10),
    ]);

  const aggregate = billAggregates[0] || {};
  const billSummary = aggregate.totals?.[0] || {};
  const nextDueDate = aggregate.nextDueDate?.[0]?.dueDate || null;
  const flatSummary = aggregate.flatCompliance?.[0] || {};
  const paymentSummary = paymentAggregates.reduce(
    (summary, payment) => {
      if (payment._id === 'completed') {
        summary.completedAmount += payment.amount || 0;
      }
      if (payment._id === 'pending_verification') {
        summary.pendingCount += payment.count || 0;
        summary.pendingAmount += payment.amount || 0;
      }
      return summary;
    },
    { completedAmount: 0, pendingCount: 0, pendingAmount: 0 }
  );

  const result = {
    role: membership.role,
    ...(isResident ? { flatId: String(flatId) } : { flats: { total: flatCount } }),
    bills: {
      count: billSummary.count || 0,
      billedAmount: billSummary.billedAmount || 0,
      outstandingAmount: billSummary.outstandingAmount || 0,
      overdueCount: billSummary.overdueCount || 0,
      overdueAmount: billSummary.overdueAmount || 0,
      nextDueDate,
    },
    collections: { completedAmount: paymentSummary.completedAmount },
    pendingPaymentVerifications: {
      count: paymentSummary.pendingCount,
      amount: paymentSummary.pendingAmount,
    },
    recentBills: recentBills.map((bill) => toBillDTO(bill, bill.flat)),
    recentPayments: recentPayments.map(toPaymentDTO),
  };

  if (!isResident) {
    result.flatCompliance = {
      billedFlats: flatSummary.billedFlats || 0,
      fullyPaidFlats: flatSummary.fullyPaidFlats || 0,
      flatsWithOutstanding: flatSummary.flatsWithOutstanding || 0,
      overdueFlats: flatSummary.overdueFlats || 0,
    };
  }
  return result;
};

module.exports = {
  calculateBillCharges,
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
  verifyOfflinePayment,
  createRazorpayOrder,
  verifyRazorpayPayment,
  processRazorpayWebhook,
  claimWebhookEvent,
  markWebhookEvent,
  listReceipts,
  getReceipt,
  dashboard,
};
