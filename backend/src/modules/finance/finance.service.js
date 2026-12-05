const mongoose = require('mongoose');
const AppError = require('../../utils/appError');
const Society = require('../societies/society.model');
const Flat = require('../flats/flat.model');
const Membership = require('../memberships/membership.model');
const Bill = require('../bills/bill.model');
const Payment = require('../payments/payment.model');
const Receipt = require('../receipts/receipt.model');
const AuditLog = require('../audit/auditLog.model');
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
  const [pendingPayment, completedPayment] = await Promise.all([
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
  ]);
  if (pendingPayment) {
    throw new AppError('A payment is already awaiting verification for this bill', 409);
  }
  if (completedPayment) {
    throw new AppError('This bill already has a completed payment', 409);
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

      const bill = await Bill.findOne({
        _id: payment.bill,
        society: societyId,
        flat: payment.flat,
      }).session(session);
      if (!bill) throw new AppError('Bill linked to payment was not found', 409);
      if (bill.status === 'paid') {
        throw new AppError('Bill already has a completed payment', 409);
      }

      const verifiedAt = new Date();
      payment.status = 'completed';
      payment.verification.verifiedBy = actorId;
      payment.verification.verificationDate = verifiedAt;
      await payment.save({ session });

      bill.status = 'paid';
      await bill.save({ session });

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
        paymentDate: verifiedAt,
        issuedAt: verifiedAt,
      }));
      const receipts = receiptDocs.length
        ? await Receipt.create(receiptDocs, { session })
        : [];
      const auditEntries = [
        {
          society: societyId,
          actor: actorId,
          action: 'PAYMENT_VERIFIED',
          entityType: 'Payment',
          entityId: payment._id,
          metadata: { billId: String(bill._id), amount: payment.amount },
        },
        {
          society: societyId,
          actor: actorId,
          action: 'BILL_MARKED_PAID',
          entityType: 'Bill',
          entityId: bill._id,
          metadata: { paymentId: String(payment._id) },
        },
        ...receipts.map((receipt) => ({
          society: societyId,
          actor: actorId,
          action: 'RECEIPT_ISSUED',
          entityType: 'Receipt',
          entityId: receipt._id,
          metadata: {
            billId: String(bill._id),
            paymentId: String(payment._id),
            chargeType: receipt.chargeType,
            amountReceived: receipt.amountReceived,
          },
        })),
      ];
      await AuditLog.create(auditEntries, { session });
      result = {
        payment: toPaymentDTO(payment),
        receipts: receipts.map(toReceiptDTO),
      };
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

const dashboard = async ({ societyId, membership }) => {
  const now = new Date();
  if (membership.role === RESIDENT_ROLE) {
    const flat = assertResidentFlat(membership);
    const [billStats, paymentStats, bills, payments] = await Promise.all([
      Bill.aggregate([
        { $match: { society: new mongoose.Types.ObjectId(societyId), flat: new mongoose.Types.ObjectId(flat) } },
        {
          $group: {
            _id: null,
            billCount: { $sum: 1 },
            billed: { $sum: '$totalAmount' },
            outstanding: {
              $sum: { $cond: [{ $eq: ['$status', 'paid'] }, 0, '$totalAmount'] },
            },
            overdueCount: {
              $sum: {
                $cond: [
                  {
                    $or: [
                      { $eq: ['$status', 'overdue'] },
                      {
                        $and: [
                          { $eq: ['$status', 'unpaid'] },
                          { $lt: ['$dueDate', now] },
                        ],
                      },
                    ],
                  },
                  1,
                  0,
                ],
              },
            },
            overdueAmount: {
              $sum: {
                $cond: [
                  {
                    $or: [
                      { $eq: ['$status', 'overdue'] },
                      {
                        $and: [
                          { $eq: ['$status', 'unpaid'] },
                          { $lt: ['$dueDate', now] },
                        ],
                      },
                    ],
                  },
                  '$totalAmount',
                  0,
                ],
              },
            },
          },
        },
      ]),
      Payment.aggregate([
        { $match: { society: new mongoose.Types.ObjectId(societyId), flat: new mongoose.Types.ObjectId(flat) } },
        {
          $group: {
            _id: null,
            pendingVerification: {
              $sum: { $cond: [{ $eq: ['$status', 'pending_verification'] }, 1, 0] },
            },
          },
        },
      ]),
      Bill.find({ society: societyId, flat }).sort({ billingYear: -1, billingMonth: -1 }).limit(5),
      Payment.find({ society: societyId, flat })
        .populate('flat', 'wing flatNumber')
        .populate('bill', 'billNumber billingMonth billingYear')
        .sort({ createdAt: -1 })
        .limit(5),
    ]);
    return {
      role: membership.role,
      flatId: flat,
      bills: {
        count: billStats[0]?.billCount || 0,
        billedAmount: billStats[0]?.billed || 0,
        outstandingAmount: billStats[0]?.outstanding || 0,
        overdueCount: billStats[0]?.overdueCount || 0,
        overdueAmount: billStats[0]?.overdueAmount || 0,
      },
      pendingPaymentVerifications: paymentStats[0]?.pendingVerification || 0,
      recentBills: bills.map((bill) => toBillDTO(bill)),
      recentPayments: payments.map(toPaymentDTO),
    };
  }

  const [flatCount, billStats, paymentStats] = await Promise.all([
    Flat.countDocuments({ society: societyId }),
    Bill.aggregate([
      { $match: { society: new mongoose.Types.ObjectId(societyId) } },
      {
        $group: {
          _id: null,
          billCount: { $sum: 1 },
          billed: { $sum: '$totalAmount' },
          outstanding: {
            $sum: { $cond: [{ $eq: ['$status', 'paid'] }, 0, '$totalAmount'] },
          },
          overdueCount: {
            $sum: {
              $cond: [
                {
                  $or: [
                    { $eq: ['$status', 'overdue'] },
                    {
                      $and: [
                        { $eq: ['$status', 'unpaid'] },
                        { $lt: ['$dueDate', now] },
                      ],
                    },
                  ],
                },
                1,
                0,
              ],
            },
          },
          overdueAmount: {
            $sum: {
              $cond: [
                {
                  $or: [
                    { $eq: ['$status', 'overdue'] },
                    {
                      $and: [
                        { $eq: ['$status', 'unpaid'] },
                        { $lt: ['$dueDate', now] },
                      ],
                    },
                  ],
                },
                '$totalAmount',
                0,
              ],
            },
          },
        },
      },
    ]),
    Payment.aggregate([
      { $match: { society: new mongoose.Types.ObjectId(societyId) } },
      {
        $group: {
          _id: null,
          collected: {
            $sum: { $cond: [{ $eq: ['$status', 'completed'] }, '$amount', 0] },
          },
          pendingVerification: {
            $sum: { $cond: [{ $eq: ['$status', 'pending_verification'] }, 1, 0] },
          },
          pendingAmount: {
            $sum: {
              $cond: [{ $eq: ['$status', 'pending_verification'] }, '$amount', 0],
            },
          },
        },
      },
    ]),
  ]);
  const billSummary = billStats[0] || {};
  const paymentSummary = paymentStats[0] || {};
  return {
    role: membership.role,
    flats: { total: flatCount },
    bills: {
      count: billSummary.billCount || 0,
      billedAmount: billSummary.billed || 0,
      outstandingAmount: billSummary.outstanding || 0,
      overdueCount: billSummary.overdueCount || 0,
      overdueAmount: billSummary.overdueAmount || 0,
    },
    collections: { completedAmount: paymentSummary.collected || 0 },
    pendingPaymentVerifications: {
      count: paymentSummary.pendingVerification || 0,
      amount: paymentSummary.pendingAmount || 0,
    },
  };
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
  listReceipts,
  getReceipt,
  dashboard,
};
